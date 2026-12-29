/**
 * The VPN host: the single AppStorageV2 owner of everything proxy-related.
 *
 * Responsibilities:
 * - Holds the parsed nodes of every subscription source, plus which node /
 *   source is currently active.
 * - Applies / removes the ArkWeb global proxy (webview.ProxyController), with
 *   SPLIT TUNNELING: the curated domestic domain list (plus whatever the user
 *   adds) goes through `insertBypassRule` and connects directly, everything
 *   else goes through the node. See meowVpnRouting.
 * - Probes node latency with a real TCP connect through the node's SOCKS5
 *   port (the same tunnel the benchmark measured with mihomo).
 * - Persists the choice through meowManagedSettings (#92-#94, #103-#104) and
 *   restores it on launch.
 *
 * The default node is the benchmark winner: ermaozi, 85-234 ms on anytls /
 * hysteria2 nodes, while every other source converged on ~25 Mbps download
 * (scripts/vpn/bench.py).
 */

import { AppStorageV2, UIContext } from "@kit.ArkUI";
import { socket } from "@kit.NetworkKit";
import { util } from "@kit.ArkTS";
import { webview } from "@kit.ArkWeb";
import lazy { meow, meowLevel } from "../../../../catstypicalframework/utils/catsLogger";
import { meowManagedSettings } from "../../../userdata/settings/classes/meowManagedSettings";
import { getMySettings } from "../../../../components/settings";
import { meowTabsBunch } from "../../tabs/classes/meowTabsBunch";
import { getAllWindowIds } from "../../../system/windows/scripts/multiwindows";
import { meowVpnNode } from "./meowVpnNode";
import {
  fetchSubscription,
  meowVpnDirectBody,
  meowVpnNodeLite,
  meowVpnRouting,
  meowVpnSourceInfo,
  meowVpnSources,
  parseSubscription,
  routingFromSegmentIndex,
  routingOf,
  sourceBody,
} from "../scripts/subscriptions";
import { bareDomainOf, bypassRuleOf, parseDomainList } from "../scripts/domains";
import { meowVpnTunnel, MEOW_SOCKS_PORT } from "../scripts/meowVpnTunnel";
import { readArrayBuffer, saveHybrid } from "../../../../catstypicalframework/utils/storage";

// Settings indices, see defaultSettingsEntries.ets #92-#94, #103-#104
const VPN_SOURCE_INDEX = 92; // 'vpn_source'
const VPN_NODE_INDEX = 93; // 'vpn_node'
const VPN_ENABLED_INDEX = 94; // 'vpn_enabled'
const VPN_ROUTING_INDEX = 103; // 'vpn_routing'
const VPN_DIRECT_INDEX = 104; // 'vpn_direct_domains'
const VPN_AUTO_UPDATE_INDEX = 109; // 'vpn_auto_update'

// How often the active subscription is refreshed from its URL (24 hours).
const AUTO_UPDATE_INTERVAL_MS = 24 * 60 * 60 * 1000;

// How long a cached DNS answer stays good (4 hours).
const DNS_CACHE_TTL = 4 * 60 * 60 * 1000;

// Per-node probe budget.
const PROBE_TIMEOUT = 4000;

// Auto-routing: while the VPN is on, a background pass re-measures every node
// of the active source and switches to the fastest when the current one has
// gone dead or another node is clearly better.
const AUTO_ROUTE_INTERVAL_MS = 60 * 1000;
// A challenger must beat the current node by this much to trigger a switch.
const AUTO_ROUTE_MARGIN_MS = 80;

