#!/usr/bin/env bash

set -euo pipefail

smoke_dir="$(mktemp -d)"
smoke_log="$smoke_dir/calcit-wss-server.log"
server_pid=""
calcit_bin="${CALCIT_BIN:-calcit}"

cleanup() {
  if [[ -n "$server_pid" ]] && kill -0 "$server_pid" 2>/dev/null; then
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
  fi
  rm -rf "$smoke_dir"
}
trap cleanup EXIT

for callback_type in String Number; do
  if [[ "$callback_type" == String ]]; then
    callback='fn (id)
  fn-type $ Fn String (-> Unit)
  , &unit'
  else
    callback='fn (id)
  fn-type $ Fn Number (-> Number)
  , 1'
  fi
  if "$calcit_bin" calcit.cirru eval --dep ./ -- "ns app.main \$ :require
  wss.core :refer \$ wss-each!
wss-each! \$ $callback" >"$smoke_dir/wrong-$callback_type.log" 2>&1; then
    echo "Calcit accepted an invalid iteration callback: $callback_type" >&2
    exit 1
  fi
  grep -q 'E_FN_ARG_TYPE_MISMATCH' "$smoke_dir/wrong-$callback_type.log"
done

if "$calcit_bin" calcit.cirru eval --dep ./ -- 'ns app.main $ :require
  wss.util :refer $ get-dylib-path
&call-dylib-edn (get-dylib-path |/dylibs/libcalcit_wss) |wss_each' >"$smoke_dir/wrong-abi.log" 2>&1; then
  echo "Calcit accepted the callback export as a synchronous buffer method" >&2
  exit 1
fi
grep -q 'wss_each_calcit_ffi_v1' "$smoke_dir/wrong-abi.log"

if "$calcit_bin" calcit.cirru eval --dep ./ -- 'ns app.main $ :require
  wss.core :refer $ wss-serve!
wss-serve! ({}) (fn (event) &unit) 7' >"$smoke_dir/wrong-bind-type.log" 2>&1; then
  echo "Calcit accepted a non-String bind address" >&2
  exit 1
fi
grep -q 'E_FN_ARG_TYPE_MISMATCH' "$smoke_dir/wrong-bind-type.log"

"$calcit_bin" calcit.cirru eval --dep ./ -- 'ns app.main $ :require
  wss.core :refer $ wss-serve! wss-each! wss-send! wss-metrics

let
    task-ref $ ref $ assert-type (Option :none) $ Option FfiTask
    each-count $ ref 0
    task $ wss-serve!
      {} (:port 19001)
      fn (event)
        match event
          (:message client-id text)
            do
              assert= &unit $ wss-each! $ fn (connected-id)
                assert= client-id connected-id
                assert= 0 $ deref each-count
                reset! each-count 1
                match (wss-send! connected-id |from-calcit)
                  (:accepted)
                    do
                      println $ wss-metrics
                      println |checked-each-callback-once
                      let
                          task-option $ deref task-ref
                        if (task-option .some?)
                          .cancel-with! (task-option .unwrap) :smoke-complete
                          raise |missing-wss-task
                  _ $ raise |unexpected-send-outcome
              assert= 0 $ deref each-count
              println |checked-each-start-before-callback
              , &unit
          _ &unit
      , (Some |127.0.0.1)
  reset! task-ref $ Option :some task
  , task' >"$smoke_log" 2>&1 &
server_pid="$!"

server_ready=""
for _ in {1..100}; do
  if grep -q 'WebSocket server started at port 19001 (127.0.0.1)' "$smoke_log"; then
    server_ready=1
    break
  fi
  if ! kill -0 "$server_pid" 2>/dev/null; then
    cat "$smoke_log"
    echo "Calcit WebSocket server exited before listening" >&2
    exit 1
  fi
  sleep 0.05
done

if [[ -z "$server_ready" ]]; then
  cat "$smoke_log"
  echo "Calcit WebSocket server did not start listening in time" >&2
  exit 1
fi

cargo run --locked --quiet --example smoke_client -- 19001

