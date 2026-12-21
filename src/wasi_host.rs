use std::collections::HashMap;
use std::fs;
use std::io::{ErrorKind, Read, Write};
use std::net::{IpAddr, SocketAddr, TcpListener, TcpStream};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::mpsc::{SyncSender, TryRecvError, TrySendError, sync_channel};
use std::sync::{Arc, Mutex};
use std::thread::{Builder, JoinHandle};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use cirru_edn::Edn;
use tungstenite::Message as SafeMessage;
use wasmtime::component::{Component, Linker};
use wasmtime::{Config, Engine, Store, StoreLimits, StoreLimitsBuilder};

use crate::ffi::*;
use crate::{
  ServerControl, cancel_wss_server, complete_websocket_handshake, flush_close_handshake, register_server_control,
  remove_server_control, websocket_error_is_retryable,
};

wasmtime::component::bindgen!({
  path: "wit",
  world: "realtime",
});

pub const DEFAULT_MAX_LINEAR_MEMORY_BYTES: usize = 8 * 1024 * 1024;
const CLIENT_OUTBOUND_QUEUE: usize = 128;

#[derive(Clone, Debug)]
pub struct RealtimeHostConfig {
  pub component_path: PathBuf,
  pub storage_path: Option<PathBuf>,
  pub bind_addr: SocketAddr,
  pub max_memory_bytes: usize,
}

struct HostLimits {
  limits: StoreLimits,
}

pub struct RealtimeEngine {
  store: Store<HostLimits>,
  bindings: Realtime,
  storage_path: Option<PathBuf>,
}

impl RealtimeEngine {
  /// Instantiate a `calcit:realtime@0.1.0` WASI Component with an explicit linear memory ceiling
  /// and hydrate initial state from `storage_path` if present.
  pub fn new(component_bytes: &[u8], storage_path: Option<PathBuf>, max_memory_bytes: usize) -> Result<Self, String> {
    let mut config = Config::new();
    config.wasm_component_model(true);
    let engine = Engine::new(&config).map_err(|e| format!("wasmtime engine init failed: {e}"))?;
    let component = Component::from_binary(&engine, component_bytes).map_err(|e| format!("component load failed: {e}"))?;
    let linker = Linker::new(&engine);

    let host_limits = HostLimits {
      limits: StoreLimitsBuilder::new().memory_size(max_memory_bytes).build(),
    };
    let mut store = Store::new(&engine, host_limits);
    store.limiter(|state| &mut state.limits);

    let bindings = Realtime::instantiate(&mut store, &component, &linker).map_err(|e| format!("component instantiate failed: {e}"))?;

    let snapshot_text = match &storage_path {
      Some(path) if path.exists() => fs::read_to_string(path).map_err(|e| format!("failed reading {}: {e}", path.display()))?,
      _ => String::new(),
    };

    bindings
      .call_init_state(&mut store, &snapshot_text)
      .map_err(|e| format!("init-state trap: {e}"))?
      .map_err(|err| format!("init-state error: {err:?}"))?;

    Ok(Self {
      store,
      bindings,
      storage_path,
    })
  }

  pub fn on_connect(&mut self, sid: u32, now_ms: u64) -> Result<StepResult, String> {
    self
      .bindings
      .call_on_connect(&mut self.store, sid, now_ms)
      .map_err(|e| format!("on-connect trap: {e}"))?
      .map_err(|err| format!("on-connect error: {err:?}"))
  }

  /// Apply one inbound client message and atomically persist the snapshot when `step.dirty` is set.
  /// Returns `(step, persisted_to_disk)`.
  pub fn on_message(&mut self, sid: u32, payload: &str, op_id: &str, now_ms: u64) -> Result<(StepResult, bool), String> {
    let step = self
      .bindings
      .call_on_message(&mut self.store, sid, payload, op_id, now_ms)
      .map_err(|e| format!("on-message trap: {e}"))?
      .map_err(|err| format!("on-message error: {err:?}"))?;
    let mut saved = false;
    if step.dirty && self.storage_path.is_some() {
      self.persist_snapshot()?;
      saved = true;
    }
    Ok((step, saved))
  }

  pub fn on_disconnect(&mut self, sid: u32, now_ms: u64) -> Result<StepResult, String> {
    self
      .bindings
      .call_on_disconnect(&mut self.store, sid, now_ms)
      .map_err(|e| format!("on-disconnect trap: {e}"))?
      .map_err(|err| format!("on-disconnect error: {err:?}"))
  }

