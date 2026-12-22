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
    id: 'au1rxx', label: 'Au1rxx', desc: 'HTTP-verified · hourly refresh',
    url: 'https://github.com/Au1rxx/free-vpn-subscriptions/raw/main/output/clash.yaml',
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
 *   name | type | server | port | credential | sni | tls
 *
 * - `credential` is the uuid (vless/vmess) or password (ss/trojan/anytls/hysteria2).
 * - `sni` may be empty.
 * - `tls` is `tls` when the node terminates TLS (anytls / vless / hysteria2
 *   with a servername); empty for plain ss / hysteria. Without it the node
 *   never completes its handshake, so it MUST be carried here.
 *
 * The fastest nodes from each source's benchmark are listed first, so the
 * panel's default "auto" pick lands on a quick one.
 */

const ERMAOZI_BODY = `
🇹🇼 TW anytls|anytls|mfjh645drfj1dr6j5.df6h451rh.xin|443|0324fbc29561|px.ads.linkedin.com|tls
🇭🇰 HK anytls|anytls|5641sdds.df6h451rh.xin|443|0324fbc29561|images.ctfassets.net|tls
🇹🇼 TW anytls 2|anytls|rtifgjdr.df6h451rh.xin|443|2902c46c8493|docs.microsoft.com|tls
🇭🇰 HK anytls 2|anytls|ibsdsf.df6h451rh.xin|443|2902c46c8493|docs.microsoft.com|tls
🇹🇼 TW anytls 3|anytls|sdf65h46wr.df6h451rh.xin|443|0324fbc29561|images.ctfassets.net|tls
🇫🇷 FR hysteria2|hysteria2|2001:bc8:32d7:17b::6|22000|dongtaiwang.com|www.microsoft.com|tls
🇫🇷 FR hysteria2 2|hysteria2|2001:bc8:32d7:17b::5|22000|dongtaiwang.com|www.microsoft.com|tls
🇫🇷 FR hysteria2 3|hysteria2|2001:bc8:32d7:17b::13|22000|dongtaiwang.com|www.microsoft.com|tls
🇫🇷 FR hysteria2 4|hysteria2|2001:bc8:32d7:17b::11|22000|dongtaiwang.com|www.microsoft.com|tls
🇺🇸 US vless|vless|172.235.32.253|443|62fe4c8e-2620-478c-9c39-3d4e12848ff4|itunes.apple.com|tls
🇺🇸 US vless 2|vless|172.236.241.130|443|62fe4c8e-2620-478c-9c39-3d4e12848ff4|itunes.apple.com|tls
🇮🇹 IT ss|ss|202.50.253.63|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇮🇹 IT ss 2|ss|202.50.253.27|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇩🇪 DE ss|ss|47.254.143.169|443|8yO3ANWefuuGs1lRKXECQA1FEhxlWFV2ppQMcBaZo5Y=||
🇫🇷 FR hysteria|hysteria|62.210.124.132|24667|dongtaiwang.com|bing.com|
🇺🇸 US hysteria|hysteria|137.175.82.42|20022|dongtaiwang.com|bing.com|
`;

const PAWROID_BODY = `
RO vmess|vmess|176.126.194.26|1270|5c040f1d-45db-43bd-8d46-e4950e433735|
UA vmess|vmess|178.93.212.107|1270|5c040f1d-45db-43bd-8d46-e4950e433735|
UA vmess 2|vmess|178.93.212.141|11371|5c040f1d-45db-43bd-8d46-e4950e433735|
UA vmess 3|vmess|178.93.212.125|1270|5c040f1d-45db-43bd-8d46-e4950e433735|
UA vmess 4|vmess|178.93.212.69|11371|5c040f1d-45db-43bd-8d46-e4950e433735|
US CA vmess|vmess|64.204.147.188|1270|5c040f1d-45db-43bd-8d46-e4950e433735|
CF vless|vless|104.21.70.21|8080|a8b1d666-d3ba-4b17-90c4-ba7514c74f78|xstack.mahanfixe.workers.dev|tls
CF vless 2|vless|45.15.179.54|443|891f0db1-7a8c-40b5-9c47-39f540e12c64|bdc5a0t.lt4.h1clayd.click|tls
CF vless 3|vless|31.76.127.59|443|bf14dc50-e9f2-49fd-8642-620446edeafb|v9-eim.pages.dev|tls
CF vless 4|vless|164.5.225.125|443|1921f41b-3860-4a73-93c1-2d89e7b44b0b|55661dt.nl9.hopnode.icu|tls
CF vless 5|vless|64.204.147.151|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
US ss|ss|64.204.147.72|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@64.204.147.72|
NZ ss|ss|202.50.253.54|2999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@202.50.253.54|
US ss 2|ss|76.9.109.9|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@76.9.109.9|
IR ss|ss|151.242.31.162|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@151.242.31.162|
`;

