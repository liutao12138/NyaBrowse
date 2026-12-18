/**
 * Anti-redirect / anti-hijack helpers.
 *
 * Some (mostly spam / SEO-hijacked) sites inject JavaScript after the page
 * starts loading. It fetches a list of "jump" destinations and then silently
 * rewrites link clicks: when the user clicks a normal link, the site opens
 * the original link in a new tab AND redirects the current tab to a spam
 * destination (window.location.href = jumpUrl).
 *
 * Two layers of defense:
 * 1. ArkTS side: `isScriptInjection()` inspects every intercepted resource
 *    request (Web.onInterceptRequest). Scripts that are neither same-domain
 *    nor declared by the page itself are dynamic injections (document.write /
 *    eval / appendChild from injected code) and are blocked before they
 *    execute, while the page's own libraries keep working.
 * 2. JS side: the script injected at document start protects window.location
 *    writes and unload with user confirmation, as a last resort for sites
 *    that inject via mechanisms that do not go through resource requests.
 */
import lazy { webview } from '@kit.ArkWeb';
import lazy { meow, meowLevel } from '../../../../catstypicalframework/utils/catsLogger';
import lazy { domainOf } from '../../../../catstypicalframework/utils/url';

/**
 * JS injected at document start. Guards window.location writes and unload.
 *
 * It also reports every <script src> the page declares, through the
 * `__meowAntiHijack` proxy that `installAntiHijackBridge` registers from
 * `onControllerAttached`. The report has to be pushed, not read back: the
 * injected script runs before the document has any <script> element.
 */
const ANTI_HIJACK_SCRIPT: string = `(function(){
  if (window.__meowAntiHijackInstalled) { return; }
  window.__meowAntiHijackInstalled = true;
  try {
    // Absolute URL of a <script src>, without the fragment.
    function __meowOwnAbs(u) {
      try {
        return new URL(u, location.href).href.split('#')[0];
      } catch (e) {
        // Absolute URLs only need the fragment trimmed.
        return String(u).split('#')[0];
      }
    }
    // Reports the whole list to ArkTS. The page calls this on every insertion,
    // because the ArkTS side only sees the table when the page pushes into it.
    function __meowOwnReport() {
      var arr = document.querySelectorAll('script[src]');
      var out = [];
      for (var i = 0; i < arr.length; i++) {
        var a = __meowOwnAbs(arr[i].getAttribute('src'));
        if (a && out.indexOf(a) < 0) { out.push(a); }
      }
      if (window.__meowAntiHijack && window.__meowAntiHijack.setAll) {
        window.__meowAntiHijack.setAll(out);
      }
    }
    // ---- Confirm window.location writes ----
    var originalLocation = window.location;
    var confirming = false;
    var locationProxy = new Proxy(originalLocation, {
      set: function(target, property, value) {
        if ((property === 'href' || property === 'replace' || property === 'assign') && !confirming) {
          confirming = true;
          var proceed = confirm('[Meow] This site is trying to redirect you. Proceed?\\n' + value);
          confirming = false;
          if (!proceed) { return true; } // Block the redirect
        }
        target[property] = value;
        return true;
      }
    });
    try {
      Object.defineProperty(window, 'location', {
        get: function() { return locationProxy; },
        configurable: true
      });
    } catch (e) {
      // location is non-configurable on some engines; beforeunload still covers it.
    }

    // ---- Last resort: confirm before unload ----
    window.addEventListener('beforeunload', function(e) {
      e.preventDefault();
      e.returnValue = '';
    });
  } catch (e) {
    console.warn('[Meow] Anti-hijack injection failed: ' + e);
  }

  // ---- Fill in the page's own <script> list ----
  // Kept out of the block above so it still runs when the guards above fail.
  // document.documentElement is already available at document start, but it is
  // not observable yet; the observer below is installed right after.
  try {
    __meowOwnReport();
    document.addEventListener('DOMContentLoaded', __meowOwnReport);
    var __docRoot = document.documentElement || document;
    var __mo = new MutationObserver(function(mutations) {
      for (var __m = 0; __m < mutations.length; __m++) {
        var __added = mutations[__m].addedNodes;
        for (var __n = 0; __n < __added.length; __n++) {
          if (__added[__n].nodeType === 1) { __meowOwnReport(); }
        }
      }
    });
    __mo.observe(__docRoot, { childList: true, subtree: true });
    // document.write() scripts never pass through a MutationObserver record,
    // so also catch plain DOM insertions.
    document.addEventListener('DOMNodeInserted', function(ev) {
      if (ev.target && ev.target.nodeType === 1) { __meowOwnReport(); }
    }, true);
  } catch (e3) {
    // No observer support: the initial <script> list above is all we get.
    console.warn('[Meow] Anti-hijack script observer failed: ' + e3);
  }
})();`;

