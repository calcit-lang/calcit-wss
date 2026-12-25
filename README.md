## (TODO) WebSocket Server binding

> Rust library for Calcit runtime.

在 <a href="https://repo.calcit-lang.org/calcit-viewer/?repo=calcit-lang/calcit-wss" target="_blank" rel="noopener noreferrer">Calcit Viewer</a> 中在线浏览 `calcit.cirru` 源码。

### Calcit 0.78.0 使用者影响

当前模块 **0.3.13** 配对正式 Calcit **0.78.0**，新增纯静态核心命名空间 `wss.wire`（`normalize-wire-op-text` 与 `format-wire-op-frame`），供实时应用复用标准 `[] :op ...` 列表帧编码与兼容 `[]` / `::` / `%:: '<EnumName>` 线路归一化解析；历史已发布模块 **0.3.12** 配对正式 Calcit **0.78.0**（将原生 `wss_metrics` FFI 边界统一为 tag-keyed `Edn::Map`，由 `wss.core/wss-metrics` 直接通过零文本序列化的 `decode-map-as` 解码为名义 `WssMetrics`），**0.3.11** 配对 Calcit **0.76.0**，**0.3.9** 配对正式 Calcit **0.66.0**；已发布的模块 **0.3.8** 配对 Calcit **0.66.0-rc.1**；已发布的模块 **0.3.7** 配对 Calcit **0.65.0-rc.1**；已发布的模块 **0.3.6** 配对正式 Calcit **0.64.0**；已发布的模块 **0.3.5** 配对正式 Calcit **0.63.0**；已发布的模块 **0.3.4** 配对正式 Calcit **0.62.0**，**0.3.3** 配对预发布 Calcit **0.62.0-alpha.4**，已发布的 0.3.2 配对 0.61.0，已发布的 0.3.1 配对 0.60.1，0.3.0 配对 0.60.0。WebSocket 消息、回调、取消顺序、C-safe ABI 与 `wss.realtime`/`wss.wasi` 合同保持不变。

### Calcit 0.60.0 使用者影响（0.3.0）

**0.3.0** 配对正式 Calcit **0.60.0**，新增 `wss.realtime` 与 `wss.wasi` 两个命名空间以统一承载 `calcit wasi --world realtime` 组件契约与 Wasmtime WebSocket + `/health` 宿主：

- `wss.realtime`（纯 Static Core，零原生依赖）提供 `OutboundFrame`、`StepResult`、`EngineError`、`to-u32`、`to-u64` 与 `classify-wire-error`，供业务状态机直接导入并编译为 `calcit:realtime@0.1.0` 组件，业务仓库无需再维护 `.wit` 或编写/编译 Rust 宿主。
- `wss.wasi` 提供 `RealtimeHostConfig`、`RealtimeHostEvent` 与可取消任务 `wss-serve-realtime-component!`，托管由 `calcit wasi --world realtime` 产出的 `program.wasm`，并在 `dirty` 时以 `.cirru.tmp` + 原子重命名持久化状态快照。
- 既有的 `wss.core/wss-serve!`、`wss-each!`、`wss-send!`、`wss-metrics` 接口与行为保持不变。

### Calcit 0.58.2 使用者影响

候选 **0.2.55** 配对正式 Calcit **0.58.2**；已发布的 0.2.54 配对 0.58.1，0.2.53 配对 0.58.0，0.2.52 配对 0.57.0，0.2.51 配对 0.53.0。正式 tag 发布后，消费者同步 CLI 并通过 Caps 构建当前平台的原生库。WebSocket 消息、回调、取消顺序和 C-safe ABI 保持原合同。

### Calcit 0.52.0 使用者影响

已发布的 **0.2.50** 配对正式 Calcit **0.52.0**。已发布的 **0.2.49** 配对 Calcit **0.51.0**，**0.2.48** 配对 Calcit **0.46.0**，**0.2.47** 配对 Calcit **0.45.1**，**0.2.46** 配对 Calcit **0.45.0**。正式 tag 发布后，消费者同步 CLI 并通过 Caps 构建当前平台的原生库。WebSocket 消息、回调、取消顺序和 C-safe ABI 保持原合同。

### 历史：主分支的 Calcit 0.38.0 配对

此前主分支使用正式 **Calcit 0.38.0** 并保留 Caps strict。本库仅运行 native，没有 npm runtime / JS/WASM 配对，不部署业务应用。
候选号不等于已发布版本。

