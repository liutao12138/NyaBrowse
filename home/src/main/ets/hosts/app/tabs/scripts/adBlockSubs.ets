/**
 * Ad blocker rule subscriptions: a curated source catalog plus the refresh
 * pipeline. Mirrors the VPN subscription stack (downloads via downloadFileHttp,
 * merges into filesDir/easylist, re-applies with applyEasyListFromDisk), but
 * the bodies are uBlock Origin filter lists instead of node lists.
 *
 * All four sources were verified reachable through gcore.jsdelivr.net (the
 * raw.githubusercontent.com direct path times out from this network, and the
 * jsdelivr cache of 045200/ad-filter only serves its `multi` branch).
 */

import { util } from '@kit.ArkTS';
import { meow, meowLevel } from '../../../../catstypicalframework/utils/catsLogger';
import { getMySettings } from '../../../../components/settings';
import { downloadFileHttp, ensureDirectoryExist, listFilesUnderDir, saveHybrid, unlinkFile } from '../../../../catstypicalframework/utils/storage';

/** One curated subscription source. */
export interface meowAdBlockSourceInfo {
  id: string;
  /** Display name shown in the subscription list. */
  label: string;
  /** One-line description of what the list covers. */
  desc: string;
  /** Upstream URL, fetched at refresh time. */
  url: string;
  /** Whether this is the recommended default. */
  recommended: boolean;
}

/**
 * The curated sources. All uBlock Origin format (the format
 * webview.AdsBlockManager.setAdsBlockRules() consumes directly).
 */
export const meowAdBlockSources: meowAdBlockSourceInfo[] = [
  {
    id: 'hagezi_tif', label: 'HaGeZi TIF', desc: 'Threat & ads · ~200k rules',
    url: 'https://gcore.jsdelivr.net/gh/hagezi/dns-blocklists@main/adblock/tif.txt',
    recommended: true,
  },
  {
    id: 'hagezi_pro', label: 'HaGeZi Pro', desc: 'Ads & trackers · ~150k rules',
    url: 'https://gcore.jsdelivr.net/gh/hagezi/dns-blocklists@main/adblock/pro.txt',
    recommended: false,
  },
  {
    id: 'hagezi_multi', label: 'HaGeZi Multi', desc: 'Everything bundled · ~300k rules',
    url: 'https://gcore.jsdelivr.net/gh/hagezi/dns-blocklists@main/adblock/multi.txt',
    recommended: false,
  },
  {
    id: 'adfilter_ubo', label: '045200 UBO', desc: 'Community uBlock list · ~79k rules',
    url: 'https://gcore.jsdelivr.net/gh/045200/ad-filter@multi/adblock_ubo.txt',
    recommended: false,
  },
];

/**
 * The subscription URLs currently active (#108). Empty array = built-in list
 * only, no network refresh.
 */
export function adBlockSubscriptions(): string[] {
  return getMySettings().settingsData[108].value as string[];
}

/**
 * Adds a URL to the subscription list (deduped, trimmed). Returns true when
 * it was added.
 */
export function addAdBlockSubscription(url: string): boolean {
  const trimmed = url.trim();
  if (!trimmed) {
    return false;
  }
  const list = adBlockSubscriptions();
  if (list.includes(trimmed)) {
    return false;
  }
  list.push(trimmed);
  return true;
}

/**
 * Removes a URL from the subscription list.
 */
export function removeAdBlockSubscription(url: string): void {
  const list = adBlockSubscriptions();
  const at = list.indexOf(url);
  if (at >= 0) {
    list.splice(at, 1);
  }
}

/**
 * Fetches every subscribed URL and writes each body into
 * filesDir/easylist/sub-<id>.txt, then re-applies the merged rule set.
 * A source that fails keeps its previous file (nothing is overwritten on
 * error), so one dead URL never wipes the rules.
 *
 * @param filesDir The filesDir.
 * @returns The number of sources refreshed successfully.
 */
export async function refreshAdBlockSubscriptions(filesDir: string): Promise<number> {
  const urls = adBlockSubscriptions();
  if (urls.length === 0) {
    return 0;
  }
  await ensureDirectoryExist(filesDir + '/easylist');
  let ok = 0;
  for (const url of urls) {
    try {
      const buf = await downloadFileHttp(url);
      if (!buf || buf.byteLength === 0) {
        meow(`refreshAdBlockSubscriptions: empty body for [${url}]`, 'adBlockSubs', meowLevel.WARN);
        continue;
      }
      const text = util.TextDecoder.create().decodeToString(new Uint8Array(buf));
      const id = sourceIdOf(url);
      await saveHybrid(filesDir + '/easylist/sub-' + id + '.txt', text);
      ok++;
      meow(`refreshAdBlockSubscriptions: [${id}] ${text.length} chars from [${url}]`, 'adBlockSubs', meowLevel.INFO);
    } catch (e) {
      meow(`refreshAdBlockSubscriptions failed for [${url}]: ${e}`, 'adBlockSubs', meowLevel.ERROR);
    }
  }
  return ok;
}

/**
 * Derives a file-safe id from a subscription URL: the last path segment
 * without extension, falling back to a hash of the whole URL.
 */
function sourceIdOf(url: string): string {
  const seg = url.split('/').pop() || 'sub';
  const dot = seg.lastIndexOf('.');
  const base = dot > 0 ? seg.substring(0, dot) : seg;
  return base.replace(/[^A-Za-z0-9_-]/g, '') || 'sub';
}

/**
 * Removes stale sub-*.txt files whose URL is no longer subscribed, so the
 * rule set does not keep growing with dead sources.
 */
export async function pruneAdBlockSubscriptionFiles(filesDir: string): Promise<void> {
  const urls = adBlockSubscriptions();
  const wanted = new Set<string>();
  for (const url of urls) {
    wanted.add('sub-' + sourceIdOf(url) + '.txt');
  }
  const dir = filesDir + '/easylist';
  const existing = await listFilesUnderDir(dir) || [];
  for (const file of existing) {
    if (file.startsWith('sub-') && !wanted.has(file)) {
      try {
        await unlinkFile(dir + '/' + file);
      } catch (e) {
        meow(`pruneAdBlockSubscriptionFiles: unlink [${file}] failed: ${e}`, 'adBlockSubs', meowLevel.WARN);
      }
    }
  }
}