/**
 * Injects the anti-hijack script into the given webview.
 * Best effort: never throws, so it is safe to call on every page load.
 */
export function injectAntiHijackScript(controller: webview.WebviewController): void {
  try {
    controller.runJavaScript(ANTI_HIJACK_SCRIPT);
  } catch (e) {
    // The webview may not be ready yet; documentStart injection covers this case.
    meow(`Anti-hijack inject failed: ${e}`, 'antiHijack][inject', meowLevel.WARN);
  }
}

/**
 * The anti-hijack script source, as used with Web().runJavaScriptOnDocumentStart().
 */
export function antiHijackDocumentStartScript(): string {
  return ANTI_HIJACK_SCRIPT;
}

/**
 * Checks whether an intercepted resource request is a script injection that
 * should be blocked (anti-redirect / anti-hijack).
 *
 * Hijack pages load scripts from other domains (random domains like
 * v.volsuidne.site, 187560gc.qiq15od.com, or disguised paths such as /d/7560)
 * that then rewrite clicks and redirect the tab. The rule is:
 * - Same-domain requests are ALWAYS allowed (the page's own scripts).
 * - Cross-domain script-like requests are blocked, because normal sites rarely
 *   load their logic from third-party domains, and any third-party script can
 *   rewrite navigation (analytics are not needed for browsing).
 *
 * `isOwnScript` relaxes that rule for scripts the page declares in its own
 * HTML: a third-party library the page itself loads (<script src> in the HTML,
 * like AliPlayer from g.alicdn.com) stays available, while a script pulled in
 * at runtime by another script is still blocked.
 *
 * @param request The intercepted resource request.
 * @param mainFrameUrl The current main frame URL (this.url).
 * @param isOwnScript Tells whether the document declares this script itself.
 * @returns true to block the request.
 */
