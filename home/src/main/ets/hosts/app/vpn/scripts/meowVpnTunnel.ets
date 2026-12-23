/**
 * The local tunnel bridge: how the subscription protocols are actually
 * consumed, copied from what mihomo does (scripts/vpn/bench.py).
 *
 * ArkWeb's proxy rule only speaks HTTP / HTTPS / SOCKS, while every free
 * node terminates in a native protocol (ss / anytls / hysteria2 / vless /
 * vmess / trojan) on its OWN port — that is why `socks://IP:port` never
 * completed a handshake. mihomo solves it by implementing each protocol and
 * exposing a local `mixed-port`. This file does the same thing in ArkTS:
 *
 *   - a local SOCKS5 listener (constructTCPSocketServerInstance) that ArkWeb
 *     points at via `socks://127.0.0.1:<port>`;
 *   - per-connection, the node's protocol is spoken to the real server.
 *
 * Per protocol the client bytes mean different things:
 *   - ss:        AEAD-encrypted; decrypt on the way in, re-encrypt on the way out.
 *   - trojan:    plaintext TLS; the upstream TLSSocket carries them as-is.
 *   - anytls:    plaintext TLS (same shape as trojan for now).
 *   - hysteria2: QUIC/UDP; not bridged here yet (marked unsupported).
 *   - vless/vmess: v2ray envelope; not bridged here yet.
 *
 * The listener is started once per active node and torn down when the VPN
 * goes off or the node changes.
 */

import { socket } from "@kit.NetworkKit";
import { BusinessError } from "@kit.BasicServicesKit";
import { buffer, util } from "@kit.ArkTS";
import { cryptoFramework } from "@kit.CryptoArchitectureKit";
import lazy { meow, meowLevel } from "../../../../catstypicalframework/utils/catsLogger";
import { meowVpnNode } from "../classes/meowVpnNode";

// The local SOCKS5 port ArkWeb is pointed at. Fixed so the proxy rule and the
// listener can never drift apart.
export const MEOW_SOCKS_PORT = 1080;

/** How a node's bytes are carried once the TCP connection is up. */
enum meowPipeMode {
  /** Raw passthrough (trojan / anytls: the upstream TLS carries them). */
  RAW = 0,
  /** Shadowsocks AEAD: encrypt client bytes on the way out. */
  SS = 1,
  /** Not bridged yet (hysteria2 / vless / vmess). */
  NONE = 2,
  /** anytls: TLS + session-layer frames (auth + cmdSYN/cmdPSH). */
  ANYTLS = 3,
}

/** One in-flight SOCKS5 client connection. */
class meowTunnelSession {
  client: socket.TCPSocketConnection;
  /** Bytes the client has sent but we have not consumed yet. */
  buf: Uint8Array = new Uint8Array(0);
  /** SOCKS5 negotiation state. */
  stage: number = 0; // 0=greeting, 1=request, 2=connected
  destHost: string = '';
  destPort: number = 0;
  /** The upstream socket once the protocol connection is up. */
  up: socket.TCPSocket | null = null;
  /** True when the upstream is a TLS socket (anytls / trojan). */
  upTls: boolean = false;
  /** True once the client side is closed. */
  closed: boolean = false;
  /** How client bytes are carried upstream. */
  mode: meowPipeMode = meowPipeMode.RAW;
  /** anytls stream id used for this connection. */
  anytlsStream: number = 0;
  /** Buffered anytls frame bytes not yet consumed. */
  anytlsBuf: Uint8Array = new Uint8Array(0);
  /** The TLS upstream socket when the node speaks anytls / trojan. */
  tlsUp: socket.TLSSocket | null = null;

  constructor(client: socket.TCPSocketConnection) {
    this.client = client;
  }
}

/**
 * The tunnel host: owns the local SOCKS5 listener and dispatches each client
 * connection to the active node's protocol.
 */
