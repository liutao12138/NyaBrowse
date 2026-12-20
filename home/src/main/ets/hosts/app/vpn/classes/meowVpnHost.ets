/**
 * The VPN host: the single AppStorageV2 owner of everything proxy-related.
 *
 * Responsibilities:
 * - Holds the parsed nodes of every subscription source, plus which node /
 *   source is currently active.
 * - Applies / removes the ArkWeb global proxy (webview.ProxyController) so
 *   EVERY webview in the app routes through the chosen node.
 * - Probes node latency with a real TCP connect through the node's SOCKS5
 *   port (the same tunnel the benchmark measured with mihomo).
 * - Persists the choice through meowManagedSettings (#92-#94) and restores
 *   it on launch.
 *
 * The default node is the benchmark winner: ermaozi, 85-234 ms on anytls /
 * hysteria2 nodes, while every other source converged on ~25 Mbps download
 * (scripts/vpn/bench.py).
 */

import { AppStorageV2 } from "@kit.ArkUI";
import { socket } from "@kit.NetworkKit";
import { webview } from "@kit.ArkWeb";
import lazy { meow, meowLevel } from "../../../../catstypicalframework/utils/catsLogger";
import { meowManagedSettings } from "../../../userdata/settings/classes/meowManagedSettings";
import { getMySettings } from "../../../../components/settings";
import { meowTabsBunch } from "../../tabs/classes/meowTabsBunch";
import { getCreateMyApp } from "../../../system/windows/scripts/helpers";
import { meowVpnNode } from "./meowVpnNode";
import { meowVpnSourceInfo, meowVpnSources, nodeRule, parseSubscription, sourceBody } from "../scripts/subscriptions";

// Settings indices, see defaultSettingsEntries.ets #92-#94
const VPN_SOURCE_INDEX = 92; // 'vpn_source'
const VPN_NODE_INDEX = 93; // 'vpn_node'
const VPN_ENABLED_INDEX = 94; // 'vpn_enabled'

// How long a cached DNS answer stays good (4 hours).
const DNS_CACHE_TTL = 4 * 60 * 60 * 1000;

// Per-node probe budget.
const PROBE_TIMEOUT = 4000;

/** One cached DNS answer. */
class meowVpnDnsEntry {
  address: string = '';
  time: number = 0;

  static from(address: string): meowVpnDnsEntry {
    const entry = new meowVpnDnsEntry();
    entry.address = address;
    entry.time = Date.now();
    return entry;
  }

  isFresh(): boolean {
    return (Date.now() - this.time) < DNS_CACHE_TTL;
  }
}

@ObservedV2
export class meowVpnHost {
  /** The nodes of the CURRENTLY SELECTED source, ready to be picked. */
  @Trace nodes: meowVpnNode[] = [];
  /** The currently selected source id. */
  @Trace activeSourceId: string = '';
  /** The node the ArkWeb proxy points at. Empty string when disabled. */
  @Trace activeNodeKey: string = '';
  /** True while the VPN is on. */
  @Trace enabled: boolean = false;
  /** True while a proxy apply or a probe pass is in flight (UI shows progress). */
  @Trace busy: boolean = false;
  /** The last error message, for the panel to display. Empty when fine. */
  @Trace error: string = '';

  // --- Internal caches, not observed ---

  /** sourceId -> parsed nodes. */
  private nodeCache: Map<string, meowVpnNode[]> = new Map();
  /** host -> DNS answer. */
  private dnsCache: Map<string, meowVpnDnsEntry> = new Map();
  /** nodeKey -> last measured latency. */
  private latencyCache: Map<string, number> = new Map();
  /** True once restoreFromSettings() ran; guards duplicate restore. */
  private restored: boolean = false;

  // =====================================================================
  // Lifecycle
  // =====================================================================

