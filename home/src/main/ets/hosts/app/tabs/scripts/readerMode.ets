import { url } from '@kit.ArkTS';
import { meow, meowLevel } from '../../../../catstypicalframework/utils/catsLogger';

/**
 * Reader mode.
 *
 * ArkWeb has no built-in reader view, so this is a self-built one:
 * 1. `readerExtractScript()` is injected on document start and defines
 *    `window.__meowReader()` — an in-page extractor that picks the article
 *    root (semantic tags first, then text-density scoring), keeps the
 *    structures that actually carry content (headings, paragraphs, tables,
 *    lists, pre/code, figures) and strips everything else (nav, aside, ads,
 *    forms, trackers). It also detects pagination links (`?page=2` style)
 *    and can pre-fetch the next page over XHR.
 * 2. The ArkTS side (meowTabInfo.openReader) calls the extractor via
 *    runJavaScript, concatenates paged articles, and hands the resulting
 *    HTML to MeowReader (an overlay Web) for rendering.
 *
 * The script is plain ES5 (no arrow functions / template literals) because
 * it runs inside the page's own JS engine and must survive minification.
 */

/**
 * One article part. `html` is the extracted content fragment.
 */
export interface meowReaderArticlePart {
  url: string; // The page this part came from
  title: string; // Page title (only meaningful for the first part)
  html: string; // Extracted content HTML
}

/**
 * What the extractor reports back.
 */
export interface meowReaderExtractResult {
  ok: boolean;
  title: string;
  html: string;
  nextUrl: string; // Pagination link of the NEXT page ('' when none)
  prevUrl: string; // Pagination link of the PREVIOUS page ('' when none)
  textLength: number; // Length of the extracted text, for sanity checks
}

/**
 * The document-start script. Only DEFINES the globals (cheap); the heavy
 * work happens when the ArkTS side calls window.__meowReader().
 */
