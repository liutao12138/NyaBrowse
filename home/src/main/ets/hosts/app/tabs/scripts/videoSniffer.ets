import { url } from '@kit.ArkTS';

/**
 * Video resource sniffer.
 *
 * Detection channels:
 * 1. Injected JS (onDocumentStart): a MutationObserver watches <video>/<source>/<audio>
 *    nodes (with src / data-src / srcset attributes) and pushes each hit to
 *    `window.__meowVideoSnifferResults` (a global array).
 *    It also periodically re-scans the DOM (some players build the nodes lazily).
 * 2. ArkTS polling: every 3 seconds, `runJavaScript` collects and clears
 *    `window.__meowVideoSnifferResults`. This works across page navigations,
 *    unlike registerJavaScriptProxy which loses its binding after navigation.
 *
 * The ArkTS side (meowTabInfo) deduplicates by absolute URL and shows a
 * "found videos" prompt; clicking an entry opens a player overlay (WebNode).
 */

/**
 * The JS snippet injected on every document start.
 * Pushes found media resources to `window.__meowVideoSnifferResults`,
 * which is polled by the ArkTS side via runJavaScript every 3 seconds.
 */
export function videoSnifferScript(): string {
  return `
(function() {
  if (window.__meowVideoSnifferInstalled) return;
  window.__meowVideoSnifferInstalled = true;

  // Result cache: works even when the native proxy is not available
  // (e.g. after a page navigation, when registerJavaScriptProxy binding is lost).
  // The ArkTS side polls this via runJavaScript every few seconds.
  if (!window.__meowVideoSnifferResults) {
    window.__meowVideoSnifferResults = [];
  }
  var _sniffSeen = {};

  function reportVideo(url, type) {
    if (!url || typeof url !== 'string') return;
    if (_sniffSeen[url]) return;
    _sniffSeen[url] = true;
    // Push to the global results array (polled by ArkTS via runJavaScript every 3s).
    try {
      window.__meowVideoSnifferResults.push({ url: url, kind: type || 'video' });
    } catch (e) {}
  }

  function scanElement(el) {
    try {
      if (!el || el.nodeType !== 1) return;
      var tag = el.tagName;
      if (tag === 'VIDEO' || tag === 'AUDIO') {
        var s = el.getAttribute('src');
        if (!s && el.src) s = el.src;
        if (s) reportVideo(s, tag === 'VIDEO' ? 'video' : 'audio');
        var kids = el.querySelectorAll('source');
        for (var i = 0; i < kids.length; i++) {
          var ks = kids[i].getAttribute('src');
          if (ks) reportVideo(ks, tag === 'VIDEO' ? 'video' : 'audio');
        }
        var msrc = el.getAttribute('data-src') || el.getAttribute('data-video') || el.getAttribute('data-url');
        if (msrc) reportVideo(msrc, 'video');
        var ss = el.getAttribute('srcset');
        if (ss) {
          var first = ss.split(',')[0].trim().split(/\\s+/)[0];
          if (first) reportVideo(first, 'video');
        }
      } else if (tag === 'SOURCE') {
        var ps = el.getAttribute('src');
        if (ps) reportVideo(ps, 'video');
      }
    } catch (e) {}
  }

  function scanRoot(root) {
    try {
      if (root.nodeType === 1) scanElement(root);
      if (root.querySelectorAll) {
        var nodes = root.querySelectorAll('video, audio, source');
        for (var j = 0; j < nodes.length; j++) scanElement(nodes[j]);
      }
    } catch (e) {}
  }

  function scanAll() {
    try {
      scanRoot(document);
    } catch (e) {}
  }

  // Video-ish request URLs usually carry a media extension in the path.
  var MEDIA_RE = /\\.(mp4|m4v|webm|mkv|mov|flv|ts|m3u8|mpd|avi|wmv|f4v|ogv|3gp|m4a|mp3|aac)(\\?|#|$)/i;

  function looksLikeMedia(u) {
    try {
      return MEDIA_RE.test(u);
    } catch (e) {
      return false;
    }
  }

  function hookUrl(url, type) {
    try {
      var u = new URL(url, location.href);
      if (looksLikeMedia(u.pathname + u.search)) {
        reportVideo(u.toString(), type);
      }
    } catch (e) {}
  }

  // Hook XHR: sniff media URLs passed to open().
  try {
    var origOpen = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function(method, url) {
      try { hookUrl(String(url), 'video'); } catch (e) {}
      return origOpen.apply(this, arguments);
    };
  } catch (e) {}

  // Hook fetch: sniff media URLs passed to fetch().
  try {
    if (window.fetch) {
      var origFetch = window.fetch;
      window.fetch = function(input, init) {
        try {
          if (typeof input === 'string') {
            hookUrl(input, 'video');
          } else if (input && input.url) {
            hookUrl(input.url, 'video');
          }
        } catch (e) {}
        return origFetch.apply(this, arguments);
      };
    }
  } catch (e) {}

  try {
    var mo = new MutationObserver(function(mutations) {
      for (var i = 0; i < mutations.length; i++) {
        var m = mutations[i];
        if (m.type === 'childList') {
          for (var j = 0; j < m.addedNodes.length; j++) scanRoot(m.addedNodes[j]);
        } else if (m.type === 'attributes') {
          scanElement(m.target);
        }
      }
    });
    mo.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['src', 'data-src', 'srcset', 'data-video', 'data-url'] });
  } catch (e) {}

  // Periodic DOM re-scan (lazy players / SPA content).
  setInterval(scanAll, 3000);
  scanAll();
})();
`;
}

