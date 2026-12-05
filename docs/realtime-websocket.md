---
title: "Bounded WebSocket servers"
summary: "Use Calcit WSS tasks, send outcomes, metrics, cancellation, and revision-aware resync for realtime applications"
scope: "module"
kind: "guide"
category: "ecosystem"
aliases:
  - "WebSocket"
  - "wss-serve"
  - "backpressured"
  - "send outcome"
  - "wss metrics"
  - "cancel websocket"
  - "revision ack resync"
entry_for:
  - "wss.core/wss-serve!"
  - "wss.core/wss-send!"
  - "wss.core/wss-metrics"
---

# Bounded WebSocket servers

`calcit-wss` provides a native WebSocket listener as a cancellable `FfiTask`. It transports messages and reports bounded send outcomes; application state, projections, revisions, acknowledgements, and resync policy remain in the workflow layer.

## Start and stop a listener

```cirru.no-check
def server-task $ wss.core/wss-serve!
  {} $ :port 9000
  fn (message) (handle-message! message)

server-task.cancel-with! :shutdown
```

Cancel only when the application can stop accepting work. Terminal completion means the listener, connection workers, and registry have been cleaned up.

本地监听可在既有 options 和 callback 后传入一个 String IP 字面量：

```cirru.no-check
wss.core/wss-serve!
  {} $ :port 9000
  , handle-message! |127.0.0.1
```

省略地址仍监听 `0.0.0.0`，省略端口仍使用 `9001`；这不是本机隔离默认值。
可传入 IPv4 或 IPv6（例如 `|::1`），不解析主机名、URL 或附带端口的文本；
端口只在原 `Map<Tag,Number>` 中设置，地址是独立的 String，不需要 Dynamic 选项。
只允许一个地址，多余参数与无效地址在启动监听之前失败。事件、背压和取消清理不变。

The public FFI metadata records only the stable call boundary: native backend,
base symbol, async invocation, and `async-task-v1` transport. The handwritten
adapter owns event delivery, task ownership, worker cleanup, and cooperative
cancellation. Inspect the deterministic contract without starting a listener:

```bash
calcit calcit.cirru ffi export --format json --ns wss.core
```

Interface IR v3 deliberately reports the callback, options map, and `FfiTask`
as unsupported generator inputs. These lifecycle details stay inside this
module; no generator may silently erase the unsupported types.

公开 FFI 元数据只记录稳定调用边界：native backend、base symbol、async invoke
和 `async-task-v1` transport。事件投递、task ownership、worker 清理与 cooperative
cancel 都由模块内部的手写 adapter 管理。Interface IR v3 会明确报告 callback、
options map 与 `FfiTask` 暂不可生成，任何生成器都不能静默擦除这些类型。

## Send outcomes are flow control

`wss-send!` returns `(:accepted)`, `(:backpressured)`, `(:too-large)`, or `(:closed)`. These are normal outcomes, not exceptions. Do not retry an arbitrary stale patch queue when a client is backpressured; retain the client acknowledgement and recompute a patch or send a snapshot from the authoritative projection.

Use `wss-metrics` for observability: queue depth, queued bytes, oldest message age, and cumulative outcomes help distinguish slow peers from application-level convergence bugs.

An accepted frame can still encounter operating-system socket backpressure after
it leaves the bounded queue. `WouldBlock`, `TimedOut`, and `Interrupted` are
retryable: the connection worker resumes tungstenite's retained pending frame
and keeps the peer connected. It does not submit the original message again, so
this transport retry cannot duplicate an application event.

已被队列接受的 frame 在实际写 socket 时仍可能遇到操作系统背压。`WouldBlock`、
`TimedOut` 与 `Interrupted` 都按可重试结果处理：连接 worker 继续 flush tungstenite
内部保留的待写 frame，而不是重新提交原消息，因此不会重复发送应用事件，也不会把
普通慢读端误判为断线。

## WASI Realtime 状态组件宿主（`wss.realtime` / `wss.wasi`）

通过 `wss.realtime` 与 `wss.wasi`，业务项目只需编写纯 Calcit 状态机并使用 `calcit wasi --world realtime` 生成 `program.wasm`，即可由共享的 `calcit-wss` 原生库直接提供 WebSocket (`/ws`)、HTTP 健康检查 (`/health`)、内存上限隔离与原子快照持久化，无需在业务仓库保留 Rust 宿主代码或 `.wit` 文件。

```cirru.no-check
wss.wasi/wss-serve-realtime-component!
  wss.wasi/RealtimeHostConfig
    :component-path |.calcit/wasi-out/program.wasm
    :storage-path $ Option :some |data/state.cirru
    :host |127.0.0.1
    :port 11015
    :max-memory-bytes 8388608
  fn (event)
    match event
      (:listening ws-url health-url)
        println |listening ws-url health-url
      (:snapshot-saved reel-length)
        println |saved reel-length
      (:error msg)
        eprintln msg
```

## 限制

- `wss.wasi/wss-serve-realtime-component!` 仅支持加载满足 `calcit:realtime@0.1.0` 的 `calcit wasi --world realtime` 组件。
- `:host` 仅接受显式 IPv4 或 IPv6 字面量（例如 `127.0.0.1` 或 `::1`），不解析主机名；传 `:port 0` 可让操作系统分配临时可用端口并通过 `(:listening ws-url health-url)` 事件返回实际地址。

## Realtime protocol boundary

- Send typed operation/message envelopes from the application.
- Advance a peer's acknowledged revision only after its acknowledgement arrives.
- On a missing revision chain or `:backpressured`, schedule a bounded resync snapshot.
- Keep outbound payloads derived from the latest session-filtered projection.
- Never use queue depth as proof that a peer applied a patch.

Use `calcit docs search backpressured --module calcit-wss` or `calcit docs read "Bounded WebSocket servers" --module calcit-wss` after installation.