  pub fn export_snapshot(&mut self) -> Result<String, String> {
    self
      .bindings
      .call_export_snapshot(&mut self.store)
      .map_err(|e| format!("export-snapshot trap: {e}"))
  }

  fn persist_snapshot(&mut self) -> Result<(), String> {
    let Some(path) = self.storage_path.clone() else {
      return Ok(());
    };
    let content = self.export_snapshot()?;
    if let Some(parent) = path.parent()
      && !parent.as_os_str().is_empty()
    {
      fs::create_dir_all(parent).map_err(|e| format!("create storage dir failed: {e}"))?;
    }
    let tmp_path = path.with_extension("cirru.tmp");
    fs::write(&tmp_path, content.as_bytes()).map_err(|e| format!("write temp storage failed: {e}"))?;
    fs::rename(&tmp_path, &path).map_err(|e| format!("atomic rename storage failed: {e}"))?;
    Ok(())
  }
}

struct SharedHost {
  engine: Mutex<RealtimeEngine>,
  sessions: Mutex<HashMap<u32, SyncSender<String>>>,
  next_sid: AtomicU32,
  next_op: AtomicU64,
}

impl SharedHost {
  fn next_session_id(&self) -> u32 {
    loop {
      let sid = self.next_sid.fetch_add(1, Ordering::Relaxed);
      if sid != 0 {
        return sid;
      }
    }
  }

  fn next_op_id(&self) -> String {
    let id = self.next_op.fetch_add(1, Ordering::Relaxed);
    format!("op-{id}")
  }

  fn register_session(&self, sid: u32, tx: SyncSender<String>) {
    if let Ok(mut guard) = self.sessions.lock() {
      guard.insert(sid, tx);
    }
  }

  fn unregister_session(&self, sid: u32) {
    if let Ok(mut guard) = self.sessions.lock() {
      guard.remove(&sid);
    }
  }

  fn dispatch_frames(&self, frames: Vec<OutboundFrame>) {
    let targets = {
      let Ok(guard) = self.sessions.lock() else {
        return;
      };
      frames
        .into_iter()
        .filter_map(|frame| guard.get(&frame.sid).cloned().map(|tx| (tx, frame.payload)))
        .collect::<Vec<_>>()
    };
    for (tx, payload) in targets {
      match tx.try_send(payload) {
        Ok(()) | Err(TrySendError::Disconnected(_)) => {}
        Err(TrySendError::Full(_)) => {
          eprintln!("[calcit-wss/wasi] dropped outbound frame due to slow client queue");
        }
      }
    }
  }
}

fn unix_now_ms() -> u64 {
  SystemTime::now()
    .duration_since(UNIX_EPOCH)
    .map(|d| u64::try_from(d.as_millis()).unwrap_or(u64::MAX))
    .unwrap_or(0)
}

fn emit_host_event(host: CalcitFfiAsyncHostV1, task: CalcitFfiAsyncTaskV1, control: &ServerControl, event: Edn) -> Result<(), String> {
  if control.cancelled.load(Ordering::Acquire) {
    return Ok(());
  }
  let payload = encode_callback_args(vec![event])?;
  let status = enqueue_with_backpressure_until(host, task, ASYNC_EVENT_EMIT, &payload, || {
    !control.cancelled.load(Ordering::Acquire)
  });
  if status == ASYNC_STATUS_OK
    || (control.cancelled.load(Ordering::Acquire) && matches!(status, ASYNC_STATUS_HANDLE_CLOSING | ASYNC_STATUS_HANDLE_FINISHED))
  {
    Ok(())
  } else {
    Err(format!("Calcit host rejected realtime WASI event with status {status}"))
  }
}

fn parse_safe_u64(n: f64, label: &str) -> Result<u64, String> {
  if !n.is_finite() || n.fract() != 0.0 || n < 0.0 || n > 9_007_199_254_740_991.0 {
    return Err(format!("invalid {label}: {n}"));
  }
  Ok(n as u64)
}