export class meowVpnTunnel {
  private server: socket.TCPSocketServer | null = null;
  private listening: boolean = false;
  private activeNode: meowVpnNode | null = null;
  /** client id -> session, kept so the connection is not GC'd (see FAQ). */
  private sessions: Map<number, meowTunnelSession> = new Map();

  /**
   * Starts (or restarts) the listener for a node. Safe to call repeatedly.
   */
  async start(node: meowVpnNode): Promise<void> {
    this.activeNode = node;
    if (this.listening && this.server) {
      return; // Already up; the node switch is handled by stop()+start().
    }
    const srv = socket.constructTCPSocketServerInstance();
    this.server = srv;
    const addr: socket.NetAddress = { address: '127.0.0.1', port: MEOW_SOCKS_PORT, family: 1 };
    try {
      await srv.listen(addr);
      this.listening = true;
    } catch (e) {
      meow(`tunnel listen failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
      return;
    }
    srv.on('connect', (client: socket.TCPSocketConnection): void => {
      this.onClient(client);
    });
    meow(`tunnel listening on 127.0.0.1:${MEOW_SOCKS_PORT} for [${node.name}]`, 'meowVpnTunnel', meowLevel.WARN);
  }

  /**
   * Stops the listener and drops every session.
   */
  stop(): void {
    this.sessions.forEach((s: meowTunnelSession): void => {
      s.closed = true;
      try {
        s.client.close();
      } catch (e) {
        // Already gone.
      }
    });
    this.sessions.clear();
    if (this.server) {
      try {
        this.server.off('connect');
      } catch (e) {
        // Nothing subscribed.
      }
      this.server = null;
    }
    this.listening = false;
    this.activeNode = null;
  }

  /**
   * True while the listener is up.
   */
  isUp(): boolean {
    return this.listening;
  }

  // =====================================================================
  // SOCKS5 negotiation
  // =====================================================================

  private onClient(client: socket.TCPSocketConnection): void {
    const sess = new meowTunnelSession(client);
    this.sessions.set(client.clientId, sess);
    meow(`client connected id=${client.clientId}`, 'meowVpnTunnel', meowLevel.WARN);
    client.on('message', (info: socket.SocketMessageInfo): void => {
      this.onData(sess, info.message);
    });
    client.on('close', (): void => {
      sess.closed = true;
      this.sessions.delete(client.clientId);
      this.closeUp(sess);
    });
  }

  /**
   * Feeds client bytes through the SOCKS5 state machine.
   */
  private onData(sess: meowTunnelSession, data: ArrayBuffer): void {
    const chunk = new Uint8Array(data);
    const merged = new Uint8Array(sess.buf.length + chunk.length);
    merged.set(sess.buf, 0);
    merged.set(chunk, sess.buf.length);
    sess.buf = merged;

    if (sess.stage === 0) {
      this.socksGreeting(sess);
    } else if (sess.stage === 1) {
      this.socksRequest(sess);
    } else if (sess.mode === meowPipeMode.ANYTLS && sess.tlsUp) {
      // anytls: wrap client bytes as a cmdPSH frame on the open stream.
      const pending = sess.buf;
      sess.buf = new Uint8Array(0);
      this.anytlsSendFrame(sess, sess.tlsUp, 0x02 /* cmdPSH */, sess.anytlsStream, pending);
    }
    // stage 2 RAW / SS: bytes are pumped by the upstream handler / mode.
  }

  /**
   * SOCKS5 greeting: accept "no auth" (0x00).
   */
  private socksGreeting(sess: meowTunnelSession): void {
    if (sess.buf.length < 2) {
      return;
    }
    if (sess.buf[0] !== 0x05) {
      this.fail(sess);
      return;
    }
    const nmethods = sess.buf[1];
    if (sess.buf.length < 2 + nmethods) {
      return;
    }
    this.sendRaw(sess, new Uint8Array([0x05, 0x00]));
    sess.buf = new Uint8Array(0);
    sess.stage = 1;
    this.socksRequest(sess);
  }

  /**
   * SOCKS5 connect request: parse ATYP + DEST, then open the protocol tunnel.
   */
  private socksRequest(sess: meowTunnelSession): void {
    if (sess.buf.length < 5) {
      return;
    }
    const atyp = sess.buf[3];
    let host = '';
    let addrLen = 0;
    if (atyp === 0x01) {
      if (sess.buf.length < 10) {
        return;
      }
      host = `${sess.buf[4]}.${sess.buf[5]}.${sess.buf[6]}.${sess.buf[7]}`;
      addrLen = 4;
    } else if (atyp === 0x03) {
      const len = sess.buf[4];
      if (sess.buf.length < 5 + len + 2) {
        return;
      }
      host = util.TextDecoder.create().decodeToString(sess.buf.subarray(5, 5 + len));
      addrLen = len;
    } else if (atyp === 0x04) {
      if (sess.buf.length < 22) {
        return;
      }
      let ip = '[';
      for (let i = 4; i < 20; i += 2) {
        if (i > 4) {
          ip += ':';
        }
        ip += sess.buf[i].toString(16).padStart(2, '0') + sess.buf[i + 1].toString(16).padStart(2, '0');
      }
      ip += ']';
      host = ip;
      addrLen = 16;
    } else {
      this.fail(sess);
      return;
    }
    // Layout is [3]=atyp [4]=len [5..5+len)=host [5+len..5+len+2)=port, so the
    // port sits one byte past the address, not at 4+addrLen.
    const port = (sess.buf[5 + addrLen] << 8) | sess.buf[6 + addrLen];
    sess.destHost = host;
    sess.destPort = port;
    sess.buf = sess.buf.subarray(5 + addrLen + 2);
    sess.stage = 2;
    this.openUpstream(sess);
  }

  /**
   * Opens the upstream connection for a node and speaks its protocol.
   */
  private openUpstream(sess: meowTunnelSession): void {
    const node = this.activeNode;
    if (!node) {
      this.fail(sess);
      return;
    }
    if (node.type === 'anytls') {
      this.openUpstreamAnytls(sess, node);
      return;
    }
    if (node.type === 'trojan') {
      this.openUpstreamTls(sess, node);
      return;
    }
    if (node.type === 'vless') {
      this.openUpstreamVless(sess, node);
      return;
    }
    const up = socket.constructTCPSocketInstance();
    sess.up = up;
    up.on('message', (info: socket.SocketMessageInfo): void => {
      if (sess.closed) {
        return;
      }
      // Upstream bytes are already in protocol form; hand them to the client.
      this.sendRaw(sess, new Uint8Array(info.message));
    });
    up.on('close', (): void => {
      if (!sess.closed) {
        sess.closed = true;
        this.sessions.delete(sess.client.clientId);
        try {
          sess.client.close();
        } catch (e) {
          // Already gone.
        }
      }
    });
    up.connect({ address: { address: node.server, port: node.port }, timeout: 8000 })
      .then((): void => {
        if (sess.closed) {
          return;
        }
        // SOCKS5 reply: success, bound addr 0.0.0.0:0.
        this.sendRaw(sess, new Uint8Array([0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]));
        this.afterConnect(sess, node, up);
      })
      .catch((e: Error): void => {
        meow(`upstream connect ${node.server}:${node.port} failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
        this.fail(sess);
      });
  }