const AU1RXX_BODY = `
hysteria2-2173518372|hysteria2|8.211.175.236|8443|u63SxILNwtrQZ7Y1ZrFaZfsA|8.211.175.236|tls
hysteria2-2178810326|hysteria2|129.225.181.46|8443|oracle_hy2_pass_2026|off|tls
hysteria2-2183584905|hysteria2|zaobasg.890718.xyz|16435|dca14e9f-0501-4b65-b740-b801c09fd80c||tls
hysteria2-2174419837|hysteria2|138.2.73.238|50160|f87376e17da040ed04c9665ce8972930|www.bing.com|tls
hysteria2-2170929242|hysteria2|202.146.222.29|443|H7mP2xY9kJ4nQ8wR5tF6vB3z||tls
trojan-2158697903|trojan|logical-kodiak.otter826.click|443|UX82473651||tls
vless-2207879798|vless|136.176.200.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2176857899|vless|82.47.148.25|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2183558602|vless|82.47.148.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2181581207|vless|82.47.148.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2170213989|vless|85.234.83.253|443|03fcc618-b93d-6796-6aed-8a38c975d581|85.234.83.253|tls
vless-2184221968|vless|82.47.148.34|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2186961460|vless|177.3.88.104|46977|5ace207a-c6e5-4d76-9341-c0726e628fe1|www.amazon.com|tls
vless-2178408779|vless|151.247.44.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2207879835|vless|158.247.233.85|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2176633115|vless|38.207.136.179|443|aadf7985-9cc4-456b-b8ec-7cdd7d5f11a6|www.apple.com|tls
vless-2180983938|vless|151.247.44.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2188475187|vless|178.83.114.25|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2179118270|vless|178.83.114.115|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2207670799|vless|82.110.49.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2170321846|vless|155.117.141.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2176188670|vless|66.90.116.78|443|29fa207c-e157-4aac-b0fb-1eda28031788|www.apple.com|tls
vless-2150513212|vless|152.69.226.63|25555|27c5483f-17f4-48ae-9a04-def53d88440d||
vless-2150056223|vless|66.90.116.135|443|6b9aec02-7ea9-4760-bbfa-738341571e01|www.apple.com|tls
vless-2201148447|vless|147.136.86.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2207670797|vless|95.134.118.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2204386621|vless|178.83.114.43|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2183399621|vless|178.83.114.34|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2207879645|vless|158.247.218.240|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2182518362|vless|178.83.114.88|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2207879745|vless|158.247.239.153|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2193740562|vless|141.164.34.105|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2203017735|vless|149.88.107.38|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2207879751|vless|158.247.197.93|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2207352499|vless|217.119.143.18|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2166444290|vless|103.137.215.121|443|7d68db13-75fc-4b2f-a2c6-e4923dc3d308|www.apple.com|tls
vless-2207879821|vless|178.83.114.79|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2196137155|vless|87.229.48.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2184066609|vless|164.37.216.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2207352493|vless|82.110.49.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2183401083|vless|176.126.194.43|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2180353813|vless|176.116.34.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2207880755|vless|45.43.192.88|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2196135776|vless|176.116.34.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2173348781|vless|176.126.194.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2183625706|vless|176.126.194.34|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2191158540|vless|185.122.130.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2178133237|vless|45.43.192.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2192590947|vless|45.43.206.70|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2201978620|vless|45.43.206.43|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2191613403|vless|178.83.114.106|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2169036132|vless|aisplay.ais.co.th|80|376a3c7f-f765-403d-ab16-b8ff7fed1f1a||
vless-2187730250|vless|176.126.192.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2162309874|vless|aisplay.ais.co.th|80|12a4595e-70f1-4bbe-8ae8-eae3363c4891||
vless-2181972845|vless|45.43.206.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2177093871|vless|176.126.194.25|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2184406217|vless|172.252.128.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2190578223|vless|45.43.206.106|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
vless-2187730248|vless|45.43.192.52|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
trojan-2177338789|trojan|94.177.131.173|443|UX82473651|logical-kodiak.otter826.click|tls
`;