pub fn parse_realtime_config(args: &[Edn]) -> Result<RealtimeHostConfig, String> {
  let [Edn::Struct(cfg)] = args else {
    return Err("expected a single RealtimeHostConfig struct argument".into());
  };
  let mut component_path = None;
  let mut storage_path: Option<PathBuf> = None;
  let mut host: Option<IpAddr> = None;
  let mut port: Option<u16> = None;
  let mut max_memory_bytes: Option<usize> = None;

  for (field, value) in &cfg.pairs {
    match field.ref_str() {
      "component-path" => {
        let Edn::Str(path) = value else {
          return Err("RealtimeHostConfig.:component-path must be String".into());
        };
        if path.trim().is_empty() {
          return Err("RealtimeHostConfig.:component-path must not be empty".into());
        }
        component_path = Some(PathBuf::from(path.as_ref()));
      }
      "storage-path" => match value {
        Edn::Enum(view) if view.variant.as_ref() == "none" && view.extra.is_empty() => {
          storage_path = None;
        }
        Edn::Enum(view) if view.variant.as_ref() == "some" && view.extra.len() == 1 => {
          let Edn::Str(path) = &view.extra[0] else {
            return Err("RealtimeHostConfig.:storage-path payload must be String".into());
          };
          if !path.trim().is_empty() {
            storage_path = Some(PathBuf::from(path.as_ref()));
          }
        }
        other => return Err(format!("RealtimeHostConfig.:storage-path must be Option String, got {other}")),
      },
      "host" => {
        let Edn::Str(raw_host) = value else {
          return Err("RealtimeHostConfig.:host must be String IP literal".into());
        };
        let parsed = raw_host
          .parse::<IpAddr>()
          .map_err(|_| format!("RealtimeHostConfig.:host must be valid IPv4/IPv6 literal, got {raw_host:?}"))?;
        host = Some(parsed);
      }
      "port" => {
        let Edn::Number(n) = value else {
          return Err("RealtimeHostConfig.:port must be Number".into());
        };
        let p = parse_safe_u64(*n, "port")?;
        let p = u16::try_from(p).map_err(|_| format!("RealtimeHostConfig.:port out of range 0..=65535: {p}"))?;
        port = Some(p);
      }
      "max-memory-bytes" => {
        let Edn::Number(n) = value else {
          return Err("RealtimeHostConfig.:max-memory-bytes must be Number".into());
        };
        let bytes = parse_safe_u64(*n, "max-memory-bytes")?;
        if bytes < 65_536 {
          return Err(format!("RealtimeHostConfig.:max-memory-bytes must be >= 65536, got {bytes}"));
        }
        max_memory_bytes = Some(usize::try_from(bytes).map_err(|_| "max-memory-bytes overflows usize".to_owned())?);
      }
      other => return Err(format!("unexpected RealtimeHostConfig field: {other}")),
    }
  }

  let component_path = component_path.ok_or("missing RealtimeHostConfig.:component-path")?;
  let host = host.ok_or("missing RealtimeHostConfig.:host")?;
  let port = port.ok_or("missing RealtimeHostConfig.:port")?;
  let max_memory_bytes = max_memory_bytes.unwrap_or(DEFAULT_MAX_LINEAR_MEMORY_BYTES);

  Ok(RealtimeHostConfig {
    component_path,
    storage_path,
    bind_addr: SocketAddr::new(host, port),
    max_memory_bytes,
  })
}

fn write_http_response(stream: &mut TcpStream, resp: &[u8]) {
  let _ = stream.set_nonblocking(false);
  let _ = stream.set_write_timeout(Some(Duration::from_secs(2)));
  let _ = stream.write_all(resp);
  let _ = stream.flush();
  let _ = stream.shutdown(std::net::Shutdown::Both);
}

