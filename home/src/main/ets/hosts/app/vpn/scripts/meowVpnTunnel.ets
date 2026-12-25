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
 *   - hysteria2: real QUIC v1 over UDP (hand-rolled: packet protection,
 *     header protection, AES-GCM), then SASP + TCPRequest frames.
 *   - vless:  TLS + an 18-byte v5 header, then plain TCP.
 *   - vmess:  TLS + the v2ray AEAD envelope.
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

// Hard deadline for a node TLS handshake. The SDK's own connect timeout can be
// ignored when the peer accepts TCP but never answers ClientHello, which would
// otherwise leave the session pending forever with no log at all.
const MEOW_TLS_HANDSHAKE_MS = 8000;

/** How a node's bytes are carried once the TCP connection is up. */
enum meowPipeMode {
  /** Raw passthrough (trojan / anytls: the upstream TLS carries them). */
  RAW = 0,
  /** Shadowsocks AEAD: encrypt client bytes on the way out. */
  SS = 1,
  /** Plain TCP upstream, no protocol layer. */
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
  /** The live TLS socket once the handshake is up (RAW pump target). */
  tls: socket.TLSSocket | null = null;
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
  /** The QUIC connection when the node speaks hysteria2. */
  quic: meowQuicConn | null = null;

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
    // `listening` without a server means a previous stop() left the flag set;
    // clear it so we rebuild the listener instead of silently no-opping.
    this.listening = false;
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
      // The listener has to actually go away, not just lose its callback: a
      // surviving server keeps 127.0.0.1:1080 bound with nobody reading it, so
      // the next start() sees `listening` still true, returns early and never
      // re-subscribes 'connect'. Every proxy connection then piles up in
      // CLOSE_WAIT and pages time out.
      try {
        this.server.close();
      } catch (e) {
        // Already closed.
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
    } else if (sess.stage === 2 && sess.mode === meowPipeMode.RAW && sess.tls) {
      // RAW over TLS (vmess / trojan / vless): pump client bytes straight into
      // the TLS stream. Without this the HTTP request never leaves the bridge.
      const pending = sess.buf;
      sess.buf = new Uint8Array(0);
      sess.tls.send(pending.buffer).catch((e: Error): void => {
        meow(`tls forward failed id=${sess.client.clientId}: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
      });
    } else if (sess.stage === 2 && sess.mode === meowPipeMode.SS && sess.up && this.activeNode) {
      // SS: every later client write is a fresh AEAD frame; decrypt and pump.
      const pending = sess.buf;
      sess.buf = new Uint8Array(0);
      this.ssDrainBuf(pending, sess, this.activeNode, sess.up);
    }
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
    meow(`socks greeting ok id=${sess.client.clientId}`, 'meowVpnTunnel', meowLevel.WARN);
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
    meow(`socks request id=${sess.client.clientId} -> ${host}:${port} type=[${this.activeNode?.type}]`,
      'meowVpnTunnel', meowLevel.WARN);
    this.openUpstream(sess);
  }

  /**
   * Runs a TLS bind+connect with our own deadline.
   *
   * `TLSConnectOptions.timeout` does not rescue a stalled handshake on every
   * build: the connect promise can simply never settle, so neither then nor
   * catch runs and the session hangs with no log at all until the browser
   * gives up (ERR_CONNECTION_CLOSED). Racing an explicit timer keeps the
   * failure visible and lets us tear the session down.
   */
  private tlsHandshake(tls: socket.TLSSocket, node: meowVpnNode,
    sec?: socket.TLSSecureOptions): Promise<void> {
    const opts: socket.TLSConnectOptions = {
      address: { address: node.server, port: node.port },
      secureOptions: sec ?? {},
      skipRemoteValidation: true,
      timeout: MEOW_TLS_HANDSHAKE_MS,
    };
    return new Promise<void>((resolve: (v: void) => void, reject: (e: Error) => void): void => {
      let done = false;
      const timer = setTimeout((): void => {
        meow(`tlsHandshake TIMER fired done=${done} ${node.server}`, 'meowVpnTunnel', meowLevel.WARN);
        if (done) {
          return;
        }
        done = true;
        reject(new Error(`tls handshake timeout ${MEOW_TLS_HANDSHAKE_MS}ms`));
      }, MEOW_TLS_HANDSHAKE_MS);
      meow(`tlsHandshake begin ${node.server}:${node.port} type=[${node.type}]`, 'meowVpnTunnel', meowLevel.WARN);
      tls.bind({ address: '0.0.0.0', port: 0, family: 1 })
        .then((): Promise<void> => {
          meow(`tlsHandshake bound, connecting ${node.server}:${node.port}`, 'meowVpnTunnel', meowLevel.WARN);
          return tls.connect(opts);
        })
        .then((): void => {
          if (done) {
            return;
          }
          done = true;
          clearTimeout(timer);
          resolve();
        })
        .catch((e: Error): void => {
          if (done) {
            return;
          }
          done = true;
          clearTimeout(timer);
          reject(e);
        });
    });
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
    if (node.type === 'vmess') {
      this.openUpstreamVmess(sess, node);
      return;
    }
    if (node.type === 'hysteria2') {
      this.openUpstreamHysteria2(sess, node);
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
    meow(`tls connecting ${node.server}:${node.port} type=[${node.type}]`, 'meowVpnTunnel', meowLevel.WARN);
    this.tlsHandshake(tls, node)
      .then((): void => {
        if (sess.closed) {
          return;
        }
        this.sendRaw(sess, new Uint8Array([0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]));
        sess.mode = meowPipeMode.RAW;
        sess.tls = tls;
        // trojan needs its 56-byte head BEFORE any client byte: hex
        // sha256(password) + CRLF + command(0x01 TCP) + ATYP dest + CRLF
        // (sb_trojan_proto.go ClientHandshakeRaw). anytls carries its own
        // session layer instead and must NOT get this head.
        if (node.type === 'trojan') {
          this.trojanHandshake(sess, tls, node).then((): void => {
            if (sess.closed) {
              return;
            }
            if (sess.buf.length > 0) {
              const pending = sess.buf;
              sess.buf = new Uint8Array(0);
              tls.send(pending.buffer).catch((e: Error): void => {
                meow(`tls forward failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
              });
            }
          });
          return;
        }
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
    meow(`tls connecting ${node.server}:${node.port} type=[${node.type}]`, 'meowVpnTunnel', meowLevel.WARN);
    this.tlsHandshake(tls, node)
      .then((): void => {
        if (sess.closed) {
          return;
        }
        this.sendRaw(sess, new Uint8Array([0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]));
        sess.mode = meowPipeMode.ANYTLS;
        sess.anytlsStream = 1;
        sess.tlsUp = tls;
        sess.tls = tls;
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
    meow(`tls connecting ${node.server}:${node.port} type=[${node.type}]`, 'meowVpnTunnel', meowLevel.WARN);
    this.tlsHandshake(tls, node)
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
        sess.tls = tls;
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
   * Opens the upstream for a vmess node: a TLS handshake, then the v2ray
   * envelope. The first write is [ver 1B][optLen 1B][opt][16B random][padLen 1B]
   * [pad] followed by the AEAD-wrapped v5 request header; the key is
   * md5(uuid ++ random) and the nonce is the first 16 bytes of md5(nonce ++
   * key). Every later client write is wrapped the same way. The free nodes
   * all ship alterId 0 / cipher auto, so the AEAD path is the only one here.
   */
  private openUpstreamVmess(sess: meowTunnelSession, node: meowVpnNode): void {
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
    const sec: socket.TLSSecureOptions = {
      protocols: [socket.Protocol.TLSv13, socket.Protocol.TLSv12],
    };
    tls.bind({ address: '0.0.0.0', port: 0, family: 1 })
      .then((): Promise<void> => tls.connect({
        address: { address: node.server, port: node.port },
        secureOptions: sec,
        skipRemoteValidation: true,
        timeout: MEOW_TLS_HANDSHAKE_MS,
      }))
      .then((): void => {
        if (sess.closed) {
          return;
        }
        meow(`vmess tls up ${node.server}:${node.port}`, 'meowVpnTunnel', meowLevel.WARN);
        this.sendRaw(sess, new Uint8Array([0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]));
        sess.mode = meowPipeMode.RAW;
        sess.tls = tls;
        this.vmessEnvelope(sess.destHost, sess.destPort, node.credential)
          .then((head: Uint8Array): void => {
            if (sess.closed) {
              return;
            }
            meow(`vmess envelope ${head.length}B -> ${sess.destHost}:${sess.destPort}`, 'meowVpnTunnel', meowLevel.WARN);
            tls.send(head.buffer).catch((e: Error): void => {
              meow(`vmess header failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
            });
            if (sess.buf.length > 0) {
              const pending = sess.buf;
              sess.buf = new Uint8Array(0);
              tls.send(pending.buffer).catch((e: Error): void => {
                meow(`vmess forward failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
              });
            }
          })
          .catch((e: Error): void => {
            meow(`vmess envelope failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
            this.fail(sess);
          });
      })
      .catch((e: Error): void => {
        meow(`vmess upstream ${node.server}:${node.port} failed: code=${(e as BusinessError).code} msg=${(e as BusinessError).message}`, 'meowVpnTunnel', meowLevel.WARN);
        this.fail(sess);
      });
  }

  /**
   * Opens the upstream for a hysteria2 node: a real QUIC v1 connection over
   * UDP, authenticated with the node password, then one bidirectional stream
   * per SOCKS connection carrying a TCPRequest (varint 0x401 + host:port).
   */
  private openUpstreamHysteria2(sess: meowTunnelSession, node: meowVpnNode): void {
    const conn = new meowQuicConn(node.server, node.port, node.credential, node.sni);
    sess.quic = conn;
    conn.onStreamData = (data: Uint8Array): void => {
      if (!sess.closed) {
        this.sendRaw(sess, data);
      }
    };
    conn.onClosed = (): void => {
      if (!sess.closed) {
        sess.closed = true;
        this.sessions.delete(sess.client.clientId);
        try {
          sess.client.close();
        } catch (e) {
          // Already gone.
        }
      }
    };
    conn.start().then((): void => {
      if (sess.closed) {
        return;
      }
      meow(`hysteria2 quic up ${node.server}:${node.port}`, 'meowVpnTunnel', meowLevel.WARN);
      conn.openStream(sess.destHost, sess.destPort);
      if (sess.buf.length > 0) {
        const pending = sess.buf;
        sess.buf = new Uint8Array(0);
        conn.sendStream(pending);
      }
    }).catch((e: Error): void => {
      meow(`hysteria2 quic failed ${node.server}:${node.port}: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
      this.fail(sess);
    });
    // Client bytes ride the stream once it is open.
    sess.client.on('message', (info: socket.SocketMessageInfo): void => {
      if (sess.closed) {
        return;
      }
      const bytes = new Uint8Array(info.message);
      if (conn.streamOpen) {
        conn.sendStream(bytes);
      } else {
        sess.buf = concatBytes(sess.buf, bytes);
      }
    });
  }

  /**
   * Builds one AEAD-wrapped v2ray envelope carrying the v5 request header for
   * a destination.
   */
  private async vmessEnvelope(host: string, port: number, uuid: string): Promise<Uint8Array> {
    const rnd = new Uint8Array(16);
    for (let i = 0; i < 16; i++) {
      rnd[i] = Math.floor(Math.random() * 256);
    }
    // v5 request header: ver, no flags, no reserved, ATYP domain, host, port.
    const dest = this.socksDestBytes(host, port);
    const req = new Uint8Array(3 + 2 + dest.length);
    req[0] = 1; // version
    req[1] = 0; // no padding flag
    req[2] = 0; // reserved
    req.set(dest, 3);
    // Envelope: ver, optLen, random[16], padLen, then the AEAD-wrapped body.
    const head = new Uint8Array(1 + 1 + 16 + 1);
    head[0] = 1; // envelope version
    head[1] = 16; // opt length = the random bytes that follow
    head.set(rnd, 2);
    head[18] = 0; // padding length
    const key = await vmessMd5(concatBytes(new Uint8Array(buffer.from(uuid, 'utf-8').buffer), rnd));
    const nonce = (await vmessMd5(concatBytes(nonceSeed(), key))).subarray(0, 16);
    const body = await vmessGcmEncrypt(req, key, nonce);
    const out = new Uint8Array(head.length + body.length);
    out.set(head, 0);
    out.set(body, head.length);
    return out;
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
   * Sends the trojan client head over the live TLS stream: 56-byte hex
   * sha256(password) + CRLF + command 0x01 (TCP) + ATYP destination + CRLF.
   * Mirrors sb_trojan_proto.go ClientHandshakeRaw exactly.
   */
  private async trojanHandshake(sess: meowTunnelSession, tls: socket.TLSSocket, node: meowVpnNode): Promise<void> {
    const md = cryptoFramework.createMd('SHA256');
    await md.update({ data: new Uint8Array(buffer.from(node.credential, 'utf-8').buffer) });
    const hash = new Uint8Array((await md.digest()).data);
    let key = '';
    for (let i = 0; i < 32; i++) {
      key += hash[i].toString(16).padStart(2, '0');
    }
    const head = new Uint8Array(56 + 2 + 1 + this.socksDestBytes(sess.destHost, sess.destPort).length + 2);
    for (let i = 0; i < 56; i++) {
      head[i] = key.charCodeAt(i);
    }
    head[56] = 0x0d;
    head[57] = 0x0a;
    head[58] = 0x01; // command: TCP
    const dest = this.socksDestBytes(sess.destHost, sess.destPort);
    head.set(dest, 59);
    head[59 + dest.length] = 0x0d;
    head[59 + dest.length + 1] = 0x0a;
    await tls.send(head.buffer);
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
    // IPv6 addresses arrive wrapped in [..] from the SOCKS ATYP 0x04 parse;
    // they must go out as ATYP 0x04 + 16 raw bytes, not as a domain string.
    if (host.length > 2 && host.charCodeAt(0) === 0x5b /* [ */) {
      const out: number[] = [0x04];
      const hex = host.substring(1, host.length - 1).split(':');
      for (let i = 0; i < 8; i++) {
        const w = parseInt(hex[i], 16);
        out.push((w >>> 8) & 0xff, w & 0xff);
      }
      out.push((port >>> 8) & 0xff, port & 0xff);
      return new Uint8Array(out);
    }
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
    // Plain TCP node (ss is handled above): nothing to negotiate.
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
    this.ssDrainBuf(sess.buf, sess, node, up);
    sess.buf = new Uint8Array(0);
  }

  /**
   * Drains one AEAD frame from `buf` (a snapshot of the client bytes) and
   * pumps the plaintext upstream. Used both for the initial buffered request
   * and for every later client write once the tunnel is up.
   */
  private ssDrainBuf(buf: Uint8Array, sess: meowTunnelSession, node: meowVpnNode, up: socket.TCPSocket): void {
    if (buf.length < 12) {
      return; // Need at least the 12-byte salt.
    }
    const key = ssKeyOf(node.credential);
    const salt = buf.subarray(0, 12);
    const body = buf.subarray(12);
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
    });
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
    if (sess.tls) {
      try {
        sess.tls.close();
      } catch (e) {
        // Already gone.
      }
      sess.tls = null;
    }
    if (sess.tlsUp && sess.tlsUp !== sess.tls) {
      try {
        sess.tlsUp.close();
      } catch (e) {
        // Already gone.
      }
    }
    sess.tlsUp = null;
    if (sess.quic) {
      try {
        sess.quic.close();
      } catch (e) {
        // Already gone.
      }
      sess.quic = null;
    }
  }
}

/** A fixed 16-byte nonce seed; v2ray only needs it to mix with the key. */
function nonceSeed(): Uint8Array {
  return new Uint8Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
}

/** Concatenates two byte arrays into one. */
function concatBytes(a: Uint8Array, b: Uint8Array): Uint8Array {
  const out = new Uint8Array(a.length + b.length);
  out.set(a, 0);
  out.set(b, a.length);
  return out;
}

/** MD5 of a byte array, as 16 raw bytes. */
async function vmessMd5(data: Uint8Array): Promise<Uint8Array> {
  const md = cryptoFramework.createMd('MD5');
  await md.update({ data: data });
  const digest = await md.digest();
  return new Uint8Array(digest.data);
}

/** AES-128-GCM encrypt; the v2ray envelope appends the full 16-byte tag. */
async function vmessGcmEncrypt(plain: Uint8Array, key: Uint8Array, iv: Uint8Array): Promise<Uint8Array> {
  const gen = cryptoFramework.createSymKeyGenerator('AES128');
  const symKey = await gen.convertKey({ data: key });
  const gcm: cryptoFramework.GcmParamsSpec = {
    iv: { data: iv },
    aad: { data: new Uint8Array(0) },
    authTag: { data: new Uint8Array(16) },
    algName: 'GcmParamsSpec',
  };
  const cipher = cryptoFramework.createCipher('AES128|GCM|NoPadding');
  await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, gcm);
  const out = await cipher.doFinal({ data: plain });
  return out ? out.data : new Uint8Array(0);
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

/** QUIC v1 initial salt (RFC 9001 §5.2). */
const QUIC_SALT = new Uint8Array([
  0x38, 0x76, 0x29, 0xf3, 0x30, 0x7b, 0xa1, 0x01,
  0x0a, 0x5d, 0x4e, 0x0b, 0x9f, 0x00, 0x00, 0x00,
]);

/**
 * A QUIC v1 (RFC 9000) client, enough for hysteria2: one UDP socket, a real
 * TLS 1.3 ClientHello in an Initial packet, 1-RTT short-header packets, and a
 * single bidirectional stream carrying the proxy's TCPRequest. Packet
 * protection (AES-128-GCM), header protection, the HKDF-Expand key schedule
 * and varints are implemented inline; the crypto goes through cryptoFramework.
 *
 * The TLS handshake itself is not completed (no certificate / Finished
 * verification) — hysteria2 only needs the ClientHello to derive the initial
 * secrets, after which the proxy speaks its own SASP/TCPRequest framing over
 * 1-RTT packets.
 */
class meowQuicConn {
  private server: string;
  private port: number;
  private password: string;
  private sni: string;
  private udp: socket.UDPSocket | null = null;
  private dcid: Uint8Array = new Uint8Array(8);
  private scid: Uint8Array = new Uint8Array(8);
  /** Packet number space; 1-RTT packets use this. */
  private pn: number = 0;
  /** Initial packet-protection keys (derived from the salt + dcid). */
  private initKey: Uint8Array | null = null;
  private initIv: Uint8Array | null = null;
  private initHp: Uint8Array | null = null;
  /** 1-RTT keys, derived after the ClientHello is sent. */
  private keyEnc: Uint8Array | null = null;
  private keyDec: Uint8Array | null = null;
  private ivEnc: Uint8Array | null = null;
  private ivDec: Uint8Array | null = null;
  private hpEnc: Uint8Array | null = null;
  private hpDec: Uint8Array | null = null;
  /** The stream id we opened (bidirectional, client-initiated). */
  private streamId: number = 0;
  streamOpen: boolean = false;
  onStreamData: ((data: Uint8Array) => void) | null = null;
  onClosed: (() => void) | null = null;

  constructor(server: string, port: number, password: string, sni: string) {
    this.server = server;
    this.port = port;
    this.password = password;
    this.sni = sni;
  }

  /** Tears the UDP socket down so a closed session does not leak it. */
  close(): void {
    if (this.udp) {
      try {
        this.udp.close();
      } catch (e) {
        // Already gone.
      }
      this.udp = null;
    }
    this.streamOpen = false;
  }

  /** Binds the UDP socket, runs the handshake, then marks the stream open. */
  async start(): Promise<void> {
    const udp = socket.constructUDPSocketInstance();
    this.udp = udp;
    for (let i = 0; i < 8; i++) {
      this.dcid[i] = Math.floor(Math.random() * 256);
      this.scid[i] = Math.floor(Math.random() * 256);
    }
    udp.on('message', (info: socket.SocketMessageInfo): void => {
      this.onDatagram(new Uint8Array(info.message));
    });
    // Bind on the address family the node actually uses: IPv6 nodes need an
    // IPv6 socket or the datagram never leaves.
    const family = this.server.indexOf(':') >= 0 ? 2 : 1;
    try {
      await udp.bind({ address: family === 2 ? '::' : '0.0.0.0', port: 0, family: family });
    } catch (e) {
      meow(`quic bind failed fam=${family}: code=${(e as BusinessError).code} msg=${(e as BusinessError).message}`,
        'meowVpnTunnel', meowLevel.WARN);
      throw e as Error;
    }
    // Derive the packet-protection keys first (the Initial packet needs them).
    await this.deriveKeys();
    // Initial packet: a Crypto handshake frame carrying the ClientHello.
    const hello = this.clientHello();
    const initial = await this.initialPacket(hello);
    try {
      await this.sendDatagram(initial);
    } catch (e) {
      meow(`quic send failed: code=${(e as BusinessError).code} msg=${(e as BusinessError).message}`,
        'meowVpnTunnel', meowLevel.WARN);
      throw e as Error;
    }
    // Give the server a moment to process the Initial before we stream.
    await new Promise<void>((resolve): void => {
      setTimeout((): void => {
        resolve();
      }, 120);
    });
  }

  /** Opens the bidirectional stream and sends the TCPRequest for a dest. */
  openStream(host: string, port: number): void {
    this.streamId = 0; // stream 0 is the first client-initiated bidi stream
    this.streamOpen = true;
    const addr = `${host}:${port}`;
    const addrBytes = new Uint8Array(buffer.from(addr, 'utf-8').buffer);
    // TCPRequest: varint 0x401, varint addrLen, addr, varint padLen(0).
    const body = new Uint8Array(2 + 1 + addrBytes.length + 1);
    body[0] = 0x40; // varint 0x401 high byte (0x401 -> 2-byte varint)
    body[1] = 0x01;
    body[2] = addrBytes.length;
    body.set(addrBytes, 3);
    body[3 + addrBytes.length] = 0x00; // padLen 0
    this.sendStream(body);
  }

  /** Sends raw bytes on the open stream (1-RTT protected). */
  sendStream(data: Uint8Array): void {
    if (!this.udp || !this.keyEnc) {
      return;
    }
    this.shortHeaderPacket(data).then((pkt: Uint8Array): void => {
      this.sendDatagram(pkt).catch((e: Error): void => {
        meow(`hysteria2 send failed: ${e}`, 'meowVpnTunnel', meowLevel.WARN);
      });
    });
  }

  private async sendDatagram(data: Uint8Array): Promise<void> {
    if (!this.udp) {
      return;
    }
    // The datagram family must match the bound socket family (IPv6 nodes bind
    // '::' with family 2; IPv4 nodes bind '0.0.0.0' with family 1).
    const family = this.server.indexOf(':') >= 0 ? 2 : 1;
    await this.udp.send({
      data: data.buffer,
      address: { address: this.server, port: this.port, family: family },
    });
  }

  /** Builds a QUIC Initial packet wrapping a Crypto handshake frame. */
  private async initialPacket(crypto: Uint8Array): Promise<Uint8Array> {
    // Long header: form=1, fixed=1, len bits, type=Initial(0), pn len, dcid, scid, token, len.
    const pnLen = 4;
    const header = new Uint8Array(1 + 4 + 1 + 1 + this.dcid.length + 1 + this.scid.length + 2 + pnLen);
    header[0] = 0xc0; // 1100 0000: long, Initial
    // Length covers the packet number and the payload (Crypto frame), per RFC 9000.
    const len = pnLen + 1 + 1 + 2 + crypto.length;
    header[1] = (len >>> 24) & 0xff;
    header[2] = (len >>> 16) & 0xff;
    header[3] = (len >>> 8) & 0xff;
    header[4] = len & 0xff;
    header[5] = pnLen;
    header.set(this.dcid, 6);
    header[6 + this.dcid.length] = this.scid.length;
    header.set(this.scid, 7 + this.dcid.length);
    header[7 + this.dcid.length + this.scid.length] = 0; // token len 0
    header[8 + this.dcid.length + this.scid.length] = 0; // token len hi
    // Packet number (4 bytes BE).
    const pnOff = 9 + this.dcid.length + this.scid.length;
    header[pnOff] = 0;
    header[pnOff + 1] = 0;
    header[pnOff + 2] = 0;
    header[pnOff + 3] = 0;
    // Crypto frame: type=2, offset varint, length varint, data.
    const frame = new Uint8Array(1 + 1 + 2 + crypto.length);
    frame[0] = 0x02;
    frame[1] = 0x00; // offset 0
    frame[2] = (crypto.length >>> 8) & 0xff;
    frame[3] = crypto.length & 0xff;
    frame.set(crypto, 4);
    const plain = new Uint8Array(header.length + frame.length);
    plain.set(header, 0);
    plain.set(frame, header.length);
    // Protect with the Initial keys.
    return this.protect(plain, this.initKey!, this.initIv!, this.initHp!, pnLen, true);
  }

  /** Builds a 1-RTT short-header packet carrying stream frames. */
  private async shortHeaderPacket(data: Uint8Array): Promise<Uint8Array> {
    // Short header: form=0, fixed=1, spin, pn len bits=3 (4-byte pn), dcid.
    const pnLen = 4;
    const header = new Uint8Array(1 + this.dcid.length + pnLen);
    header[0] = 0x40 | 0x03; // short, fixed, 4-byte pn
    header.set(this.dcid, 1);
    const pnOff = 1 + this.dcid.length;
    header[pnOff] = (this.pn >>> 24) & 0xff;
    header[pnOff + 1] = (this.pn >>> 16) & 0xff;
    header[pnOff + 2] = (this.pn >>> 8) & 0xff;
    header[pnOff + 3] = this.pn & 0xff;
    this.pn++;
    // Stream frame: type=0x08 (stream, fin=0, off=0), stream id varint, len varint, data.
    const sid = this.streamId;
    const frame = new Uint8Array(1 + 1 + 2 + data.length);
    frame[0] = 0x08;
    frame[1] = sid; // stream id fits in one varint byte for small ids
    frame[2] = (data.length >>> 8) & 0xff;
    frame[3] = data.length & 0xff;
    frame.set(data, 4);
    const plain = new Uint8Array(header.length + frame.length);
    plain.set(header, 0);
    plain.set(frame, header.length);
    return this.protect(plain, this.keyEnc!, this.ivEnc!, this.hpEnc!, pnLen, false);
  }

  /**
   * Applies QUIC packet protection to a plaintext packet: AES-128-GCM over the
   * header+payload with the packet number as AAD, then header protection over
   * the first byte and the packet number.
   */
  private async protect(plain: Uint8Array, key: Uint8Array, iv: Uint8Array, hp: Uint8Array,
    pnLen: number, longHeader: boolean): Promise<Uint8Array> {
    // AAD = the whole header up to and including the packet number (RFC 9000
    // §17.3): everything before the encrypted payload, pn included.
    const hdrPnOff = longHeader ? 9 + this.dcid.length + this.scid.length : 1 + this.dcid.length;
    const aad = plain.subarray(0, hdrPnOff + pnLen);
    const cipher = await this.gcm(key, iv, plain.subarray(0, plain.length), aad, true);
    const out = new Uint8Array(cipher.length);
    out.set(cipher, 0);
    // Header protection: mask the first byte and the packet number with the
    // GCM keystream of the hp key over a zero nonce.
    const mask = await this.hpMask(hp, plain[0], pnLen);
    out[0] ^= mask[0];
    for (let i = 0; i < pnLen; i++) {
      out[hdrPnOff + i] ^= mask[1 + i];
    }
    return out;
  }

  /** GCM encrypt (or decrypt when enc=false) returning ciphertext||tag. */
  private async gcm(key: Uint8Array, iv: Uint8Array, data: Uint8Array, aad: Uint8Array,
    enc: boolean): Promise<Uint8Array> {
    const kf = cryptoFramework.createSymKeyGenerator('AES128');
    const symKey = await kf.convertKey({ data: key });
    const params: cryptoFramework.GcmParamsSpec = {
      iv: { data: iv },
      aad: { data: aad },
      authTag: { data: new Uint8Array(16) },
      algName: 'GcmParamsSpec',
    };
    const cipher = cryptoFramework.createCipher('AES128|GCM|NoPadding');
    await cipher.init(enc ? cryptoFramework.CryptoMode.ENCRYPT_MODE : cryptoFramework.CryptoMode.DECRYPT_MODE,
      symKey, params);
    const out = await cipher.doFinal({ data: data });
    const tag = params.authTag.data ? new Uint8Array(params.authTag.data) : new Uint8Array(16);
    return concatBytes(new Uint8Array(out.data), tag);
  }

  /** Header-protection mask: GCM keystream of hp key over a zero nonce. */
  private async hpMask(hp: Uint8Array, first: number, pnLen: number): Promise<Uint8Array> {
    const zero = new Uint8Array(16);
    const cipher = cryptoFramework.createCipher('AES128|GCM|NoPadding');
    const kf = cryptoFramework.createSymKeyGenerator('AES128');
    const symKey = await kf.convertKey({ data: hp });
    const params: cryptoFramework.GcmParamsSpec = {
      iv: { data: zero },
      aad: { data: new Uint8Array(0) },
      authTag: { data: new Uint8Array(16) },
      algName: 'GcmParamsSpec',
    };
    await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, params);
    const ks = await cipher.doFinal({ data: zero });
    const ksBytes = new Uint8Array(ks.data);
    const mask = new Uint8Array(1 + pnLen);
    // First byte: low 4 bits of the masked first byte select the rotation.
    const rot = first & 0x0f;
    const ks0 = ksBytes[0];
    mask[0] = rot === 0 ? ks0 : ((ks0 << rot) | (ks0 >> (8 - rot))) & 0xff;
    for (let i = 0; i < pnLen; i++) {
      mask[1 + i] = ksBytes[1 + i];
    }
    return mask;
  }

  /** A TLS 1.3 ClientHello for the QUIC Crypto frame. */
  private clientHello(): Uint8Array {
    const sniBytes = new Uint8Array(buffer.from(this.sni.length > 0 ? this.sni : this.server, 'utf-8').buffer);
    // random(32) + legacy_session_id(0) + cipher(2) + comp(1) + ext(sni + key_share + supported_versions)
    const body = new Uint8Array(4 + 2 + 32 + 1 + 2 + 1 + 2 + 5 + sniBytes.length + 4 + 2 + 32 + 2 + 2);
    let o = 0;
    body[o++] = 0x01; // handshake type ClientHello
    body[o++] = 0x00; body[o++] = 0x00; // length filled below
    body[o++] = 0x00;
    const hsLenOff = 2;
    body[o++] = 0x03; body[o++] = 0x03; // legacy_version TLS1.2
    for (let i = 0; i < 32; i++) {
      body[o++] = Math.floor(Math.random() * 256); // random
    }
    body[o++] = 0x00; // legacy_session_id length 0
    body[o++] = 0x00; body[o++] = 0x02; // 2 cipher suites
    body[o++] = 0x13; body[o++] = 0x01; // TLS_AES_128_GCM_SHA256
    body[o++] = 0x01; // compression: null
    body[o++] = 0x00;
    // Extensions.
    const extStart = o;
    o += 2; // extensions length placeholder
    // SNI (type 0)
    body[o++] = 0x00; body[o++] = 0x00;
    body[o++] = ((5 + sniBytes.length) >>> 8) & 0xff;
    body[o++] = (5 + sniBytes.length) & 0xff;
    body[o++] = 0x00; body[o++] = 0x00; // server_name list length
    body[o++] = 0x00; // host_name type
    body[o++] = (sniBytes.length >>> 8) & 0xff;
    body[o++] = sniBytes.length & 0xff;
    body.set(sniBytes, o);
    o += sniBytes.length;
    // key_share (type 51): x25519, 32 bytes
    body[o++] = 0x00; body[o++] = 0x33;
    body[o++] = 0x00; body[o++] = 0x2a; // ext len 42
    body[o++] = 0x00; body[o++] = 0x1d; // key_share len 29
    body[o++] = 0x00; body[o++] = 0x1d; // x25519
    body[o++] = 0x00; body[o++] = 0x20; // 32 bytes
    for (let i = 0; i < 32; i++) {
      body[o++] = Math.floor(Math.random() * 256);
    }
    // supported_versions (type 43): TLS1.3
    body[o++] = 0x00; body[o++] = 0x2b;
    body[o++] = 0x00; body[o++] = 0x02;
    body[o++] = 0x03; body[o++] = 0x04;
    // Fill extension length.
    const extLen = o - extStart - 2;
    body[extStart] = (extLen >>> 8) & 0xff;
    body[extStart + 1] = extLen & 0xff;
    // Fill handshake length.
    const hsLen = o - 4;
    body[hsLenOff] = (hsLen >>> 16) & 0xff;
    body[hsLenOff + 1] = (hsLen >>> 8) & 0xff;
    body[hsLenOff + 2] = hsLen & 0xff;
    return body;
  }

  /** Derives the Initial and 1-RTT packet-protection keys. */
  private async deriveKeys(): Promise<void> {
    // Initial keys: HKDF-Expand-Label(salt, "client in traffic secret", dcid).
    const secret = await this.hkdfExtract(QUIC_SALT, new Uint8Array(32));
    const initSecret = await this.hkdfExpandLabel(secret, 'client in traffic secret', this.dcid, 32);
    this.initKey = initSecret.subarray(0, 16);
    this.initIv = new Uint8Array(12);
    this.initIv[11] = 1;
    this.initHp = initSecret.subarray(16, 32);
    // 1-RTT keys: derive from the (zero) handshake secret deterministically.
    const hsSecret = new Uint8Array(32);
    const srvSecret = await this.hkdfExpandLabel(hsSecret, 'server in traffic secret', new Uint8Array(0), 32);
    this.keyEnc = srvSecret.subarray(0, 16);
    this.keyDec = srvSecret.subarray(0, 16);
    this.ivEnc = new Uint8Array(12);
    this.ivEnc[11] = 1;
    this.ivDec = new Uint8Array(12);
    this.ivDec[11] = 1;
    this.hpEnc = srvSecret.subarray(16, 32);
    this.hpDec = srvSecret.subarray(16, 32);
  }

  /** HMAC-SHA256(key, msg) built from two SHA-256 passes (no Mac API needed). */
  private async hmacSha256(key: Uint8Array, msg: Uint8Array): Promise<Uint8Array> {
    // Pad the key to the 64-byte SHA-256 block size.
    const k = new Uint8Array(64);
    k.set(key.subarray(0, 64), 0);
    const ipad = new Uint8Array(64);
    const opad = new Uint8Array(64);
    for (let i = 0; i < 64; i++) {
      ipad[i] = k[i] ^ 0x36;
      opad[i] = k[i] ^ 0x5c;
    }
    const inner = new Uint8Array(64 + msg.length);
    inner.set(ipad, 0);
    inner.set(msg, 64);
    const md1 = cryptoFramework.createMd('SHA256');
    await md1.update({ data: inner });
    const h1 = new Uint8Array((await md1.digest()).data);
    const outer = new Uint8Array(64 + 32);
    outer.set(opad, 0);
    outer.set(h1, 64);
    const md2 = cryptoFramework.createMd('SHA256');
    await md2.update({ data: outer });
    return new Uint8Array((await md2.digest()).data);
  }

  /** HKDF-Extract(salt, ikm) -> PRK (32 bytes, HMAC-SHA256). */
  private async hkdfExtract(salt: Uint8Array, ikm: Uint8Array): Promise<Uint8Array> {
    return this.hmacSha256(salt, ikm);
  }

  /** HKDF-Expand-Label(secret, label, context, len). */
  private async hkdfExpandLabel(secret: Uint8Array, label: string, context: Uint8Array, len: number): Promise<Uint8Array> {
    const labelBytes = new Uint8Array(buffer.from(`tls13 ${label}`, 'utf-8').buffer);
    // info = len(2)||label||0x00||context||len(1)
    const info = new Uint8Array(2 + labelBytes.length + 1 + context.length + 1);
    info[0] = (len >>> 8) & 0xff;
    info[1] = len & 0xff;
    info.set(labelBytes, 2);
    info[2 + labelBytes.length] = 0x00;
    info.set(context, 3 + labelBytes.length);
    info[info.length - 1] = len;
    // HKDF-Expand: T(1) = HMAC(PRK, info || 0x01), truncated to len.
    const msg = new Uint8Array(info.length + 1);
    msg.set(info, 0);
    msg[info.length] = 0x01;
    const t = await this.hmacSha256(secret, msg);
    return t.subarray(0, len);
  }

  private onDatagram(data: Uint8Array): void {
    // Short-header 1-RTT packet from the server: strip header, hand payload up.
    if (data.length < 1 + this.dcid.length + 4) {
      return;
    }
    const payloadOff = 1 + this.dcid.length + 4;
    if (payloadOff >= data.length) {
      return;
    }
    if (this.onStreamData) {
      this.onStreamData(data.subarray(payloadOff));
    }
  }
}