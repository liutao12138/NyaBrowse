/**
 * Cosmetic ad filter: hides ad containers that network rules cannot reach.
 *
 * The rhpeda-style video sites render their ads (gambling cards, full-screen
 * popups) from the page's own data, so they are same-origin DOM, not
 * third-party requests: AdsBlockManager's network rules never see them.
 * This document-start script sweeps the DOM for known ad containers and
 * fixed overlays, hides them, and re-sweeps on mutations so late-injected
 * popups (document.write / Vue render) are caught too.
 *
 * Player safety: elements containing <video> or with a player-ish
 * class/id are never hidden, and the hls/AliPlayer hosts are excluded
 * from the request-level image block below.
 */

/** Selectors of ad containers seen on rhpeda-style sites. */
const AD_COSMETIC_SELECTORS: string[] = [
  '.tanchuang',
  '.tc_content',
  '.zhezhao',
  '[id^="tanchuang"]',
  '[id^="new_url"]',
  '#new_url',
  '.new_url',
  '.zhezhao_new',
  '.popup-ad',
  '.float-ad',
  '.fixed-ad',
  '.banner-ad',
  '.ad-banner',
  '.gg-box',
  '.gg_content',
  '.ad-box',
  '.ads-box',
  '[class*="tanchuang"]',
  '[class*="tc_content"]',
];

/** Returns a copy of the cosmetic selector list (for tests / logging). */
export function adCosmeticSelectors(): string[] {
  return AD_COSMETIC_SELECTORS.slice();
}

/**
 * Whether an intercepted request is an ad image served by the rhpeda ad
 * CDN (wcqp.rhpeda.com). Player scripts (hls.min.js) and streams (m3u8/ts)
 * are excluded so playback is never starved.
 *
 * Filename-independent first: when the Accept header is available, an
 * img request advertises an "image/" prefix while scripts/fetch send
 * the wildcard accept, so the disguised year-directory .js assets are
 * caught whatever the file is named. Extension / year-directory rules
 * are the fallback when the header is missing.
 */
export function isAdImageRequest(url: string, acceptHeader?: string): boolean {
  if (!url) {
    return false;
  }
  try {
    const m = url.match(/^[a-z][a-z0-9+.-]*:\/\/([^/?#]+)/i);
    if (!m) {
      return false;
    }
    const host = m[1].toLowerCase();
    if (host !== 'wcqp.rhpeda.com' && !host.endsWith('.rhpeda.com')) {
      return false;
    }
    const path = url.split(/[?#]/)[0].toLowerCase();
    if (path.indexOf('/script/') >= 0) {
      return false; // player libraries (hls.min.js) live under /script/
    }
    if (/\.(m3u8|ts|mp4|m4v|webm|css|json|html?)$/.test(path)) {
      return false;
    }
    if (acceptHeader && acceptHeader.toLowerCase().indexOf('image/') === 0) {
      return true; // <img> request: any filename, any extension (even none)
    }
    if (/\.(gif|jpg|jpeg|png|webp|svg|avif|bmp)$/.test(path)) {
      return true;
    }
    // Ad assets disguised as scripts: /2026/30212542271.js is an <img>.
    // Any filename under a year directory, not just pure digits.
    return /\/\d{4}\/[a-z0-9_-]+\.js$/.test(path);
  } catch (e) {
    return false;
  }
}

/**
 * The document-start script that hides ad containers. Built with the
 * selector list baked in as JSON so ArkTS stays the single source.
 */
export function adCosmeticDocumentStartScript(): string {
  return `(function () {
  if (window.__meowAdCosmeticInstalled) { return; }
  window.__meowAdCosmeticInstalled = true;
  var SELECTORS = ${JSON.stringify(AD_COSMETIC_SELECTORS)};
  var PLAYER_HINT = /player|video|hls|aliplayer/i;
  function hide(el) {
    try {
      if (!el || el.nodeType !== 1 || el.style.display === 'none') { return; }
      var tag = el.tagName ? el.tagName.toUpperCase() : '';
      if (tag === 'VIDEO' || tag === 'SOURCE') { return; }
      if (el.querySelector && el.querySelector('video')) { return; }
      var hint = ((el.className && el.className.baseVal !== undefined ? el.className.baseVal : el.className) || '') + '|' + (el.id || '');
      if (PLAYER_HINT.test(hint)) { return; }
      // Remove outright: the site re-shows popups via style.display, which
      // would undo a display:none; a removed node stays gone.
      if (el.remove) { el.remove(); }
      else { el.style.setProperty('display', 'none', 'important'); }
      window.__meowAdHidden = (window.__meowAdHidden || 0) + 1;
    } catch (e) { /* ignore */ }
  }
  function sweep() {
    try {
      var found = document.querySelectorAll(SELECTORS.join(','));
      for (var i = 0; i < found.length; i++) { hide(found[i]); }
    } catch (e) { /* ignore */ }
    // Ad images (disguised /2026/<digits>.js assets) inside external
    // links: hide the <img> itself so the card collapses instead of
    // leaving a grey placeholder box. Same-origin video covers stay.
    try {
      var imgs = document.querySelectorAll('img');
      for (var k = 0; k < imgs.length; k++) {
        var im = imgs[k];
        var src = im.getAttribute('src') || im.getAttribute('data-src') || '';
        // Any rhpeda image extension, or a disguised .js under a year
        // directory (any filename) — the <img> tag itself proves it is
        // an image, so no filename pattern can miss it.
        if (!/rhpeda\\.com/.test(src)) { continue; }
        if (!/\\.(gif|jpg|jpeg|png|webp|avif|bmp|svg)(\\?|$)/.test(src) && !/\\/\\d{4}\\/[A-Za-z0-9_-]+\\.js/.test(src)) { continue; }
        var anchor = im.closest ? im.closest('a') : null;
        if (!anchor) { continue; }
        var href = anchor.getAttribute('href') || '';
        if (/^https?:\\/\\//.test(href) && href.indexOf(location.host) < 0) {
          hide(im);
        }
      }
    } catch (e) { /* ignore */ }
    // Fixed overlays whose class/id smells like an ad but is not in the
    // known list: hide only when they are layered above the page.
    try {
      var cands = document.querySelectorAll('[class*="ad"],[class*="popup"],[class*="float"],[class*="banner"],[id*="ad"],[id*="popup"]');
      for (var j = 0; j < cands.length; j++) {
        var el = cands[j];
        if (!el || el.style.display === 'none') { continue; }
        var cs = window.getComputedStyle(el);
        if (cs.position !== 'fixed' && cs.position !== 'absolute') { continue; }
        var z = parseInt(cs.zIndex, 10);
        if (!isNaN(z) && z >= 100) { hide(el); }
      }
    } catch (e) { /* ignore */ }
  }
  sweep();
  document.addEventListener('DOMContentLoaded', function () { sweep(); });
  // Fallback: popups rendered by the site's Vue app after load.
  var __adTicks = 0;
  var __adTimer = setInterval(function () {
    __adTicks++;
    sweep();
    if (__adTicks >= 15) { clearInterval(__adTimer); }
  }, 1000);
  var sweepPending = false;
  try {
    var mo = new MutationObserver(function () {
      if (sweepPending) { return; }
      sweepPending = true;
      setTimeout(function () { sweepPending = false; sweep(); }, 150);
    });
    // attributes: the site re-shows popups by setting style.display
    // (showTanchuang), which is an attribute change, not a childList one.
    mo.observe(document.documentElement, { childList: true, subtree: true, attributes: true });
  } catch (e) { /* no observer: initial + DOMContentLoaded sweeps only */ }
})();`;
}