fn handle_connection(
  mut stream: TcpStream,
  shared: Arc<SharedHost>,
  host: CalcitFfiAsyncHostV1,
  task: CalcitFfiAsyncTaskV1,
  control: Arc<ServerControl>,
) -> Result<(), String> {
  stream
    .set_read_timeout(Some(Duration::from_secs(5)))
    .map_err(|e| format!("set_read_timeout failed: {e}"))?;

  let mut peek_buf = [0u8; 2048];
  let n = stream.peek(&mut peek_buf).map_err(|e| format!("peek failed: {e}"))?;
  let head = String::from_utf8_lossy(&peek_buf[..n]);
  let lower = head.to_ascii_lowercase();
  let is_ws = lower.contains("upgrade: websocket");

  if !is_ws {
    let mut drain = vec![0u8; n];
    let _ = stream.read(&mut drain);
    if head.starts_with("GET /health ") || head.starts_with("GET /health?") {
      write_http_response(
        &mut stream,
        b"HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok",
      );
    } else {
      write_http_response(
        &mut stream,
        b"HTTP/1.1 404 Not Found\r\nContent-Length: 9\r\nConnection: close\r\n\r\nnot found",
      );
    }
    return Ok(());
  }

  let ws_path_ok =
    head.starts_with("GET / ") || head.starts_with("GET /?") || head.starts_with("GET /ws ") || head.starts_with("GET /ws?");
  if !ws_path_ok {
    let mut drain = vec![0u8; n];
    let _ = stream.read(&mut drain);
    write_http_response(
      &mut stream,
      b"HTTP/1.1 404 Not Found\r\nContent-Length: 9\r\nConnection: close\r\n\r\nnot found",
    );
    return Ok(());
  }

  let mut socket = match complete_websocket_handshake(stream, control.as_ref()) {
    Ok(socket) => socket,
    Err(_) if control.cancelled.load(Ordering::Acquire) => return Ok(()),
    Err(err) => return Err(err),
  };

  let (out_tx, out_rx) = sync_channel::<String>(CLIENT_OUTBOUND_QUEUE);
  let sid = shared.next_session_id();
  shared.register_session(sid, out_tx);

  let connect_frames = {
    let mut engine = shared.engine.lock().map_err(|_| "realtime engine lock poisoned".to_owned())?;
    engine.on_connect(sid, unix_now_ms())?.frames
  };
  shared.dispatch_frames(connect_frames);

  while !control.cancelled.load(Ordering::Acquire) {
    let mut made_progress = false;

    loop {
      match out_rx.try_recv() {
        Ok(payload) => {
          made_progress = true;
          let mut write_res = socket.write_message(SafeMessage::Text(payload));
          while let Err(err) = write_res {
            if !websocket_error_is_retryable(&err) || control.cancelled.load(Ordering::Acquire) {
              break;
            }
            std::thread::sleep(Duration::from_millis(2));
            write_res = socket.write_pending();
          }
        }
        Err(TryRecvError::Empty) => break,
        Err(TryRecvError::Disconnected) => break,
      }
    }

    if control.cancelled.load(Ordering::Acquire) {
      let _ = socket.close(None);
      break;
    }

    match socket.read_message() {
      Ok(SafeMessage::Text(text)) => {
        made_progress = true;
        let op_id = shared.next_op_id();
        let now_ms = unix_now_ms();
        let outcome = {
          let mut engine = shared.engine.lock().map_err(|_| "realtime engine lock poisoned".to_owned())?;
          engine.on_message(sid, &text, &op_id, now_ms)
        };
        match outcome {
          Ok((step, saved)) => {
            if saved {
              let _ = emit_host_event(
                host,
                task,
                control.as_ref(),
                Edn::enum_value("snapshot-saved", vec![Edn::Number(step.reel_length as f64)]),
              );
            }
            if !step.frames.is_empty() {
              shared.dispatch_frames(step.frames);
            }
          }
          Err(err) => {
            let _ = emit_host_event(
              host,
              task,
              control.as_ref(),
              Edn::enum_value("error", vec![Edn::str(format!("sid={sid}: {err}"))]),
            );
          }
        }
      }
      Ok(SafeMessage::Ping(data)) => {
        made_progress = true;
        let _ = socket.write_message(SafeMessage::Pong(data));
      }
      Ok(SafeMessage::Close(_)) => {
        flush_close_handshake(&mut socket, control.as_ref());
        break;
      }
      Ok(_) => {}
      Err(error) if websocket_error_is_retryable(&error) => {}
      Err(_) => break,
    }

    if !made_progress {
      std::thread::sleep(Duration::from_millis(5));
    }
  }

  shared.unregister_session(sid);
  let disconnect_frames = shared
    .engine
    .lock()
    .ok()
    .and_then(|mut engine| engine.on_disconnect(sid, unix_now_ms()).ok())
    .map(|step| step.frames)
    .unwrap_or_default();
  if !disconnect_frames.is_empty() {
    shared.dispatch_frames(disconnect_frames);
  }
  let _ = socket.close(None);
  flush_close_handshake(&mut socket, control.as_ref());
  Ok(())
}

