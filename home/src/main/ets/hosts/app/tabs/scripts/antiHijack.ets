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
  // Capture page errors (a library that downloads but throws mid-eval,
  // e.g. AliPlayer, leaves window.Aliplayer undefined with no other trace).
  try {
    window.__meowErrors = [];
    window.addEventListener('error', function(e) {
      try {
        if (window.__meowErrors.length < 20) {
          var fn = (e.filename || '');
          window.__meowErrors.push((e.message || 'unknown') + ' @' + (e.lineno || 0) + ':' + (e.colno || 0) + ' ' + fn.split('/').slice(-1)[0]);
        }
      } catch (e0) { /* ignore */ }
    }, true);
  } catch (e0) { /* ignore */ }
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
    // domReady marks the DOMContentLoaded report: only then is every static
    // <script> tag parsed, so only then may undeclared cross-domain scripts
    // be treated as injections (a script tag fetches before the observer
    // that would report it runs, so blocking earlier loses the race).
    function __meowOwnReport(domReady) {
      var arr = document.querySelectorAll('script[src]');
      var out = [];
      for (var i = 0; i < arr.length; i++) {
        var a = __meowOwnAbs(arr[i].getAttribute('src'));
        if (a && out.indexOf(a) < 0) { out.push(a); }
      }
      // A nested iframe belongs to this frame's tree: walk it and merge its
      // declarations into ours, so the main frame pushes the union and the
      // iframe's own libraries (AliPlayer!) reach the table before the
      // iframe's script requests are answered.
      try {
        var fr = document.querySelectorAll('iframe');
        for (var f = 0; f < fr.length; f++) {
          try {
            var d = fr[f].contentDocument;
            if (!d) { continue; }
            var fr2 = d.querySelectorAll('script[src]');
            for (var g = 0; g < fr2.length; g++) {
              var b = __meowOwnAbs(fr2[g].getAttribute('src'));
              if (b && out.indexOf(b) < 0) { out.push(b); }
            }
          } catch (e2) { /* cross-origin iframe: its own report covers it */ }
        }
      } catch (e1) { /* no iframe to merge */ }
      if (window.__meowAntiHijack && window.__meowAntiHijack.setAll) {
        window.__meowAntiHijack.setAll(out, !!domReady);
      }
      __meowAliWatch();
    }
    // Watch the AliPlayer library tag: a full download that leaves
    // window.Aliplayer undefined means the tag was answered empty or the
    // script threw during eval. Record which, once, per tag.
    function __meowAliWatch() {
      try {
        var tags = document.querySelectorAll('script[src*="aliplayer"]');
        for (var i = 0; i < tags.length; i++) {
          if (tags[i].__meowAliWatched) { continue; }
          tags[i].__meowAliWatched = true;
          window.__meowAliState = 'seen:Aliplayer=' + (typeof window.Aliplayer) +
            ',perf=' + performance.getEntriesByName(tags[i].getAttribute('src')).length;
          tags[i].addEventListener('load', function() {
            window.__meowAliState = 'load:Aliplayer=' + (typeof window.Aliplayer) +
              ',perf=' + performance.getEntriesByName(tags[i].getAttribute('src')).length;
          });
          tags[i].addEventListener('error', function() {
            window.__meowAliState = 'error,perf=' + performance.getEntriesByName(tags[i].getAttribute('src')).length;
          });
        }
      } catch (e0) { /* ignore */ }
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
    __meowOwnReport(false);
    document.addEventListener('DOMContentLoaded', function() { __meowOwnReport(true); });
    // Coalesce mutation bursts into one report: __meowOwnReport walks every
    // script[src] (and every same-origin iframe) and pushes through the
    // native bridge, so reporting per added node made busy pages (video
    // sites, feeds) re-scan the whole document hundreds of times a second.
    var __reportPending = false;
    function __meowOwnReportSoon() {
      if (__reportPending) { return; }
      __reportPending = true;
      setTimeout(function() {
        __reportPending = false;
        __meowOwnReport();
      }, 120);
    }
    function __nodeHasScript(node) {
      if (!node || node.nodeType !== 1) { return false; }
      if (node.tagName === 'SCRIPT') { return true; }
      try { return !!node.querySelector && !!node.querySelector('script[src]'); }
      catch (e) { return false; }
    }
    // Pushes only the scripts this node brings in, synchronously, so a
    // dynamically inserted <script> (e.g. hls.min.js inserted by 17.js) is
    // in the native table before its own fetch is answered. The debounced
    // full report below would otherwise land 120ms later, after the request
    // was already judged an injection (Hls is not defined).
    function __meowOwnMergeAdded(node) {
      try {
        var out = [];
        if (!node || node.nodeType !== 1) { return; }
        if (node.tagName === 'SCRIPT') {
          var s = node.getAttribute && node.getAttribute('src');
          if (s) {
            var a = __meowOwnAbs(s);
            if (a && out.indexOf(a) < 0) { out.push(a); }
          }
        } else {
          try {
            var kids = node.querySelectorAll ? node.querySelectorAll('script[src]') : [];
            for (var i = 0; i < kids.length; i++) {
              var b = __meowOwnAbs(kids[i].getAttribute('src'));
              if (b && out.indexOf(b) < 0) { out.push(b); }
            }
          } catch (e) { /* ignore */ }
        }
        if (out.length && window.__meowAntiHijack && window.__meowAntiHijack.merge) {
          window.__meowAntiHijack.merge(out);
        }
      } catch (e) { /* ignore */ }
    }
    var __docRoot = document.documentElement || document;
    var __mo = new MutationObserver(function(mutations) {
      for (var __m = 0; __m < mutations.length; __m++) {
        var __added = mutations[__m].addedNodes;
        for (var __n = 0; __n < __added.length; __n++) {
          if (__nodeHasScript(__added[__n])) {
            __meowOwnMergeAdded(__added[__n]);
            __meowOwnReportSoon();
          }
        }
      }
    });
    __mo.observe(__docRoot, { childList: true, subtree: true });
    // document.write() scripts never pass through a MutationObserver record,
    // so also catch plain DOM insertions.
    document.addEventListener('DOMNodeInserted', function(ev) {
      if (__nodeHasScript(ev.target)) {
        __meowOwnMergeAdded(ev.target);
        __meowOwnReportSoon();
      }
    }, true);
    // Late-arriving <script> tags inside an iframe: re-report periodically
    // while the document is still young.
    var __lateTicks = 0;
    var __lateTimer = setInterval(function() {
      __lateTicks++;
      __meowOwnReport();
      if (__lateTicks >= 12) { clearInterval(__lateTimer); }
    }, 500);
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
    // runJavaScript REJECTS (not throws) when the webview is gone, so the
    // rejection needs its own handler or it takes the app down with it.
    controller.runJavaScript(ANTI_HIJACK_SCRIPT).catch((e: Error) => {
      meow(`Anti-hijack inject rejected: ${e?.message || e}`, 'antiHijack][inject', meowLevel.WARN);
    });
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
    // The frame's own URL, not the tab's: for an iframe request this is the
    // iframe document's URL, so a script from the iframe's own host always
    // passes (the player iframe on jsav10.top loads AliPlayer this way).
    const mainDomain = domainOf(mainFrameUrl);
    const reqDomain = domainOf(url);
    // A same-domain script is the page's own (its loader, its bundle): always
    // allowed. This must not depend on the declaration table being filled —
    // the table is pushed by the injected script and can lag the first script
    // request of a page (a same-domain loader blocked this way left the page
    // blank: smile.wolfsexuno.buzz's webloader/loader-v2.js).
    if (mainDomain && reqDomain && reqDomain === mainDomain) {
      return false;
    }
    // Cross-domain script: block it unless the page declares it itself, or
    // the shared table is still empty (nothing reported yet — a late report
    // from an iframe would have allowed this script, so let it through).
    if (isOwnScript && isOwnScript(url)) {
      return false;
    }
    // With no frame URL to compare against, there is nothing to prove the
    // script is foreign: let it through rather than blank the page.
    if (!mainDomain) {
      return false;
    }
    // Only block once the page's DOMContentLoaded report has landed: a static
    // <script> tag issues its fetch before the MutationObserver that would
    // report it runs, so blocking earlier always loses the race and drops
    // declared libraries like AliPlayer (g.alicdn.com).
    if (reqDomain && OWN_SCRIPTS.isDomReady() && OWN_SCRIPTS.isRemembered()) {
      return true;
    }
    return false;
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
 *
 * The table is global, and the JS side re-pushes the union of every
 * document's script list (see the per-frame bridge in ANTI_HIJACK_SCRIPT):
 * the main frame keeps merging in the scripts its iframes declare, so an
 * iframe's own library (e.g. AliPlayer from g.alicdn.com in the aliplayer
 * iframe) lands in the table before the iframe's script request is answered.
 */