export function readerExtractScript(): string {
  return `
(function() {
  if (window.__meowReaderInstalled) return;
  window.__meowReaderInstalled = true;

  // ---------------------------------------------------------------- utils

  function absUrl(href) {
    if (!href) return '';
    try { return new URL(href, location.href).toString(); } catch (e) { return href; }
  }

  function sameDomain(u) {
    try { return new URL(u, location.href).host === location.host; } catch (e) { return false; }
  }
  // (kept for future use: domain-locked pagination detection)

  // ----------------------------------------------------------------- junk

  // Tags that never belong in the reading flow.
  var JUNK_TAGS = {
    SCRIPT: 1, STYLE: 1, NOSCRIPT: 1, LINK: 1, META: 1, BASE: 1, TITLE: 1,
    NAV: 1, ASIDE: 1, FOOTER: 1, HEADER: 1, FORM: 1, BUTTON: 1, INPUT: 1,
    SELECT: 1, TEXTAREA: 1, LABEL: 1, SVG: 1, CANVAS: 1, IFRAME: 1, OBJECT: 1,
    EMBED: 1, TEMPLATE: 1, PICTURE: 1, MAP: 1, AREA: 1
  };

  // Class / id fragments that mark a junk subtree.
  var JUNK_RE = /(^|[-_ ])(ad|ads|advert|banner|sidebar|side-bar|nav|navbar|menu|footer|header|toolbar|share|social|comment|related|recommend|hot|rank|crumb|breadcrumb|pagination|pager|page-nav|sidecol|side-col|widget|promo|popup|modal|cookie|subscribe|follow|app-download|download-app|qrcode|weixin|weibo|feedback|copyright|breadcrumb|breadcrumb|tag-cloud|tags|archive|meta|byline|author-info|read-more|more-news|guess|like|interest|feed-card|feedcard|card-list|recommend-list)([-_ ]|$)/i;

  function isJunk(el) {
    if (!el || el.nodeType !== 1) return false;
    var tag = el.tagName;
    if (JUNK_TAGS[tag]) return true;
    var cls = el.className;
    if (typeof cls === 'string' && cls && JUNK_RE.test(cls)) return true;
    var id = el.id || '';
    if (id && JUNK_RE.test(id)) return true;
    // Hidden nodes.
    var st = el.getAttribute('style') || '';
    if (/display\\s*:\\s*none/i.test(st)) return true;
    return false;
  }

  // -------------------------------------------------------------- scoring

  // A "text block" is a leaf-ish element holding real prose.
  var BLOCK_TAGS = { P: 1, H1: 1, H2: 1, H3: 1, H4: 1, H5: 1, H6: 1, LI: 1, DT: 1, DD: 1, BLOCKQUOTE: 1, PRE: 1, TD: 1, TH: 1, FIGCAPTION: 1 };

  // Visible text length. innerText first (respects display:none), but for
  // subtree scoring we must NOT use it: innerText on a nested element reports
  // the text of everything VISIBLE around it, so a small wrapper deep inside
  // a big page inherits the whole page's length and out-scores its parent.
  // ownTextLen()/subtreeTextLen() therefore use textContent.
  function textLen(el) {
    try {
      var t = el.innerText || el.textContent || '';
      return t.replace(/\\s+/g, '').length;
    } catch (e) { return 0; }
  }

  // Text of the element's own subtree only (descendants included, no leakage
  // from ancestors). This is the honest measure for comparing containers.
  function subtreeTextLen(el) {
    try {
      var t = el.textContent || '';
      return t.replace(/\\s+/g, '').length;
    } catch (e) { return 0; }
  }

  // Text of an element EXCLUDING its descendants. Using textLen() here would
  // make deeply nested containers inherit every ancestor's visible text and
  // outrank the real article root (the bug that made a 44-node wrapper win
  // with 1198 points while the page's 120 <li> went unseen).
  function ownTextLen(el) {
    try {
      var total = 0;
      var kids = el.childNodes;
      for (var i = 0; i < kids.length; i++) {
        var k = kids[i];
        if (k.nodeType === 3) total += (k.nodeValue || '').replace(/\\s+/g, '').length;
        else if (k.nodeType === 1 && BLOCK_TAGS[k.tagName]) total += textLen(k);
      }
      return total;
    } catch (e) { return 0; }
  }

  // Score every element; the best-scoring element is the article root.
  // Works on the live document OR on a detached <html> copy (pagination).
  //
  // Two complementary signals, because real pages come in two flavours:
  //   - prose pages: a container whose DIRECT children are <p>/<h*>/<li>
  //                  wins on the "own" term (classic readability heuristic).
  //   - card / grid pages (video sites, dashboards, link lists): nothing
  //     has meaningful direct blocks, so the winner has to be the container
  //     that HOLDS the most text overall; the "total" term covers that.
  //
  // Both are dampened by the element's own text length so a deeply nested
  // wrapper can't outrank the container it lives in, and ties go to the
  // OUTERMOST holder (serialize() must not descend into a wrapper whose
  // subtree it then strips away).
  function scoreRootsIn(scope) {
    var best = null, bestScore = 0;
    var all = scope.querySelectorAll('article, main, [role=main], section, div, td');
    for (var i = 0; i < all.length; i++) {
      var el = all[i];
      if (isJunk(el)) continue;
      var own = ownTextLen(el);
      var total = subtreeTextLen(el);
      // Direct-block signal dominates; subtree text is the safety net for
      // grid-like pages. Weighted so a huge empty wrapper stays low.
      var score = own * 2 + total * 0.35;
      // Bonus for article / main semantics.
      if (el.tagName === 'ARTICLE') score *= 1.6;
      if (el.tagName === 'MAIN') score *= 1.4;
      if (el.getAttribute('role') === 'main') score *= 1.4;
      // Strictly greater => the first (outermost) holder of a score wins.
      if (score > bestScore) { bestScore = score; best = el; }
    }
    return { el: best, score: bestScore };
  }

  // ---------------------------------------------------------- serializing

  // Structures worth keeping, in document order.
  var KEEP_TAGS = {
    H1: 1, H2: 1, H3: 1, H4: 1, H5: 1, H6: 1,
    P: 1, BLOCKQUOTE: 1, PRE: 1,
    TABLE: 1, THEAD: 1, TBODY: 1, TFOOT: 1, TR: 1, TD: 1, TH: 1, CAPTION: 1,
    UL: 1, OL: 1, LI: 1, DL: 1, DT: 1, DD: 1,
    FIGURE: 1, FIGCAPTION: 1, HR: 1, B: 1, STRONG: 1, I: 1, EM: 1, U: 1, S: 1,
    SUB: 1, SUP: 1, BR: 1, CODE: 1, KBD: 1, MARK: 1, ABBR: 1, TIME: 1, DEL: 1, INS: 1
  };

  function absSrc(el, attr) {
    var v = el.getAttribute(attr);
    if (!v) return '';
    // Strip srcset descriptors: "a.png 1x, b.png 2x" -> first URL.
    v = v.split(',')[0].trim().split(/\\s+/)[0];
    return absUrl(v);
  }

  // Serialize one node into clean HTML.
  function serialize(el, depth) {
    if (!el || depth > 40) return '';
    if (el.nodeType === 3) {
      var t = el.nodeValue || '';
      return t.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/\\s+/g, ' ');
    }
    if (el.nodeType !== 1) return '';
    if (isJunk(el)) return '';
    var tag = el.tagName;

    // IMG: keep as a plain <img> with an absolute src.
    //
    // Lazy-load pages (class="lazy") keep the real poster in data-src /
    // data-original and park a placeholder (loading.svg, a 1px gif, a
    // blank/spacer) in src until the card scrolls into view. The plain
    // src is therefore often NOT the picture: prefer the data-* attributes,
    // and treat a placeholder src as "no image yet" so we don't ship a
    // spinner / broken tile into the reader.
    if (tag === 'IMG') {
      var alt = el.getAttribute('alt') || '';
      var src = el.getAttribute('data-src') || el.getAttribute('data-original')
        || el.getAttribute('data-true-src') || el.getAttribute('data-lazy') || '';
      if (!src) src = el.getAttribute('src') || '';
      if (!src) src = absSrc(el, 'srcset');
      // A placeholder src counts as missing unless nothing better exists.
      var isPlaceholder = /^(data:|\\/?img\\/(loading|blank|spacer|placeholder|lazy)|.*\\/(loading|blank|spacer|placeholder|lazy)[^\\/]*\\.(svg|gif|png))$/i.test(src);
      if (isPlaceholder) {
        // Try srcset as the last resort; otherwise drop the image entirely
        // (the card keeps its heading) rather than render a spinner.
        var fromSet = absSrc(el, 'srcset');
        if (fromSet) src = fromSet;
        else return '';
      }
      if (src) {
        return '<img src="' + src.replace(/"/g, '&quot;') + '" alt="' + alt.replace(/"/g, '&quot;') + '" />';
      }
      return '';
    }

    // A / LINK: keep the anchor text and the href (absolute).
    //
    // A link whose only content was a placeholder/thumbnail that got dropped
    // (e.g. a video card's poster link) would serialize to an empty <a></a>
    // and become invisible in the reader. Give such a link a visible label so
    // the entry point survives: "▶ 播放" for video-ish hrefs, a generic
    // "链接" otherwise.
    if (tag === 'A') {
      var href = absUrl(el.getAttribute('href') || '');
      var inner = serializeChildren(el, depth + 1);
      if (!inner) inner = el.textContent || '';
      if (!inner.replace(/\\s|&nbsp;/g, '')) {
        inner = /play|video|vod|播放|视频/i.test(href) ? '▶ 播放' : '链接';
      }
      if (href && /^https?:/i.test(href)) {
        return '<a href="' + href.replace(/"/g, '&quot;') + '">' + inner + '</a>';
      }
      return inner;
    }

    if (!KEEP_TAGS[tag]) {
      // Unknown wrapper (div/span/section...): keep its children inline.
      return serializeChildren(el, depth + 1);
    }

    // For tables / lists keep the structural tags; for paragraphs keep text.
    var inner2 = serializeChildren(el, depth + 1);
    if (tag === 'P' || tag === 'LI' || tag === 'DT' || tag === 'DD' || tag === 'BLOCKQUOTE' || tag === 'PRE' || /^H[1-6]$/.test(tag)) {
      if (!inner2.replace(/\\s|&nbsp;/g, '')) return '';
    }
    if (/^H[1-6]$/.test(tag) || tag === 'P' || tag === 'LI' || tag === 'TD' || tag === 'TH' || tag === 'DT' || tag === 'DD') {
      return '<' + tag.toLowerCase() + '>' + inner2 + '</' + tag.toLowerCase() + '>';
    }
    if (tag === 'TABLE' || tag === 'THEAD' || tag === 'TBODY' || tag === 'TFOOT' || tag === 'TR' || tag === 'TD' || tag === 'TH' || tag === 'CAPTION') {
      return '<' + tag.toLowerCase() + '>' + inner2 + '</' + tag.toLowerCase() + '>';
    }
    if (tag === 'UL' || tag === 'OL' || tag === 'DL' || tag === 'FIGURE' || tag === 'FIGCAPTION') {
      return '<' + tag.toLowerCase() + '>' + inner2 + '</' + tag.toLowerCase() + '>';
    }
    if (tag === 'HR') return '<hr />';
    if (tag === 'BR') return '<br />';
    // Inline emphasis etc.
    return '<' + tag.toLowerCase() + '>' + inner2 + '</' + tag.toLowerCase() + '>';
  }

  function serializeChildren(el, depth) {
    var out = '';
    var kids = el.childNodes;
    for (var i = 0; i < kids.length; i++) {
      out += serialize(kids[i], depth);
    }
    return out;
  }

  // ----------------------------------------------------------- pagination

  // A pagination link: same host, same directory path, differing only by a
  // numeric page parameter (?page=2, _2.html, /2/ ...) or by a consecutive
  // numbered file name (reader.html -> reader2.html -> reader3.html).
  function pageIndexOf(u) {
    try {
      var m = /[?&](?:page|p|pg)=\\d+/i.exec(u);
      if (m) return parseInt(m[0].replace(/[^0-9]/g, ''), 10);
      var m2 = /_(\\d+)\\.html?$/i.exec(u);
      if (m2) return parseInt(m2[1], 10);
      // Consecutive file names: strip the extension, take trailing digits.
      var m3 = /^(.*?)(\\d+)\\.html?$/i.exec(u.split('/').pop() || '');
      if (m3) return parseInt(m3[2], 10);
      return 0;
    } catch (e) { return 0; }
  }

  function baseDir(u) {
    try {
      var p = new URL(u, location.href).pathname;
      var i = p.lastIndexOf('/');
      return i >= 0 ? p.substring(0, i + 1) : '/';
    } catch (e) { return ''; }
  }

  // The next pagination link of a page, given the page's own HTML and URL.
  // Used both for the live document and for fetched pages.
  function nextLinkIn(html, baseUrl) {
    try {
      var doc = document.createElement('html');
      doc.innerHTML = html;
      var links = doc.querySelectorAll('a[href]');
      var hereIdx = pageIndexOf(baseUrl);
      if (!hereIdx) hereIdx = 1;
      var hereDir = baseDir(baseUrl);
      var best = '', bestDiff = 9999;
      for (var i = 0; i < links.length; i++) {
        var href = links[i].getAttribute('href') || '';
        if (!href || href.charAt(0) === '#' || /^javascript:/i.test(href)) continue;
        var abs;
        try { abs = new URL(href, baseUrl).toString(); } catch (e) { continue; }
        var idx = pageIndexOf(abs);
        if (!idx) continue;
        if (idx <= hereIdx) continue;
        if (baseDir(abs) !== hereDir) continue;
        var d = idx - hereIdx;
        if (d < bestDiff) { bestDiff = d; best = abs; }
      }
      return best;
    } catch (e) { return ''; }
  }

  function findPageLinks() {
    var html = document.documentElement ? document.documentElement.outerHTML : '';
    return { next: nextLinkIn(html, location.href), prev: '' };
  }

  // Expose the shared next-link finder for the paged-extraction snippet.
  window.__meowReaderNextIn = nextLinkIn;

  // ----------------------------------------------------------------- API

  // Extract the current page. Returns the result object (ArkWeb serializes
  // plain objects natively, so do NOT JSON.stringify here).
  window.__meowReader = function() {
    var res = { ok: false, title: document.title || '', html: '', nextUrl: '', prevUrl: '', textLength: 0 };
    try {
      var scored = scoreRootsIn(document);
      var root = scored.el;
      if (!root || scored.score < 40) {
        // Fallback: the largest text-heavy container.
        root = document.body;
      }
      var html = serialize(root, 0);
      var text = textOf(html);
      if (text.length < 20) {
        res.ok = false;
        return res;
      }
      var pg = findPageLinks();
      res.ok = true;
      res.html = html;
      res.nextUrl = pg.next;
      res.prevUrl = pg.prev;
      res.textLength = text.length;
      return res;
    } catch (e) {
      res.ok = false;
      return res;
    }
  };

  // Measure the visible text length of an HTML fragment.
  function textOf(html) {
    var probe = document.createElement('div');
    probe.innerHTML = html;
    return (probe.innerText || probe.textContent || '').replace(/\\s+/g, ' ').trim();
  }

  // Fetch a page's HTML over XHR (synchronous, for pagination pre-fetch).
  window.__meowReaderFetch = function(u) {
    try {
      var xhr = new XMLHttpRequest();
      xhr.open('GET', u, false);
      xhr.send(null);
      if (xhr.status >= 200 && xhr.status < 300) {
        return { ok: true, html: xhr.responseText || '', title: '' };
      }
      return { ok: false, html: '', title: '' };
    } catch (e) {
      return { ok: false, html: '', title: '' };
    }
  };

  // Extract from a fetched page's HTML string (pagination parts).
  // Re-parses into a detached <html> copy so the live DOM is untouched.
  window.__meowReaderFromHtml = function(html) {
    var res = { ok: false, title: '', html: '', nextUrl: '', prevUrl: '', textLength: 0 };
    try {
      var doc = document.createElement('html');
      doc.innerHTML = html;
      // <title> may live inside; grab it.
      var t = doc.querySelector('title');
      if (t) res.title = t.textContent || '';
      var body = doc.querySelector('body') || doc;
      // Junk removal on the detached copy.
      var junk = body.querySelectorAll('script, style, link, meta, noscript, nav, aside, footer, header, form, button, svg, canvas, iframe');
      for (var i = 0; i < junk.length; i++) {
        if (junk[i].parentNode) junk[i].parentNode.removeChild(junk[i]);
      }
      var scored = scoreRootsIn(doc);
      var root = scored.el || body;
      var out = serialize(root, 0);
      var text = textOf(out);
      if (text.length < 20) { res.ok = false; return res; }
      res.ok = true;
      res.html = out;
      res.textLength = text.length;
      return res;
    } catch (e) {
      res.ok = false;
      return res;
    }
  };

  // -------------------------------------------------------------- debug

  // Diagnostic dump used while tuning the extractor against real sites.
  window.__meowReaderDebug = function() {
    var r = {};
    try {
      var body = document.body;
      r.bodyTextLen = (body.innerText || '').replace(/\\s+/g, '').length;
      r.articleCount = document.querySelectorAll('article').length;
      r.mainCount = document.querySelectorAll('main').length;
      r.roleMainCount = document.querySelectorAll('[role=main]').length;
      r.sectionCount = document.querySelectorAll('section').length;
      r.pCount = document.querySelectorAll('p').length;
      r.hCount = document.querySelectorAll('h1,h2,h3,h4,h5,h6').length;
      r.liCount = document.querySelectorAll('li').length;
      r.divCount = document.querySelectorAll('div').length;
      r.aCount = document.querySelectorAll('a').length;
      r.imgCount = document.querySelectorAll('img').length;
      // The scored root and what serialize() makes of it. Comparing
      // bestSubtreeTextLen against extractTextLen is the quickest way to see
      // whether content was lost to isJunk or simply never present.
      var scored = scoreRootsIn(document);
      r.bestScore = scored.score;
      r.bestTag = scored.el ? scored.el.tagName : 'none';
      r.bestClass = scored.el ? (scored.el.className || '').toString().slice(0, 60) : '';
      r.bestSubtreeTextLen = scored.el ? subtreeTextLen(scored.el) : 0;
      r.bestDescendants = scored.el ? scored.el.querySelectorAll('*').length : 0;
      var out = window.__meowReader();
      r.extractOk = out.ok;
      r.extractTextLen = out.textLength;
      r.extractHtmlLen = out.html.length;
      r.extractHead = out.html.slice(0, 200);
      // Lazy-load census: how many <img> still carry a placeholder src
      // (loading.svg / data: gif) and whether the real poster sits in
      // data-src / data-original instead.
      var imgs = document.querySelectorAll('img');
      var lazyPh = 0, recoverable = 0, samples = [];
      for (var q = 0; q < imgs.length; q++) {
        var s = imgs[q].getAttribute('src') || '';
        var isPh = /loading|placeholder|lazy|blank|spacer/i.test(s) || s.indexOf('data:') === 0 || s === '';
        if (isPh) {
          lazyPh++;
          var d = imgs[q].getAttribute('data-src') || imgs[q].getAttribute('data-original') || imgs[q].getAttribute('data-true-src') || '';
          if (d) { recoverable++; if (samples.length < 3) samples.push(s + ' => ' + d.slice(0, 60)); }
          else if (samples.length < 3) {
            // Dump EVERY attribute of an unrecoverable placeholder so we can
            // see where the real poster URL actually lives, if anywhere.
            var attrs = [];
            for (var z = 0; z < imgs[q].attributes.length; z++) {
              var at = imgs[q].attributes[z];
              attrs.push(at.name + '=' + (at.value || '').slice(0, 50));
            }
            samples.push('[' + attrs.join(' | ') + ']');
          }
        }
      }
      r.imgTotal = imgs.length;
      r.imgLazyPlaceholder = lazyPh;
      r.imgRecoverable = recoverable;
      r.imgSamples = samples;
      // Hypothesis test: do lazy <img>s that are scrolled into view get a
      // real src? We can't await the IO callback synchronously, so just
      // record what is currently filled vs placeholder among lazy images.
      var lazyAll = document.querySelectorAll('img.lazy, img[class*=lazy]');
      var lazyFilled = 0, lazyEmpty = 0, lazyEx = [];
      for (var w = 0; w < lazyAll.length; w++) {
        var ls = lazyAll[w].getAttribute('src') || '';
        if (/loading|data:|^$/i.test(ls)) lazyEmpty++;
        else { lazyFilled++; if (lazyEx.length < 2) lazyEx.push(ls.slice(0, 55)); }
      }
      r.lazyTotal = lazyAll.length;
      r.lazyFilled = lazyFilled;
      r.lazyEmpty = lazyEmpty;
      r.lazyEx = lazyEx;
    } catch (e) { r.err = String(e); }
    return r;
  };
})();
`;
}

