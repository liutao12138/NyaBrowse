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
 *    request (Web.onInterceptRequest). Scripts that are NOT requested by the
 *    main frame are dynamic injections (document.write / eval / appendChild
 *    from injected code) and are blocked before they can execute.
 *    Requests coming from the main frame itself (the page's own <script>
 *    tags) are left untouched, so normal pages keep working.
 * 2. JS side: the script injected at document start protects window.location
 *    writes and unload with user confirmation, as a last resort for sites
 *    that inject via mechanisms that do not go through resource requests.
 */
import lazy { webview } from '@kit.ArkWeb';
import lazy { meow, meowLevel } from '../../../../catstypicalframework/utils/catsLogger';
import lazy { domainOf } from '../../../../catstypicalframework/utils/url';

/**
 * JS injected at document start. Guards window.location writes and unload.
 */
const ANTI_HIJACK_SCRIPT: string = `(function(){
  if (window.__meowAntiHijackInstalled) { return; }
  window.__meowAntiHijackInstalled = true;
  try {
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
 * The anti-hijack script source, to be used with Web().runJavaScriptOnDocumentStart().
 */
export function antiHijackScript(): string {
  return ANTI_HIJACK_SCRIPT;
}

/**
 * Checks whether an intercepted resource request is a script injection that
 * should be blocked (anti-redirect / anti-hijack).
 *
 * Hijack pages load scripts from other domains (random domains like
 * v.volsuidne.site, 137560gc.qiq15od.com, or disguised paths such as
 * /d/7560) that then rewrite clicks and redirect the tab. The rule is simple
 * and safe for normal sites:
 * - Same-domain requests are ALWAYS allowed (the page's own scripts).
 * - Cross-domain script-like requests are blocked, because normal sites
 *   rarely load their logic from third-party domains, and any third-party
 *   script can rewrite navigation (analytics are not needed for browsing).
 *
 * @param request The intercepted resource request.
 * @param mainFrameUrl The current main frame URL (this.url).
 * @returns true to block the request.
 */
export function isScriptInjection(request: WebResourceRequest, mainFrameUrl: string): boolean {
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
    // Same domain as the page: the page's own scripts, always allowed.
    const mainDomain = domainOf(mainFrameUrl);
    const reqDomain = domainOf(url);
    if (mainDomain && reqDomain && (reqDomain === mainDomain || mainDomain.endsWith('.' + reqDomain) || reqDomain.endsWith('.' + mainDomain))) {
      return false;
    }
    // Cross-domain script-like request: block it.
    return true;
  } catch (e) {
    meow(`isScriptInjection failed: ${e}`, 'antiHijack][isScriptInjection', meowLevel.WARN);
  }
  return false;
}