export class meowOwnScriptTable {
  private ownScripts: string[] = [];
  private remembered: boolean = false;
  private domReady: boolean = false;

  /**
   * Merges in one document's report instead of replacing the whole list.
   *
   * Each frame runs the anti-hijack script and pushes its own list through
   * the shared bridge; a replace would let the last report (always the main
   * frame's) wipe out what the iframes declared, and their script requests
   * are answered before those declarations arrive. Merging keeps every
   * frame's declarations, which is the union the page really declared.
   */
  merge(scriptUrls: string[]): void {
    let added: boolean = false;
    for (let i = 0; i < scriptUrls.length; i++) {
      const u: string = scriptUrls[i];
      if (u && this.ownScripts.indexOf(u) < 0) {
        this.ownScripts.push(u);
        added = true;
      }
    }
    if (added) {
      this.remembered = true;
    }
  }

  /** Replaces the whole list with the one reported by the page.
   *  `domReady` marks the DOMContentLoaded report: only then is every static
   *  <script> tag parsed, so only then may undeclared cross-domain scripts
   *  be treated as injections (sticky once true). */
  setAll(scriptUrls: string[], domReady?: boolean): void {
    const next: string[] = [];
    for (let i = 0; i < scriptUrls.length; i++) {
      const u: string = scriptUrls[i];
      if (u && next.indexOf(u) < 0) {
        next.push(u);
      }
    }
    this.ownScripts = next;
    this.remembered = this.ownScripts.length > 0;
    if (domReady === true) {
      this.domReady = true;
    }
  }