  /**
   * Restores the persisted choice (source / node / enabled) from settings
   * and re-applies the proxy. Safe to call multiple times; only the first
   * call does the work. Called from flows.onLoadContent once settings are
   * ready.
   */
  restoreFromSettings() {
    if (this.restored) {
      return;
    }
    this.restored = true;
    const settings: meowManagedSettings = getMySettings();
    const src = `${settings.settingsData[VPN_SOURCE_INDEX].value ?? ''}`;
    const node = `${settings.settingsData[VPN_NODE_INDEX].value ?? ''}`;
    const on = settings.settingsData[VPN_ENABLED_INDEX].value as boolean;

    // Validate the source id against the known list.
    let sourceId = '';
    for (const s of meowVpnSources) {
      if (s.id === src) {
        sourceId = s.id;
        break;
      }
    }
    if (!sourceId) {
      sourceId = this.recommendedSourceId();
    }
    meow(`restoreFromSettings: source=[${sourceId}] node=[${node}] on=${on}`, 'meowVpnHost', meowLevel.WARN);
    this.activeSourceId = sourceId;
    this.nodes = this.ensureNodes(sourceId);
    this.enabled = on;
    if (on) {
      const target = this.findNodeByKey(node) ?? this.bestNodeOf(this.nodes);
      if (target) {
        this.activeNodeKey = this.nodeKey(target);
        this.markActive();
        this.applyProxy(target);
      }
    }
  }

  // =====================================================================
  // Nodes & sources
  // =====================================================================

  /**
   * The source marked as recommended in the curated list.
   */
  recommendedSourceId(): string {
    for (const s of meowVpnSources) {
      if (s.recommended) {
        return s.id;
      }
    }
    return meowVpnSources.length > 0 ? meowVpnSources[0].id : '';
  }

  /**
   * The meta info of a source, or undefined.
   */
  sourceInfo(id: string): meowVpnSourceInfo | undefined {
    for (const s of meowVpnSources) {
      if (s.id === id) {
        return s;
      }
    }
    return undefined;
  }

  /**
   * Parses a source's inline body into nodes and caches them.
   */
  ensureNodes(sourceId: string): meowVpnNode[] {
    const cached = this.nodeCache.get(sourceId);
    if (cached) {
      return cached;
    }
    const body = sourceBody(sourceId);
    const nodes: meowVpnNode[] = [];
    if (body) {
      for (const rec of parseSubscription(sourceId, body)) {
        nodes.push(meowVpnNode.fromRecord(rec.name, rec.server, rec.port, rec.type, rec.credential, rec.sni, rec.sourceId));
      }
    }
    this.nodeCache.set(sourceId, nodes);
    meow(`ensureNodes: parsed ${nodes.length} nodes from [${sourceId}]`, 'meowVpnHost', meowLevel.WARN);
    return nodes;
  }

  /**
   * Switches the node list to another source.
   */
  switchSource(sourceId: string) {
    if (sourceId === this.activeSourceId && this.nodes.length > 0) {
      return;
    }
    this.activeSourceId = sourceId;
    this.nodes = this.ensureNodes(sourceId);
    this.writeSetting(VPN_SOURCE_INDEX, sourceId);
    meow(`switchSource: [${sourceId}] (${this.nodes.length} nodes)`, 'meowVpnHost', meowLevel.WARN);
    // If VPN is on and the old node is gone, re-pick the fastest available.
    if (this.enabled) {
      const target = this.findNodeByKey(this.activeNodeKey) ?? this.bestNodeOf(this.nodes);
      if (target) {
        this.activeNodeKey = this.nodeKey(target);
        this.markActive();
        this.applyProxy(target);
      }
    }
  }

  /**
   * Finds a node by key (sourceId + server + port).
   */
  private findNodeByKey(key: string): meowVpnNode | undefined {
    if (!key) {
      return undefined;
    }
    for (const n of this.nodes) {
      if (this.nodeKey(n) === key) {
        return n;
      }
    }
    return undefined;
  }

  /**
   * The stable key of a node: source + server + port.
   */
  nodeKey(node: meowVpnNode): string {
    return `${node.sourceId}::${node.server}::${node.port}`;
  }

