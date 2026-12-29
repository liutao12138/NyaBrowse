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

import { util } from '@kit.ArkTS';
import { downloadFileHttp } from '../../../../catstypicalframework/utils/storage';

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
  /** Whether this source can be refreshed from its URL at runtime. */
  refreshable: boolean;
}

export const meowVpnSources: meowVpnSourceInfo[] = [
  {
    id: 'ermaozi', label: 'Ermaozi', desc: 'Low latency · anytls / hysteria2',
    url: 'https://gcore.jsdelivr.net/gh/ermaozi01/free_clash_vpn@main/subscribe/clash.yml',
    recommended: true,
    refreshable: true,
  },
  {
    id: 'pawdroid', label: 'Pawdroid', desc: '20 nodes · high survival, slower',
    url: 'https://raw.githubusercontent.com/Pawdroid/Free-servers/main/sub',
    recommended: false,
    refreshable: true,
  },
  {
    id: 'crawler', label: 'Node Crawler', desc: '519 nodes · 5-layer verified',
    url: 'https://gcore.jsdelivr.net/gh/Berlinye555/vpn-node-crawler@main/output/clash.yaml',
    recommended: false,
    refreshable: true,
  },
  {
    id: 'daily', label: 'Daily Free', desc: '2000+ nodes · mostly dead',
    url: 'https://gcore.jsdelivr.net/gh/cbusifabcap/daily_free_vpn@main/README.md',
    recommended: false,
    refreshable: true,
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

const CRAWLER_BODY = `
🇺🇸 美国 01 🟡 ⚡|vmess|67.220.73.211|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 02 🟡 🏠|vmess|38.64.138.187|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node001|vless|38.128.66.63|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇺🇸 美国 04 🟡 ⚡|vmess|173.232.182.123|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node002|vless|173.232.182.169|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node003|vless|173.232.182.88|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node004|vless|173.232.182.52|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇺🇸 美国 08 🟡 ⚡|vmess|173.232.182.53|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node005|vless|173.232.182.115|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇺🇸 美国 10 🟡 ⚡|vmess|173.232.182.161|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 11 🟡 ⚡|vmess|173.232.182.51|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 12 🟡 ⚡|vmess|173.232.182.44|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node006|vless|195.211.98.43|443|1b4b11d5-4c2d-4533-9a55-636757cdee94|www.cloudflare.com|tls
node007|vless|38.114.121.53|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇺🇸 美国 16 🟡 ⚡|vmess|173.232.182.42|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node008|vless|173.232.182.160|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇺🇸 美国 18 🟢 🏠|vmess|38.64.138.148|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 19 🟡 ⚡|vmess|173.232.182.132|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 20 🟡 ⚡|vmess|173.232.182.141|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 21 🟡 ⚡|vmess|173.232.182.15|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 22 🟡 ⚡|vmess|173.232.182.35|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 23 🟡 ⚡|vmess|173.232.182.150|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 24 🟡 ⚡|vmess|173.232.182.105|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 25 🟢 🏠|vmess|38.64.138.197|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node009|vless|173.232.182.124|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇺🇸 美国 27 🟡 ⚡|vmess|173.232.182.152|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 28 🟢 🏠|vmess|38.64.138.108|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node010|vless|173.232.182.70|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node011|vless|173.232.182.142|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇺🇸 美国 31 🟡 ⚡|vmess|173.232.182.69|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 32 🟡 ⚡|vless|178.156.195.20|443|b6f2f614-c456-489d-9560-c58f0e2c07cb|static.243.48.222.5.clients.your-server.de|
🇺🇸 美国 33 🟢 🏠|vmess|38.64.138.84|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node012|vless|121.127.34.133|443|4b0f681b-16c7-449e-a9f3-e2fda6690633|addons.mozilla.org|tls
🇺🇸 美国 35 🟡 ⚡|vmess|38.128.66.106|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 36 🟡 ⚡|vmess|38.83.113.86|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 37 🟡 ⚡|vmess|38.128.66.70|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 38 🟡 ⚡|vmess|207.210.125.15|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 39 🟡 ⚡|vmess|173.232.182.24|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node013|vless|173.232.182.61|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node014|vless|178.93.212.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇺🇸 美国 42 🟡 🏠|vmess|173.249.164.15|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 43 🟢 🏠|vmess|92.113.194.15|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇨🇦 加拿大 02 🟡 ⚡|vmess|178.93.212.179|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node015|vless|104.18.41.145|443|4d945644-69ab-47e0-98b3-d43a6313135d|mhoX6Xz96zGe3qv5HISuFj9B.paGeS.DEV|tls
node016|vless|142.214.215.218|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇺🇸 美国 45 🟡 ⚡|vmess|173.232.182.80|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 46 🟢 🏠|vmess|173.249.164.33|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 47 🟢 🏠|vmess|140.150.199.18|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node017|vless|178.93.212.79|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇺🇸 美国 48 🟡 ⚡|vmess|173.232.182.168|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node018|vless|172.64.79.254|2053|51a0af77-a60c-4d9b-81a4-f50e1b38d90b|j4mr-d9oj1at9i-8kuayba9kocwx7uzn.pages.dev|tls
🇺🇸 美国 51 🟡 ⚡|vmess|173.232.182.17|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 52 🟢 ⚡|vmess|140.150.199.34|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 53 🟡 ⚡|vmess|162.251.60.97|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 54 🟡 ⚡|vmess|173.232.182.179|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 55 🟡 ⚡|vmess|208.110.83.234|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 56 🟡 ⚡|vmess|173.232.182.134|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 57 🟡 ⚡|vmess|173.232.182.143|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇺🇸 美国 58 🟡 ⚡|vmess|148.72.132.151|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node019|vless|38.64.138.224|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇨🇦 加拿大 04 🟡 ⚡|vmess|178.93.212.161|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇨🇦 加拿大 05 🟡 ⚡|vmess|178.93.212.152|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node020|vless|162.159.152.91|8443|13a35482-25e7-4939-831f-4fb3b70c493a|iok990.pages.dev|tls
🇨🇦 加拿大 06 🟡 ⚡|vless|178.93.212.196|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|
node021|ss|173.244.56.6|443|shadowsocks||
node022|vless|178.93.212.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node023|vless|162.159.158.225|2083|13a35482-25e7-4939-831f-4fb3b70c493a|jghj-4yv.pages.dev|tls
node024|vless|104.26.12.54|8443|70bd7e36-518b-4ff7-a185-9085d220bdda|dry-snow-82af.xncncnxnnsnz.workers.dev|tls
node025|vless|188.114.96.6|8443|70bd7e36-518b-4ff7-a185-9085d220bdda|dry-snow-82af.xncncnxnnsnz.workers.dev|tls
node026|vless|172.66.170.172|80|e081da45-9fae-4687-9376-f9a6a0dbbe83||
node027|vless|162.159.138.144|8443|13a35482-25e7-4939-831f-4fb3b70c493a|iok990.pages.dev|tls
node028|vless|104.17.140.253|2083|13a35482-25e7-4939-831f-4fb3b70c493a|hhh-73a.pages.dev|tls
🇨🇦 加拿大 09 🟡 ⚡|vmess|178.93.212.188|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node029|vless|188.114.98.0|443|775c9d67-2ef3-47e8-8e23-656b68333da8|web-flow-263808-gw.poryya22o.workers.dev|tls
🇨🇦 加拿大 10 🟡 ⚡|vmess|178.93.212.24|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node030|vless|8.6.112.0|443|e324f793-580c-43b7-9d23-58119efbcc9d|worker3.cexop17836.workers.dev|tls
node031|ss|185.204.92.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node032|vless|188.114.98.0|443|a4a951b9-901d-4db8-8a7d-6df82c4b5c23|cvhpyn.pages.dev|tls
node033|vless|188.114.98.0|443|7b102311-43fd-4e8f-877e-8090623c101d|vp10.pages.dev|tls
node034|vless|178.93.212.70|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node035|vless|saas.sin.fan|2087|5d7b401c-78fa-4254-872e-6d42bf7e75ec|vp3.1145678.xyz|tls
node036|vless|178.93.212.187|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node037|vless|188.114.96.3|443|5b716e51-489e-4e97-b5c8-dd10803eff93|snc9ne2f7zclhn5uzth7hcfgsrnympmmrnej7w2uzdjtsyt2fssssssssssssss.n0xp4ed8mc.workers.dev|tls
node038|vless|162.159.149.225|2053|51a0af77-a60c-4d9b-81a4-f50e1b38d90b|j4mr-d9oj1at9i-8kuayba9kocwx7uzn.pages.dev|tls
node039|vless|188.114.98.5|443|c3647117-baf4-4072-a872-fc762fc24ec9|cdn-edge-2fba99-gw.eng-ops-7084b7.workers.dev|tls
🇨🇦 加拿大 14 🟡 ⚡|vmess|178.93.212.78|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node040|vless|178.93.212.133|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node041|vless|162.159.158.123|2053|51a0af77-a60c-4d9b-81a4-f50e1b38d90b|ns4t32a2zc38o0on-ghqgwsswrh4mqda.pages.dev|tls
node042|vless|162.159.130.234|2087|5d7b401c-78fa-4254-872e-6d42bf7e75ec|vp3.1145678.xyz|tls
node043|vless|5.175.141.15|443|f863bc2a-daf7-4c9c-8070-b780ddbaddcb|worker2.peramip455.workers.dev|tls
node044|vless|188.114.97.6|443|b2f2f9f2-1864-48ea-839b-22815faff1f1|stf839dvvyog9d2qa4-b8z6ahgn7b7qi.pages.dev|tls
🇨🇦 加拿大 17 🟡 ⚡|vmess|178.93.212.159|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node045|vless|178.93.212.232|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇨🇦 加拿大 19 🟡 ⚡|vmess|178.93.212.62|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node046|vless|178.93.212.97|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node047|vless|162.159.158.100|443|ef413bb6-c1f1-4eb9-8b1e-d112ac195a1d|1-5l3.pages.dev|tls
node048|vless|8.6.112.0|443|eac64826-e281-49c2-88bf-cd0078675b09|worker3.cexewob845.workers.dev|tls
node049|vless|saas.sin.fan|8443|5d7b401c-78fa-4254-872e-6d42bf7e75ec|vp17.1145678.xyz|tls
node050|vless|188.114.98.0|443|d4733e5a-5850-4523-942e-f28f82ebf4a9|party-5cn.pages.dev|tls
node051|vless|188.114.98.0|443|9921b176-e013-4b66-adc3-a6bc33c3ab7d|cdn-edge-334a28-gw.build-svc-987d46.workers.dev|tls
🇨🇦 加拿大 22 🟡 ⚡|vmess|178.93.212.125|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node052|ss|151.242.20.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node053|vless|188.114.96.9|443|2e305ebe-f6e6-4689-b32f-cd04ab5ff541|IdB8ONMVbntuYT5t7t6cEJfw8vLrb.paGEs.DeV|tls
node054|vless|188.114.98.0|443|bb2a729c-6185-4170-8769-6f5b9f64d5b8|cloud-sync-3d1512-gw.maziarkish.workers.dev|tls
node055|vless|104.21.77.142|2096|b9ede7a5-5b4b-4aee-ac37-2c307e587e47|courses.mftplus.qzz.io|tls
node056|ss|151.242.20.36|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇨🇦 加拿大 24 🟡 ⚡|vmess|178.93.212.51|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node057|trojan|185.158.133.107|443|pH[]S[Bh:_:D6T4k|AZaDneT-692.PagEs.DEv|
🇨🇦 加拿大 25 🟡 ⚡|vmess|178.93.212.8|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node058|vless|178.93.212.142|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇨🇦 加拿大 27 🟡 ⚡|vmess|178.93.212.35|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇨🇦 加拿大 28 🟡 ⚡|vmess|178.93.212.6|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node059|vless|162.159.236.176|2053|13a35482-25e7-4939-831f-4fb3b70c493a|dfdgxdf.pages.dev|tls
node060|vless|188.114.97.3|443|e7727c1e-c5a7-4810-b31a-2eeb22f95d6d|kjjwrmfezmelh9amswcvmuscxxuuqdzzgw9khj7cfgcp59yju9edrihsssssss6.oh7mn.workers.dev|tls
node061|vless|162.159.158.179|443|13a35482-25e7-4939-831f-4fb3b70c493a|iok990.pages.dev|tls
🇲🇽 墨西哥 04 🟢 🏠|ss|151.242.20.27|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇨🇦 加拿大 30 🟡 ⚡|vmess|178.93.212.150|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇨🇦 加拿大 31 🟡 ⚡|vmess|178.93.212.105|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node062|vless|saas.sin.fan|2053|5d7b401c-78fa-4254-872e-6d42bf7e75ec|vp21.1145678.xyz|tls
node063|vless|162.159.236.234|2053|13a35482-25e7-4939-831f-4fb3b70c493a|jghj-4yv.pages.dev|tls
node064|vless|162.159.236.202|2083|13a35482-25e7-4939-831f-4fb3b70c493a|iok990.pages.dev|tls
node065|ss|178.93.231.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node066|vless|178.93.212.61|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇨🇦 加拿大 35 🟡 ⚡|vmess|178.93.212.69|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node067|vless|snowflake.com|443|e818a20d-9bcd-4744-9061-ca51b9c8aeea|wallweb-4ez.pages.dev|tls
🇨🇦 加拿大 37 🟡 ⚡|vmess|178.93.212.204|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇨🇦 加拿大 38 🟡 ⚡|vmess|178.93.212.143|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇬🇧 英国 03 🟢 🏠|ss|185.122.130.27|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🌍 其他 04 🟢 ⚡|vless|172.64.147.2|443|506e4a91-1d05-5683-b84c-2113f673cb19|vltj.qzz.io|
node068|vless|190.93.244.166|2096|b2853d19-fada-44dc-8d44-967d1af122e0|wqa3miojjr8fyozhiui--su3-ucg1gdx.pages.dev|tls
node069|vless|104.26.0.1|443|e56059f1-5a1a-4d0a-a2d0-58ecb4eb2f3f|ezaccess-project-f62c30.pages.dev|tls
🇮🇪 爱尔兰 02 🟢 🏠|vmess|185.204.92.17|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node070|vless|185.122.130.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node071|vless|185.18.250.2|443|2e87dd5b-ca5b-4d8b-9bf0-0ed9dfa43da2|worker3.hiyere5918.workers.dev|tls
node072|vless|162.159.152.4|443|f2a73750-3087-48ff-a763-1348c15dce68|rayan-007.maxima.dpdns.org|tls
node073|vless|185.122.130.25|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇮🇪 爱尔兰 03 🟢 🏠|vmess|185.204.92.15|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node074|vless|192.65.217.123|443|1d16c6e0-1bbe-435b-b661-90043fee999c|notls.lukongtou.eu.org|tls
node075|vless|27.50.48.13|443|c98a16e4-0dc5-42f0-b3db-30f04525c123|vless2-8vx.pages.dev|tls
🇲🇽 墨西哥 06 🟢 🏠|vmess|151.242.20.6|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node076|vless|185.204.92.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node077|vless|151.242.20.34|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇲🇽 墨西哥 08 🟢 🏠|vmess|151.242.20.15|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node078|ss|176.126.194.45|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇬🇧 英国 07 🟢 🏠|vmess|185.122.130.15|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node079|ss|176.126.194.36|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node080|vless|46.202.30.193|443|536b3bb6-5c30-4db6-9036-eda873c01767|worker3.tacemor185.workers.dev|tls
🇲🇽 墨西哥 09 🟢 🏠|vmess|151.242.20.35|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node081|vless|151.242.20.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node082|vless|185.204.92.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇬🇧 英国 09 🟢 🏠|vmess|185.122.130.24|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇬🇧 英国 10 🟡 🏠|vmess|176.126.194.24|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇬🇧 英国 11 🟡 🏠|vmess|176.126.192.6|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇬🇧 英国 12 🟡 🏠|vmess|176.126.194.33|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node083|vless|176.126.192.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node084|vless|176.126.194.34|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node085|vless|176.126.194.43|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node086|vless|45.135.235.255|443|48cfe81c-3f0b-457f-b740-fbbfc6f679aa|worker3.jegakey970.workers.dev|tls
node087|vless|176.126.194.25|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node088|vless|216.238.78.167|443|5d7b401c-78fa-4254-872e-6d42bf7e75ec|v1n3.11676767.xyz|tls
node089|vless|176.126.194.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node090|vless|courses.mftplus.qzz.io|2096|b9ede7a5-5b4b-4aee-ac37-2c307e587e47|courses.mftplus.qzz.io|tls
🇬🇧 英国 20 🟡 🏠|vmess|176.126.194.6|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node091|ss|95.155.131.144|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node092|vless|172.67.145.14|443|50414e45-4c5f-5a45-5553-7bac159e3b40|web-app-ji3j1z.app-wuuhuw.workers.dev|tls
🇬🇧 英国 21 🟡 🏠|vmess|176.126.194.42|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇬🇧 英国 23 🟡 🏠|vmess|176.126.194.15|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node093|ss|178.93.91.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node094|ss|178.92.58.27|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node095|ss|178.93.91.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node096|ss|95.155.131.153|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node097|ss|87.82.61.72|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node098|ss|149.7.16.32|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node099|ss|178.92.58.45|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node100|ss|95.155.131.135|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node101|ss|178.92.58.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node102|ss|5.188.181.201|9041|U6qnYRhfyDmn8sgn||
🇩🇪 德国 16 🟡|vless|8.6.112.0|443|2ef30a82-2f35-42a7-8908-da4b6124f293|worker3.jiyaho8345.workers.dev|
node103|ss|87.82.61.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node104|ss|79.127.169.139|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node105|ss|87.82.61.36|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node106|ss|5.188.181.201|9031|BwcAUZk8hUFAkDGN||
node107|ss|5.188.181.201|9042|S7KwUu7yBy58S3Ga||
node108|ss|5.188.181.201|9005|ZET59LF6DvCC8KVt||
node109|ss|5.188.181.201|9029|dU3DSNS8wYPXzEKw||
node110|ss|5.188.181.201|9040|p9z5BVADH2YFs3MN||
node111|ss|5.188.181.201|9000|a3GFYt36Sm82Vys9||
node112|ss|5.188.181.201|9019|GA9KzeEgvfxNrgmM||
node113|ss|149.7.16.86|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node114|ss|151.242.31.27|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node115|ss|38.114.120.7|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node116|ss|147.90.31.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node117|ss|89.222.112.203|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node118|ss|5.188.181.201|9030|GeregetR8cvQHzYr||
node119|ss|89.222.112.193|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node120|ss|89.222.112.194|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node121|ss|leviko-nl0400.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node122|ss|87.82.61.45|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node123|ss|178.92.58.54|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node124|ss|108.129.170.145|443|wZz7goSzOWaLvfTMtXcfkCmsXpRJA60yl6Reo8UzKMo=||
node125|ss|178.92.58.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇺🇸 美国 74 🟢 🏠|ss|188.221.171.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node126|ss|82.38.31.189|8080|k1dBOmOB4oqi7Ump37a1bQ||
node127|ss|82.38.31.156|8080|oZIoA69Q8yhcQV8ka3Pa3A||
node128|ss|82.38.31.49|8080|oZIoA69Q8yhcQV8ka3Pa3A||
node129|ss|217.217.212.27|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node130|ss|151.242.31.189|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node131|ss|149.7.16.122|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node132|ss|82.38.31.48|8080|oZIoA69Q8yhcQV8ka3Pa3A||
node133|ss|78.105.114.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node134|ss|82.38.31.182|8080|k1dBOmOB4oqi7Ump37a1bQ||
node135|ss|217.217.212.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node136|ss|82.38.31.176|8080|k1dBOmOB4oqi7Ump37a1bQ||
node137|ss|82.152.192.53|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node138|ss|79.127.134.247|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node139|ss|151.245.149.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node140|ss|82.38.31.212|8080|k1dBOmOB4oqi7Ump37a1bQ||
node141|ss|5.188.181.201|9020|BNmAXXxAHYpTRdzu||
node142|ss|87.82.61.54|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node143|ss|89.222.112.204|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node144|ss|95.155.131.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node145|ss|217.217.212.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node146|ss|89.222.112.211|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node147|ss|82.152.192.226|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node148|ss|18.130.66.14|443|Cg2Dw4OhdBZhqbeO9ZTA3g/Gk/AvsrYZGhAJeGnQIx4=||
node149|ss|87.82.61.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node150|ss|89.222.112.199|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node151|ss|34.243.61.14|443|fm8CL5jyZM9rt9PW1BLZjVQUvhtm5fZo0v9bFn4EYwg=||
node152|ss|82.38.31.39|8080|oZIoA69Q8yhcQV8ka3Pa3A||
node153|ss|38.114.120.4|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node154|ss|87.82.61.63|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node155|ss|82.152.192.218|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node156|ss|95.155.131.117|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node157|ss|82.38.31.35|8080|oZIoA69Q8yhcQV8ka3Pa3A||
node158|ss|151.242.31.144|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node159|ss|212.60.154.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node160|ss|217.217.212.54|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node161|ss|38.114.120.172|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node162|ss|38.109.228.65|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node163|ss|82.38.31.179|8080|k1dBOmOB4oqi7Ump37a1bQ||
node164|ss|82.38.31.203|8080|k1dBOmOB4oqi7Ump37a1bQ||
node165|ss|151.242.31.36|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node166|ss|23.162.152.8|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node167|ss|82.153.62.172|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node168|ss|82.38.31.190|8080|k1dBOmOB4oqi7Ump37a1bQ||
node169|ss|82.38.31.204|8080|k1dBOmOB4oqi7Ump37a1bQ||
node170|ss|172.99.190.19|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node171|ss|82.152.192.154|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node172|ss|82.152.192.87|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node173|ss|82.152.192.103|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node174|ss|38.109.228.74|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node175|ss|38.114.120.78|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node176|ss|82.152.192.162|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node177|ss|82.153.62.36|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node178|ss|82.153.62.163|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node179|ss|87.83.235.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node180|ss|38.114.120.46|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node181|ss|34.250.56.198|443|j7Di48WGyRsTcyKs5VMtRYggFG8IF5Y4uE7IRo+Ko/A=||
node182|vless|38.213.228.141|443|5d7b401c-78fa-4254-872e-6d42bf7e75ec|v1n3.11676767.xyz|tls
node183|ss|151.242.31.198|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node184|ss|87.86.210.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node185|ss|82.152.192.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node186|ss|217.216.246.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node187|ss|62.41.37.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node188|ss|87.82.61.117|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node189|ss|64.204.147.252|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node190|ss|172.99.190.21|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node191|ss|52.50.111.244|443|4rCXw3bQb7Ikxo3062sKNjvExNF3qtC7IZzDqoLg0F8=||
node192|ss|34.247.67.35|443|6YSUXkR17cOCbPeVMrgK6Pe6dC47fMdnRUyqhg4V5FM=||
node193|ss|186.241.190.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node194|ss|87.82.61.27|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node195|ss|158.173.197.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node196|ss|87.83.1.45|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node197|ss|64.204.147.144|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇩🇪 德国 39 🟡|ss|64.204.147.189|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node198|ss|82.152.192.234|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node199|ss|38.114.120.48|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node200|ss|38.114.120.210|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node201|ss|64.204.147.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node202|ss|64.204.147.108|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node203|ss|139.162.158.227|8080|begdxaan2sdodzio||
node204|ss|151.242.31.99|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node205|ss|64.204.147.243|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node206|ss|64.204.147.207|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node207|ss|64.204.147.225|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node208|ss|158.173.199.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node209|ss|151.242.31.171|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node210|ss|151.242.31.180|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node211|ss|13.40.148.99|443|Cg2Dw4OhdBZhqbeO9ZTA3g/Gk/AvsrYZGhAJeGnQIx4=||
node212|ss|87.82.206.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node213|ss|54.195.167.96|443|v97Hz5ediHp2BrJcq5Vknn10Xw6w/Lz/q7xQ3+/mCj8=||
node214|ss|158.173.198.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node215|ss|212.60.154.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node216|ss|87.86.208.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node217|ss|82.152.192.95|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node218|ss|64.204.147.72|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node219|ss|38.109.228.61|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node220|ss|82.152.192.250|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node221|ss|64.204.147.45|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node222|ss|172.99.189.146|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node223|ss|82.152.192.39|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node224|ss|82.152.192.60|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node225|ss|79.127.184.76|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node226|ss|178.83.209.171|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node227|ss|82.153.233.72|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node228|ss|178.83.209.36|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node229|ss|leviko-is1966.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node230|ss|79.127.184.89|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node231|ss|149.50.214.5|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇮🇹 意大利 01 🟡|ss|202.50.253.137|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node232|ss|82.152.192.111|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node233|ss|82.152.192.242|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node234|ss|79.127.184.116|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node235|ss|38.109.228.67|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node236|ss|82.152.192.194|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node237|ss|18.203.221.205|443|Z8yy3mrTNggga+EFt6YONkom0phLrgz3AO5EYBilQI8=||
🇪🇪 爱沙尼亚 02 🟡 🏠|ss|158.173.197.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node238|ss|87.86.208.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node239|ss|34.244.216.184|443|/a6Ny8zxe+CtwhgBEoK7dSgmLP2+cHaJWflR/lo/Lgs=||
node240|ss|208.69.78.133|443|ncIkubmoDGslAA||
🇮🇹 意大利 02 🟡|ss|202.50.253.54|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node241|ss|leviko-be9118.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node242|ss|23.166.88.7|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node243|ss|79.127.184.117|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node244|ss|172.99.189.79|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node245|ss|38.109.228.250|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node246|ss|38.109.228.128|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node247|ss|178.94.213.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node248|ss|79.127.184.112|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node249|ss|leviko-md6615.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node250|ss|149.50.214.4|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node251|ss|79.127.184.75|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node252|ss|leviko-ee6815.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node253|ss|38.109.228.201|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node254|ss|79.127.184.90|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node255|ss|178.83.209.117|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node256|ss|149.50.214.2|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node257|ss|leviko-be3413.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node258|ss|38.109.228.43|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node259|ss|172.99.189.49|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node260|ss|38.109.228.46|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node261|ss|79.127.184.110|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node262|ss|79.127.184.78|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node263|ss|79.127.184.82|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node264|ss|15.237.183.254|443|+Swuws7mvR4pbA6jXQMD2jNPg0A9xX/Ozu+aHYTMdvg=||
node265|ss|172.99.189.227|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node266|ss|172.99.189.248|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node267|ss|172.99.189.35|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node268|ss|38.109.228.111|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node269|ss|38.109.228.244|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node270|ss|202.50.253.20|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node271|ss|38.109.228.143|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node272|ss|leviko-be3244.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node273|ss|178.83.209.90|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node274|ss|38.109.228.189|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node275|ss|38.109.228.53|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇮🇹 意大利 06 🟡|ss|202.50.253.45|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node276|ss|91.146.124.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node277|ss|178.95.224.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node278|ss|202.50.253.47|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node279|ss|38.109.228.21|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node280|ss|167.17.64.128|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node281|ss|23.166.88.189|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node282|ss|154.47.19.38|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node283|ss|151.247.78.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node284|ss|136.176.200.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node285|ss|149.88.103.207|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node286|ss|151.247.88.54|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node287|ss|23.166.88.174|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇸🇪 瑞典 02 🟡|vmess|muivpn1.iyooz.ir|8080|86650ab4-4b00-40e8-b70c-e4b18c0bd436||
node288|ss|151.247.88.72|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node289|ss|84.20.4.84|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇮🇹 意大利 10 🟡|ss|202.50.253.81|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node290|ss|81.22.36.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node291|vless|159.60.146.82|443|e98a123b-7a6f-444d-985d-ad2c389a85ec|flow-vault-hiizyn.pages.dev|tls
node292|ss|202.50.253.9|2999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node293|ss|151.247.88.36|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node294|ss|178.83.209.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node295|ss|95.177.87.58|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node296|ss|136.176.200.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node297|ss|186.190.215.207|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node298|ss|8.216.8.135|5555|'123456'||
node299|ss|8.216.19.169|5555|'123456'||
node300|ss|47.74.0.207|5555|'123456'||
node301|ss|8.211.154.126|5555|'123456'||
node302|ss|47.245.32.129|5555|'123456'||
node303|ss|151.247.88.81|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node304|ss|47.91.18.202|5555|'123456'||
node305|ss|leviko-fi2124.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node306|ss|186.190.215.82|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node307|ss|8.216.9.15|5555|'123456'||
node308|ss|151.247.88.45|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node309|ss|47.245.42.226|5555|'123456'||
node310|ss|8.216.17.86|6666|'123456'||
node311|ss|8.216.4.158|5555|'123456'||
node312|ss|8.216.0.168|5555|'123456'||
node313|ss|202.50.253.144|2999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node314|ss|47.91.15.175|5555|'123456'||
node315|ss|8.211.131.30|5555|'123456'||
node316|ss|178.83.209.126|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇮🇹 意大利 14 🟡|ss|202.50.253.27|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇸🇪 瑞典 10 🟡 🏠|ss|151.247.88.63|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node317|ss|93.177.115.36|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node318|ss|8.211.129.80|5555|'123456'||
node319|ss|23.166.88.206|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇮🇹 意大利 15 🟡|ss|202.50.253.90|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node320|ss|8.216.8.0|5555|'123456'||
node321|ss|202.50.253.27|2999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node322|ss|178.83.209.45|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node323|ss|80.174.120.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇯🇵 日本 21 🟡|ss|47.245.54.15|5555|'123456'||
🇯🇵 日本 22 🟡|ss|47.74.24.29|5555|'123456'||
node324|ss|31.77.117.9|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node325|ss|23.166.88.134|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node326|ss|178.83.209.135|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node327|ss|leviko-se9962.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node328|ss|8.216.15.55|5555|'123456'||
node329|ss|202.50.253.29|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node330|ss|93.177.115.27|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node331|ss|151.247.88.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node332|ss|8.216.3.83|5555|'123456'||
node333|ss|45.159.13.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node334|ss|154.47.19.45|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇫🇷 法国 43 🟢 🏠|vmess|178.92.58.44|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇮🇹 意大利 20 🟡|ss|202.50.253.99|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node335|ss|202.50.253.128|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node336|ss|151.247.78.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node337|ss|80.174.120.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇮🇹 意大利 22 🟡|ss|202.50.253.72|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node338|ss|31.77.117.18|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node339|ss|154.47.19.33|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node340|ss|62.93.179.119|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇪🇸 西班牙 20 🟡|ss|108.181.121.178|443|WSyL4XTwNsdv||
node341|ss|154.47.19.43|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node342|vless|51.158.206.34|23576|48ff2b70-e180-582f-8866-d9a2edeed5f5|fuck.rkn|tls
node343|vless|87.83.1.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node344|ss|8.209.253.213|5555|'123456'||
node345|ss|23.166.88.74|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node346|ss|leviko-se2901.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇮🇹 意大利 24 🟡|ss|202.50.253.36|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇬🇧 英国 51 🟢 🏠|vmess|87.82.61.125|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node347|ss|47.74.40.77|5555|'123456'||
node348|ss|leviko-es0122.shopingggg.ir|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node349|ss|lists.damnsanket.link|48048|FDKQkKoUQwkcm4V4ysPLL894ZVevZujsBSw8iTzyRpdngc86FMNbWH18knxqgUJfRCTYMVZSSutTYYKTzjgfxttmLiACttBy||
node350|vless|87.85.245.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node351|ss|47.91.31.150|5555|'123456'||
🇬🇧 英国 52 🟢 🏠|vmess|87.83.1.33|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇫🇷 法国 45 🟡 🏠|vmess|87.85.245.6|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node352|ss|93.177.115.90|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇬🇧 英国 53 🟡|vmess|142.202.51.113|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node353|vless|95.155.131.61|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node354|ss|213.183.63.60|9029|dU3DSNS8wYPXzEKw||
node355|ss|202.50.253.108|2999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
🇫🇷 法国 46 🟡|vmess|91.134.82.254|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇩🇪 德国 58 🟡|vmess|64.204.147.188|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node356|vless|178.93.91.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node357|ss|84.247.155.196|80|3eOFeNssde7PYYMv||
node358|vless|178.92.58.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node359|vless|95.155.131.34|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node360|ss|93.177.115.54|19999|ZRpgaBeGxtENIXgvhpkZBKz9GnWRS2dYcx9O+a2iwN4=||
node361|vless|78.105.114.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇩🇪 德国 59 🟡|vmess|64.204.147.44|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇩🇪 德国 60 🟡|vmess|64.204.147.33|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇩🇪 德国 61 🟡|vmess|151.242.31.132|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node362|vless|163.245.42.56|443|b9bfa54d-bc44-4592-a6d6-89a9665d286f|mother-earth.fyi|tls
node363|vless|leviko-fr2484.shopingggg.ir|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node364|vless|87.86.208.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node365|vless|152.70.58.201|443|8892e34a-339b-4526-b88d-cf68c516231c|www.nvidia.com|tls
node366|vless|188.166.109.59|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇳🇱 荷兰 41 🟡 🏠|vmess|82.23.165.53|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇩🇪 德国 62 🟡|vmess|64.204.147.78|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node367|vless|51.255.37.164|443|b9bfa54d-bc44-4592-a6d6-89a9665d286f|mother-earth.fyi|tls
node368|vless|178.92.58.34|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node369|vless|147.90.31.25|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇫🇷 法国 53 🟢 🏠|vmess|178.93.91.8|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇩🇪 德国 63 🟡|vmess|151.242.31.51|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node370|vless|64.204.147.79|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node371|vless|95.155.131.169|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node372|vless|104.164.82.74|443|b9bfa54d-bc44-4592-a6d6-89a9665d286f|mother-earth.fyi|tls
node373|vless|82.118.19.153|443|adcaa148-7c66-4282-a81a-99ec8afa029d|www.cloudflare.com|tls
node374|vless|217.217.212.34|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇧🇪 比利时 21 🟢 🏠|vmess|188.191.111.18|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node375|vless|178.92.58.25|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node376|vless|144.31.125.60|443|9015f0bc-2053-4ca1-9b9b-a018b97b32d2|www.intel.com|tls
🇩🇪 德国 67 🟡|vmess|151.242.31.69|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node377|vless|79.127.169.139|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇳🇱 荷兰 45 🟡 🏠|vmess|147.90.31.24|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇩🇪 德国 68 🟡|vmess|64.204.147.222|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node378|vless|217.217.212.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node379|vless|217.217.212.25|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇬🇧 英国 54 🟢 🏠|vmess|87.82.61.6|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇩🇪 德国 69 🟡|vmess|64.204.147.143|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node380|vless|87.86.210.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node381|vless|212.60.154.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇩🇪 德国 70 🟡|vmess|64.204.147.114|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node382|vless|62.210.91.10|23576|48ff2b70-e180-582f-8866-d9a2edeed5f5|fuck.rkn|tls
🇬🇧 英国 55 🟡 🏠|vmess|87.83.1.42|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node383|vless|82.23.165.25|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node384|vless|87.82.206.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node385|vless|leviko-lu9294.shopingggg.ir|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇧🇪 比利时 22 🟢 🏠|vmess|82.152.192.225|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node386|vless|62.210.91.2|23576|48ff2b70-e180-582f-8866-d9a2edeed5f5|fuck.rkn|tls
node387|vless|82.23.165.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇳🇱 荷兰 50 🟢 🏠|vmess|82.23.165.6|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node388|vless|147.90.31.16|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node389|vless|147.90.31.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇳🇱 荷兰 53 🟡 🏠|vmess|82.23.165.71|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node390|vless|87.82.206.7|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
node391|vless|185.121.179.122|443|63c5f8b3-3d3d-46a9-ae1f-58635cdaf891|de.stream-node6.com|tls
node392|vless|104.21.73.135|443|50414e45-4c5f-5a45-5553-7bac159e3b40|web-app-ji3j1z.app-wuuhuw.workers.dev|tls
🇧🇪 比利时 23 🟢 🏠|vmess|82.152.192.233|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇳🇱 荷兰 55 🟡 🏠|vmess|82.23.165.69|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node393|vless|95.155.131.160|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇳🇱 荷兰 57 🟢 🏠|vmess|147.90.31.17|1270|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node394|vless|82.23.165.52|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇳🇱 荷兰 59 🟢 🏠|vmess|217.217.212.15|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
node395|vless|64.204.147.250|52014|652c1a22-1b2a-42f0-8b01-16de5ca99da3|cloudflare.com|tls
🇩🇪 德国 72 🟡|vmess|82.153.62.133|11371|5c040f1d-45db-43bd-8d46-e4950e433735|xmfhlpy.com|
🇩🇪 德国 73 🟡 🏠|vless|170.62.194.102|443|e9a26cdb-9557-4575-971b-49ce16f905ac|anytype.io|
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
  /** Transport: '' (raw) or 'ws'; only set by the Clash YAML parser. */
  network?: string;
  /** WebSocket path when network is 'ws'. */
  wsPath?: string;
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
 * Decodes a Base64 subscription body into node records. The body is a
 * whitespace-separated list of share URIs (ss:// vmess:// vless:// trojan://
 * ...), exactly what the classic "Base64 列表" subscription returns.
 */
export async function parseBase64Subscription(sourceId: string, body: string): Promise<meowVpnNodeLite[]> {
  const nodes: meowVpnNodeLite[] = [];
  let decoded = '';
  try {
    const bin = await new util.Base64Helper().decode(body.replace(/\s+/g, ''));
    decoded = util.TextDecoder.create().decodeToString(bin);
  } catch (e) {
    return nodes;
  }
  for (const rawLine of decoded.split('\n')) {
    const line = rawLine.trim();
    if (!line) {
      continue;
    }
    const rec = await parseShareUri(sourceId, line);
    if (rec) {
      nodes.push(rec);
    }
  }
  return nodes;
}

/**
 * Parses a plain-text body of share URIs (one per line, no Base64 wrapper)
 * into node records. Used by sources whose README is itself the list.
 */
export async function parsePlainListSubscription(sourceId: string, body: string): Promise<meowVpnNodeLite[]> {
  const nodes: meowVpnNodeLite[] = [];
  for (const rawLine of body.split('\n')) {
    const line = rawLine.trim();
    if (!line || !/^(ss|vmess|vless|trojan):\/\//.test(line)) {
      continue;
    }
    const rec = await parseShareUri(sourceId, line);
    if (rec) {
      nodes.push(rec);
    }
  }
  return nodes;
}

/**
 * Parses one share URI (ss:// vmess:// vless:// trojan:// ...) into a record.
 * Returns null when the URI is not recognisable.
 */
async function parseShareUri(sourceId: string, uri: string): Promise<meowVpnNodeLite | null> {
  const hashAt = uri.indexOf('#');
  const name = hashAt >= 0 ? decodeURIComponent(uri.substring(hashAt + 1)) : '';
  const body = hashAt >= 0 ? uri.substring(0, hashAt) : uri;
  if (uri.startsWith('vmess://')) {
    return await parseVmessUri(sourceId, body, name);
  }
  if (uri.startsWith('vless://') || uri.startsWith('trojan://')) {
    return parseAuthHostUri(sourceId, uri.startsWith('vless://') ? 'vless' : 'trojan', body, name);
  }
  if (uri.startsWith('ss://')) {
    return await parseSsUri(sourceId, body, name);
  }
  return null;
}

/** vmess://<base64 JSON> */
async function parseVmessUri(sourceId: string, body: string, name: string): Promise<meowVpnNodeLite | null> {
  let json = '';
  try {
    const bin = await new util.Base64Helper().decode(body.replace(/\s+/g, ''));
    json = util.TextDecoder.create().decodeToString(bin);
  } catch (e) {
    return null;
  }
  let obj: Record<string, string>;
  try {
    obj = JSON.parse(json) as Record<string, string>;
  } catch (e) {
    return null;
  }
  const port = Number.parseInt(obj['port'] ?? '', 10);
  if (!Number.isFinite(port) || !obj['add']) {
    return null;
  }
  return {
    name: name || obj['ps'] || 'vmess',
    type: 'vmess',
    server: obj['add'],
    port: port,
    credential: obj['id'] ?? '',
    sni: obj['sni'] ?? obj['host'] ?? '',
    tls: obj['tls'] === 'tls' || obj['tls'] === 'true',
    sourceId: sourceId,
  };
}

/** vless://uuid@host:port?params  /  trojan://password@host:port?params */
function parseAuthHostUri(sourceId: string, type: string, body: string, name: string): meowVpnNodeLite | null {
  const at = body.indexOf('@');
  if (at < 0) {
    return null;
  }
  const cred = body.substring(0, at);
  let rest = body.substring(at + 1);
  const q = rest.indexOf('?');
  const qs = q >= 0 ? rest.substring(q + 1) : '';
  if (q >= 0) {
    rest = rest.substring(0, q);
  }
  const colon = rest.lastIndexOf(':');
  if (colon < 0) {
    return null;
  }
  const server = rest.substring(0, colon);
  const port = Number.parseInt(rest.substring(colon + 1), 10);
  if (!Number.isFinite(port) || !server) {
    return null;
  }
  let sni = '';
  const sniMatch = qs.match(/(?:^|&)sni=([^&]+)/);
  if (sniMatch) {
    sni = decodeURIComponent(sniMatch[1]);
  }
  return {
    name: name || type,
    type: type,
    server: server,
    port: port,
    credential: cred,
    sni: sni,
    tls: true,
    sourceId: sourceId,
  };
}

/** ss://<base64 method:password>@host:port  (SIP002) */
async function parseSsUri(sourceId: string, body: string, name: string): Promise<meowVpnNodeLite | null> {
  const at = body.indexOf('@');
  if (at < 0) {
    return null;
  }
  let credPart = body.substring(0, at);
  let hostPort = body.substring(at + 1);
  const q = hostPort.indexOf('?');
  if (q >= 0) {
    hostPort = hostPort.substring(0, q);
  }
  // SIP002: credPart is base64 of "method:password". Older formats may be plain.
  let credential = credPart;
  try {
    const bin = await new util.Base64Helper().decode(credPart);
    const decoded = util.TextDecoder.create().decodeToString(bin);
    if (decoded.includes(':')) {
      credential = decoded;
    }
  } catch (e) {
    // keep raw
  }
  const colon = hostPort.lastIndexOf(':');
  if (colon < 0) {
    return null;
  }
  const server = hostPort.substring(0, colon);
  const port = Number.parseInt(hostPort.substring(colon + 1), 10);
  if (!Number.isFinite(port) || !server) {
    return null;
  }
  return {
    name: name || 'ss',
    type: 'ss',
    server: server,
    port: port,
    credential: credential,
    sni: '',
    tls: false,
    sourceId: sourceId,
  };
}

/**
 * Parses a Clash YAML body (the `proxies:` list) into node records. Handles
 * vless / vmess / trojan / ss / hysteria2 / anytls; skips group entries
 * (type select/url-test/...) and anything missing a port.
 */
export function parseYamlSubscription(sourceId: string, body: string): meowVpnNodeLite[] {
  const nodes: meowVpnNodeLite[] = [];
  const lines = body.split('\n');
  let inProxies = false;
  let cur: Record<string, string> = {};
  const flush = (): void => {
    const rec = yamlRecordToLite(sourceId, cur);
    if (rec) {
      nodes.push(rec);
    }
    cur = {};
  };
  for (const rawLine of lines) {
    const line = rawLine.replace(/\r$/, '');
    if (!inProxies) {
      if (/^proxies\s*:/.test(line)) {
        inProxies = true;
      }
      continue;
    }
    const entryStart = /^\s*-\s/.test(line);
    if (!entryStart && /^\S/.test(line)) {
      // left the proxies block (next top-level key)
      flush();
      break;
    }
    if (entryStart) {
      flush();
      const kv = line.replace(/^\s*-\s+/, '');
      const eq = kv.indexOf(':');
      if (eq > 0) {
        cur[kv.substring(0, eq).trim()] = kv.substring(eq + 1).trim();
      }
      continue;
    }
    const kv = line.trim();
    const eq = kv.indexOf(':');
    if (eq > 0) {
      cur[kv.substring(0, eq).trim()] = kv.substring(eq + 1).trim();
    }
  }
  flush();
  return nodes;
}

/** Turns one collected YAML proxy block into a node record, or null. */
function yamlRecordToLite(sourceId: string, cur: Record<string, string>): meowVpnNodeLite | null {
  const type = cur['type'] ?? '';
  if (!type || type === 'select' || type === 'url-test' || type === 'fallback') {
    return null;
  }
  const server = cur['server'] ?? '';
  const port = Number.parseInt(cur['port'] ?? '', 10);
  if (!server || !Number.isFinite(port)) {
    return null;
  }
  let credential = cur['password'] ?? cur['uuid'] ?? '';
  let sni = cur['sni'] ?? cur['servername'] ?? '';
  let tls = cur['tls'] === 'true' || type === 'trojan' || type === 'hysteria2' || type === 'anytls';
  // The YAML parser flattens nested blocks, so `ws-opts: { path: ... }` lands
  // as cur['path']. Only meaningful when network is 'ws'.
  const network = cur['network'] ?? '';
  const wsPath = network === 'ws' ? (cur['path'] ?? '') : '';
  return {
    name: cur['name'] ?? type,
    type: type,
    server: server,
    port: port,
    credential: credential,
    sni: sni,
    tls: tls,
    sourceId: sourceId,
    network: network,
    wsPath: wsPath,
  };
}

/**
 * Fetches a source's URL and parses it into node records, choosing the parser
 * by body shape: Base64 list vs Clash YAML. Returns an empty array on any
 * failure so the caller can fall back to the inline body.
 */
export async function fetchSubscription(sourceId: string, url: string): Promise<meowVpnNodeLite[]> {
  try {
    const buf = await downloadFileHttp(url);
    if (!buf) {
      return [];
    }
    const text = util.TextDecoder.create().decodeToString(new Uint8Array(buf));
    const trimmed = text.trim();
    if (trimmed.startsWith('proxies:') || /\n\s*-\s+name:/.test(trimmed) || trimmed.includes('type:')) {
      return parseYamlSubscription(sourceId, text);
    }
    let b64: meowVpnNodeLite[] = [];
    try {
      b64 = await parseBase64Subscription(sourceId, text);
    } catch (e2) {
      // Not Base64 at all (e.g. a markdown README): fall through.
    }
    if (b64.length > 0) {
      return b64;
    }
    // Not Base64: try a plain list of share URIs (one per line).
    return await parsePlainListSubscription(sourceId, text);
  } catch (e) {
    return [];
  }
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
    case 'crawler':
      return CRAWLER_BODY;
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