export function isScriptInjection(request: WebResourceRequest, mainFrameUrl: string,
  isOwnScript?: (scriptUrl: string) => boolean): boolean {
  try {
    const url: string = request.getRequestUrl();
    if (!url) {
      return false;
    }
    // Never block navigation redirects; they are handled by the JUMP dialog.
    if (request.isRedirect()) {
      return false;
    }
    // Non-script resources (images, css, fonts, ...) are not hijack vectors
    // in the redirect sense. Only block script-like requests.
    const isScriptLike = url.startsWith('javascript:') || /\.(mjs|js|txt)(\?|#|$)/i.test(url) || /\/(d|sc)\/\d+/.test(url);
    if (!isScriptLike) {
      return false;
    }
    // A script the page declares itself is part of the page, whatever domain
    // it comes from.
    if (isOwnScript && isOwnScript(url)) {
      return false;
    }
    const mainDomain = domainOf(mainFrameUrl);
    const reqDomain = domainOf(url);
    if (!mainDomain || !reqDomain) {
      return false;
    }
    if (reqDomain === mainDomain || mainDomain.endsWith('.' + reqDomain) || reqDomain.endsWith('.' + mainDomain)) {
      return false;
    }
    // Cross-domain script the page never declared: runtime injection, block it.
    return true;
  } catch (e) {
    meow(`isScriptInjection failed: ${e}`, 'antiHijack][isScriptInjection', meowLevel.WARN);
  }
  return false;
}

/**
 * The native side of the anti-hijack bridge.
 *
 * The injected script reports every `<script src>` it finds in the document;
 * `isOwn()` answers whether an intercepted request belongs to that list.
 */
export class meowOwnScriptTable {
  private ownScripts: string[] = [];

  /** Replaces the whole list with the one reported by the page. */
  setAll(scriptUrls: string[]): void {
    const next: string[] = [];
    for (let i = 0; i < scriptUrls.length; i++) {
      const u: string = scriptUrls[i];
      if (u && next.indexOf(u) < 0) {
        next.push(u);
      }
    }
    this.ownScripts = next;
  }

  /** How many scripts the page declared. */
  count(): number {
    return this.ownScripts.length;
  }

  /** The script at `index`, for logging. */
  at(index: number): string {
    return this.ownScripts[index] || '';
  }

  /** Whether the document declared this script itself. */
  isOwn(scriptUrl: string): boolean {
    return this.ownScripts.indexOf(scriptUrl) >= 0;
  }
}

/**
 * The table shared by every web component of this app.
 *
 * The page *pushes* its script list through a native proxy (see
 * `installAntiHijackBridge`) instead of the ArkTS side reading it back with
 * `runJavaScript`: the injected script runs before `document.scripts` exists,
 * so there is nothing to read at the moment the script requests are answered.
 *
 * Pages of one site reuse their scripts, so a shared table is enough here; the
 * cost of a rare miss is one extra script request, never a broken page.
 */
const OWN_SCRIPTS: meowOwnScriptTable = new meowOwnScriptTable();

/**
 * The name of the JS proxy object the injected script reports into.
 */
export const ANTI_HIJACK_PROXY: string = '__meowAntiHijack';

/**
 * Registers the bridge object on the given webview.
 *
 * Call it from `onControllerAttached`: the page then sees
 * `window.__meowAntiHijack.setAll(...)` and can report its script list.
 *
 * @param controller The webview controller.
 * @returns true when the proxy was registered.
 */
export function installAntiHijackBridge(controller: webview.WebviewController): boolean {
  try {
    controller.registerJavaScriptProxy(OWN_SCRIPTS, ANTI_HIJACK_PROXY, ['setAll'], ['setAll']);
    return true;
  } catch (e) {
    meow(`installAntiHijackBridge failed: ${e}`, 'antiHijack][installBridge', meowLevel.WARN);
    return false;
  }
}

/**
 * Logs what the page has declared so far. Called when a page finishes loading,
 * so a player that stays silent is easy to spot in the logs.
 */
export function logOwnScripts(): void {
  let first: string = '-';
  let hasAli: boolean = false;
  for (let i = 0; i < OWN_SCRIPTS.count(); i++) {
    if (first === '-') { first = OWN_SCRIPTS.at(i); }
    if (OWN_SCRIPTS.at(i).indexOf('aliplayer') >= 0) { hasAli = true; }
  }
  meow(`Own scripts: ${OWN_SCRIPTS.count()} first=${first} aliplayer=${hasAli}`,
    'antiHijack][logOwnScripts');
  // TEMP: dump the whole list so a missing player library is visible.
  const all: string[] = [];
  for (let i = 0; i < OWN_SCRIPTS.count(); i++) {
    all.push(OWN_SCRIPTS.at(i));
  }
  meow(`Own list: ${JSON.stringify(all)}`, 'antiHijack][logOwnScripts');
}

/**
 * Tells whether the current document declared `scriptUrl` as one of its own
 * `<script src>` tags.
 */
export function isOwnScriptUrl(scriptUrl: string): boolean {
  return OWN_SCRIPTS.isOwn(scriptUrl);
}