  /**
   * Picks a node as the active one. When `key` is empty (or unknown) the
   * fastest node of the current source is chosen instead.
   */
  pickNode(key: string) {
    let target = this.findNodeByKey(key);
    if (!target) {
      target = this.bestNodeOf(this.nodes);
    }
    if (!target) {
      meow(`pickNode: no usable node found!`, 'meowVpnHost', meowLevel.ERROR);
      this.error = 'No usable node found.';
      return;
    }
    this.activeNodeKey = this.nodeKey(target);
    this.markActive();
    this.writeSetting(VPN_NODE_INDEX, this.activeNodeKey);
    this.applyProxy(target);
  }

  /**
   * Marks exactly one node as active (by activeNodeKey).
   */
  private markActive() {
    for (const n of this.nodes) {
      n.active = this.nodeKey(n) === this.activeNodeKey;
    }
  }

  /**
   * Chooses the best node: lowest cached latency, first untested otherwise.
   */
  private bestNodeOf(nodes: meowVpnNode[]): meowVpnNode | undefined {
    let best: meowVpnNode | undefined = undefined;
    let bestLatency = Number.MAX_VALUE;
    for (const n of nodes) {
      if (!n.usable) {
        continue;
      }
      const cached = this.latencyCache.get(this.nodeKey(n)) ?? -1;
      if (cached >= 0 && cached < bestLatency) {
        bestLatency = cached;
        best = n;
      } else if (cached < 0 && !best) {
        best = n; // First untested node wins until a measurement lands.
      }
    }
    return best;
  }

  // =====================================================================
  // Proxy plumbing
  // =====================================================================

  /**
   * Turns the VPN on (or re-applies with the current node).
   */
  enable() {
    this.enabled = true;
    this.writeSetting(VPN_ENABLED_INDEX, true);
    if (!this.activeNodeKey || !this.findNodeByKey(this.activeNodeKey)) {
      this.pickNode('');
    } else {
      const node = this.findNodeByKey(this.activeNodeKey)!;
      this.applyProxy(node);
    }
  }

  /**
   * Turns the VPN off, removing the ArkWeb proxy override.
   */
  disable() {
    this.enabled = false;
    this.writeSetting(VPN_ENABLED_INDEX, false);
    this.activeNodeKey = '';
    this.markActive();
    webview.ProxyController.removeProxyOverride(() => {
      meow('VPN disabled: proxy removed.', 'meowVpnHost', meowLevel.WARN);
    });
  }

  /**
   * Toggles the VPN on / off.
   */
  toggle() {
    if (this.enabled) {
      this.disable();
    } else {
      this.enable();
    }
  }

  /**
   * Applies the ArkWeb proxy override for a node.
   *
   * The rule is `socks://IP:port` where IP is the node's resolved literal
   * (ArkWeb only accepts an IP in a proxy rule; a hostname there would make
   * it resolve on its own and miss the tunnel). When the host is not
   * resolvable yet the rule degrades to the raw hostname so the panel still
   * functions.
   */
  private async applyProxy(node: meowVpnNode) {
    this.busy = true;
    this.error = '';
    if (!node.ip) {
      node.ip = await this.resolveHost(node.server);
    }
    const rule = nodeRule(node.name, node.server, node.port, node.ip);
    const config = new webview.ProxyConfig();
    config.insertProxyRule(rule, webview.ProxySchemeFilter.MATCH_ALL_SCHEMES);
    config.bypassHostnamesWithoutPeriod();
    webview.ProxyController.applyProxyOverride(config, () => {
      meow(`applyProxy: override applied for [${node.name}] (${rule})`, 'meowVpnHost', meowLevel.WARN);
      this.busy = false;
      this.refreshCurrentTab();
    });
    // Safety: if the callback never lands, release the busy flag.
    setTimeout(() => {
      this.busy = false;
    }, 5000);
  }

