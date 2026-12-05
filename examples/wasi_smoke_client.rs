use std::env;
use std::io::{Read, Write};
use std::net::TcpStream;
use std::thread::sleep;
use std::time::{Duration, Instant};

use tungstenite::{Message, stream::MaybeTlsStream};

fn main() -> Result<(), String> {
  let port = env::args()
    .nth(1)
    .ok_or_else(|| "expected WASI smoke port".to_owned())?
    .parse::<u16>()
    .map_err(|e| format!("invalid WASI smoke port: {e}"))?;

  // 1. Verify HTTP /health endpoint.
  let deadline = Instant::now() + Duration::from_secs(5);
  let mut http = loop {
    match TcpStream::connect(("127.0.0.1", port)) {
      Ok(stream) => break stream,
      Err(_) if Instant::now() < deadline => sleep(Duration::from_millis(20)),
      Err(e) => return Err(format!("health connect failed: {e}")),
    }
  };
  http
    .set_read_timeout(Some(Duration::from_secs(5)))
    .map_err(|e| format!("health read timeout failed: {e}"))?;
  http
    .write_all(b"GET /health HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    .map_err(|e| format!("health write failed: {e}"))?;
  let mut resp = String::new();
  http.read_to_string(&mut resp).map_err(|e| format!("health read failed: {e}"))?;
  if !resp.contains("200 OK") || !resp.ends_with("\r\n\r\nok") {
    return Err(format!("unexpected /health response: {resp:?}"));
  }

  // 2. Connect WebSocket /ws, read connect greeting, send message, read reply.
  let ws_url = format!("ws://127.0.0.1:{port}/ws");
  let (mut socket, _) = tungstenite::connect(ws_url.as_str()).map_err(|e| format!("ws connect failed: {e}"))?;
  let MaybeTlsStream::Plain(stream) = socket.get_mut() else {
    return Err("expected plain loopback TCP stream".into());
  };
  stream
    .set_read_timeout(Some(Duration::from_secs(5)))
    .map_err(|e| format!("ws timeout failed: {e}"))?;

  let greeting = socket.read_message().map_err(|e| format!("read greeting failed: {e}"))?;
  if greeting != Message::Text("connected:1".to_owned()) {
    return Err(format!("unexpected greeting: {greeting:?}"));
  }

  socket
    .write_message(Message::Text("ping-wasi".to_owned()))
    .map_err(|e| format!("write ws message failed: {e}"))?;
  let reply = socket.read_message().map_err(|e| format!("read reply failed: {e}"))?;
  if reply != Message::Text("echo:ping-wasi".to_owned()) {
    return Err(format!("unexpected reply: {reply:?}"));
  }

  let _ = socket.close(None);
  Ok(())
}