/**
 * Build the JS that extracts the current page + pre-fetches every following
 * page (pagination), returning all parts in one call.
 * @param maxPages Safety cap on concatenated pages (default 8).
 */
export function readerPagedJs(maxPages: number = 8): string {
  return `
(function() {
  var out = { parts: [], ok: false };
  try {
    var first = window.__meowReader();
    if (!first || !first.ok) return out;
    out.parts.push({ url: location.href, title: first.title || document.title || '', html: first.html });
    var nextUrl = first.nextUrl;
    var guard = 0;
    while (nextUrl && guard < ${maxPages}) {
      guard++;
      var fetched = window.__meowReaderFetch(nextUrl);
      if (!fetched || !fetched.ok) break;
      var part = window.__meowReaderFromHtml(fetched.html);
      if (!part || !part.ok) break;
      out.parts.push({ url: nextUrl, title: fetched.title || '', html: part.html });
      // Find the NEXT page of the fetched page (shared helper in the
      // document-start script: window.__meowReaderNextIn).
      nextUrl = window.__meowReaderNextIn(fetched.html, nextUrl);
    }
    out.ok = out.parts.length > 0;
    return out;
  } catch (e) { return out; }
})();
`;
}

/**
 * Build the JS that dumps the debug info of window.__meowReaderDebug().
 */
