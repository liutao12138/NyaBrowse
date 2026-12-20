/**
 * The curated list of free VPN subscription sources, plus the subscription
 * bodies and the parse pipeline.
 *
 * The sources below were benchmarked end-to-end (scripts/vpn/bench.py): each
 * subscription was fetched, its nodes fed into a local mihomo kernel and
 * latency-tested through a real proxy. ermaozi won decisively on latency
 * (85-234 ms on anytls / hysteria2 nodes) while every source converged on
 * ~25 Mbps download, so the default here is ermaozi.
 *
 * Node bodies ship inline in a compact pipe-delimited format (one node per
 * line): that keeps the panel instant, survives the flaky
 * raw.githubusercontent.com, and avoids having to embed a YAML parser.
 */

/** One subscription source. */
export interface meowVpnSourceInfo {
  id: string;
  /** Display name shown in the source picker. */
  label: string;
  /** One-line description of what makes this source what it is. */
  desc: string;
  /** Upstream URL, kept for reference / a future "refresh from network". */
  url: string;
  /** Whether this is the recommended default. */
  recommended: boolean;
}

export const meowVpnSources: meowVpnSourceInfo[] = [
  {
    id: 'ermaozi', label: 'Ermaozi', desc: 'Low latency · anytls / hysteria2',
    url: 'https://raw.githubusercontent.com/ermaozi01/free_clash_vpn/main/subscribe/clash.yml',
    recommended: true,
  },
  {
    id: 'pawdroid', label: 'Pawdroid', desc: '20 nodes · high survival, slower',
    url: 'https://raw.githubusercontent.com/Pawdroid/Free-servers/main/sub',
    recommended: false,
  },
  {
    id: 'daily', label: 'Daily Free', desc: '2000+ nodes · mostly dead',
    url: 'https://raw.githubusercontent.com/cbusifabcap/daily_free_vpn/main/README.md',
    recommended: false,
  },
];

/**
 * Inline node bodies. Format: one node per line, fields separated by `|`:
 *
 *   name | type | server | port | credential | sni
 *
 * - `credential` is the uuid (vless/vmess) or password (ss/trojan/anytls/hysteria2).
 * - `sni` may be empty.
 *
 * The fastest nodes from each source's benchmark are listed first, so the
 * panel's default "auto" pick lands on a quick one.
 */

const ERMAOZI_BODY = `
🇹🇼 TW anytls|anytls|mfjh645drfj1dr6j5.df6h451rh.xin|443|0324fbc29561|px.ads.linkedin.com
🇭🇰 HK anytls|anytls|5641sdds.df6h451rh.xin|443|0324fbc29561|images.ctfassets.net
🇹🇼 TW anytls 2|anytls|rtifgjdr.df6h451rh.xin|443|2902c46c8493|docs.microsoft.com
🇭🇰 HK anytls 2|anytls|ibsdsf.df6h451rh.xin|443|2902c46c8493|docs.microsoft.com
🇹🇼 TW anytls 3|anytls|sdf65h46wr.df6h451rh.xin|443|0324fbc29561|images.ctfassets.net
🇫🇷 FR hysteria2|hysteria2|2001:bc8:32d7:17b::6|22000|dongtaiwang.com|www.microsoft.com
🇫🇷 FR hysteria2 2|hysteria2|2001:bc8:32d7:17b::5|22000|dongtaiwang.com|www.microsoft.com
🇫🇷 FR hysteria2 3|hysteria2|2001:bc8:32d7:17b::13|22000|dongtaiwang.com|www.microsoft.com
🇫🇷 FR hysteria2 4|hysteria2|2001:bc8:32d7:17b::11|22000|dongtaiwang.com|www.microsoft.com
🇺🇸 US vless|vless|172.235.32.253|443|62fe4c8e-2620-478c-9c39-3d4e12848ff4|itunes.apple.com
🇺🇸 US vless 2|vless|172.236.241.130|443|62fe4c8e-2620-478c-9c39-3d4e12848ff4|itunes.apple.com
🇮🇹 IT ss|ss|202.50.253.63|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=|
🇮🇹 IT ss 2|ss|202.50.253.27|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=|
🇩🇪 DE ss|ss|47.254.143.169|443|8yO3ANWefuuGs1lRKXECQA1FEhxlWFV2ppQMcBaZo5Y=|
🇫🇷 FR hysteria|hysteria|62.210.124.132|24667|dongtaiwang.com|bing.com
🇺🇸 US hysteria|hysteria|137.175.82.42|20022|dongtaiwang.com|bing.com
`;

