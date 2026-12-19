import lazy { webview } from '@kit.ArkWeb';
import { AppStorageV2 } from '@kit.ArkUI';
import lazy { meow, meowLevel } from '../../../../catstypicalframework/utils/catsLogger';
import { meowTabsBunch } from '../classes/meowTabsBunch';
import { getAllWindowIds } from '../../../system/windows/scripts/multiwindows';
import { applyThirdPartyCookies } from './cookies';

/**
 * Incognito (private) mode.
 *
 * ArkWeb does NOT have a per-tab incognito switch: cookies, localStorage and
 * the HTTP cache are all engine-wide and shared by every Web component. So
 * "private" here means a *policy*, enforced at the points where a trace would
 * otherwise be written down:
 *
 *  - history       -> meowTabInfo.tryPunchHistoryWebState() bails out early.
 *  - web state     -> meowTabInfo.saveWebState() bails out early.
 *  - sniffed media -> meowTabInfo.addSniffedVideo() bails out early.
 *  - cookies       -> session cookies are wiped when the last private tab goes.
 *  - web storage   -> same.
 *
 * This file owns the cookie / storage half of that policy.
 */

/**
 * Counts the private tabs currently open in ANY window.
 *
 * Cookies are engine-wide, so the restore-the-policy decision must look at the
 * whole app, not just the window that happens to be closing a tab.
 * @returns The number of incognito tabs alive right now.
 */
export function countIncognitoTabs(): number {
  let n = 0;
  for (const wId of getAllWindowIds()) {
    const bunch = AppStorageV2.connect<meowTabsBunch>(meowTabsBunch, `meowTabsBunch_${wId}`);
    if (!bunch) continue;
    for (const tab of bunch.tabs) {
      if (tab.isIncognito) n++;
    }
  }
  return n;
}

/**
 * Wipes the traces a private browsing session leaves in the web engine.
 *
 * Call this once the last incognito tab is gone. Persistent cookies and
 * localStorage written by the private pages are dropped (they were never meant
 * to survive), and the third-party cookie policy of the app is restored from
 * settings.
 */
export function scrubIncognitoTraces() {
  // Third-party cookie policy back to whatever the user configured.
  applyThirdPartyCookies();

  try {
    // Session cookies (no Max-Age / Expires) are the real "private" trace.
    webview.WebCookieManager.clearSessionCookieSync();
  } catch (e) {
    meow(`clearSessionCookieSync() failed: ${e}`, 'incognito][scrubIncognitoTraces', meowLevel.ERROR);
  }

  try {
    // HTML5 storage written while private. deleteAllData(true) targets the
    // incognito storage partition when the kernel maintains one.
    webview.WebStorage.deleteAllData(true);
  } catch (e) {
    meow(`WebStorage.deleteAllData(true) failed: ${e}`, 'incognito][scrubIncognitoTraces', meowLevel.ERROR);
  }

  meow(`Scrubbed incognito traces: session cookies + web storage cleared.`, 'incognito][scrubIncognitoTraces', meowLevel.WARN);
}

/**
 * Disables third-party cookies for a private session. Safe to call repeatedly.
 */
export function enterIncognitoCookies() {
  try {
    webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(false);
  } catch (e) {
    meow(`putAcceptThirdPartyCookieEnabled(false) failed: ${e}`, 'incognito][enterIncognitoCookies', meowLevel.ERROR);
  }
}