export function readerDebugJs(): string {
  return `JSON.stringify({ installed: !!window.__meowReaderInstalled, hasReader: typeof window.__meowReader, hasDebug: typeof window.__meowReaderDebug, url: location.href });`;
}

/**
 * Whether a URL is worth offering reader mode for (http/https, not a
 * resource or a rawfile).
 */
export function readerEligible(inputUrl: string): boolean {
  if (!inputUrl) return false;
  try {
    const u = url.URL.parseURL(inputUrl);
    if (u.protocol !== 'http:' && u.protocol !== 'https:') return false;
    return true;
  } catch (e) {
    return false;
  }
}

/**
 * Reader typography CSS: generous line-height, readable measure, themed
 * colors that follow the system dark mode via CSS prefers-color-scheme.
 * Single source of truth — MeowReader.ets renders with it.
 */
export const READER_CSS: string = `
  :root { color-scheme: light dark; }
  html, body { margin: 0; padding: 0; background: #ffffff; }
  @media (prefers-color-scheme: dark) { html, body { background: #17181a; } }
  body {
    font-family: system-ui, -apple-system, 'HarmonyOS Sans', 'PingFang SC', 'Microsoft YaHei', sans-serif;
    font-size: 17px;
    line-height: 1.75;
    color: #222426;
    padding: 20px 22px 40px;
    max-width: 760px;
    margin: 0 auto;
    word-wrap: break-word;
  }
  @media (prefers-color-scheme: dark) { body { color: #d8dade; } }
  /* Image-gallery pages want more horizontal room so several cards fit per
     screen; prose pages keep the tight 760px reading measure. */
  body:has(ul li img), body:has(ol li img) { max-width: 1120px; }
  h1, h2, h3, h4, h5, h6 { line-height: 1.35; margin: 1.4em 0 0.6em; font-weight: 600; }
  h1 { font-size: 1.5em; } h2 { font-size: 1.3em; } h3 { font-size: 1.15em; }
  p { margin: 0.9em 0; }
  a { color: #2f6fed; text-decoration: none; }
  @media (prefers-color-scheme: dark) { a { color: #6d9bff; } }
  ul, ol { padding-left: 1.6em; margin: 0.9em 0; }
  li { margin: 0.35em 0; }
  blockquote {
    margin: 1em 0; padding: 0.4em 1em; border-left: 3px solid #c9cdd4;
    color: #5a5f66; background: rgba(0,0,0,0.03);
  }
  @media (prefers-color-scheme: dark) {
    blockquote { border-left-color: #3c4048; color: #9aa0a8; background: rgba(255,255,255,0.04); }
  }
  pre {
    background: #f3f4f6; padding: 12px 14px; border-radius: 8px; overflow-x: auto;
    font-size: 14px; line-height: 1.5;
  }
  @media (prefers-color-scheme: dark) { pre { background: #202226; } }
  code { font-family: 'JetBrains Mono', Consolas, monospace; font-size: 0.92em; }
  table { border-collapse: collapse; width: 100%; margin: 1em 0; font-size: 15px; display: block; overflow-x: auto; }
  th, td { border: 1px solid #d7dade; padding: 7px 10px; text-align: left; }
  th { background: #f3f4f6; font-weight: 600; }
  @media (prefers-color-scheme: dark) {
    th, td { border-color: #3a3e45; }
    th { background: #202226; }
  }
  img { max-width: 100%; height: auto; border-radius: 6px; margin: 0.6em 0; }
  figure { margin: 1em 0; }
  figcaption { font-size: 13px; color: #7a7f87; text-align: center; margin-top: 0.4em; }
  hr { border: none; border-top: 1px solid #e2e4e8; margin: 1.6em 0; }
  @media (prefers-color-scheme: dark) { hr { border-top-color: #33363c; } }

  /* -------------------------------------------------- card / gallery grid
     Many real pages (video catalogues, image galleries, product lists) are
     a <ul> whose <li> each holds an <img> + a heading — a repeating card.
     A plain reading column stretches every image to the full 760px measure
     and shows one card per screen. When a list contains images we instead
     lay it out as a responsive grid: uniform, equal-size cards, several per
     screen, which is the shape that page was already meant to have.

     Triggered ONLY when a list item actually carries an image, so ordinary
     prose <ul>/<ol> keep their normal list styling. */
  ul:has(li img), ol:has(li img) {
    display: grid;
    /* auto-fill => as many columns as fit; min 150px keeps cards legible */
    grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
    gap: 14px;
    padding-left: 0;
    list-style: none;
    margin: 1em 0;
  }
  ul:has(li img) > li, ol:has(li img) > li {
    margin: 0;
    display: flex;
    flex-direction: column;
    background: #fafafb;
    border-radius: 10px;
    overflow: hidden;
    box-shadow: 0 1px 3px rgba(0,0,0,0.08);
  }
  @media (prefers-color-scheme: dark) {
    ul:has(li img) > li, ol:has(li img) > li {
      background: #202226;
      box-shadow: 0 1px 3px rgba(0,0,0,0.35);
    }
  }
  /* The image itself: one fixed size for EVERY card so the grid stays even.
     object-fit: cover crops rather than letterboxes; a fixed 2:3 portrait
     ratio suits posters, and square-ish thumbnails crop cleanly too. */
  ul:has(li img) > li > img, ul:has(li img) > li > a > img {
    width: 100%;
    aspect-ratio: 2 / 3;
    height: auto;
    object-fit: cover;
    border-radius: 0;
    margin: 0;
    display: block;
  }
  /* The card caption (the <h3>/<p> that followed the image). */
  ul:has(li img) > li > h3,
  ul:has(li img) > li > p,
  ul:has(li img) > li > a {
    display: block;
    font-size: 13px;
    line-height: 1.4;
    margin: 0;
    padding: 8px 10px 10px;
    color: inherit;
    /* clamp to two lines so uneven titles keep the rows aligned */
    display: -webkit-box;
    -webkit-line-clamp: 2;
    -webkit-box-orient: vertical;
    overflow: hidden;
    word-break: break-word;
  }
  ul:has(li img) > li > h3 { font-weight: 600; }
`;

