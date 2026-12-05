
{}
  :about "|Machine-generated snapshot. Do not edit directly — changes will be overwritten. Use `calcit query` to inspect and `calcit edit`/`calcit tree` to modify. Run `calcit docs agents --contract` before mutations; use `--full` for first orientation or changed contract digest. Manual edits must follow format and schema conventions, then run `calcit edit format`."
  :package |wss
  :entries $ {}
    :default $ {} (:description |) (:init-fn 'wss.test/main!) (:mode :native) (:reload-fn 'wss.test/reload!) (:target :native)
      :feature-policy $ {}
      :modules $ []
      :type-slots $ {}
    :demo $ {} (:description |) (:init-fn 'wss.test/demo!) (:mode :native) (:reload-fn 'wss.test/reload!) (:target :native)
      :feature-policy $ {}
      :modules $ []
      :type-slots $ {}
  :files $ {}
    'wss.core $ %{} 'FileEntry
      :defs $ {}
        'WssClientMetrics $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defstruct WssClientMetrics (:client-id Number) (:queue-depth Number) (:queue-bytes Number) (:oldest-age-ms Number)
          :examples $ []
          :schema $ quote StructDef
        'WssDisconnectMetrics $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defstruct WssDisconnectMetrics (:peer-closed Number) (:server-cancelled Number) (:local-close Number) (:command-channel-closed Number) (:read-failed Number) (:write-failed Number)
          :examples $ []
          :schema $ quote StructDef
        'WssEvent $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defenum WssEvent (:connect Number) (:disconnect Number) (:message Number String) (:blob Number Buffer)
          :examples $ []
          :schema $ quote EnumDef
        'WssMetrics $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defstruct WssMetrics
            :clients $ List WssClientMetrics
            :send-outcomes WssSendMetrics
            :disconnect-reasons WssDisconnectMetrics
          :examples $ []
          :schema $ quote StructDef
        'WssSendMetrics $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defstruct WssSendMetrics (:accepted Number) (:backpressured Number) (:too-large Number) (:closed Number)
          :examples $ []
          :schema $ quote StructDef
        'WssSendOutcome $ %{} 'CodeEntry
          :doc "|Outbound send result: accepted, backpressured, too-large, or closed."
          :code $ quote $ defenum WssSendOutcome (:accepted) (:backpressured) (:too-large) (:closed)
          :examples $ []
          :schema $ quote EnumDef
        'wss-each! $ %{} 'CodeEntry
          :doc "|遍历调用时已连接客户端的稳定快照。callback: Number -> Unit。实际 host 启动结果经运行时检查为 Unit 后返回；Unit 表示 one-shot 排队已启动，不表示回调已执行完成。回调随后通过 async-task-v1 host 队列执行，每个快照 id 一次；本迭代不提供取消句柄。"
          :code $ quote $ defn wss-each! (cb)
            decode-map-as
              &call-dylib-edn-fn (get-dylib-path |/dylibs/libcalcit_wss) |wss_each cb
              , 'Unit
          :examples $ []
          :ffi $ {} (:backend :native) (:invoke :async) (:symbol |wss_each) (:transport :async-task-v1)
          :schema $ quote $ Fn
            Fn Number $ -> Unit
            -> Unit
          :tests $ []
            %{} 'TestEntry (:name |empty-client-unit)
              :code $ quote $ assert= &unit
                wss-each! $ fn (client-id)
                  hint-fn $ Fn Number $ -> Unit
                  raise |unexpected-client-in-empty-snapshot
              :tags $ #{} :ffi :native
            %{} 'TestEntry (:name |checked-unit-preserves-value)
              :code $ quote $ assert= &unit (decode-map-as &unit 'Unit)
              :tags $ #{} :ffi :native
            %{} 'TestEntry (:name |checked-unit-rejects-nil)
              :code $ quote $ assert= true
                try
                  do (decode-map-as nil 'Unit) false
                  fn (message)
                    hint-fn $ Fn String $ -> Bool
                    .includes? message "|decode-map-as failed at $: expected &unit, got nil"
              :tags $ #{} :ffi :native
            %{} 'TestEntry (:name |checked-unit-rejects-number)
              :code $ quote $ assert= true
                try
                  do (decode-map-as 1 'Unit) false
                  fn (message)
                    hint-fn $ Fn String $ -> Bool
                    .includes? message "|decode-map-as failed at $: expected &unit, got number"
              :tags $ #{} :ffi :native
            %{} 'TestEntry (:name |checked-unit-rejects-string)
              :code $ quote $ assert= true
                try
                  do (decode-map-as |wrong 'Unit) false
                  fn (message)
                    hint-fn $ Fn String $ -> Bool
                    .includes? message "|decode-map-as failed at $: expected &unit"
              :tags $ #{} :ffi :native
        'wss-metrics $ %{} 'CodeEntry
          :doc "|Return a typed process-lifetime metrics snapshot with live per-client queue depth, bytes, oldest age, send outcomes, and disconnect reasons."
          :code $ quote $ defn wss-metrics ()
            parse-cirru-edn-as
              format-cirru-edn $ &call-dylib-edn (get-dylib-path |/dylibs/libcalcit_wss) |wss_metrics
              , 'WssMetrics
          :examples $ []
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
          :examples $ []
          :ffi $ {} (:backend :native) (:invoke :sync) (:symbol |wss_send) (:transport :edn-buffer-v1)
          :schema $ quote $ Fn Number String (-> WssSendOutcome)
        'wss-serve! $ %{} 'CodeEntry
          :doc "|启动可取消的原生 WebSocket 服务；参数为 Map<Tag,Number> 选项、WssEvent -> Unit 回调，以及可省略的一个 String IP 地址。省略地址仍监听 0.0.0.0，端口默认 9001；显式使用 127.0.0.1 可限制为本机。仅接受 IPv4/IPv6 字面量，不解析域名、URL 或带端口文本。返回 FfiTask；通过 .cancel! / .cancel-with! 停止并清理连接。"
          :code $ quote $ defn wss-serve! (options cb & bind-addresses)
            if
              > (.len bind-addresses) 1
              raise |Expected-at-most-one-WebSocket-bind-address
              , &unit
            match (first bind-addresses)
              (:none)
                ffi:task $ &call-dylib-edn-fn (get-dylib-path |/dylibs/libcalcit_wss) |wss_serve options cb
              (:some address)
                ffi:task $ &call-dylib-edn-fn (get-dylib-path |/dylibs/libcalcit_wss) |wss_serve options address cb
          :examples $ []
          :ffi $ {} (:backend :native) (:invoke :async) (:symbol |wss_serve) (:transport :async-task-v1)
          :schema $ quote $ Fn (Map Tag Number)
            Fn WssEvent $ -> Unit
            & String
            -> FfiTask
          :tests $ []
            %{} 'TestEntry (:name |rejects-extra-bind-addresses)
              :code $ quote $ assert= true
                try
                  do
                    wss-serve! ({})
                      fn (event) &unit
                      , |127.0.0.1 |::1
                    , false
                  fn (message) (= message |Expected-at-most-one-WebSocket-bind-address)
              :tags $ #{} :bind-address :native
            %{} 'TestEntry (:name |rejects-non-ip-bind-address-before-listening)
              :code $ quote $ let
                  rejects? $ fn (address)
                    try
                      do
                        wss-serve! ({})
                          fn (event) &unit
                          , address
                        , false
                      fn (message)
                        and (.includes? message |wss_serve_calcit_ffi_async_v1) (ends-with? message "|failed to start with status 8")
                assert= true $ rejects? |localhost
                assert= true $ rejects? |127.0.0.1:9001
              :tags $ #{} :bind-address :native
      :ns $ %{} 'NsEntry (:doc |)
        :code $ quote $ ns wss.core
          :require
            wss.$meta :refer $ calcit-dirname
            wss.util :refer $ get-dylib-path
    'wss.realtime $ %{} 'FileEntry
      :defs $ {}
        'EngineError $ %{} 'CodeEntry
          :doc "|Closed component boundary error enum matching WIT declaration order"
          :code $ quote $ defenum EngineError (:invalid-wire String) (:invalid-snapshot String) (:unknown-op String)
          :examples $ []
          :schema $ quote EnumDef
        'OutboundFrame $ %{} 'CodeEntry
          :doc "|Outbound frame sent by a calcit:realtime@0.1.0 component to one connected session"
          :code $ quote $ defstruct OutboundFrame (:sid UInt32) (:payload String)
          :examples $ []
          :schema $ quote StructDef
        'StepResult $ %{} 'CodeEntry
          :doc "|Realtime step outcome matching WIT declaration order (frames, dirty, reel-length)"
          :code $ quote $ defstruct StepResult
            :frames $ List OutboundFrame
            :dirty Bool
            :reel-length UInt32
          :examples $ []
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
          :examples $ []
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
          :examples $ []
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
          :examples $ []
          :schema $ quote $ Fn Number (-> UInt64)
          :tests $ [] $ %{} 'TestEntry (:name |clamp)
            :code $ quote $ do
              assert= (to-u64 100)
                .unwrap $ number->uint64 100
              assert= (to-u64 -1)
                .unwrap $ number->uint64 0
      :ns $ %{} 'NsEntry (:doc |)
        :code $ quote $ ns wss.realtime
    'wss.test $ %{} 'FileEntry
      :defs $ {}
        'demo! $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defn demo! ()
            wss-serve!
              {} $ :port 9001
              fn (income) (println income)
                wss-each! $ fn (id)
                  wss-send! id $ str "|hello from: " income
                  , &unit
            println "|demo started"
            , &unit
          :examples $ []
          :schema $ quote $ Fn (-> Unit) (:features :io)
        'main! $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defn main! () (run-tests)
          :examples $ []
          :schema $ quote $ Fn (-> Unit) (:features :io)
        'reload! $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defn reload! () (println "|did nothing on reload") &unit
          :examples $ []
          :schema $ quote $ Fn (-> Unit) (:features :io)
        'run-tests $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defn run-tests () (println "|%%%% test for lib") (println calcit-filename calcit-dirname) &unit
          :examples $ []
          :schema $ quote $ Fn (-> Unit) (:features :io)
      :ns $ %{} 'NsEntry (:doc |)
        :code $ quote $ ns wss.test
          :require
            wss.core :refer $ wss-serve! wss-each! wss-send!
            wss.$meta :refer $ calcit-dirname calcit-filename
    'wss.util $ %{} 'FileEntry
      :defs $ {}
        'get-dylib-ext $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defmacro get-dylib-ext ()
            match (&get-os) (:macos |.dylib) (:windows |.dll) (_ |.so)
          :examples $ []
          :schema $ quote $ Macro
            -> $ Expr String
            :capabilities :platform-read
        'get-dylib-path $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defn get-dylib-path (p)
            str (or-current-path calcit-dirname) p $ get-dylib-ext
          :examples $ []
          :schema $ quote $ Fn String (-> String)
        'or-current-path $ %{} 'CodeEntry (:doc |)
          :code $ quote $ defn or-current-path (p)
            if (blank? p) |. p
          :examples $ []
          :schema $ quote $ Fn String (-> String)
      :ns $ %{} 'NsEntry (:doc |)
        :code $ quote $ ns wss.util
          :require $ wss.$meta :refer $ calcit-dirname calcit-filename
    'wss.wasi $ %{} 'FileEntry
      :defs $ {}
        'RealtimeHostConfig $ %{} 'CodeEntry
          :doc "|Configuration for hosting a calcit:realtime@0.1.0 WASI Component"
          :code $ quote $ defstruct RealtimeHostConfig (:component-path String)
            :storage-path $ Option String
            :host String
            :port Number
            :max-memory-bytes Number
          :examples $ []
          :schema $ quote StructDef
        'RealtimeHostEvent $ %{} 'CodeEntry
          :doc "|Lifecycle events emitted by wss-serve-realtime-component!"
          :code $ quote $ defenum RealtimeHostEvent (:listening String String) (:snapshot-saved Number) (:error String)
          :examples $ []
          :schema $ quote EnumDef
        'wss-serve-realtime-component! $ %{} 'CodeEntry
          :doc "|Start a cancellable WebSocket + HTTP /health host backed by a calcit:realtime@0.1.0 WASI Component"
          :code $ quote $ defn wss-serve-realtime-component! (config cb)
            ffi:task $ &call-dylib-edn-fn (get-dylib-path |/dylibs/libcalcit_wss) |wss_serve_realtime config cb
          :examples $ []
          :ffi $ {} (:backend :native) (:invoke :async) (:symbol |wss_serve_realtime) (:transport :async-task-v1)
          :schema $ quote $ Fn RealtimeHostConfig
            Fn RealtimeHostEvent $ -> Unit
            -> FfiTask
      :ns $ %{} 'NsEntry (:doc |)
        :code $ quote $ ns wss.wasi
          :require $ wss.util :refer $ get-dylib-path
