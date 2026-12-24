
{}
  :about "|Machine-generated snapshot. Do not edit directly — changes will be overwritten. Use `calcit query` to inspect and `calcit edit`/`calcit tree` to modify. Run `calcit docs agents --contract` before mutations; use `--full` for first orientation or changed contract digest. Manual edits must follow format and schema conventions, then run `calcit edit format`."
  :package |wss
  :entries $ {}
    :default $ {} (:init-fn 'wss.test/main!) (:reload-fn 'wss.test/reload!) (:target :native)
      :modules $ []
    :demo $ {} (:init-fn 'wss.test/demo!) (:reload-fn 'wss.test/reload!) (:target :native)
      :modules $ []
  :files $ {}
    'wss.core $ %{} 'FileEntry
      :defs $ {}
        'WssClientMetrics $ %{} 'CodeEntry
          :code $ quote $ defstruct WssClientMetrics (:client-id Number) (:queue-depth Number) (:queue-bytes Number) (:oldest-age-ms Number)
          :schema $ quote StructDef
        'WssDisconnectMetrics $ %{} 'CodeEntry
          :code $ quote $ defstruct WssDisconnectMetrics (:peer-closed Number) (:server-cancelled Number) (:local-close Number) (:command-channel-closed Number) (:read-failed Number) (:write-failed Number)
          :schema $ quote StructDef
        'WssEvent $ %{} 'CodeEntry
          :code $ quote $ defenum WssEvent (:connect Number) (:disconnect Number) (:message Number String) (:blob Number Buffer)
          :schema $ quote EnumDef
        'WssMetrics $ %{} 'CodeEntry
          :code $ quote $ defstruct WssMetrics
            :clients $ List WssClientMetrics
            :send-outcomes WssSendMetrics
            :disconnect-reasons WssDisconnectMetrics
          :schema $ quote StructDef
        'WssSendMetrics $ %{} 'CodeEntry
          :code $ quote $ defstruct WssSendMetrics (:accepted Number) (:backpressured Number) (:too-large Number) (:closed Number)
          :schema $ quote StructDef
        'WssSendOutcome $ %{} 'CodeEntry
          :doc "|Outbound send result: accepted, backpressured, too-large, or closed."
          :code $ quote $ defenum WssSendOutcome (:accepted) (:backpressured) (:too-large) (:closed)
          :schema $ quote EnumDef
        'wss-each! $ %{} 'CodeEntry
          :doc "|遍历调用时已连接客户端的稳定快照。callback: Number -> Unit。实际 host 启动结果经运行时检查为 Unit 后返回；Unit 表示 one-shot 排队已启动，不表示回调已执行完成。回调随后通过 async-task-v1 host 队列执行，每个快照 id 一次；本迭代不提供取消句柄。"
          :code $ quote $ defn wss-each! (cb)
            &call-dylib-edn-fn (get-dylib-path |/dylibs/libcalcit_wss) |wss_each cb
            , &unit
          :ffi $ {} (:backend :native) (:invoke :async) (:symbol |wss_each) (:transport :async-task-v1)
          :schema $ quote $ Fn
            Fn Number $ -> Unit
            -> Unit
          :tests $ []
            %{} 'TestEntry (:name |empty-client-unit)
              :code $ quote $ assert= &unit
                wss-each! $ fn (client-id)
                  fn-type $ Fn Number $ -> Unit
                  raise |unexpected-client-in-empty-snapshot
              :tags $ #{} :ffi :native
            %{} 'TestEntry (:name |checked-unit-preserves-value)
              :code $ quote $ assert= &unit (decode-map-as &unit 'Unit)
              :tags $ #{} :ffi :native
            %{} 'TestEntry
              :expect-trap "|decode-map-as failed at $: expected &unit, got enum"
              :name |checked-unit-rejects-nil
              :code $ quote $ decode-map-as None 'Unit
              :tags $ #{} :ffi :native
            %{} 'TestEntry
              :expect-trap "|decode-map-as failed at $: expected &unit, got number"
              :name |checked-unit-rejects-number
              :code $ quote $ decode-map-as 1 'Unit
              :tags $ #{} :ffi :native
            %{} 'TestEntry (:expect-trap "|decode-map-as failed at $: expected &unit") (:name |checked-unit-rejects-string)
              :code $ quote $ decode-map-as |wrong 'Unit
              :tags $ #{} :ffi :native
        'wss-metrics $ %{} 'CodeEntry
          :doc "|Return a typed process-lifetime metrics snapshot with live per-client queue depth, bytes, oldest age, send outcomes, and disconnect reasons."
          :code $ quote $ defn wss-metrics ()
            decode-map-as
              &call-dylib-edn (get-dylib-path |/dylibs/libcalcit_wss) |wss_metrics
              , WssMetrics
          :ffi $ {} (:backend :native) (:invoke :sync) (:symbol |wss_metrics) (:transport :edn-buffer-v1)
          :schema $ quote $ Fn (-> WssMetrics)
        'wss-send! $ %{} 'CodeEntry
          :doc "|Try to enqueue a text message for one WebSocket client. Returns WssSendOutcome; backpressured and too-large are normal flow-control results."
          :code $ quote $ defn wss-send! (client message)
            let
                outcome $ &call-dylib-edn (get-dylib-path |/dylibs/libcalcit_wss) |wss_send client message
              match outcome
                (:accepted) (WssSendOutcome :accepted)
                (:backpressured) (WssSendOutcome :backpressured)
                (:too-large) (WssSendOutcome :too-large)
                (:closed) (WssSendOutcome :closed)
                _ $ raise $ str |unexpected-wss-send-outcome: outcome
          :ffi $ {} (:backend :native) (:invoke :sync) (:symbol |wss_send) (:transport :edn-buffer-v1)
          :schema $ quote $ Fn Number String (-> WssSendOutcome)
        'wss-serve! $ %{} 'CodeEntry
          :doc "|启动可取消的原生 WebSocket 服务；参数为 Map<Tag,Number> 选项、WssEvent -> Unit 回调，以及可省略的一个 String IP 地址。省略地址仍监听 0.0.0.0，端口默认 9001；显式使用 127.0.0.1 可限制为本机。仅接受 IPv4/IPv6 字面量，不解析域名、URL 或带端口文本。返回 FfiTask；通过 .cancel! / .cancel-with! 停止并清理连接。"
          :code $ quote $ defn wss-serve! (options cb bind-address)
            match bind-address
              (:none)
                ffi:task $ &call-dylib-edn-fn (get-dylib-path |/dylibs/libcalcit_wss) |wss_serve options cb
              (:some address)
                ffi:task $ &call-dylib-edn-fn (get-dylib-path |/dylibs/libcalcit_wss) |wss_serve options address cb
          :ffi $ {} (:backend :native) (:invoke :async) (:symbol |wss_serve) (:transport :async-task-v1)
          :schema $ quote $ Fn (Map Tag Number)
            Fn WssEvent $ -> Unit
            Option String
            -> FfiTask
          :tests $ []
            %{} 'TestEntry (:expect-trap "|failed to start with status 8") (:name |rejects-non-ip-bind-address-before-listening)
              :code $ quote $ wss-serve! ({})
                fn (event)
                  fn-type $ Fn WssEvent $ -> Unit
                  , &unit
                Some |localhost
              :tags $ #{} :bind-address :native
            %{} 'TestEntry (:expect-trap "|failed to start with status 8") (:name |rejects-host-port-bind-address-before-listening)
              :code $ quote $ wss-serve! ({})
                fn (event)
                  fn-type $ Fn WssEvent $ -> Unit
                  , &unit
                Some |127.0.0.1:9001
              :tags $ #{} :bind-address :native
      :ns $ %{} 'NsEntry $ :code
        quote $ ns wss.core $ :require
          wss.$meta :refer $ calcit-dirname
          wss.util :refer $ get-dylib-path
    'wss.realtime $ %{} 'FileEntry
      :defs $ {}
        'EngineError $ %{} 'CodeEntry
          :doc "|Closed component boundary error enum matching WIT declaration order"
          :code $ quote $ defenum EngineError (:invalid-wire String) (:invalid-snapshot String) (:unknown-op String)
          :schema $ quote EnumDef
        'OutboundFrame $ %{} 'CodeEntry
          :doc "|Outbound frame sent by a calcit:realtime@0.1.0 component to one connected session"
          :code $ quote $ defstruct OutboundFrame (:sid UInt32) (:payload String)
          :schema $ quote StructDef
        'StepResult $ %{} 'CodeEntry
          :doc "|Realtime step outcome matching WIT declaration order (frames, dirty, reel-length)"
          :code $ quote $ defstruct StepResult
            :frames $ List OutboundFrame
            :dirty Bool
            :reel-length UInt32
          :schema $ quote StructDef
        'classify-wire-error $ %{} 'CodeEntry
          :doc "|Classify a wire decode error string into EngineError :unknown-op or :invalid-wire"
          :code $ quote $ defn classify-wire-error (msg)
            if
              and
                &>= (&str:count msg) 8
                &= (&str:slice msg 0 8) "|Unknown "
              EngineError :unknown-op msg
              EngineError :invalid-wire msg
          :schema $ quote $ Fn String (-> EngineError)
          :tests $ [] $ %{} 'TestEntry (:name |cases)
            :code $ quote $ do
              assert= (classify-wire-error "|Unknown op :foo") (EngineError :unknown-op "|Unknown op :foo")
              assert= (classify-wire-error |bad-edn) (EngineError :invalid-wire |bad-edn)
        'to-u32 $ %{} 'CodeEntry
          :doc "|Clamp runtime Number to UInt32 for the WIT realtime boundary"
          :code $ quote $ defn to-u32 (n)
            match (number->uint32 n)
              (:ok v) v
              (:err _)
                .unwrap $ number->uint32 0
          :schema $ quote $ Fn Number (-> UInt32)
          :tests $ [] $ %{} 'TestEntry (:name |clamp)
            :code $ quote $ do
              assert= (to-u32 42)
                .unwrap $ number->uint32 42
              assert= (to-u32 -5)
                .unwrap $ number->uint32 0
        'to-u64 $ %{} 'CodeEntry
          :doc "|Clamp runtime Number to UInt64 for the WIT realtime boundary"
          :code $ quote $ defn to-u64 (n)
            match (number->uint64 n)
              (:ok v) v
              (:err _)
                .unwrap $ number->uint64 0
          :schema $ quote $ Fn Number (-> UInt64)
          :tests $ [] $ %{} 'TestEntry (:name |clamp)
            :code $ quote $ do
              assert= (to-u64 100)
                .unwrap $ number->uint64 100
              assert= (to-u64 -1)
                .unwrap $ number->uint64 0
      :ns $ %{} 'NsEntry $ :code
        quote $ ns wss.realtime
    'wss.test $ %{} 'FileEntry
      :defs $ {}
        'demo! $ %{} 'CodeEntry
          :code $ quote $ defn demo! ()
            wss-serve!
              {} $ :port 9001
              fn (income) (println income)
                wss-each! $ fn (id)
                  wss-send! id $ str "|hello from: " income
                  , &unit
            println "|demo started"
            , &unit
          :schema $ quote $ Fn (-> Unit) (:features :io)
        'main! $ %{} 'CodeEntry
          :code $ quote $ defn main! () (run-tests)
          :schema $ quote $ Fn (-> Unit) (:features :io)
        'reload! $ %{} 'CodeEntry
          :code $ quote $ defn reload! () (println "|did nothing on reload") &unit
          :schema $ quote $ Fn (-> Unit) (:features :io)
        'run-tests $ %{} 'CodeEntry
          :code $ quote $ defn run-tests () (println "|%%%% test for lib") (println calcit-filename calcit-dirname) &unit
          :schema $ quote $ Fn (-> Unit) (:features :io)
      :ns $ %{} 'NsEntry $ :code
        quote $ ns wss.test $ :require
          wss.core :refer $ wss-serve! wss-each! wss-send!
          wss.$meta :refer $ calcit-dirname calcit-filename
    'wss.util $ %{} 'FileEntry
      :defs $ {}
        'get-dylib-ext $ %{} 'CodeEntry
          :code $ quote $ defmacro get-dylib-ext ()
            match (&get-os) (:macos |.dylib) (:windows |.dll) (_ |.so)
          :schema $ quote $ Macro
            -> $ Expr String
            :capabilities :platform-read
        'get-dylib-path $ %{} 'CodeEntry
          :code $ quote $ defn get-dylib-path (p)
            str (or-current-path calcit-dirname) p $ get-dylib-ext
          :schema $ quote $ Fn String (-> String)
        'or-current-path $ %{} 'CodeEntry
          :code $ quote $ defn or-current-path (p)
            if (blank? p) |. p
          :schema $ quote $ Fn String (-> String)
      :ns $ %{} 'NsEntry $ :code
        quote $ ns wss.util $ :require
          wss.$meta :refer $ calcit-dirname calcit-filename
    'wss.wasi $ %{} 'FileEntry
      :defs $ {}
        'RealtimeHostConfig $ %{} 'CodeEntry
          :doc "|Configuration for hosting a calcit:realtime@0.1.0 WASI Component"
          :code $ quote $ defstruct RealtimeHostConfig (:component-path String)
            :storage-path $ Option String
            :host String
            :port Number
            :max-memory-bytes Number
          :schema $ quote StructDef
        'RealtimeHostEvent $ %{} 'CodeEntry
          :doc "|Lifecycle events emitted by wss-serve-realtime-component!"
          :code $ quote $ defenum RealtimeHostEvent (:listening String String) (:snapshot-saved Number) (:error String)
          :schema $ quote EnumDef
        'wss-serve-realtime-component! $ %{} 'CodeEntry
          :doc "|Start a cancellable WebSocket + HTTP /health host backed by a calcit:realtime@0.1.0 WASI Component"
          :code $ quote $ defn wss-serve-realtime-component! (config cb)
            ffi:task $ &call-dylib-edn-fn (get-dylib-path |/dylibs/libcalcit_wss) |wss_serve_realtime config cb
          :ffi $ {} (:backend :native) (:invoke :async) (:symbol |wss_serve_realtime) (:transport :async-task-v1)
          :schema $ quote $ Fn RealtimeHostConfig
            Fn RealtimeHostEvent $ -> Unit
            -> FfiTask
      :ns $ %{} 'NsEntry $ :code
        quote $ ns wss.wasi $ :require
          wss.util :refer $ get-dylib-path
    'wss.wire $ %{} 'FileEntry
      :defs $ {}
        'format-wire-op-frame $ %{} 'CodeEntry
          :doc "|Format a canonical Cirru EDN list wire frame ([] :op ...) from an operation tag and EdnValue payload list, avoiding nominal %:: enum headers on the wire."
          :code $ quote $ defn format-wire-op-frame (op payloads)
            edn:format $ EdnValue :list $ prepend payloads
              EdnValue :tag $ .to-string op
          :schema $ quote $ Fn Tag (List EdnValue) (-> String)
          :tests $ [] $ %{} 'TestEntry (:name |round-trip-frames)
            :code $ quote $ do
              let
                  empty-payloads $ assert-type ([]) (List EdnValue)
                  zero-frame $ format-wire-op-frame :user/log-out empty-payloads
                  msg-frame $ format-wire-op-frame :message/send $ [] (EdnValue :string |hello)
                  login-frame $ format-wire-op-frame :user/log-in $ [] (EdnValue :string |alice) (EdnValue :string |secret)
                  map-payload $ EdnValue :map $ {}
                      EdnValue :tag |id
                      EdnValue :string |m1
                  map-frame $ format-wire-op-frame :session/remove-message $ [] map-payload
                assert= zero-frame "|[] :user/log-out"
                assert= (starts-with? zero-frame "|%:: ") false
                assert= (normalize-wire-op-text zero-frame) (Result :ok zero-frame)
                assert= (edn:parse zero-frame)
                  Result :ok $ EdnValue :list $ [] (EdnValue :tag |user/log-out)
                assert= msg-frame "|[] :message/send |hello"
                assert= (normalize-wire-op-text msg-frame) (Result :ok msg-frame)
                assert= (edn:parse msg-frame)
                  Result :ok $ EdnValue :list $ [] (EdnValue :tag |message/send) (EdnValue :string |hello)
                assert= (normalize-wire-op-text login-frame) (Result :ok login-frame)
                assert= (edn:parse login-frame)
                  Result :ok $ EdnValue :list $ [] (EdnValue :tag |user/log-in) (EdnValue :string |alice) (EdnValue :string |secret)
                assert= (normalize-wire-op-text map-frame) (Result :ok map-frame)
                assert= (edn:parse map-frame)
                  Result :ok $ EdnValue :list $ [] (EdnValue :tag |session/remove-message) map-payload
        'normalize-wire-op-text $ %{} 'CodeEntry
          :doc "|Normalize raw WebSocket wire operation text into canonical Cirru EDN list text ([] :op ...). Trims surrounding whitespace, converts :: and %:: enum headers into [] list form, strips optional legacy trailing &unit, and returns Result :err for empty or malformed frames."
          :code $ quote $ defn normalize-wire-op-text (raw)
            let
                trimmed $ trim raw
                strip-trailing-unit $ fn (body)
                  fn-type $ Fn String $ -> String
                  let
                      cleaned $ trim body
                      nl-unit $ str &newline |&unit
                    cond
                        .ends-with? cleaned "| &unit"
                        trim $ .slice cleaned 0 $ Some
                          &- (.len cleaned) 6
                      (.ends-with? cleaned nl-unit)
                        trim $ .slice cleaned 0 $ Some
                          &- (.len cleaned) 6
                      true cleaned
                finalize $ fn (body err-msg)
                  fn-type $ Fn String String $ -> (Result String String)
                  let
                      cleaned $ strip-trailing-unit body
                    if
                      or (empty? cleaned) (= cleaned |&unit)
                      Result :err err-msg
                      Result :ok $ str "|[] " cleaned
              cond
                  starts-with? trimmed "|%:: "
                  let
                      after $ trim $ .slice trimmed 4
                      space-idx $ .unwrap-or (.find-index after "| ") -1
                      newline-idx $ .unwrap-or (.find-index after &newline) -1
                      split-idx $ cond
                          and (> space-idx 0) (> newline-idx 0)
                          if (< space-idx newline-idx) space-idx newline-idx
                        (> space-idx 0) space-idx
                        (> newline-idx 0) newline-idx
                        true -1
                    if (> split-idx 0)
                      finalize
                        .slice after $ &+ split-idx 1
                        , "|Expected wire operation after %:: enum header"
                      Result :err "|Expected wire operation after %:: enum header"
                (starts-with? trimmed "|:: ")
                  finalize (.slice trimmed 3) "|Expected wire operation after ::"
                (starts-with? trimmed "|[] ")
                  finalize (.slice trimmed 3) "|Expected wire operation inside []"
                true $ Result :err "|Expected wire operation list or enum frame"
          :schema $ quote $ Fn String
            -> $ Result String String
          :tests $ []
            %{} 'TestEntry (:name |list-frames)
              :code $ quote $ do
                assert= (normalize-wire-op-text "|[] :ping") (Result :ok "|[] :ping")
                assert= (normalize-wire-op-text "|  \n [] :message/send |hello  \n") (Result :ok "|[] :message/send |hello")
                let
                    multiline $ str "|[] :router/change" &newline "|  {} (:name :home)"
                    res $ normalize-wire-op-text multiline
                  assert= res $ Result :ok multiline
                  match res
                    (:ok text)
                      match (edn:parse text)
                        (:ok parsed)
                          assert= parsed $ EdnValue :list $ [] (EdnValue :tag |router/change)
                            EdnValue :map $ {} $
                              EdnValue :tag |name
                              EdnValue :tag |home
                        (:err msg) (raise msg)
                    (:err msg) (raise msg)
            %{} 'TestEntry (:name |tuple-and-enum-frames)
              :code $ quote $ do
                assert= (normalize-wire-op-text "|:: :ping") (Result :ok "|[] :ping")
                assert= (normalize-wire-op-text "|:: :message/send |hello") (Result :ok "|[] :message/send |hello")
                assert= (normalize-wire-op-text "|%:: 'RemoteOp :user/log-out") (Result :ok "|[] :user/log-out")
                assert= (normalize-wire-op-text "|%:: 'RemoteOp :message/send |hello") (Result :ok "|[] :message/send |hello")
                let
                    multiline-enum $ str "|%:: 'RemoteOp" &newline "|  :message/send |hello"
                    res $ normalize-wire-op-text multiline-enum
                  assert= res $ Result :ok "|[] :message/send |hello"
                  match res
                    (:ok text)
                      assert= (edn:parse text)
                        Result :ok $ EdnValue :list $ [] (EdnValue :tag |message/send) (EdnValue :string |hello)
                    (:err msg) (raise msg)
            %{} 'TestEntry (:name |legacy-trailing-unit)
              :code $ quote $ do
                assert= (normalize-wire-op-text "|%:: 'RemoteOp :user/log-out &unit") (Result :ok "|[] :user/log-out")
                assert=
                  normalize-wire-op-text $ str "|%:: 'RemoteOp :user/log-out" &newline "|  &unit"
                  Result :ok "|[] :user/log-out"
                assert=
                  normalize-wire-op-text $ str "|%:: 'RemoteOp :user/log-out" &newline |&unit
                  Result :ok "|[] :user/log-out"
                assert= (normalize-wire-op-text "|:: :ping &unit") (Result :ok "|[] :ping")
                assert= (normalize-wire-op-text "|[] :ping &unit") (Result :ok "|[] :ping")
                match (normalize-wire-op-text "|%:: 'RemoteOp :user/log-out &unit")
                  (:ok text)
                    assert= (edn:parse text)
                      Result :ok $ EdnValue :list $ [] (EdnValue :tag |user/log-out)
                  (:err msg) (raise msg)
            %{} 'TestEntry (:name |invalid-inputs)
              :code $ quote $ do
                let
                    assert-err $ fn (raw)
                      fn-type $ Fn String $ -> Unit
                      match (normalize-wire-op-text raw)
                        (:err _) &unit
                        (:ok text)
                          raise $ str "|Expected error for input, got: " text
                  assert-err |
                  assert-err "|   "
                  assert-err |[]
                  assert-err |::
                  assert-err |%::
                  assert-err "|%:: 'RemoteOp"
                  assert-err "|%:: 'RemoteOp &unit"
                  assert-err "|{} (:a 1)"
                  assert-err "|do 42"
      :ns $ %{} 'NsEntry $ :code
        quote $ ns wss.wire
