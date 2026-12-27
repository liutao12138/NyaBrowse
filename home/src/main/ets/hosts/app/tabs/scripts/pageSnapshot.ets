/**
 * Whole-page screenshot filename helper.
 *
 * The snapshot itself is taken by meowTabInfo.captureWholePage (ArkWeb
 * webPageSnapshot); this file only owns the deterministic part - turning the
 * page title + URL into a legal file name - so it can be unit-tested without
 * any system API.
 */
import { domainOf } from '../../../../catstypicalframework/utils/url';
import { makeFilenameLegal } from '../../../../catstypicalframework/utils/storage';

/** Maximum length of the title part before the host. */
const TITLE_MAX: number = 40;

/**
 * Builds the file name for a whole-page snapshot:
 * `<title> - <host> - <yyyyMMdd_HHmmss>.png`.
 *
 * When the title is empty (or missing) the host alone is used; when the host
 * is also missing the name falls back to `screenshot`.
 *
 * @param title The page title (may be undefined / empty).
 * @param url The page URL (may be undefined / empty).
 * @param at The capture timestamp in milliseconds (defaults to Date.now()).
 * @returns A legal file name ending in `.png`.
 */
export function snapshotFileName(title: string | undefined, url: string | undefined, at: number = Date.now()): string {
  const host = domainOf(url || '');
  const cleanTitle = (title || '').trim().replace(/[\\/:*?"<>|\r\n\t]+/g, ' ').replace(/\s+/g, ' ').trim();
  let base = '';
  if (cleanTitle.length > 0) {
    base = cleanTitle.length > TITLE_MAX ? cleanTitle.substring(0, TITLE_MAX) : cleanTitle;
    if (host) {
      base += ` - ${host}`;
    }
  } else if (host) {
    base = host;
  } else {
    base = 'screenshot';
  }
  const stamp = timestampStamp(at);
  return makeFilenameLegal(`${base} - ${stamp}.png`);
}

/**
 * Formats a millisecond timestamp as `yyyyMMdd_HHmmss` (local time).
 */
function timestampStamp(at: number): string {
  const d = new Date(at);
  const pad = (n: number): string => n < 10 ? `0${n}` : `${n}`;
  return `${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}_${pad(d.getHours())}${pad(d.getMinutes())}${pad(d.getSeconds())}`;
}