for _ in {1..100}; do
  if ! kill -0 "$server_pid" 2>/dev/null; then
    break
  fi
  sleep 0.05
done

if kill -0 "$server_pid" 2>/dev/null; then
  cat "$smoke_log"
  echo "Calcit host did not exit after WebSocket cancellation" >&2
  exit 1
fi

if ! wait "$server_pid"; then
  cat "$smoke_log"
  echo "Calcit WebSocket smoke exited unsuccessfully" >&2
  exit 1
fi
server_pid=""

if grep -q '\[Error\]' "$smoke_log"; then
  cat "$smoke_log"
  echo "Calcit WebSocket smoke reported an async FFI error" >&2
  exit 1
fi

if ! grep -q 'WssMetrics' "$smoke_log" || ! grep -q 'checked-each-callback-once' "$smoke_log" || ! grep -q 'checked-each-start-before-callback' "$smoke_log"; then
  cat "$smoke_log"
  echo "Calcit WebSocket smoke did not complete metrics and checked iteration" >&2
  exit 1
fi

cat "$smoke_log"

if command -v node >/dev/null 2>&1 && node -e 'process.exit(typeof WebSocket === "function" ? 0 : 1)'; then
  close_log="$smoke_dir/calcit-wss-clean-close.log"
  "$calcit_bin" calcit.cirru eval --dep ./ -- 'ns app.main $ :require
  wss.core :refer $ wss-serve! wss-send!
let
    task-ref $ ref $ assert-type (Option :none) $ Option FfiTask
    disconnects $ ref 0
    task $ wss-serve!
      {} (:port 19004)
      fn (event)
        match event
          (:connect client-id)
            do
              wss-send! client-id |hello
              , &unit
          (:disconnect client-id)
            let ((n (+ 1 (deref disconnects))))
              reset! disconnects n
              if (>= n 2)
                let ((t (deref task-ref)))
                  if (t .some?) (.cancel-with! (t .unwrap) :clean-close-smoke-done) &unit
                , &unit
          _ &unit
      , (Some |127.0.0.1)
  reset! task-ref $ Option :some task
  , task' >"$close_log" 2>&1 &
  server_pid="$!"

  server_ready=""
  for _ in {1..100}; do
    if grep -q 'WebSocket server started at port 19004 (127.0.0.1)' "$close_log"; then
      server_ready=1
      break
    fi
    if ! kill -0 "$server_pid" 2>/dev/null; then
      cat "$close_log"
      echo "Clean-close smoke server exited before listening" >&2
      exit 1
    fi
    sleep 0.05
  done
  if [[ -z "$server_ready" ]]; then
    cat "$close_log"
    echo "Clean-close smoke server did not start listening in time" >&2
    exit 1
  fi

  node -e '
    async function runCase(label, closeArgs) {
      return new Promise((resolve, reject) => {
        const ws = new WebSocket("ws://127.0.0.1:19004");
        const timer = setTimeout(() => reject(new Error(`${label}: close timed out`)), 5000);
        let errors = 0;
        ws.onmessage = () => ws.close(...closeArgs);
        ws.onerror = () => { errors += 1; };
        ws.onclose = (e) => {
          clearTimeout(timer);
          resolve({ code: e.code, reason: e.reason, wasClean: e.wasClean, errors });
        };
      });
    }
    (async () => {
      const explicit = await runCase("explicit-1000", [1000, "test complete"]);
      if (explicit.code !== 1000 || explicit.reason !== "test complete" || !explicit.wasClean || explicit.errors !== 0) {
        console.error("Unexpected explicit close result:", explicit);
        process.exit(1);
      }
      const fallback = await runCase("default-close", []);
      if (!fallback.wasClean || fallback.errors !== 0) {
        console.error("Unexpected default close result:", fallback);
        process.exit(1);
      }
      console.log("Verified clean WebSocket close handshake:", { explicit, fallback });
    })().catch((err) => {
      console.error(err);
      process.exit(1);
    });
  '

  for _ in {1..100}; do
    if ! kill -0 "$server_pid" 2>/dev/null; then
      break
    fi
    sleep 0.05
  done
  if kill -0 "$server_pid" 2>/dev/null; then
    cat "$close_log"
    echo "Clean-close smoke server did not exit after cancellation" >&2
    exit 1
  fi
  wait "$server_pid"
  server_pid=""
  cat "$close_log"