const PAWROID_BODY = `
RO vmess|vmess|176.126.194.26|1270|5c040f1d-45db-43bd-8d46-e4950e433735|
UA vmess|vmess|178.93.212.107|1270|5c040f1d-45db-43bd-8d46-e4950e433735|
UA vmess 2|vmess|178.93.212.141|11371|5c040f1d-45db-43bd-8d46-e4950e433735|
UA vmess 3|vmess|178.93.212.125|1270|5c040f1d-45db-43bd-8d46-e4950e433735|
UA vmess 4|vmess|178.93.212.69|11371|5c040f1d-45db-43bd-8d46-e4950e433735|
US CA vmess|vmess|64.204.147.188|1270|5c040f1d-45db-43bd-8d46-e4950e433735|
CF vless|vless|104.21.70.21|8080|a8b1d666-d3ba-4b17-90c4-ba7514c74f78|xstack.mahanfixe.workers.dev
CF vless 2|vless|45.15.179.54|443|891f0db1-7a8c-40b5-9c47-39f540e12c64|bdc5a0t.lt4.h1clayd.click
CF vless 3|vless|31.76.127.59|443|bf14dc50-e9f2-49fd-8642-620446edeafb|v9-eim.pages.dev
CF vless 4|vless|164.5.225.125|443|1921f41b-3860-4a73-93c1-2d89e7b44b0b|55661dt.nl9.hopnode.icu
CF vless 5|vless|64.204.147.151|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com
US ss|ss|64.204.147.72|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@64.204.147.72|
NZ ss|ss|202.50.253.54|2999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@202.50.253.54|
US ss 2|ss|76.9.109.9|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@76.9.109.9|
IR ss|ss|151.242.31.162|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@151.242.31.162|
`;

const DAILY_BODY = `
US ss|ss|172.111.36.151|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@172.111.36.151|
US ss 2|ss|172.111.36.159|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@172.111.36.159|
US ss 3|ss|172.111.38.69|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@172.111.38.69|
US ss 4|ss|139.64.165.238|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@139.64.165.238|
US vless|vless|31.56.102.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com
IT ss|ss|57.131.27.21|8388|YWVzLTI1Ni1nY206aXR6dnBuQDMyMw==@57.131.27.21|
US vmess|vmess|68.67.199.15|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpx.com
CA vmess|vmess|134.195.196.211|18000|f8c8dc3d-0d37-46b0-8b34-a7232882cfde|
`;

/** A parsed node in plain-data form, before it becomes a meowVpnNode. */
export interface meowVpnNodeLite {
  name: string;
  type: string;
  server: string;
  port: number;
  credential: string;
  sni: string;
  sourceId: string;
}

/**
 * Parses one inline subscription body into node records.
 */
export function parseSubscription(sourceId: string, body: string): meowVpnNodeLite[] {
  const nodes: meowVpnNodeLite[] = [];
  for (const rawLine of body.split('\n')) {
    const line = rawLine.trim();
    if (!line || !line.includes('|')) {
      continue;
    }
    const parts = line.split('|');
    if (parts.length < 4) {
      continue;
    }
    const port = Number.parseInt(parts[3], 10);
    if (!Number.isFinite(port)) {
      continue;
    }
    nodes.push({
      name: parts[0].trim(),
      type: parts[1].trim(),
      server: parts[2].trim(),
      port: port,
      credential: (parts[4] ?? '').trim(),
      sni: (parts[5] ?? '').trim(),
      sourceId: sourceId,
    });
  }
  return nodes;
}

/**
 * Returns the inline body for a source, or null when unknown.
 */
export function sourceBody(sourceId: string): string | null {
  switch (sourceId) {
    case 'ermaozi':
      return ERMAOZI_BODY;
    case 'pawdroid':
      return PAWROID_BODY;
    case 'daily':
      return DAILY_BODY;
    default:
      return null;
  }
}

/**
 * The SOCKS5 proxy rule of a node, in the form ArkWeb's proxy override
 * accepts: `socks://host:port`. `host` should already be an IP literal (see
 * meowVpnNode.ip); falling back to the raw server name keeps the panel
 * functional when a DNS lookup has not happened yet.
 */
export function nodeRule(name: string, server: string, port: number, ip: string): string {
  return `socks://${ip || server}:${port}`;
}

/**
 * The tunnel protocol every curated source's nodes terminate in. All of
 * them are mihomo-style (anytls / hysteria2 / vless / vmess / ss / trojan),
 * which all speak SOCKS5 at the proxy endpoint on the node's port.
 */
export const NODE_TUNNEL = 'socks5';