// restoreFromSettings may run before the settings file has been read
// (flows.onLoadContent does not await earlyOnWindowStageCreate). Poll until
// meowManagedSettings.ready flips, ~2.4 s of patience in total.
const RESTORE_RETRY_MS = 60;
const RESTORE_MAX_TRIES = 40;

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
  /**
   * How much traffic the proxy takes. Split is the default: the curated
   * domestic list stays direct, everything else goes through the node.
   */
  @Trace routing: meowVpnRouting = meowVpnRouting.SPLIT;
  /** True while a proxy apply or a probe pass is in flight (UI shows progress). */
  @Trace busy: boolean = false;
  /** The last error message, for the panel to display. Empty when fine. */
  @Trace error: string = '';
  /** How many bypass rules the current override carries, for the panel. */
  @Trace bypassCount: number = 0;

  // --- Internal caches, not observed ---

  /** sourceId -> parsed nodes. */
  private nodeCache: Map<string, meowVpnNode[]> = new Map();
  /** sourceId -> nodes refreshed from the network (override the inline body). */
  private refreshOverrides: Map<string, meowVpnNode[]> = new Map();
  /** True once the persisted refresh overrides have been loaded from disk. */
  private overridesLoaded: boolean = false;
  /** host -> DNS answer. */
  private dnsCache: Map<string, meowVpnDnsEntry> = new Map();
  /** nodeKey -> last measured latency. */
  private latencyCache: Map<string, number> = new Map();
  /** True once restoreFromSettings() ran; guards duplicate restore. */
  private restored: boolean = false;
  /**
   * Per-domain speed verdicts from the dynamic probe: domain -> 'direct' when
   * the local connection won, 'proxy' when the node won, '' while still
   * testing. Domains marked 'direct' are injected as bypass rules on top of
   * the curated list, so a domain that is faster locally never rides the
   * tunnel even though it is not in the static whitelist.
   */
  private speedVerdicts: Map<string, string> = new Map();
  /** Domains currently being probed, so we never double-probe. */
  private probingDomains: Set<string> = new Set();
  /** Handle of the pending auto-route tick (setTimeout id), -1 when idle. */
  private autoRouteTimer: number = -1;
  /** True while an auto-route pass is running, so ticks never overlap. */
  private autoRouteRunning: boolean = false;
  /** Handle of the pending subscription auto-update tick, -1 when idle. */
  private autoUpdateTimer: number = -1;
  /** True while a subscription auto-update pass is running. */
  private autoUpdateRunning: boolean = false;
  /** The local SOCKS5 bridge ArkWeb is pointed at (see meowVpnTunnel). */
  private tunnel: meowVpnTunnel = new meowVpnTunnel();

  // =====================================================================
  // Lifecycle
  // =====================================================================

  /**
   * Restores the persisted choice (source / node / enabled / routing) from
   * settings and re-applies the proxy. Safe to call multiple times; only the
   * first call does the work. Called from flows.onLoadContent, which may run
   * BEFORE the settings file has been read — see the retry below.
   */
  async restoreFromSettings(triesLeft: number = RESTORE_MAX_TRIES) {
    if (this.restored) {
      return;
    }
    const settings: meowManagedSettings = getMySettings();
    if (!settings.ready) {
      // The settings file is still being read. Reading now would only ever
      // return built-in defaults, so the split list / node choice would be
      // lost on every launch. Come back shortly instead.
      if (triesLeft <= 0) {
        meow('Settings never became ready; keeping the default VPN choice.',
          'meowVpnHost][restoreFromSettings', meowLevel.WARN);
        this.restored = true;
        return;
      }
      setTimeout((): void => {
        this.restoreFromSettings(triesLeft - 1);
      }, RESTORE_RETRY_MS);
      return;
    }
    this.restored = true;
    const src = `${settings.settingsData[VPN_SOURCE_INDEX].value ?? ''}`;
    const node = `${settings.settingsData[VPN_NODE_INDEX].value ?? ''}`;
    const on = settings.settingsData[VPN_ENABLED_INDEX].value as boolean;
    this.routing = routingOf(`${settings.settingsData[VPN_ROUTING_INDEX].value ?? ''}`);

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
    meow(`restoreFromSettings: source=[${sourceId}] node=[${node}] on=${on} routing=[${this.routing}]`,
      'meowVpnHost', meowLevel.WARN);
    this.activeSourceId = sourceId;
    // Apply any persisted network refresh before resolving nodes.
    const hostCtx: Context | undefined = UIContext.getLastFocusedUIContext()?.getHostContext();
    if (hostCtx) {
      await this.loadRefreshOverrides(hostCtx.filesDir);
    }
    this.nodes = this.ensureNodes(sourceId);
    this.enabled = on;
    if (on) {
      const target = this.findNodeByKey(node) ?? this.bestNodeOf(this.nodes);
      if (target) {
        this.activeNodeKey = this.nodeKey(target);
        this.markActive();
        this.applyProxy(target);
      }
      this.scheduleAutoRoute();
    }
    // Kick off the subscription auto-update loop (no-op when disabled).
    this.scheduleAutoUpdate();
  }

  // =====================================================================
  // Subscription auto-update
  // =====================================================================

  /**
   * Keeps the subscription auto-update loop alive. Called once after restore;
   * refreshes the ACTIVE source from its URL on launch and then every 24 h,
   * but only while the #109 switch is on. A no-op when already scheduled.
   */
  scheduleAutoUpdate() {
    if (this.autoUpdateTimer >= 0) {
      return;
    }
    const on = getMySettings().settingsData[VPN_AUTO_UPDATE_INDEX].value as boolean;
    if (!on) {
      return;
    }
    this.autoUpdateTick();
  }

  /**
   * Stops the auto-update loop.
   */
  stopAutoUpdate() {
    if (this.autoUpdateTimer >= 0) {
      clearTimeout(this.autoUpdateTimer);
      this.autoUpdateTimer = -1;
    }
  }

  /**
   * One tick: refresh the active source from its URL, then reschedule 24 h
   * later. Runs in the background and never blocks the VPN: a failure simply
   * keeps the inline body / previous override.
   */
  private autoUpdateTick() {
    this.autoUpdateTimer = -1;
    if (this.autoUpdateRunning) {
      return;
    }
    const on = getMySettings().settingsData[VPN_AUTO_UPDATE_INDEX].value as boolean;
    if (!on) {
      return;
    }
    const hostCtx: Context | undefined = UIContext.getLastFocusedUIContext()?.getHostContext();
    if (!hostCtx) {
      return;
    }
    this.autoUpdateRunning = true;
    const sourceId = this.activeSourceId;
    const info = this.sourceInfo(sourceId);
    if (info && info.refreshable) {
      this.refreshSource(sourceId, hostCtx.filesDir)
        .catch((e: Error): void => {
          meow(`autoUpdate: [${sourceId}] failed: ${e}`, 'meowVpnHost', meowLevel.WARN);
        })
        .finally((): void => {
          this.autoUpdateRunning = false;
          this.autoUpdateTimer = setTimeout((): void => {
            this.autoUpdateTick();
          }, AUTO_UPDATE_INTERVAL_MS);
        });
    } else {
      this.autoUpdateTimer = setTimeout((): void => {
        this.autoUpdateTick();
      }, AUTO_UPDATE_INTERVAL_MS);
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
   * Parses a source's inline body into nodes and caches them. A network
   * refresh override (see refreshSource) wins over the inline body.
   */
  ensureNodes(sourceId: string): meowVpnNode[] {
    const cached = this.nodeCache.get(sourceId);
    if (cached) {
      return cached;
    }
    const override = this.refreshOverrides.get(sourceId);
    if (override) {
      this.nodeCache.set(sourceId, override);
      meow(`ensureNodes: using refreshed nodes for [${sourceId}] (${override.length})`, 'meowVpnHost', meowLevel.WARN);
      return override;
    }
    const body = sourceBody(sourceId);
    const nodes: meowVpnNode[] = [];
    if (body) {
      for (const rec of parseSubscription(sourceId, body)) {
        nodes.push(meowVpnNode.fromRecord(rec.name, rec.server, rec.port, rec.type, rec.credential, rec.sni, rec.tls, rec.sourceId, rec.network ?? '', rec.wsPath ?? ''));
      }
    }
    this.nodeCache.set(sourceId, nodes);
    meow(`ensureNodes: parsed ${nodes.length} nodes from [${sourceId}]`, 'meowVpnHost', meowLevel.WARN);
    return nodes;
  }

  /**
   * Loads the persisted refresh overrides from filesDir/vpn-refresh.json.
   * Safe to call repeatedly; only the first call does any IO.
   *
   * @param filesDir The filesDir.
   */
  async loadRefreshOverrides(filesDir: string): Promise<void> {
    if (this.overridesLoaded) {
      return;
    }
    this.overridesLoaded = true;
    try {
      const buf = await readArrayBuffer(filesDir + '/vpn-refresh.json');
      if (!buf) {
        return;
      }
      const text = util.TextDecoder.create().decodeToString(new Uint8Array(buf));
      const parsed = JSON.parse(text) as Record<string, meowVpnNodeLite[]>;
      for (const sourceId of Object.keys(parsed)) {
        const recs = parsed[sourceId];
        if (!Array.isArray(recs) || recs.length === 0) {
          continue;
        }
        const nodes: meowVpnNode[] = [];
        for (const rec of recs) {
          nodes.push(meowVpnNode.fromRecord(rec.name, rec.server, rec.port, rec.type, rec.credential, rec.sni, rec.tls, rec.sourceId, rec.network ?? '', rec.wsPath ?? ''));
        }
        this.refreshOverrides.set(sourceId, nodes);
      }
      meow(`loadRefreshOverrides: loaded ${this.refreshOverrides.size} refreshed sources`, 'meowVpnHost', meowLevel.WARN);
    } catch (e) {
      meow(`loadRefreshOverrides failed: ${e}`, 'meowVpnHost', meowLevel.WARN);
    }
  }

  /**
   * Persists the current refresh overrides to filesDir/vpn-refresh.json.
   *
   * @param filesDir The filesDir.
   */
  private async saveRefreshOverrides(filesDir: string): Promise<void> {
    const out: Record<string, meowVpnNodeLite[]> = {};
    this.refreshOverrides.forEach((nodes: meowVpnNode[], sourceId: string): void => {
      const recs: meowVpnNodeLite[] = [];
      for (const n of nodes) {
        recs.push({
          name: n.name, type: n.type, server: n.server, port: n.port,
          credential: n.credential, sni: n.sni, tls: n.tls, sourceId: n.sourceId,
        });
      }
      out[sourceId] = recs;
    });
    try {
      await saveHybrid(filesDir + '/vpn-refresh.json', JSON.stringify(out), true);
    } catch (e) {
      meow(`saveRefreshOverrides failed: ${e}`, 'meowVpnHost', meowLevel.ERROR);
    }
  }

  /**
   * Refreshes a source from its URL: fetches the body, parses it (Base64 or
   * YAML), stores the result as an override, and re-applies if this source is
   * the active one. Returns the refreshed node count, or -1 on failure.
   *
   * @param sourceId The source to refresh.
   * @param filesDir The filesDir.
   */
  async refreshSource(sourceId: string, filesDir: string): Promise<number> {
    const info = this.sourceInfo(sourceId);
    if (!info || !info.refreshable) {
      meow(`refreshSource: [${sourceId}] not refreshable`, 'meowVpnHost', meowLevel.WARN);
      return -1;
    }
    this.busy = true;
    try {
      const recs = await fetchSubscription(sourceId, info.url);
      if (recs.length === 0) {
        meow(`refreshSource: [${sourceId}] returned 0 nodes, keeping inline body`, 'meowVpnHost', meowLevel.WARN);
        return -1;
      }
      const nodes: meowVpnNode[] = [];
      for (const rec of recs) {
        nodes.push(meowVpnNode.fromRecord(rec.name, rec.server, rec.port, rec.type, rec.credential, rec.sni, rec.tls, rec.sourceId, rec.network ?? '', rec.wsPath ?? ''));
      }
      this.refreshOverrides.set(sourceId, nodes);
      this.nodeCache.delete(sourceId);
      await this.saveRefreshOverrides(filesDir);
      meow(`refreshSource: [${sourceId}] refreshed to ${nodes.length} nodes`, 'meowVpnHost', meowLevel.WARN);
      if (sourceId === this.activeSourceId) {
        this.nodes = nodes;
        if (this.enabled) {
          const target = this.findNodeByKey(this.activeNodeKey) ?? this.bestNodeOf(nodes);
          if (target) {
            this.activeNodeKey = this.nodeKey(target);
            this.markActive();
            this.applyProxy(target);
          }
          this.scheduleAutoRoute();
        }
      }
      return nodes.length;
    } catch (e) {
      meow(`refreshSource: [${sourceId}] failed: ${e}`, 'meowVpnHost', meowLevel.ERROR);
      return -1;
    } finally {
      this.busy = false;
    }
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
      this.scheduleAutoRoute();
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
    this.scheduleAutoRoute();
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
    this.stopAutoRoute();
    this.tunnel.stop();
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
   *
   * Split tunneling happens through the bypass list: every domain that
   * should stay on the local connection is injected with `insertBypassRule`,
   * and ArkWeb connects those straight up while everything else goes through
   * the node. `enableReverseBypass(true)` flips that, used by the "only the
   * listed sites" idea (not exposed yet).
   */
  private async applyProxy(node: meowVpnNode) {
    this.busy = true;
    this.error = '';
    if (!node.ip) {
      node.ip = await this.resolveHost(node.server, node.port);
    }
    // Point ArkWeb at the LOCAL bridge, not the node's native port: the node
    // speaks its own protocol (anytls / ss / ...), while the bridge answers
    // SOCKS5 on 127.0.0.1 and forwards to the node. The rule is therefore
    // always the fixed local address.
    const rule = `socks://127.0.0.1:${MEOW_SOCKS_PORT}`;
    await this.tunnel.start(node);
    const config = new webview.ProxyConfig();
    if (this.routing === meowVpnRouting.NONE) {
      // The VPN is on but idle: keep the node picked, proxy nothing.
      config.bypassHostnamesWithoutPeriod();
      webview.ProxyController.applyProxyOverride(config, () => {
        meow(`applyProxy: override applied (routing=none, nothing proxied) for [${node.name}]`,
          'meowVpnHost', meowLevel.WARN);
        this.bypassCount = 0;
        this.busy = false;
        this.refreshOpenTabs();
      });
      this.releaseBusyGuard();
      return;
    }
    config.insertProxyRule(rule, webview.ProxySchemeFilter.MATCH_ALL_SCHEMES);
    config.bypassHostnamesWithoutPeriod();
    let injected = 0;
    // Loopback and the emulator's host gateway must never go through the node:
    // the node sits on the far side of the tunnel and cannot dial back into
    // the host (10.0.2.2) or itself (127.0.0.1). Domain bypass rules are
    // `*.domain` patterns and never match IP literals, so add them explicitly.
    for (const localHost of ['127.0.0.1', '10.0.2.2']) {
      try {
        config.insertBypassRule(localHost);
        injected++;
      } catch (e) {
        meow(`insertBypassRule(${localHost}) failed: ${e}`, 'meowVpnHost', meowLevel.WARN);
      }
    }
    if (this.routing === meowVpnRouting.SPLIT) {
      const domains = this.directDomains();
      // Dynamic verdicts: domains the live probe found faster locally than
      // through the node join the bypass list too.
      for (const domain of this.speedVerdicts.keys()) {
        if (this.speedVerdicts.get(domain) === 'direct' && !domains.includes(domain)) {
          domains.push(domain);
        }
      }
      for (const domain of domains) {
        const bypass = bypassRuleOf(domain);
        if (!bypass) {
          continue;
        }
        try {
          config.insertBypassRule(bypass);
          injected++;
        } catch (e) {
          // A single bad rule must not kill the whole override.
          meow(`insertBypassRule(${bypass}) failed: ${e}`, 'meowVpnHost', meowLevel.WARN);
        }
      }
    }
    webview.ProxyController.applyProxyOverride(config, () => {
      meow(`applyProxy: override applied for [${node.name}] (${rule}) routing=[${this.routing}] bypass=${injected}`,
        'meowVpnHost', meowLevel.WARN);
      this.bypassCount = injected;
      this.busy = false;
      this.refreshOpenTabs();
    });
    this.releaseBusyGuard();
  }

  /**
   * Releases the busy flag if the apply callback never lands. The override
   * can silently drop on a dead window, and a stuck spinner is worse than a
   * stale one.
   */
  private releaseBusyGuard() {
    setTimeout(() => {
      this.busy = false;
    }, 5000);
  }

  /**
   * The domains that stay on the local connection while the VPN is on: the
   * curated list plus whatever the user added (#104).
   *
   * @returns The bare domain list, de-duplicated.
   */
  directDomains(): string[] {
    const merged: string[] = [];
    const seen: Set<string> = new Set();
    for (const domain of parseDomainList(meowVpnDirectBody())) {
      if (!seen.has(domain)) {
        seen.add(domain);
        merged.push(domain);
      }
    }
    const extraRaw = getMySettings().settingsData[VPN_DIRECT_INDEX].value;
    const extra: string[] = Array.isArray(extraRaw) ? extraRaw as string[] : [];
    for (const raw of extra) {
      const domain = bareDomainOf(raw);
      if (domain && !seen.has(domain)) {
        seen.add(domain);
        merged.push(domain);
      }
    }
    return merged;
  }

  /**
   * Dynamic per-domain speed test. Called when a page navigation hits a host
   * that is neither in the curated whitelist nor already decided. We time a
   * direct TCP connect to the host and (when the VPN is live) a connect to
   * the active node, then keep the faster side as a verdict. A 'direct'
   * verdict makes the next applyProxy inject the host as a bypass rule, so
   * the domain stops riding the tunnel even though it was never whitelisted.
   *
   * @param host The bare host of the navigation, '' to skip.
   */
  probeDomainSpeed(host: string) {
    if (!host || !host.includes('.')) {
      return;
    }
    if (this.probingDomains.has(host)) {
      return;
    }
    const known = this.speedVerdicts.get(host);
    if (known === 'direct' || known === 'proxy') {
      return; // Already decided; trust it.
    }
    this.probingDomains.add(host);
    const node = this.enabled ? this.findNodeByKey(this.activeNodeKey) : undefined;
    const directMs = this.timeConnect(host, 443);
    const proxyMs = node ? this.timeConnect(node.ip || node.server, node.port) : Promise.resolve(-1);
    Promise.all([directMs, proxyMs]).then((res: number[]) => {
      const direct = res[0];
      const proxy = res[1];
      let verdict = 'direct';
      if (proxy >= 0 && (direct < 0 || proxy < direct)) {
        verdict = 'proxy';
      }
      this.speedVerdicts.set(host, verdict);
      this.probingDomains.delete(host);
      meow(`probeDomainSpeed(${host}): direct=${direct}ms proxy=${proxy}ms -> ${verdict}`,
        'meowVpnHost', meowLevel.WARN);
      // A domain that wins locally should stop using the tunnel right away.
      if (verdict === 'direct' && this.enabled && this.routing === meowVpnRouting.SPLIT) {
        const live = this.findNodeByKey(this.activeNodeKey);
        if (live) {
          this.applyProxy(live);
        }
      }
    }).catch((e: Error) => {
      this.probingDomains.delete(host);
      meow(`probeDomainSpeed(${host}) failed: ${e}`, 'meowVpnHost', meowLevel.WARN);
    });
  }

  /**
   * Times one TCP connect in milliseconds. -1 on failure / timeout.
   *
   * @param host Host to connect to.
   * @param port Port to connect to.
   * @returns The connect time, or -1.
   */
  private timeConnect(host: string, port: number): Promise<number> {
    const sock = socket.constructTCPSocketInstance();
    const start = Date.now();
    return sock.connect({ address: { address: host, port: port }, timeout: PROBE_TIMEOUT })
      .then(() => sock.close().then((): number => Date.now() - start))
      .catch((): number => {
        try {
          sock.close();
        } catch (e) {
          // Already closed.
        }
        return -1;
      });
  }

  /**
   * Changes the routing mode and re-applies whatever is live.
   *
   * @param mode The new mode.
   */
  setRouting(mode: meowVpnRouting) {
    if (this.routing === mode) {
      return;
    }
    this.routing = mode;
    this.writeSetting(VPN_ROUTING_INDEX, mode);
    meow(`setRouting: [${mode}]`, 'meowVpnHost', meowLevel.WARN);
    if (!this.enabled) {
      return; // Nothing is proxied yet; the choice lands on the next enable.
    }
    const node = this.findNodeByKey(this.activeNodeKey);
    if (node) {
      this.applyProxy(node);
    }
  }

  /**
   * Changes the routing mode from a segment-control index.
   *
   * @param index 0 = split, 1 = all, 2 = none.
   */
  setRoutingBySegment(index: number) {
    this.setRouting(routingFromSegmentIndex(index));
  }

  /**
   * Re-applies the override when the VPN is live. The panel edits the
   * user's direct-domain array (#104) in place, so it calls this after every
   * edit instead of the host mutating the array itself.
   */
  reapplyIfLive() {
    if (!this.enabled) {
      return;
    }
    const node = this.findNodeByKey(this.activeNodeKey);
    if (node) {
      this.applyProxy(node);
    }
  }

  /**
   * Re-navigates EVERY window's current tab so the pages actually go through
   * the new routing. The override only takes effect on the NEXT load, so
   * without this the user would have to hit reload manually.
   */
  private refreshOpenTabs() {
    for (const windowId of getAllWindowIds()) {
      try {
        const tabs = AppStorageV2.connect(meowTabsBunch, `meowTabsBunch_${windowId}`);
        tabs?.refreshCurrent();
      } catch (e) {
        meow(`refreshOpenTabs failed for [${windowId}]: ${e}`, 'meowVpnHost', meowLevel.WARN);
      }
    }
  }

  /**
   * Resolves a hostname to an IPv4 literal.
   * Order: in-memory cache -> system DNS. A failed lookup returns ''.
   */
  private async resolveHost(host: string, port: number = 443): Promise<string> {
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
      // Connect to the node's own port: port 9 (discard) is refused by most
      // hosts, which made every hostname resolution "fail".
      await sock.connect({ address: { address: host, port: port } });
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
      node.ip = await this.resolveHost(node.server, node.port);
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
      // TCP alone lies for vmess: the CF edge answers the handshake but the
      // WS upgrade 403s. Confirm the data path before trusting the node.
      if (node.type === 'vmess' && node.latency >= 0) {
        const alive = await this.tunnel.probeVmessData(node);
        if (!alive) {
          node.latency = -1;
        }
      }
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
  // Auto routing
  // =====================================================================

  /**
   * Keeps the auto-route loop alive while the VPN is on. Called after every
   * enable / restore; a no-op when already scheduled. The loop stops itself
   * when the VPN goes off.
   */
  scheduleAutoRoute() {
    if (this.autoRouteTimer >= 0) {
      return;
    }
    this.autoRouteTick();
  }

  /**
   * Stops the auto-route loop (called when the VPN is disabled).
   */
  stopAutoRoute() {
    if (this.autoRouteTimer >= 0) {
      clearTimeout(this.autoRouteTimer);
      this.autoRouteTimer = -1;
    }
  }

  /**
   * One tick: measure every node of the active source in parallel, then pick
   * the fastest. The current node keeps its seat unless it is dead or a
   * challenger beats it by the margin — that keeps the tunnel from hopping
   * around on tiny fluctuations.
   */
  private autoRouteTick() {
    this.autoRouteTimer = -1;
    if (!this.enabled || this.autoRouteRunning) {
      return;
    }
    this.autoRouteRunning = true;
    const current = this.findNodeByKey(this.activeNodeKey);
    const pass: Promise<void>[] = [];
    for (const n of this.nodes) {
      if (!n.usable) {
        continue;
      }
      pass.push(this.probeOne(n).catch((): void => {}));
    }
    Promise.all(pass).then((): void => {
      this.autoRouteRunning = false;
      if (!this.enabled) {
        return;
      }
      const best = this.bestNodeOf(this.nodes);
      if (!best) {
        return;
      }
      const bestKey = this.nodeKey(best);
      const currentLat = current ? (this.latencyCache.get(this.nodeKey(current)) ?? -1) : -1;
      const bestLat = this.latencyCache.get(bestKey) ?? -1;
      let shouldSwitch = false;
      if (!current) {
        shouldSwitch = true; // No active node at all: take the best.
      } else if (bestLat < 0) {
        shouldSwitch = false; // Every probe failed (flaky emulator): keep the seat.
      } else if (currentLat < 0) {
        shouldSwitch = true; // Current node is dead: replace it.
      } else if (bestLat < currentLat - AUTO_ROUTE_MARGIN_MS) {
        shouldSwitch = true; // Clear winner.
      }
      if (shouldSwitch && bestKey !== this.activeNodeKey) {
        meow(`autoRoute: switching ${this.activeNodeKey} -> ${bestKey} (${bestLat}ms vs ${currentLat}ms)`,
          'meowVpnHost', meowLevel.WARN);
        this.pickNode(bestKey);
      }
      // Keep the loop going.
      this.autoRouteTimer = setTimeout((): void => {
        this.autoRouteTick();
      }, AUTO_ROUTE_INTERVAL_MS);
    }).catch((): void => {
      this.autoRouteRunning = false;
      this.autoRouteTimer = setTimeout((): void => {
        this.autoRouteTick();
      }, AUTO_ROUTE_INTERVAL_MS);
    });
  }

  // =====================================================================
  // Settings
  // =====================================================================

  /**
   * Writes a setting entry (VPN quintet only) and persists.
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