/**
 * A sniffer finding: one media resource URL.
 */
export class meowVideoSniffItem {
  url: string;
  kind: string; // 'video' | 'audio'
  label: string; // file name / path fragment for display

  constructor(url: string, kind: string, label: string) {
    this.url = url;
    this.kind = kind;
    this.label = label;
  }
}

/**
 * Whether a response mime type looks like a media resource.
 */
export function isVideoMimeType(mime: string): boolean {
  if (!mime) return false;
  const m = mime.toLowerCase();
  return m.startsWith('video/') || m.startsWith('audio/') ||
    m === 'application/x-mpegurl' || m === 'application/vnd.apple.mpegurl' ||
    m === 'application/dash+xml' || m === 'application/x-flash-video' ||
    m === 'video mp4' || m === 'video x-matroska' || m === 'video webm' ||
    m === 'video x-flv' || m === 'video x-msvideo' || m === 'video 3gpp';
}

/**
 * Whether a URL looks like a direct video/audio resource (by extension).
 * Used to detect when the browser navigates directly to a video URL —
 * in that case, ArkWeb renders the video natively and the injected JS
 * script does NOT run (no HTML document to inject into).
 */
const VIDEO_EXT_RE = /\.(mp4|m4v|webm|mkv|mov|flv|ts|m3u8|mpd|avi|wmv|f4v|ogv|3gp|m4a|mp3|aac)(\?|#|$)/i;

export function isDirectVideoUrl(inputUrl: string): boolean {
  if (!inputUrl) return false;
  try {
    return VIDEO_EXT_RE.test(inputUrl);
  } catch (e) {
    return false;
  }
}

/**
 * Extract a display label from a URL (file name / last path segment).
 */
export function videoLabelFromUrl(inputUrl: string): string {
  try {
    const u = url.URL.parseURL(inputUrl);
    let p = decodeURIComponent(u.pathname);
    if (p.length === 0 || p === '/') {
      return u.hostname;
    }
    const idx = p.lastIndexOf('/');
    if (idx >= 0 && idx < p.length - 1) {
      return p.substring(idx + 1);
    }
    return p;
  } catch (e) {
    return inputUrl;
  }
}