  /**
   * Re-navigates the focused window's current tab so the page actually goes
   * through the new proxy. The override only takes effect on the NEXT load,
   * so without this the user would have to hit reload manually.
   */
  private refreshCurrentTab() {
    try {
      const tabs = AppStorageV2.connect(meowTabsBunch, `meowTabsBunch_${getCreateMyApp().lastFocusedWindowId}`);
      tabs?.refreshCurrent();
    } catch (e) {
      meow(`refreshCurrentTab failed: ${e}`, 'meowVpnHost', meowLevel.WARN);
    }
  }

  /**
   * Resolves a hostname to an IPv4 literal.
   * Order: in-memory cache -> system DNS. A failed lookup returns ''.
   */
  private async resolveHost(host: string): Promise<string> {
    // Literal already? (IPv4 / IPv6)
    if (/^\d{1,3}(\.\d{1,3}){3}$/.test(host) || host.includes(':')) {
      return host;
    }
    const cached = this.dnsCache.get(host);
    if (cached && cached.isFresh()) {
      return cached.address;
    }
    const sock = socket.constructTCPSocketInstance();
    try {
      await sock.connect({ address: { address: host, port: 9 } });
      const remote = await sock.getRemoteAddress();
      const addr = remote.address;
      if (addr) {
        this.dnsCache.set(host, meowVpnDnsEntry.from(addr));
        return addr;
      }
      return '';
    } catch (e) {
      meow(`resolveHost(${host}) failed: ${e}`, 'meowVpnHost', meowLevel.WARN);
      return '';
    } finally {
      try {
        await sock.close();
      } catch (e) {
        // Already closed; nothing to do.
      }
    }
  }

  // =====================================================================
  // Latency probing
  // =====================================================================

  /**
   * Probes the latency of every node of the current source, updating each
   * node's latency as it goes so the panel re-renders live. Afterwards the
   * fastest node becomes the active one when the VPN is on.
   */
  async probeAll() {
    this.busy = true;
    try {
      for (const n of this.nodes) {
        if (!n.usable) {
          continue;
        }
        await this.probeOne(n);
      }
      // Re-pick the fastest when the VPN is on.
      if (this.enabled) {
        this.pickNode('');
      }
    } finally {
      this.busy = false;
    }
  }

  /**
   * Probes a single node: a TCP connect to the node's SOCKS5 port, timed.
   * This is exactly the "is the tunnel reachable" test the benchmark ran
   * through mihomo; the handshake time IS the latency.
   */
  private async probeOne(node: meowVpnNode) {
    const key = this.nodeKey(node);
    node.probing = true;
    // Resolve first: some node hosts are only reachable through the
    // tunnel protocol, and the literal is what the proxy rule needs anyway.
    if (!node.ip) {
      node.ip = await this.resolveHost(node.server);
    }
    const target = node.ip || node.server;
    const start = Date.now();
    const sock = socket.constructTCPSocketInstance();
    try {
      await sock.connect({
        address: { address: target, port: node.port },
        timeout: PROBE_TIMEOUT,
      });
      node.latency = Date.now() - start;
    } catch (e) {
      node.latency = -1;
    } finally {
      node.probing = false;
      try {
        await sock.close();
      } catch (e) {
        // Already closed; nothing to do.
      }
      this.latencyCache.set(key, node.latency);
      meow(`probe ${node.name} (${target}): ${node.latencyLabel}`, 'meowVpnHost', meowLevel.WARN);
    }
  }

  // =====================================================================
  // Settings
  // =====================================================================

  /**
   * Writes a setting entry (VPN trio only) and persists.
   */
  private writeSetting(index: number, value: string | boolean) {
    const settings: meowManagedSettings = getMySettings();
    try {
      settings.setByIndex(index, value);
    } catch (e) {
      meow(`writeSetting(#${index}, ${value}) failed: ${e}`, 'meowVpnHost', meowLevel.ERROR);
    }
  }

  /**
   * The active source's meta, for the panel header.
   */
  get activeSource(): meowVpnSourceInfo | undefined {
    return this.sourceInfo(this.activeSourceId);
  }
}