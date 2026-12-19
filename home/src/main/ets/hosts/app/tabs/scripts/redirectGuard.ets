/**
 * Abnormal-redirect guard.
 *
 * Some sites keep chaining navigations: a redirect A → B → C → D ... within a
 * short period of time. When that chain goes on forever (or reaches a URL the
 * browser cannot display - mailto:, intent:, itms-apps:, ...), the tab bounces
 * away from every page the user wanted to read.
 *
 * Two rules, both decided in `meowTabInfo.requestLoad`:
 * 1. **Loop / chain guard**: if the same URL is requested repeatedly within a
 *    short window (e.g. a meta-refresh loop A → B → A), or the chain of
 *    navigations has grown longer than `MAX_CHAIN_LENGTH` within
 *    `CHAIN_WINDOW_MS`, the current request is blocked instead of loading.
 * 2. **External jump**: a request whose scheme is not viewable (mailto:,
 *    intent:, itms-apps:, ...) is never loaded in this tab - the user is
 *    asked (JUMP dialog) whether to open it outside the browser instead.
 */
import lazy { domainOf } from '../../../../catstypicalframework/utils/url';

/** How long a navigation chain stays relevant. */
const CHAIN_WINDOW_MS: number = 12000;
/** How many navigations within the window count as an endless chain. */
const MAX_CHAIN_LENGTH: number = 6;
/** How long a repeated URL (same page requested again) must be spaced out. */
const LOOP_WINDOW_MS: number = 3000;
/** How many URLs a chain record keeps (enough for a loop check). */
const CHAIN_HISTORY_CAP: number = 10;

/**
 * One navigation recorded on the chain.
 */
export class meowRedirectEntry {
  url: string;
  at: number;

  constructor(url: string, at: number) {
    this.url = url;
    this.at = at;
  }
}

/**
 * The redirect chain of one tab, pruned on every read.
 */
export class meowRedirectChain {
  entries: meowRedirectEntry[] = [];

  /** Drops entries older than `windowMs`. */
  prune(windowMs: number) {
    const now = Date.now();
    this.entries = this.entries.filter((e) => now - e.at <= windowMs);
  }

  /** Records a navigation. Returns the pruned chain length. */
  push(url: string): number {
    this.prune(CHAIN_WINDOW_MS);
    this.entries.push(new meowRedirectEntry(url, Date.now()));
    if (this.entries.length > CHAIN_HISTORY_CAP) {
      this.entries = this.entries.slice(this.entries.length - CHAIN_HISTORY_CAP);
    }
    return this.entries.length;
  }

  /** Whether this URL already appeared within `windowMs`. */
  hasRepeat(url: string, windowMs: number): boolean {
    const now = Date.now();
    for (const e of this.entries) {
      if (now - e.at <= windowMs && e.url === url) {
        return true;
      }
    }
    return false;
  }

  /** The URLs in the chain, oldest first. */
  urls(): string[] {
    return this.entries.map((e) => e.url);
  }
}

/**
 * One record per tab. Call `redirectGuardClear()` when a tab is closed or
 * starts a brand new user-driven navigation, otherwise the map grows forever.
 */
const CHAINS: Map<meowTabInfoKey, meowRedirectChain> = new Map();

type meowTabInfoKey = object; // Structural key: any object holding a chain.

/**
 * Gets (or creates) the chain of a tab.
 */
export function redirectChainOf(key: object): meowRedirectChain {
  let chain = CHAINS.get(key);
  if (!chain) {
    chain = new meowRedirectChain();
    CHAINS.set(key, chain);
  }
  return chain;
}

/**
 * Clears the chain of a tab. Called on tab close and on user-initiated
 * navigation (a fresh start for the guard).
 */
export function redirectGuardClear(key: object): void {
  CHAINS.delete(key);
}

/**
 * Records the navigation and answers whether it is an abnormal one.
 *
 * @param key The tab-like object that owns the chain.
 * @param url The URL about to be loaded.
 * @returns An abnormal-redirect verdict:
 *  - 'none': normal navigation.
 *  - 'repeat': this URL (same page) was requested again within LOOP_WINDOW_MS.
 *  - 'chain': the chain of navigations is longer than MAX_CHAIN_LENGTH.
 */
export function redirectGuardVerdict(key: object, url: string): string {
  const chain = redirectChainOf(key);
  chain.prune(CHAIN_WINDOW_MS);
  if (chain.hasRepeat(url, LOOP_WINDOW_MS)) {
    return 'repeat';
  }
  chain.push(url);
  if (chain.entries.length > MAX_CHAIN_LENGTH) {
    return 'chain';
  }
  return 'none';
}

/**
 * Whether a request URL looks like a full page (http/https). Used to decide
 * whether the chain guard applies at all (only full pages are recorded).
 */
export function isFullPageUrl(inputUrl: string): boolean {
  return inputUrl.startsWith('http://') || inputUrl.startsWith('https://');
}

/**
 * A human-readable description of a chain, for the logs.
 */
export function describeRedirectChain(chain: meowRedirectChain): string {
  const urls = chain.urls();
  const domains: string[] = [];
  for (const u of urls) {
    const d = domainOf(u);
    if (d && (domains.length === 0 || domains[domains.length - 1] !== d)) {
      domains.push(d);
    }
  }
  return `${urls.length} navigations: ${domains.join(' → ')}`;
}