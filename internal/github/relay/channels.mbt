///|
pub(all) struct Stream {
  read : async () -> Bytes?
  write : async (Bytes) -> Unit
  eof : async () -> Unit
  close : async () -> Unit
}

///|
pub(all) struct Tunnel {
  refresh : async (Int32) -> Unit
  open : async (Int32) -> Stream
}

///|
priv struct Channel {
  mut peer : Int32?
  mut credit : Int64
  mut limit : Int32
  mut remaining : Int32
  data : @deque.Deque[Bytes]
  changed : @cond_var.Cond
  mut eof : Bool
  mut closed : Bool
}

///|
priv struct Mux {
  wire : Transport
  writing : @async.Mutex
  channels : Map[Int32, Channel]
  mut next : Int32
  ports : Set[Int32]
  announced : @cond_var.Cond
  refresh_lock : @async.Mutex
  mut refreshed : Bool?
}

///|
const WINDOW = 1048576

///|
const CHUNK = 32768

///|
fn Mux::new(wire : Transport) -> Mux {
  {
    wire,
    writing: @async.Mutex(),
    channels: {},
    next: 0,
    ports: Set([]),
    announced: @cond_var.Cond(),
    refresh_lock: @async.Mutex(),
    refreshed: None,
  }
}

///|
async fn Mux::send(self : Mux, payload : Bytes) -> Unit {
  self.writing.acquire()
  defer self.writing.release()
  self.wire.send(payload)
}

///|
/// The host advertises ports to the client. Unlike ssh -L, the client then
/// opens forwarded-tcpip channels back to the host on this same session.
async fn Mux::request(self : Mux, r : Reader) -> Unit {
  let kind = r.field()
  let reply = r.take(1) != b"\x00"
  if kind == b"tcpip-forward" || kind == b"cancel-tcpip-forward" {
    ignore(r.field())
    let port = r.int()
    guard port > 0 && port <= 65535 else {
      raise Failure("invalid forwarded port")
    }
    let add = kind == b"tcpip-forward"
    if add {
      self.ports.insert(port)
    } else {
      self.ports.remove(port)
    }
    if reply {
      self.send(if add { b"\x51" + word(port) } else { b"\x51" })
    }
    self.announced.broadcast()
  } else if reply {
    self.send(b"\x52")
  }
}

///|
async fn Mux::dispatch(self : Mux, packet : Bytes) -> Unit {
  let r = reader(packet)
  let kind = r.take(1)[0].to_int()
  match kind {
    80 => self.request(r)
    81 | 82 => {
      self.refreshed = Some(kind == 81)
      self.announced.broadcast()
    }
    90 => {
      ignore(r.field())
      self.send(b"\x5c" + r.take(4) + word(1) + word(0) + word(0))
    }
    91..<=98 => {
      let id = r.int()
      guard self.channels.get(id) is Some(ch) else { return }
      match kind {
        91 => {
          guard ch.peer is None else { raise Failure("duplicate SSH channel") }
          ch.peer = Some(r.int())
          ch.credit = r.int().reinterpret_as_uint().to_int64()
          ch.limit = r
            .int()
            .reinterpret_as_uint()
            .min(CHUNK.reinterpret_as_uint())
            .reinterpret_as_int()
          guard ch.limit > 0 else { raise Failure("invalid SSH channel size") }
        }
        92 => {
          ch.closed = true
          self.channels.remove(id)
        }
        93 => ch.credit += r.int().reinterpret_as_uint().to_int64()
        94 | 95 => {
          if kind == 95 {
            ignore(r.int())
          }
          let bytes = r.field()
          guard !ch.eof &&
            bytes.length() <= CHUNK &&
            bytes.length() <= ch.remaining else {
            raise Failure("invalid SSH channel data")
          }
          if !bytes.is_empty() {
            ch.remaining -= bytes.length()
            ch.data.push_back(bytes)
          }
        }
        96 => ch.eof = true
        97 => {
          self.channels.remove(id)
          ch.closed = true
          if ch.peer is Some(peer) {
            self.send(b"\x61" + word(peer))
          }
        }
        98 => {
          ignore(r.field())
          if r.take(1) != b"\x00" && ch.peer is Some(peer) {
            self.send(b"\x64" + word(peer))
          }
        }
        _ => ()
      }
      ch.changed.broadcast()
    }
    _ => ()
  }
}

///|
async fn Mux::pump(self : Mux, handshake : Handshake) -> Unit {
  for ;; {
    let packet = self.wire.receive()
    if packet[0] == 20 {
      self.writing.acquire()
      defer self.writing.release()
      self.wire.exchange(handshake, peer=packet)
    } else {
      self.dispatch(packet)
    }
  }
}

///|
async fn Mux::refresh(self : Mux, port : Int32) -> Unit {
  self.refresh_lock.acquire()
  defer self.refresh_lock.release()
  @async.with_timeout(
    30000,
    error=Failure("timed out forwarding port \{port}"),
    () => {
      self.refreshed = None
      self.send(b"\x50" + field(b"RefreshPorts") + b"\x01")
      while self.refreshed is None || !self.ports.contains(port) {
        if self.refreshed == Some(false) {
          raise Failure("relay rejected port refresh")
        }
        self.announced.wait()
      }
    },
  )
}

///|
async fn Mux::open(self : Mux, port : Int32) -> Stream {
  let id = self.next
  self.next += 1
  let ch : Channel = {
    peer: None,
    credit: 0,
    limit: 0,
    remaining: WINDOW,
    data: @deque.Deque([]),
    changed: @cond_var.Cond(),
    eof: false,
    closed: false,
  }
  self.channels[id] = ch
  errdefer self.channels.remove(id)
  let session = port == 0
  let kind = if session { b"session" } else { b"forwarded-tcpip" }
  let target = if session {
    b""
  } else {
    field(b"127.0.0.1") + word(port) + word(0) + word(0)
  }
  self.send(
    b"\x5a" + field(kind) + word(id) + word(WINDOW) + word(CHUNK) + target,
  )
  @async.with_timeout(30000, error=Failure("timed out opening SSH channel"), () => {
    while ch.peer is None && !ch.closed {
      ch.changed.wait()
    }
  })
  guard ch.peer is Some(peer) else {
    raise Failure("relay refused SSH channel")
  }
  let dest = word(peer)
  {
    read: () => {
      while ch.data.is_empty() && !ch.eof && !ch.closed {
        ch.changed.wait()
      }
      guard ch.data.pop_front() is Some(bytes) else { return None }
      // Only restore credit for bytes the consumer has actually drained.
      if !ch.closed {
        ch.remaining += bytes.length()
        self.send(b"\x5d" + dest + word(bytes.length()))
      }
      Some(bytes)
    },
    write: bytes => {
      let mut off = 0
      while off < bytes.length() {
        while ch.credit == 0 && !ch.closed {
          ch.changed.wait()
        }
        guard !ch.closed else { raise Failure("SSH channel closed") }
        let len = ch.credit
          .min(ch.limit.to_int64())
          .to_int()
          .min(bytes.length() - off)
        ch.credit -= len.to_int64()
        self.send(b"\x5e" + dest + field(bytes[off:off + len].to_owned()))
        off += len
      }
    },
    eof: () => if !ch.closed { self.send(b"\x60" + dest) },
    close: () => {
      if !ch.closed {
        self.channels.remove(id)
        ch.closed = true
        ch.changed.broadcast()
        self.send(b"\x61" + dest)
      }
    },
  }
}