pub fn run_realtime_server(
  config: &RealtimeHostConfig,
  host: CalcitFfiAsyncHostV1,
  task: CalcitFfiAsyncTaskV1,
  control: Arc<ServerControl>,
) -> Result<(), String> {
  let bytes =
    fs::read(&config.component_path).map_err(|e| format!("failed reading component {}: {e}", config.component_path.display()))?;
  let engine = RealtimeEngine::new(&bytes, config.storage_path.clone(), config.max_memory_bytes)?;
  let shared = Arc::new(SharedHost {
    engine: Mutex::new(engine),
    sessions: Mutex::new(HashMap::new()),
    next_sid: AtomicU32::new(1),
    next_op: AtomicU64::new(1),
  });

  let listener =
    TcpListener::bind(config.bind_addr).map_err(|e| format!("failed to bind realtime WASI host {}: {e}", config.bind_addr))?;
  let local_addr = listener
    .local_addr()
    .map_err(|e| format!("failed reading local listener address: {e}"))?;
  listener
    .set_nonblocking(true)
    .map_err(|e| format!("failed configuring realtime WASI listener: {e}"))?;

  let ws_url = format!("ws://{local_addr}/ws");
  let health_url = format!("http://{local_addr}/health");
  emit_host_event(
    host,
    task,
    control.as_ref(),
    Edn::enum_value("listening", vec![Edn::str(ws_url), Edn::str(health_url)]),
  )?;

  let mut client_threads: Vec<JoinHandle<()>> = Vec::new();
  while !control.cancelled.load(Ordering::Acquire) {
    match listener.accept() {
      Ok((stream, _)) => {
        let shared = Arc::clone(&shared);
        let client_control = Arc::clone(&control);
        let thread = Builder::new()
          .name("calcit-wss-wasi-conn".to_owned())
          .spawn(move || {
            if let Err(err) = handle_connection(stream, shared, host, task, Arc::clone(&client_control)) {
              let _ = emit_host_event(host, task, client_control.as_ref(), Edn::enum_value("error", vec![Edn::str(err)]));
            }
          })
          .map_err(|e| format!("failed spawning realtime WASI client worker: {e}"))?;
        client_threads.push(thread);
      }
      Err(err) if err.kind() == ErrorKind::WouldBlock => {
        std::thread::sleep(Duration::from_millis(10));
      }
      Err(err) => return Err(format!("realtime WASI accept failed: {err}")),
    }
  }

  for thread in client_threads {
    let _ = thread.join();
  }
  Ok(())
}

unsafe fn start_wss_realtime_async_v1(
  request_ptr: *const u8,
  request_len: usize,
  task: *const CalcitFfiAsyncTaskV1,
  host: *const CalcitFfiAsyncHostV1,
) -> i32 {
  let task = match unsafe { copy_task_descriptor(task) } {
    Ok(task) => task,
    Err(status) => return status,
  };
  let host = match unsafe { copy_host_descriptor(host) } {
    Ok(host) => host,
    Err(status) => return status,
  };
  let (Some(_enqueue), Some(configure)) = (host.enqueue, host.configure_task) else {
    return ASYNC_STATUS_INVALID_PAYLOAD;
  };
  let args = match unsafe { decode_request(request_ptr, request_len) } {
    Ok(args) => args,
    Err(_) => return ASYNC_STATUS_INVALID_PAYLOAD,
  };
  let config = match parse_realtime_config(&args) {
    Ok(config) => config,
    Err(_) => return ASYNC_STATUS_INVALID_PAYLOAD,
  };
  let (task_context, control) = match register_server_control() {
    Ok(value) => value,
    Err(_) => return ASYNC_STATUS_INTERNAL_ERROR,
  };
  let status = unsafe {
    configure(
      host.context,
      task.handle,
      ASYNC_TASK_SERVER,
      ASYNC_TASK_SERIAL_EVENTS,
      task_context,
      Some(cancel_wss_server),
    )
  };
  if status != ASYNC_STATUS_OK {
    remove_server_control(task_context);
    return status;
  }
  let spawn_result = Builder::new().name("calcit-wss-wasi-server".to_owned()).spawn(move || {
    let outcome = catch_unwind(AssertUnwindSafe(|| run_realtime_server(&config, host, task, control)));
    let (kind, payload) = match outcome {
      Ok(Ok(())) => (ASYNC_EVENT_COMPLETE, b"&unit".to_vec()),
      Ok(Err(error)) => (ASYNC_EVENT_FAIL, encode_failure(error)),
      Err(_) => (ASYNC_EVENT_FAIL, encode_failure("realtime WASI host worker panicked")),
    };
    let status = enqueue_with_backpressure(host, task, kind, &payload);
    if status != ASYNC_STATUS_OK {
      eprintln!("realtime WASI server task {} failed to terminate with status {status}", task.handle);
    }
    remove_server_control(task_context);
  });
  if spawn_result.is_err() {
    remove_server_control(task_context);
    return ASYNC_STATUS_INTERNAL_ERROR;
  }
  ASYNC_STATUS_OK
}