fi

smoke_log="$smoke_dir/calcit-wss-callback-error.log"
"$calcit_bin" calcit.cirru eval --dep ./ -- 'ns app.main $ :require
  wss.core :refer $ wss-serve! wss-each!
let
    task-ref $ ref $ assert-type (Option :none) $ Option FfiTask
    task $ wss-serve!
      {} (:port 19002)
      fn (event)
        match event
          (:message client-id text)
            wss-each! $ fn (connected-id)
              assert= client-id connected-id
              .cancel-with! ((deref task-ref) .unwrap) :callback-error-smoke
              raise |checked-each-callback-error
          _ &unit
      , (Some |127.0.0.1)
  reset! task-ref $ Option :some task
  , task' >"$smoke_log" 2>&1 &
server_pid="$!"

server_ready=""
for _ in {1..100}; do
  if grep -q 'WebSocket server started at port 19002 (127.0.0.1)' "$smoke_log"; then
    server_ready=1
    break
  fi
  if ! kill -0 "$server_pid" 2>/dev/null; then
    cat "$smoke_log"
    echo "Callback error smoke exited before listening" >&2
    exit 1
  fi
  sleep 0.05
done
if [[ -z "$server_ready" ]]; then
  cat "$smoke_log"
  echo "Callback error smoke did not start listening in time" >&2
  exit 1
fi

cargo run --locked --quiet --example smoke_client -- 19002 --expect-close
for _ in {1..100}; do
  if ! kill -0 "$server_pid" 2>/dev/null; then
    break
  fi
  sleep 0.05
done
if kill -0 "$server_pid" 2>/dev/null; then
  cat "$smoke_log"
  echo "Callback error smoke did not release the server" >&2
  exit 1
fi
# Calcit 0.29 propagates this deliberate async callback failure to exit 1.
callback_status=0
wait "$server_pid" || callback_status=$?
if [[ "$callback_status" -ne 1 ]]; then
  cat "$smoke_log"
  echo "Callback error smoke expected exit 1, got $callback_status" >&2
  exit 1
fi
server_pid=""
grep -q '\[Error\].*checked-each-callback-error' "$smoke_log"
cat "$smoke_log"

# Verify WASI realtime Component hosting (wss.realtime + wss.wasi)
wasi_snapshot="$smoke_dir/realtime-smoke.cirru"
wasi_component_dir="$smoke_dir/wasi-out"
wasi_storage="$smoke_dir/realtime-state.cirru"
wasi_log="$smoke_dir/wasi-host.log"

