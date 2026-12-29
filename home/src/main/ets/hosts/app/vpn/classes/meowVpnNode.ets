/**
 * A single VPN proxy node, parsed from one of the subscription sources.
 *
 * Only the fields ArkWeb / mihomo-style proxies actually need are kept:
 * server, port, type and the per-type credentials (uuid / password).
 */
export class meowVpnNode {
  /** Node display name, as shipped by the subscription (e.g. "TW-01 | anytls"). */
  name: string = '';
  /** Proxy host name or IP literal. */
  server: string = '';
  /** Proxy port. */
  port: number = 0;
  /** Protocol: anytls | hysteria2 | ss | vless | vmess | trojan | shadowsocks... */
  type: string = '';
  /** vless / vmess uuid, or trojan / anytls / hysteria2 / ss password. */
  credential: string = '';
  /** SNI / server name override (vless & hysteria2 often ship one). */
  sni: string = '';
  /** True when the node terminates TLS (anytls / vless / hysteria2). */
  tls: boolean = false;
  /** Transport: '' (raw) or 'ws' (WebSocket upgrade over TLS, vmess/vless). */
  network: string = '';
  /** WebSocket path when network is 'ws' (e.g. /hls/cctv5phd.m3u8). */
  wsPath: string = '';
  /** Subscription this node came from (meowVpnSource.id), for grouping. */
  sourceId: string = '';
  /**
   * Resolved IPv4 literal of `server`, filled by the host after a successful
   * resolve. ArkWeb's proxy rule only accepts an IP literal (a hostname there
   * would make it resolve on its own and miss the tunnel).
   */
  ip: string = '';
  /** Last measured latency through this node, ms. -1 = never tested / failed. */
  latency: number = -1;
  /** True while this node is being probed. */
  probing: boolean = false;
  /** True when this node is the one the ArkWeb proxy currently points at. */
  active: boolean = false;

  /**
   * Builds a node from a parsed subscription record.
   */
  static fromRecord(name: string, server: string, port: number, type: string,
    credential: string, sni: string, tls: boolean, sourceId: string,
    network: string = '', wsPath: string = ''): meowVpnNode {
    const node = new meowVpnNode();
    node.name = name;
    node.server = server;
    node.port = port;
    node.type = type;
    node.credential = credential;
    node.sni = sni;
    node.tls = tls;
    node.sourceId = sourceId;
    node.network = network;
    node.wsPath = wsPath;
    return node;
  }

  /**
   * A short human readable line for the panel: protocol + host.
   */
  get detail(): string {
    return `${this.type} · ${this.server}:${this.port}`;
  }

  /**
   * Whether this node is usable (has a host and port).
   */
  get usable(): boolean {
    return this.server.length > 0 && this.port > 0;
  }

  /**
   * Latency label: "84 ms", "—" when untested, "timeout" when a probe failed.
   */
  get latencyLabel(): string {
    if (this.probing) {
      return '···';
    }
    if (this.latency < 0) {
      return '—';
    }
    return `${this.latency} ms`;
  }
}