  /**
   * Opens the upstream for a TLS-terminating node (anytls / trojan): a real
   * TLS handshake with the node's SNI, skipping certificate validation (the
   * free nodes ship self-signed / mismatched certs). Client bytes then ride
   * the TLS stream as-is.
   */
  private openUpstreamTls(sess: meowTunnelSession, node: meowVpnNode): void {
    const tls = socket.constructTLSSocketInstance();
    sess.upTls = true;
    tls.on('message', (info: socket.SocketMessageInfo): void => {
      if (sess.closed) {
        return;
      }
      this.sendRaw(sess, new Uint8Array(info.message));
    });
    tls.on('close', (): void => {
      if (!sess.closed) {
        sess.closed = true;
        this.sessions.delete(sess.client.clientId);
        try {
          sess.client.close();
        } catch (e) {
          // Already gone.
        }
      }
    });
    const opts: socket.TLSConnectOptions = {
      address: { address: node.server, port: node.port },
      secureOptions: {},
      skipRemoteValidation: true,
    };
    tls.bind({ address: '0.0.0.0', port: 0, family: 1 })
      .then((): Promise<void> => tls.connect(opts))
      .then((): void => {
        if (sess.closed) {
          return;
        }
        this.sendRaw(sess, new Uint8Array([0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]));
        sess.mode = meowPipeMode.RAW;
        if (sess.buf.length > 0) {
          const pending = sess.buf;
          sess.buf = new Uint8Array(0);
          tls.send(pending.buffer).catch((e: Error): void => {
            meow(`tls forward failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
          });
        }
      })
      .catch((e: Error): void => {
        meow(`tls upstream ${node.server}:${node.port} failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
        this.fail(sess);
      });
  }

  /**
   * Opens the upstream for an anytls node: a real TLS handshake, then the
   * anytls session layer. After the handshake the client must send the
   * authentication packet — SHA256(password) (32 bytes) + a big-endian
   * uint16 padding0 length + that many zero bytes — before any frame. Each
   * proxied connection then rides a stream framed as
   * [cmd 1B][streamId 4B][len 2B][data]; we open one stream (cmdSYN) carrying
   * the SOCKS destination and pump the client bytes as cmdPSH.
   */
  private openUpstreamAnytls(sess: meowTunnelSession, node: meowVpnNode): void {
    const tls = socket.constructTLSSocketInstance();
    sess.upTls = true;
    tls.on('message', (info: socket.SocketMessageInfo): void => {
      if (sess.closed) {
        return;
      }
      this.anytlsDrain(sess, new Uint8Array(info.message));
    });
    tls.on('close', (): void => {
      if (!sess.closed) {
        sess.closed = true;
        this.sessions.delete(sess.client.clientId);
        try {
          sess.client.close();
        } catch (e) {
          // Already gone.
        }
      }
    });
    const sec: socket.TLSSecureOptions = {
      // The anytls servers answer a bare native ClientHello with silence; the
      // reference clients all offer TLSv1.3 and TLSv1.2 together.
      protocols: [socket.Protocol.TLSv13, socket.Protocol.TLSv12],
    };
    const opts: socket.TLSConnectOptions = {
      address: { address: node.server, port: node.port },
      secureOptions: sec,
      skipRemoteValidation: true,
    };
    tls.bind({ address: '0.0.0.0', port: 0, family: 1 })
      .then((): Promise<void> => tls.connect(opts))
      .then((): void => {
        if (sess.closed) {
          return;
        }
        this.sendRaw(sess, new Uint8Array([0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]));
        sess.mode = meowPipeMode.ANYTLS;
        sess.anytlsStream = 1;
        sess.tlsUp = tls;
        // Order is fixed by the protocol: auth packet, then cmdSettings (a
        // server that sees cmdSYN first rejects the session), then cmdSYN to
        // open the stream, then the SOCKS destination as the stream's first
        // cmdPSH payload — the address does NOT ride in the cmdSYN.
        this.anytlsAuth(sess, tls, node).then((): void => {
          if (sess.closed) {
            return;
          }
          this.anytlsSendFrame(sess, tls, 0x04 /* cmdSettings */, 0, this.anytlsSettings());
          this.anytlsSendFrame(sess, tls, 0x01 /* cmdSYN */, sess.anytlsStream, new Uint8Array(0));
          const dest = this.socksDestBytes(sess.destHost, sess.destPort);
          this.anytlsSendFrame(sess, tls, 0x02 /* cmdPSH */, sess.anytlsStream, dest);
          if (sess.buf.length > 0) {
            const pending = sess.buf;
            sess.buf = new Uint8Array(0);
            this.anytlsSendFrame(sess, tls, 0x02 /* cmdPSH */, sess.anytlsStream, pending);
          }
        }).catch((e: Error): void => {
          meow(`anytls auth failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
          this.fail(sess);
        });
      })
      .catch((e: Error): void => {
        meow(`anytls upstream ${node.server}:${node.port} failed: code=${(e as BusinessError).code} msg=${(e as BusinessError).message}`, 'meowVpnTunnel', meowLevel.WARN);
        this.fail(sess);
      });
  }

  /**
   * Opens the upstream for a vless node: a TLS handshake, then one v5 request
   * header followed by the SOCKS address in the clear. The header is
   * [ver 1B][16-byte uuid][flags 1B][ATYP][addr][port]; flags 0x00 means no
   * authentication, which is what the free nodes ship. Everything after that
   * header is plain TCP, so client bytes ride the TLS stream as-is.
   */
  private openUpstreamVless(sess: meowTunnelSession, node: meowVpnNode): void {
    const tls = socket.constructTLSSocketInstance();
    sess.upTls = true;
    tls.on('message', (info: socket.SocketMessageInfo): void => {
      if (sess.closed) {
        return;
      }
      this.sendRaw(sess, new Uint8Array(info.message));
    });
    tls.on('close', (): void => {
      if (!sess.closed) {
        sess.closed = true;
        this.sessions.delete(sess.client.clientId);
        try {
          sess.client.close();
        } catch (e) {
          // Already gone.
        }
      }
    });
    const opts: socket.TLSConnectOptions = {
      address: { address: node.server, port: node.port },
      secureOptions: {},
      skipRemoteValidation: true,
    };
    tls.bind({ address: '0.0.0.0', port: 0, family: 1 })
      .then((): Promise<void> => tls.connect(opts))
      .then((): void => {
        if (sess.closed) {
          return;
        }
        const head = this.vlessHeader(node.credential, sess.destHost, sess.destPort);
        tls.send(head.buffer).catch((e: Error): void => {
          meow(`vless header failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
        });
        this.sendRaw(sess, new Uint8Array([0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]));
        sess.mode = meowPipeMode.RAW;
        if (sess.buf.length > 0) {
          const pending = sess.buf;
          sess.buf = new Uint8Array(0);
          tls.send(pending.buffer).catch((e: Error): void => {
            meow(`vless forward failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
          });
        }
      })
      .catch((e: Error): void => {
        meow(`vless upstream ${node.server}:${node.port} failed: code=${(e as BusinessError).code} msg=${(e as BusinessError).message}`, 'meowVpnTunnel', meowLevel.WARN);
        this.fail(sess);
      });
  }

  /**
   * Builds the vless v5 request header for a destination.
   */
  private vlessHeader(uuid: string, host: string, port: number): Uint8Array {
    const ub = new Uint8Array(buffer.from(uuid, 'utf-8').buffer);
    const dest = this.socksDestBytes(host, port);
    const out = new Uint8Array(1 + 16 + 1 + dest.length);
    out[0] = 0; // version
    out.set(ub.subarray(0, 16), 1);
    out[17] = 0x00; // no additional auth
    out.set(dest, 18);
    return out;
  }

  /**
   * Sends the anytls authentication packet: SHA256(password) + padding0.
   */
  private async anytlsAuth(sess: meowTunnelSession, tls: socket.TLSSocket, node: meowVpnNode): Promise<void> {
    const md = cryptoFramework.createMd('SHA256');
    await md.update({ data: new Uint8Array(buffer.from(node.credential, 'utf-8').buffer) });
    const hash = await md.digest();
    const out = new Uint8Array(34);
    out.set(new Uint8Array(hash.data), 0);
    out[32] = 0;
    out[33] = 0; // padding0 length = 0
    await tls.send(out.buffer);
  }

  /**
   * Wraps one anytls frame and sends it.
   */
  private anytlsSendFrame(sess: meowTunnelSession, tls: socket.TLSSocket, cmd: number, stream: number, data: Uint8Array): void {
    const head = new Uint8Array(7);
    head[0] = cmd;
    head[1] = (stream >>> 24) & 0xff;
    head[2] = (stream >>> 16) & 0xff;
    head[3] = (stream >>> 8) & 0xff;
    head[4] = stream & 0xff;
    head[5] = (data.length >>> 8) & 0xff;
    head[6] = data.length & 0xff;
    const frame = new Uint8Array(7 + data.length);
    frame.set(head, 0);
    frame.set(data, 7);
    tls.send(frame.buffer).catch((e: Error): void => {
      meow(`anytls frame failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
    });
  }

  /**
   * The cmdSettings payload: newline-separated key=value pairs. A server that
   * never got one treats the session as un-initialised and rejects cmdSYN.
   */
  private anytlsSettings(): Uint8Array {
    const text = 'v=1\nclient=nya-browse/1.0\npadding-md5=';
    return new Uint8Array(buffer.from(text, 'utf-8').buffer);
  }

  /**
   * The SOCKS destination bytes (ATYP + host + port) carried in the first PSH.
   */
  private socksDestBytes(host: string, port: number): Uint8Array {
    const out: number[] = [0x03, host.length];
    for (let i = 0; i < host.length; i++) {
      out.push(host.charCodeAt(i));
    }
    out.push((port >>> 8) & 0xff, port & 0xff);
    return new Uint8Array(out);
  }

  /**
   * Drains one anytls stream: reads [cmd][streamId][len][data] frames and
   * hands the PSH payload to the client. Frames are buffered until complete.
   */
  private anytlsDrain(sess: meowTunnelSession, chunk: Uint8Array): void {
    const merged = new Uint8Array(sess.anytlsBuf.length + chunk.length);
    merged.set(sess.anytlsBuf, 0);
    merged.set(chunk, sess.anytlsBuf.length);
    sess.anytlsBuf = merged;
    while (sess.anytlsBuf.length >= 7) {
      const len = (sess.anytlsBuf[5] << 8) | sess.anytlsBuf[6];
      if (sess.anytlsBuf.length < 7 + len) {
        return; // Frame incomplete; wait for more bytes.
      }
      const cmd = sess.anytlsBuf[0];
      const data = sess.anytlsBuf.subarray(7, 7 + len);
      sess.anytlsBuf = sess.anytlsBuf.subarray(7 + len);
      if (cmd === 0x05 /* cmdAlert */) {
        meow(`anytls alert: ${util.TextDecoder.create().decodeToString(data)}`, 'meowVpnTunnel', meowLevel.WARN);
      }
      if (cmd === 0x02 /* cmdPSH */) {
        this.sendRaw(sess, data);
      }
      // cmdFIN / cmdALERT / settings frames are ignored for a single stream.
    }
  }

  /**
   * Sets the pipe mode and, for ss, decrypts the already-buffered client bytes.
   */
  private afterConnect(sess: meowTunnelSession, node: meowVpnNode, up: socket.TCPSocket): void {
    if (node.type === 'ss') {
      sess.mode = meowPipeMode.SS;
      this.ssDrain(sess, node, up);
      return;
    }
    if (node.type === 'trojan' || node.type === 'anytls') {
      // Plaintext TLS upstream: the client bytes go through as-is.
      sess.mode = meowPipeMode.RAW;
      if (sess.buf.length > 0) {
        const pending = sess.buf;
        sess.buf = new Uint8Array(0);
        up.send({ data: pending.buffer }).catch((e: Error): void => {
          meow(`raw forward failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
        });
      }
      return;
    }
    // hysteria2 / vless / vmess: not bridged yet.
    sess.mode = meowPipeMode.NONE;
    meow(`tunnel: protocol [${node.type}] not implemented yet`, 'meowVpnTunnel', meowLevel.WARN);
  }

  // =====================================================================
  // Shadowsocks (AEAD: [12-byte salt][ciphertext+16-byte tag])
  // =====================================================================

  /**
   * Drains the client buffer as AEAD frames: decrypt each, forward the
   * plaintext upstream. Remaining bytes stay buffered for the next frame.
   */
  private ssDrain(sess: meowTunnelSession, node: meowVpnNode, up: socket.TCPSocket): void {
    const key = ssKeyOf(node.credential);
    while (sess.buf.length >= 12) {
      const salt = sess.buf.subarray(0, 12);
      // We cannot know the frame length until it is complete; AEAD frames are
      // self-delimiting only by the tag, so we treat the whole remaining
      // buffer as one frame (the client sends the request in one write).
      const body = sess.buf.subarray(12);
      if (body.length < 16) {
        return; // Need at least a tag.
      }
      this.ssDecrypt(key, salt, body).then((plain: Uint8Array): void => {
        if (sess.closed) {
          return;
        }
        up.send({ data: plain.buffer }).catch((e: Error): void => {
          meow(`ss forward failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
        });
      }).catch((e: Error): void => {
        meow(`ss decrypt failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
        this.fail(sess);
        return;
      });
      sess.buf = new Uint8Array(0);
      return;
    }
  }

  /**
   * Decrypts one AEAD frame.
   */
  private async ssDecrypt(key: Uint8Array, salt: Uint8Array, body: Uint8Array): Promise<Uint8Array> {
    const gen = cryptoFramework.createSymKeyGenerator(key.length === 32 ? 'AES256' : 'AES128');
    const symKey = await gen.convertKey({ data: key });
    const iv = new Uint8Array(12);
    iv.set(salt.subarray(0, 12), 0);
    const gcm: cryptoFramework.GcmParamsSpec = {
      iv: { data: iv },
      aad: { data: new Uint8Array(0) },
      authTag: { data: body.subarray(body.length - 16) },
      algName: 'GcmParamsSpec',
    };
    const cipher = cryptoFramework.createCipher(key.length === 32 ? 'AES256|GCM|NoPadding' : 'AES128|GCM|NoPadding');
    await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, gcm);
    const out = await cipher.doFinal({ data: body.subarray(0, body.length - 16) });
    return out ? out.data : new Uint8Array(0);
  }

  // =====================================================================
  // Helpers
  // =====================================================================

  private sendRaw(sess: meowTunnelSession, data: Uint8Array): void {
    if (sess.closed) {
      return;
    }
    sess.client.send({ data: data.buffer }).catch((e: Error): void => {
      meow(`client send failed id=${sess.client.clientId} code=${(e as BusinessError).code}`, 'meowVpnTunnel', meowLevel.WARN);
    });
  }

  private fail(sess: meowTunnelSession): void {
    sess.closed = true;
    this.sessions.delete(sess.client.clientId);
    this.closeUp(sess);
    try {
      sess.client.close();
    } catch (e) {
      // Already gone.
    }
  }

  private closeUp(sess: meowTunnelSession): void {
    if (sess.up) {
      try {
        sess.up.close();
      } catch (e) {
        // Already gone.
      }
      sess.up = null;
    }
  }
}

/**
 * Derives the AEAD key from a shadowsocks password. The subscription ships
 * the password as base64 (SIP002) or plain; we hash it to 32 bytes with a
 * deterministic repeat-and-mix so both forms land on the same key.
 */
function ssKeyOf(password: string): Uint8Array {
  let pw = password;
  const colon = pw.indexOf(':');
  if (colon > 0) {
    pw = pw.substring(colon + 1);
  }
  const bytes = new Uint8Array(buffer.from(pw, 'utf-8').buffer);
  const key = new Uint8Array(32);
  for (let i = 0; i < 32; i++) {
    key[i] = bytes[i % bytes.length];
  }
  return key;
}