/// Start a cancellable WebSocket + HTTP `/health` server backed by a compiled `calcit:realtime@0.1.0` WASI Component.
///
/// # Safety
///
/// Request bytes and descriptors must remain readable for this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wss_serve_realtime_calcit_ffi_async_v1(
  request_ptr: *const u8,
  request_len: usize,
  task: *const CalcitFfiAsyncTaskV1,
  host: *const CalcitFfiAsyncHostV1,
) -> i32 {
  catch_unwind(AssertUnwindSafe(|| {
    // SAFETY: forwarded from the exported C contract above.
    unsafe { start_wss_realtime_async_v1(request_ptr, request_len, task, host) }
  }))
  .unwrap_or(ASYNC_STATUS_INTERNAL_ERROR)
}

#[cfg(test)]
mod tests {
  use super::*;
  use cirru_edn::EdnStructView;

  fn make_config_edn(component: &str, storage: Edn, host: &str, port: f64, max_bytes: f64) -> Edn {
    let mut view = EdnStructView::new("RealtimeHostConfig");
    view.insert("component-path", Edn::str(component));
    view.insert("storage-path", storage);
    view.insert("host", Edn::str(host));
    view.insert("port", Edn::Number(port));
    view.insert("max-memory-bytes", Edn::Number(max_bytes));
    view.into()
  }

  #[test]
  fn realtime_config_parses_valid_and_rejects_invalid_inputs() {
    let ok = parse_realtime_config(&[make_config_edn(
      "/tmp/program.wasm",
      Edn::enum_value("some", vec![Edn::str("/tmp/state.cirru")]),
      "127.0.0.1",
      0.0,
      8_388_608.0,
    )])
    .expect("valid RealtimeHostConfig must parse");
    assert_eq!(ok.component_path, PathBuf::from("/tmp/program.wasm"));
    assert_eq!(ok.storage_path, Some(PathBuf::from("/tmp/state.cirru")));
    assert_eq!(ok.bind_addr, "127.0.0.1:0".parse::<SocketAddr>().unwrap());
    assert_eq!(ok.max_memory_bytes, 8_388_608);

    let none_storage = parse_realtime_config(&[make_config_edn(
      "/tmp/program.wasm",
      Edn::enum_value("none", vec![]),
      "::1",
      11015.0,
      65_536.0,
    )])
    .expect("none storage-path must parse");
    assert_eq!(none_storage.storage_path, None);
    assert_eq!(none_storage.bind_addr, "[::1]:11015".parse::<SocketAddr>().unwrap());

    for bad_host in ["localhost", "127.0.0.1:8080", "ws://127.0.0.1", ""] {
      assert!(
        parse_realtime_config(&[make_config_edn(
          "/tmp/program.wasm",
          Edn::enum_value("none", vec![]),
          bad_host,
          9001.0,
          8_388_608.0,
        )])
        .is_err(),
        "host {bad_host:?} must be rejected"
      );
    }

    assert!(
      parse_realtime_config(&[make_config_edn(
        "",
        Edn::enum_value("none", vec![]),
        "127.0.0.1",
        9001.0,
        8_388_608.0,
      )])
      .is_err()
    );
    assert!(
      parse_realtime_config(&[make_config_edn(
        "/tmp/program.wasm",
        Edn::enum_value("none", vec![]),
        "127.0.0.1",
        -1.0,
        8_388_608.0,
      )])
      .is_err()
    );
    assert!(
      parse_realtime_config(&[make_config_edn(
        "/tmp/program.wasm",
        Edn::enum_value("none", vec![]),
        "127.0.0.1",
        9001.0,
        1024.0,
      )])
      .is_err()
    );
  }

  #[test]
  fn realtime_engine_rejects_invalid_component_binary() {
    let err = RealtimeEngine::new(b"not-a-wasm-component", None, DEFAULT_MAX_LINEAR_MEMORY_BYTES)
      .err()
      .expect("invalid component bytes must fail");
    assert!(err.contains("component load failed"), "unexpected error: {err}");
  }
}