/**
 * Assemble the full document for one page of the article.
 * @param parts All pre-fetched parts (index selects the page).
 * @param index Which page to render.
 * @param fallbackTitle Title to use when the part has none.
 */
export function readerPageHtml(parts: meowReaderArticlePart[], index: number, fallbackTitle: string): string {
  const idx = Math.min(Math.max(index, 0), Math.max(parts.length - 1, 0));
  const part = parts[idx];
  const title = part && part.title ? part.title : fallbackTitle;
  const body = part ? part.html : '';
  meow(`readerPageHtml: part html length = ${body.length}`, 'readerMode][readerPageHtml', meowLevel.INFO);
  return `<!DOCTYPE html><html><head><meta charset="utf-8" />` +
    `<meta name="viewport" content="width=device-width, initial-scale=1" />` +
    `<title>${escapeHtml(title)}</title>` +
    `<style>${READER_CSS}</style></head><body>${body}</body></html>`;
}

/**
 * The reader font size (in percent) applied to the overlay's injected content.
 * 100 = the built-in default (17px base). Scaled by READER_FONT_PERCENT.
 * @param percent The font size percentage (clamped to a sane range).
 */
export function readerFontSizePercent(percent: number): number {
  const v = Math.round(percent);
  return v < 50 ? 50 : (v > 200 ? 200 : v);
}

/**
 * The reader body max-width (in px) applied to the overlay's injected content.
 * Default 760px (the prose reading measure); wide mode 1120px.
 * @param wide True for the wide reading measure.
 */
export function readerBodyMaxWidth(wide: boolean): number {
  return wide ? 1120 : 760;
}

/**
 * The CSS override injected after READER_CSS: scales the body base font size
 * and pins the body max-width, overriding the built-in defaults.
 * @param percent The font size percentage.
 * @param maxWidth The body max-width in px.
 */
export function readerCssOverride(percent: number, maxWidth: number): string {
  const p = readerFontSizePercent(percent);
  const w = Math.round(maxWidth);
  return `
  body { font-size: ${(17 * p / 100).toFixed(1)}px; }
  body { max-width: ${w}px; }
  ul:has(li img), ol:has(li img) { max-width: ${Math.max(w, 1120)}px; }
`;
}

function escapeHtml(input: string): string {
  return input
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}