const DAILY_BODY = `
US ss|ss|172.111.36.151|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@172.111.36.151|
US ss 2|ss|172.111.36.159|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@172.111.36.159|
US ss 3|ss|172.111.38.69|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@172.111.38.69|
US ss 4|ss|139.64.165.238|19999|YWVzLTI1Ni1nY206WlJwZ2FCZUd4dEVOSVhndmhwa1pCS3o5R25XUlMyZFljeDlPK2EyaXdOND0=@139.64.165.238|
US vless|vless|31.56.102.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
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
  tls: boolean;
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
      tls: (parts[6] ?? '').trim() === 'tls',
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
    case 'au1rxx':
      return AU1RXX_BODY;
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

// =====================================================================
// Split tunneling
// =====================================================================

/**
 * How much of the traffic the proxy takes.
 *
 * The VPN used to be all-or-nothing: `insertProxyRule(rule, MATCH_ALL_SCHEMES)`
 * pushed EVERY request through the node. Domestic sites then paid for a
 * ~85-450 ms hop to TW / HK / FR plus a ~25 Mbps tunnel, so pages that used
 * to load fast got slower the moment the VPN went on. These three modes let
 * the user decide per site instead.
 */
export enum meowVpnRouting {
  /** Proxy only what is not on the direct list; everything else connects directly. */
  SPLIT = 'split',
  /** Everything goes through the node, like before. */
  ALL = 'all',
  /** The VPN stays on (nodes stay picked) but nothing is proxied. */
  NONE = 'none',
}

/**
 * Parses a routing mode string back into the enum, falling back to split.
 *
 * @param raw The stored value of #103.
 * @returns The mode.
 */
export function routingOf(raw: string): meowVpnRouting {
  switch (raw) {
    case 'all':
      return meowVpnRouting.ALL;
    case 'none':
      return meowVpnRouting.NONE;
    default:
      return meowVpnRouting.SPLIT;
  }
}

/**
 * The index of a routing mode inside the VPN panel's segment control.
 *
 * @param mode The mode.
 * @returns 0 = split, 1 = all, 2 = none.
 */
export function routingSegmentIndex(mode: meowVpnRouting): number {
  switch (mode) {
    case meowVpnRouting.ALL:
      return 1;
    case meowVpnRouting.NONE:
      return 2;
    default:
      return 0;
  }
}

/**
 * The mode of a segment index, the inverse of routingSegmentIndex().
 *
 * @param index 0 = split, 1 = all, 2 = none.
 * @returns The mode.
 */
export function routingFromSegmentIndex(index: number): meowVpnRouting {
  switch (index) {
    case 1:
      return meowVpnRouting.ALL;
    case 2:
      return meowVpnRouting.NONE;
    default:
      return meowVpnRouting.SPLIT;
  }
}

/**
 * Domains that stay on the local connection even while the VPN is on.
 *
 * They are either served from inside mainland China (so a round trip through
 * the node only adds latency) or already fast enough on their own that the
 * tunnel cannot beat it. Entries are bare domains; ArkWeb's bypass rules
 * match the domain and every subdomain of it.
 */
const DOMESTIC_DIRECT_BODY = `
baidu.com
bdstatic.com
bdimg.com
bcebos.com
baidubce.com
bdyx.com
zhihu.com
zhimg.com
bilibili.com
biliapi.net
bilivideo.com
hdslb.com
douyin.com
douyinstatic.com
douyinvod.com
snssdk.com
toutiao.com
bytedance.com
bytedns.net
toutiaoapi.com
ixigua.com
douyinpic.com
weibo.com
weibo.cn
sinaimg.cn
sina.com.cn
sinajs.cn
qq.com
gtimg.cn
qpic.cn
qlogo.cn
myqcloud.com
idqqimg.com
wechat.com
taobao.com
tmall.com
alicdn.com
aliyuncs.com
alipay.com
alipayobjects.com
mmstat.com
1688.com
aliexpress.com
etao.com
jd.com
360buyimg.com
jingdong.com
pinduoduo.com
pddpic.com
yangkeduo.com
meituan.com
sankuai.com
dianping.com
mtimg.cn
ele.me
xiaojukeji.com
kuaishou.com
kwai.com
yximg.com
gifshow.com
so.com
360.cn
qhimg.com
qihoo66.com
sogou.com
sogoucdn.com
bing.com
netease.com
163.com
126.net
127.net
ydstatic.com
ydsandbox.com
baiducontent.com
youdao.com
dangdang.com
csdn.net
csdnimg.cn
juejin.cn
jianshu.com
aliyun.com
aliyuncdn.com
qiniu.com
qiniucdn.com
upaiyun.com
cdnhwc.com
huaweicdn.com
huaweicloud.com
hms-core.com
hicloud.com
dbankcloud.cn
vmall.com
hihonor.com
mi.com
miui.com
xiaomi.com
xmpush.cn
oppo.com
oppoms.com
heytap.com
heytapcs.com
vivo.com.cn
iqiyi.com
qyimg.com
iqiyipic.com
youku.com
ykimg.com
sohu.com
itc.cn
le.com
qqmail.com
foxmail.com
139.com
10086.cn
10010.com
189.cn
miwifi.com
bilibili.tv
biliapi.com
acgvideo.com
smzdm.com
zhihuishu.com
chaoxing.com
icourse163.org
docer.com
doc88.com
docin.com
wkuan.com
51cto.com
iteye.com
oschina.net
gitee.com
gitee.io
bceapp.com
`;

/**
 * Domains that must go through the node because they are unreachable (or
 * painfully slow) from the local connection.
 */
const FOREIGN_PROXY_BODY = `
google.com
googleapis.com
googleusercontent.com
gstatic.com
google.cn
google-analytics.com
googleadservices.com
googleapis.cn
gmail.com
googlemail.com
youtube.com
ytimg.com
youtu.be
youtubekids.com
youtube-nocookie.com
ggpht.com
googlevideo.com
android.com
chromium.org
googleblog.com
recaptcha.net
withgoogle.com
github.com
githubassets.com
githubusercontent.com
githubcopilot.com
githubusercontent.dev
gitlab.com
gitlab.io
stackoverflow.com
sstatic.net
imgur.com
wikipedia.org
wikimedia.org
wikidata.org
wiktionary.org
reddit.com
redd.it
redditstatic.com
redditmedia.com
x.com
twitter.com
twimg.com
t.co
fb.com
fbcdn.net
facebook.com
instagram.com
cdninstagram.com
threads.net
whatsapp.com
whatsapp.net
telegram.org
t.me
tdesktop.com
telegra.ph
mastodon.social
mastodon.cloud
bsky.app
bsky.social
discord.com
discord.gg
discordapp.com
discordapp.net
twitch.tv
ttvnw.net
linkedin.com
licdn.com
pinterest.com
pinimg.com
tumblr.com
wordpress.com
wp.com
medium.com
substack.com
substackcdn.com
quora.com
quoracdn.net
npmjs.com
npmjs.org
yarnpkg.com
nodejs.org
python.org
pypi.org
pythonhosted.org
docker.com
docker.io
hub.docker.com
crates.io
rust-lang.org
doc.rust-lang.org
rustup.rs
golang.org
go.dev
proxy.golang.org
pkg.go.dev
kotlinlang.org
maven.org
mvnrepository.com
gradle.org
spring.io
getbootstrap.com
jsdelivr.net
unpkg.com
cdnjs.cloudflare.com
cloudflare.com
cloudflare-dns.com
cf-img.com
cloudfront.net
akamaihd.net
akamai.com
cdn77.net
fastly.net
fastly.com
edgekey.net
edgesuite.net
highwinds.com
wixsite.com
squarespace.com
notion.so
notion.site
notion-static.com
figma.com
figmacdn.com
framer.com
framerstatic.com
webflow.com
canva.com
canva.me
airtable.com
atlassian.com
atlassian.net
jira.com
trello.com
slack.com
slack-imgs.com
slack-edge.com
zoom.us
dropbox.com
dropboxusercontent.com
box.com
onedrive.com
sharepoint.com
onedrive.live.com
live.com
office.com
office.net
microsoft.com
microsoftonline.com
msn.com
msedge.net
microsoft.net
msn.cn
bing.net
outlook.com
sharepointonline.com
skype.com
skypeforbusiness.com
appcenter.ms
azure.com
azurefd.net
visualstudio.com
vsassets.io
dot.net
powershellgallery.com
churberg.com
openai.com
oaistatic.com
oaiusercontent.com
chatgpt.com
claude.ai
claude.com
anthropic.com
gemini.google.com
bard.google.com
perplexity.ai
perplexity.com
mistral.ai
huggingface.co
hf.co
replicate.com
stability.ai
staging
cohere.com
groq.com
deepseek.com
moonshot.cn
kimi.ai
kimi.com
z.ai
zhipu.com
minimax.tech
minimaxi.com
qwen.ai
alixiaoyi.com
sora.com
midjourney.com
deviantart.com
deviantart.net
flickr.com
yahoo.com
yahoodns.net
yahoo.co.jp
aol.com
duckduckgo.com
ddg.com
startpage.com
brave.com
search.brave.com
ecosia.org
wolframalpha.com
wolfram.com
archive.org
sfd.io
wiley.com
sciencedirect.com
springer.com
nature.com
acm.org
ieee.org
arxiv.org
semanticscholar.org
researchgate.net
ncbi.nlm.nih.gov
pubmed.ncbi.nlm.nih.gov
pubmed.gov
thelancet.com
cell.com
sci-hub.se
doi.org
crossref.org
orcid.org
shodanhq.com
sina.com.hk
newsy.com
bloomberg.com
reuters.com
cnn.com
bbc.com
bbc.co.uk
nytimes.com
theguardian.com
wsj.com
ft.com
economist.com
washingtonpost.com
time.com
forbes.com
businessinsider.com
techcrunch.com
theverge.com
arstechnica.com
wired.com
engadget.com
mashable.com
vox.com
buzzfeed.com
vice.com
huffpost.com
nbcnews.com
abcnews.go.com
cbsnews.com
foxnews.com
apnews.com
aljazeera.com
dw.com
france24.com
euronews.com
nhk.or.jp
asahi.com
yomiuri.co.jp
mainichi.jp
koreaherald.com
straitstimes.com
scmp.com
nikkei.com
asiahit.com
9to5google.com
9to5mac.com
theinformation.com
venturebeat.com
techmeme.com
producthunt.com
phncdn.com
indiehackers.com
hackernews.com
ycombinator.com
slideshare.net
scribd.com
academia.edu
patreon.com
gumroad.com
ko-fi.com
buymeacoffee.com
onlyfans.com
soundcloud.com
sndcdn.com
spotify.com
scdn.co
deezer.com
tidal.com
bandcamp.com
bandcampstatic.com
mixcloud.com
audius.co
soundon.fm
vimeo.com
vimeocdn.com
dailymotion.com
dailymotion.net
twitchcdn.net
kick.com
rumble.com
bitchute.com
odyssee.com
lbry.com
speckle.app
peertube.tv
peer.tv
imgflip.com
giphy.com
tenor.com
gifbin.com
imgur.co
postimg.cc
ibb.co
catbox.moe
0x0.st
litterbox.catbox.moe
file.io
transfer.sh
we.tl
wetransfer.com
sendspace.com
zippyshare.com
mediafire.com
mega.nz
mega.co.nz
drive.google.com
docs.google.com
photos.google.com
keep.google.com
maps.google.com
translate.google.com
books.google.com
scholar.google.com
calendar.google.com
meet.google.com
talk.google.com
chrome.google.com
play.google.com
analytics.google.com
tagmanager.google.com
doubleclick.net
googlesyndication.com
googleoptimize.com
googlehostedservice.com
googlecode.com
googlecommerce.com
googlegroups.com
gmodules.com
2mdn.net
admomentum.com
adnxs.com
adsrvr.org
advertising.com
amazon-adsystem.com
amazon.com
amazonaws.com
media-amazon.com
amazonimages.com
ebay.com
ebaystatic.com
ebayimg.com
etsy.com
etsystatic.com
shopify.com
shopifycdn.com
stripe.com
stripecdn.com
stripe.network
paypal.com
paypalobjects.com
paypa1.com
squareup.com
squarespace-cdn.com
walmart.com
wal-mart.com
target.com
costco.com
homedepot.com
lowes.com
bestbuy.com
newegg.com
microcenter.com
zappos.com
wayfair.com
overstock.com
nordstrom.com
macys.com
kohls.com
sephora.com
ultabeauty.com
ikea.com
ikano.co
wayfair.cn
alibaba.com
lazada.co.th
shopee.com
shopee.tw
tokopedia.com
bukalapak.com
blibli.com
sea.com
airbnb.com
airbnbstatic.com
booking.com
bookingmedia.com
expedia.com
hotels.com
kayak.com
trivago.com
tripadvisor.com
tripadvisormedia.com
skyscanner.com
agoda.com
priceline.com
orbitz.com
hotelscombined.com
trainline.com
omio.com
klook.com
traveloka.com
czed.com
chinapower.com
amadeus.com
sabre.com
opentable.com
yelp.com
yelpcdn.com
ubereats.com
uber.com
doordash.com
grubhub.com
instacart.com
deliveroo.com
justeat.com
seamless.com
postmates.com
lyft.com
grabbike.com
careem.com
zomato.com
swiggy.com
ola.com
didi-chuxing.com
grab.com
gojek.com
airwallex.com
wise.com
transferwise.com
revolut.com
monzo.com
starlingbank.com
n26.com
bunq.com
klarna.com
afterpay.com
affirm.com
adyen.com
braintreegateway.com
braintreepayments.com
checkout.com
mollie.com
plaid.com
plaidcanvas.com
finicity.com
yodlee.com
mx.com
envestro.com
tradingview.com
stocktwits.com
morningstar.com
barrons.com
investing.com
investopedia.com
fool.com
seekingalpha.com
finviz.com
tradingeconomics.com
worldbank.org
imf.org
oecd.org
statista.com
ibisworld.com
euromonitor.com
similarweb.com
semrush.com
ahrefs.com
moz.com
splittest.com
backlinkwatch.com
spyfu.com
builtwith.com
wappalyzer.com
whatcms.org
gtmetrix.com
webpagetest.org
debugbear.com
site24x7.com
pingdom.com
statuspage.io
uptrends.com
logrocket.com
hotjar.com
clicktale.net
crazyegg.com
fullstory.com
mixpanel.com
amplitude.com
segment.com
segment.io
rudderlab.com
rudderstack.com
plausible.io
goatcounter.com
matomo.org
piwik.org
woorank.com
pagepeed.net
pagespeed.web.dev
bluebird.me
`;

/**
 * The curated direct-domains, one per line.
 */
export function meowVpnDirectBody(): string {
  return DOMESTIC_DIRECT_BODY;
}

/**
 * The curated proxy-domains, one per line.
 */
export function meowVpnProxyBody(): string {
  return FOREIGN_PROXY_BODY;
}

/**
 * The domain helpers live in domains.ets so meowVpnHost can use them without
 * importing the whole subscription table. Re-exported here for convenience.
 */
export { bareDomainOf, bypassRuleOf, normalizeDomain, parseDomainList } from './domains';