  /** Whether the page's DOMContentLoaded report has landed. */
  isDomReady(): boolean {
    return this.domReady;
  }

  /** Clears the table for a new navigation. */
  reset(): void {
    this.ownScripts = [];
    this.remembered = false;
    this.domReady = false;
  }

  /** How many scripts the page declared. */
  count(): number {
    return this.ownScripts.length;
  }

  /** The script at `index`, for logging. */
  at(index: number): string {
    return this.ownScripts[index] || '';
  }

  /** Whether any site has reported an entry into this table yet. */
  isRemembered(): boolean {
    return this.remembered;
  }

  /** For tests only: simulate a page having reported its script list. */
  setRemembered(value: boolean): void {
    this.remembered = value;
  }

  /** For tests only: simulate the DOMContentLoaded report. */
  setDomReady(value: boolean): void {
    this.domReady = value;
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
    controller.registerJavaScriptProxy(OWN_SCRIPTS, ANTI_HIJACK_PROXY, ['setAll', 'merge'], ['setAll', 'merge']);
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

/** For tests only: drive the shared table's remembered flag. */
export function setAntiHijackRememberedForTest(value: boolean): void {
  OWN_SCRIPTS.setRemembered(value);
}

/** For tests only: drive the shared table's domReady flag. */
export function setAntiHijackDomReadyForTest(value: boolean): void {
  OWN_SCRIPTS.setDomReady(value);
}

/** Clears the shared table for a new navigation. */
export function resetOwnScripts(): void {
  OWN_SCRIPTS.reset();
}