自 Calcit 0.32.1 起，native `identical?` 对容器采用身份比较；需要结构值比较的消费者应使用 `=`。
本次未改变本库的运行逻辑，不代表下游已经完成此语义检查。

本轮由官方 formatter 规范 `WssMetrics.clients` 的列表类型写法，原 smoke 继续使用紧凑 Fn / Option 写法。
监听地址、消息、发送结果、指标、受检 Unit、背压及
取消清理合同不变。默认地址仍为 `0.0.0.0`，本地验收必须显式传入 loopback。
实现提供普通 `ws://` 监听，不自带 TLS；模块名不代表新增 `wss://` 能力。

消费者原生构建现在从第一步使用 `cargo build --release --locked`，锁文件不匹配时直接失败，
不在安装时自动改锁；需要更新锁时应在源码中审阅提交。原平台产物复制规则保留，不再清空整个
dylibs 目录；CI 直接运行原 build.sh，减少重复构建/复制步骤，关联 [#65](https://github.com/calcit-lang/calcit-wss/issues/65)。
本 PR 不自动删除下游手动构建步骤，消费者仍需独立验收。Cargo crate保持0.2.36，不发布crates.io包。

### Usages

currently 3 APIs are provided:

```cirru
wss.core/wss-serve!
  {} $ :port 9000
  fn (income) (println income)
    wss.core/wss-each! $ fn (id)
      do
        wss.core/wss-send! id $ str "\"hello from: " income
        , &unit
```

`wss-serve!` returns a typed `FfiTask`. Stop the listener and all connection
workers with `.cancel!` or `.cancel-with!`; terminal completion is emitted
only after native resources are released. `wss-send!` accepts a non-negative
safe-integer client id and a string message, then returns `(:accepted)`,
`(:backpressured)`, `(:too-large)`, or `(:closed)`. These outcomes are normal
flow control rather than exceptions. `wss-each!` iterates over a stable snapshot
of currently connected client ids. `wss-metrics` returns a typed `WssMetrics`
snapshot containing live per-client queue depth/bytes/oldest age plus cumulative
process-lifetime send outcomes and disconnect reasons.

### 共享 Wire Op 编解码（`wss.wire`）

`wss.wire` 是零原生依赖的纯 Static Core 命名空间，在 native 与 JS 后端行为一致，用于统一 WebSocket 操作帧的线缆规范化与编码：

- `wss.wire/normalize-wire-op-text`（`Fn String -> (Result String String)`）：裁剪首尾空白，将 `[] ...`、`:: ...` 与 `%:: '<EnumName> ...`（含可选历史尾随 `&unit`）规范化为 `edn:parse` 可直接解析的标准 Cirru EDN 列表文本 `[] ...`；对空文本、缺少操作体或非操作帧返回 `Result :err String`。
- `wss.wire/format-wire-op-frame`（`Fn Tag (List EdnValue) -> String`）：将操作 Tag 与 `List EdnValue` 负载格式化为标准 Cirru EDN 列表帧（`[] :op ...`），避免在 WebSocket 线缆上泄漏名义枚举的 `%::` 头。

```cirru.no-check
wss.wire/format-wire-op-frame :message/send ([] (EdnValue :string |hello))
; => "[] :message/send |hello"

wss.wire/normalize-wire-op-text "|%:: 'RemoteOp :user/log-out &unit"
; => Result :ok "[] :user/log-out"
```

### 选择监听地址

`wss-serve!` 保留原来的两个参数：`Map<Tag,Number>` 选项与 `WssEvent -> Unit`
回调；可在后面增加一个可选的 `Option<String>` IP 地址（省略时默认为 `None`），不需要扩大 options 的类型：

```cirru.no-check
wss.core/wss-serve!
  {} $ :port 9000
  , on-message! $ Some |127.0.0.1
```

显式 `127.0.0.1` 只监听本机 IPv4；IPv6 可使用 `|::1`，由操作系统决定是否可用。
地址仅接受 IP 字面量，不能包含端口、URL 或主机名；端口仍由 `:port` 指定。
地址省略时保持原来的 `0.0.0.0`，端口省略时仍为 `9001`。多余地址及非法地址会被拒绝，
不启动监听器；非 String 地址由类型检查拒绝。异步事件、发送、背压与取消清理顺序不变。
本地测试和验收应显式使用 loopback，不能把默认监听地址当作本机隔离保证。

`wss-metrics` 返回类型化的 `WssMetrics` 快照：其中包含当前每个连接的队列深度、
累计字节数和最老消息等待时间，以及进程生命周期内累计的 send outcome 与断开原因。
该接口用于诊断和模板层策略，不会改变、合并或消费业务队列。

`wss-each!` 接收 `Number -> Unit` 回调，遍历调用时的稳定客户端快照。
它使用不可取消的 one-shot `async-task-v1` ABI；返回的 Unit 只表示原生启动成功，
不表示回调已经完成。模块用 `decode-map-as` 检查真实 host 返回值，保留 Unit，
并拒绝 nil、Number 等错误结果，而不是丢弃返回值后补一个 Unit。
回调随后通过 host 队列执行，每个快照 id 一次；异常仍由原异步错误路径报告。
不要依赖回调在 `wss-each!` 返回前执行，也不要把其返回值当作可取消 Task。

每个连接的 outbound 业务队列按消息数和累计字节数双重限制（当前分别为 64 条、
1 MiB，单消息上限 256 KiB）。队列满时模块不会丢弃或合并 patch，而是返回
`(:backpressured)`，供上层基于 acknowledged revision 重新计算；取消和 close
使用独立控制路径，不会被业务队列占满所阻塞。取消时 worker 最多发送一条已
accepted 的队首消息后关闭，不会任意 drain backlog。

Each connection has an outbound business queue bounded by both message count and
total bytes (currently 64 messages and 1 MiB, with a 256 KiB per-message limit).
The module never drops or merges patches when full; it returns
`(:backpressured)` so the workflow can recompute from an acknowledged revision.
Cancellation and close use an independent control path that remains available
when the business queue is full. On cancellation, a worker flushes at most one
already accepted head message before closing; it does not drain an arbitrary
backlog.

Maintainers can run `bash scripts/check-wss-ffi.sh` after copying the release
dylib into `dylibs/`; it requires connect, inbound message, buffer-v1 send,
typed metrics decoding, task cancellation, and clean host exit to all succeed.
The Rust test suite additionally uses a real WebSocket whose peer completes the
handshake but stops reading. It verifies queue-full backpressure, cancellation
with a pending backlog, bounded post-cancel dequeue, and a `server-cancelled`
disconnect reason even when cancellation races a socket error.

Rust 测试还会建立一个完成握手后停止读取的真实 WebSocket，验证队列满时返回背压、
存在 backlog 时取消不会继续 drain，并且取消与 socket error 竞态时仍统一记录为
`server-cancelled`。操作系统用 `WouldBlock` / `TimedOut` 暂停 socket 写入时，worker
会继续 flush tungstenite 已保留的 frame；不会重复入队，也不会把慢读端误判为断线。

The writer also resumes tungstenite's retained frame after an operating-system
`WouldBlock` or `TimedOut` result. It neither enqueues that message twice nor
misclassifies an ordinary slow reader as a disconnected client.

### 共享 FFI 基础层 / Shared FFI foundation

本模块使用 [`calcit_native_ffi`](https://github.com/calcit-lang/calcit-native-ffi)
维护 C-safe descriptors、buffer ownership、Cirru EDN adapter 与 backpressure
transport。WebSocket client registry、连接 worker 和取消/terminal 顺序仍由本仓库维护。

This module uses
[`calcit_native_ffi`](https://github.com/calcit-lang/calcit-native-ffi) for
C-safe descriptors, buffer ownership, Cirru EDN adapters, and backpressure
transport. The WebSocket client registry, connection workers, and
cancellation/terminal ordering remain owned by this repository.

Audit the versioned typed FFI contract without opening a socket:

```bash
calcit calcit.cirru ffi export --format json --ns wss.core
```

该只读 inventory 会展示同步 send/metrics 边界，并把 `wss-serve!` 标记为
`async + async-task-v1`；`wss-each!` 同样使用这个异步协议，但没有取消句柄。
连接 worker、task ownership 和 cooperative cancellation
都由本模块的手写 adapter 管理，不再要求 Calcit 调用方声明生命周期状态。
Interface IR v3 对 callback、Map options 和 `FfiTask` 仍给出显式 unsupported
diagnostic，生成器不得把这些类型静默擦除。

普通 WebSocket 业务事件使用可取消背压：server 取消后最长 10ms 停止等待 host
队列。队列持续饱和时默认最多等待 5 秒。清理 listener、连接 worker 与 client
registry 后的 terminal 事件不应用业务取消 predicate，继续利用 host 预留容量收尾。

Ordinary WebSocket business events use cancellable backpressure: after server
cancellation they stop waiting on host queue capacity within 10ms, while a
persistently saturated queue has a default five-second deadline. The terminal
event after listener, connection-worker, and client-registry cleanup does not
use the business cancellation predicate and relies on host-reserved capacity.

Install to `~/.config/calcit/modules/`, compile and provide `*.{dylib,so}` file with `./build.sh`.

### Develop

当前分支配对 Calcit 0.78.0 和模块版本 0.3.13，使用 Caps 0.2.1、stable Rust 和已提交的 Cargo.lock。
监听地址能力已在早期版本提供。连接、发送、背压、
取消顺序和 `wss-each!` 的受检 Unit 启动结果保持不变，不涉及业务部署。

`wss-metrics` 在真实 native 返回处使用 `decode-map-as` 递归检查 `WssMetrics` 及其嵌套字段；原生返回不符合既有契约时立即报错，不只依赖返回类型声明。三个 demo/测试副作用函数在原有操作后实际返回声明的 Unit。

原生 `wss_metrics` FFI 边界直接返回 tag-keyed `Edn::Map`（含嵌套的 `clients`、`send-outcomes` 与 `disconnect-reasons`），在 Calcit 侧由 `decode-map-as` 零文本序列化解码为具名 `WssMetrics`，消除历史 `Edn::Struct` 到文本序列化再解析的额外开销。

在历史 Calcit 0.38.0 / WSS 0.2.44 迁移中，项目调整了 `wss-serve!` 的可变参数类型和原 smoke 中的复合类型引用。保留 Rust、Cargo 依赖与锁文件、工作流和 ABI。现有事件、发送结果和指标已具名建模，本轮没有新增 Dynamic 或推测性的 union。正式配对保留全部 19 定义、
7 项附带测试、Rust 14 项及原真实回环 WS 集成门禁；验收以本次精确提交的 Linux CI 为准。
本地 0.38.0 全部 19 定义、完整 strict、零 unresolved Dynamic/deprecated、Rust 14 项、七项附带测试、Clippy、release 构建和原回环 WS smoke 均通过；Linux C-safe 导出检查仍以原 CI 为准。
消费者发布说明需结合精确模块 tag，而非仅凭主线版本声明。
模块自身的验证不代表所有消费者都已完成严格迁移。
先执行 `caps --strict --ci`、`caps verify --toolchain`，再执行两个 native entry
的 `--check-only`；`demo` 只做静态检查，不以启动长期监听器作为构建门禁。
公开门禁覆盖全部四个命名空间（19 个定义），保留默认严格类型检查，
使用当前 weak-types 视图报告类型覆盖和债务。旧 quality 门禁通过后退役；
原 CI 不预览 proof/fix 规则；本轮额外在本地执行完整 strict verify，不改变 CI 或通过新增改写规则、放宽 baseline 来迁移。
原有 Rust 生命周期、背压测试与真实连接/发送/取消 smoke 继续由 CI 执行。
`wss-each!` 的 definition `:tests` 覆盖空客户端和 checked Unit 正反例，
CI 在复制真实 dylib 后执行 `calcit test 'wss.core/wss-each!' --require-match`。
真实 WebSocket smoke 另验证非空客户端 id、一次回调及实际启动结果为 Unit，
拒绝参数或返回类型错误的回调，并验证回调抛错后仍报告错误且能取消、关闭连接。
故意抛错场景要求 host 退出 1 并报告对应 callback error；
正常连接场景仍要求退出 0，不把异步失败吞掉。
这是 native 模块，没有前端部署资源，不新增 COS/CDN 配置。

本模块通过自身门禁不表示下游应用已完成迁移或部署；消费者仍需安装明确的正式模块版本，
使用匹配的 CLI/runtime 重跑严格检查与真实业务验收。

CI 的 Actions 使用正式标签；Calcit 工具链从 deps.cirru 选择上述正式版本。标签可移动的供应链
风险仍然存在；只读权限和不保留 checkout 凭据并不等同于不可变版本。

For task lifecycle, backpressure, metrics, and revision-aware resync guidance,
use `calcit docs read "Bounded WebSocket servers" --module calcit-wss` after
the module is installed.

Run buildin demo with:

```bash
calcit calcit.cirru --entry demo
```

### Workflow

https://github.com/calcit-lang/dylib-workflow

### License

MIT