cat <<'EOF' >"$wasi_snapshot"
{} (:package |wss-wasi-smoke)
  :entries $ {} $ :default
    {} (:description |) (:init-fn 'wasi-smoke.main/main!) (:mode :native) (:reload-fn 'wasi-smoke.main/reload!) (:target :wasm)
      :feature-policy $ {}
      :modules $ [] |calcit-wss/
      :type-slots $ {}
  :files $ {} $ 'wasi-smoke.main
    %{} 'FileEntry
      :defs $ {}
        '*last $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defref *last |empty
          :examples $ []
          :schema $ quote $ Ref String
        'main! $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defn main! () &unit
          :examples $ []
          :schema $ quote $ Fn (-> Unit)
        'reload! $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defn reload! () &unit
          :examples $ []
          :schema $ quote $ Fn (-> Unit)
        'init-state $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defwasm-export init-state (snapshot-edn)
            do
              when (not= snapshot-edn |)
                reset! *last snapshot-edn
              Result :ok &unit
          :examples $ []
          :schema $ quote $ Fn String
            -> $ Result Unit rt/EngineError
            :features :state
        'on-connect $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defwasm-export on-connect (sid now-ms)
            Result :ok $ rt/StepResult
              , :frames
                [] $ rt/OutboundFrame :sid sid :payload (str |connected: sid)
              , :dirty false :reel-length (rt/to-u32 1)
          :examples $ []
          :schema $ quote $ Fn UInt32 UInt64
            -> $ Result rt/StepResult rt/EngineError
            :features :state
        'on-message $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defwasm-export on-message (sid payload op-id now-ms)
            do
              reset! *last payload
              Result :ok $ rt/StepResult
                , :frames
                  [] $ rt/OutboundFrame :sid sid :payload (str |echo: payload)
                , :dirty true :reel-length (rt/to-u32 2)
          :examples $ []
          :schema $ quote $ Fn UInt32 String String UInt64
            -> $ Result rt/StepResult rt/EngineError
            :features :state
        'on-disconnect $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defwasm-export on-disconnect (sid now-ms)
            Result :ok $ rt/StepResult
              , :frames ([]) :dirty false :reel-length (rt/to-u32 2)
          :examples $ []
          :schema $ quote $ Fn UInt32 UInt64
            -> $ Result rt/StepResult rt/EngineError
            :features :state
        'export-snapshot $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defwasm-export export-snapshot () @*last
          :examples $ []
          :schema $ quote $ Fn (-> String) (:features :state)
      :ns $ %{} 'NsEntry (:doc |)
        :code $ quote $ ns wasi-smoke.main $ :require (wss.realtime :as rt)
EOF

mkdir -p "$smoke_dir/.calcit/modules"
ln -s "$(pwd)" "$smoke_dir/.calcit/modules/calcit-wss"
"$calcit_bin" "$wasi_snapshot" wasi --world realtime --emit-path "$wasi_component_dir/"

"$calcit_bin" calcit.cirru eval --dep ./ -- "ns app.main \$ :require
  wss.wasi :refer \$ wss-serve-realtime-component! RealtimeHostConfig
let
    task-ref \$ ref \$ assert-type (Option :none) \$ Option FfiTask
    cfg \$ RealtimeHostConfig :component-path \"|$wasi_component_dir/program.wasm\" :storage-path (Option :some \"|$wasi_storage\") :host |127.0.0.1 :port 19003 :max-memory-bytes 8388608
    task \$ wss-serve-realtime-component! cfg \$ fn (event)
      match event
        (:listening ws-url health-url)
          do
            println |wasi-listening ws-url health-url
            , &unit
        (:snapshot-saved n)
          do
            println |wasi-snapshot-saved n
            let ((t (deref task-ref)))
              if (t .some?) (.cancel-with! (t .unwrap) :wasi-smoke-complete) &unit
        (:error msg)
          raise msg
  reset! task-ref \$ Option :some task
  , task" >"$wasi_log" 2>&1 &
server_pid="$!"

server_ready=""
for _ in {1..100}; do
  if grep -q 'wasi-listening' "$wasi_log"; then
    server_ready=1
    break
  fi
  if ! kill -0 "$server_pid" 2>/dev/null; then
    cat "$wasi_log"
    echo "WASI realtime host exited before listening" >&2
    exit 1
  fi
  sleep 0.05
done
if [[ -z "$server_ready" ]]; then
  cat "$wasi_log"
  echo "WASI realtime host did not start listening in time" >&2
  exit 1
fi

cargo run --locked --quiet --example wasi_smoke_client -- 19003
for _ in {1..100}; do
  if ! kill -0 "$server_pid" 2>/dev/null; then
    break
  fi
  sleep 0.05
done
if kill -0 "$server_pid" 2>/dev/null; then
  cat "$wasi_log"
  echo "WASI realtime host did not exit after cancellation" >&2
  exit 1
fi
wait "$server_pid"
server_pid=""
grep -q 'wasi-snapshot-saved 2' "$wasi_log"
if [[ ! -f "$wasi_storage" ]] || [[ "$(cat "$wasi_storage")" != "ping-wasi" ]]; then
  echo "Expected persisted WASI snapshot 'ping-wasi', got: $(cat "$wasi_storage" 2>/dev/null || echo missing)" >&2
  exit 1
fi
cat "$wasi_log"
