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
        // MSE players (DASH / hls.js) set video.src to a blob: URL, which the
        // extension filter below would drop. Report currentSrc when it is not
        // a plain http(s) media URL so the ArkTS side can offer it anyway.
        try {
          var cs = el.currentSrc;
          if (cs && cs.indexOf('blob:') === 0) reportVideo(cs, tag === 'VIDEO' ? 'video' : 'audio');
        } catch (e) {}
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

  // Players are often built inside an iframe (maccms sites document.write an
  // <iframe> around AliPlayer / DPlayer), and a MutationObserver on the main
  // document never sees nodes in another document. Walk same-origin iframes so
  // their <video>/<source> nodes are sniffed too. Cross-origin frames throw on
  // contentDocument access and are simply skipped.
  function scanFrames() {
    try {
      var fs = document.querySelectorAll('iframe');
      for (var i = 0; i < fs.length; i++) {
        try {
          var d = fs[i].contentDocument;
          if (!d) continue;
          scanRoot(d);
        } catch (e) {}
      }
    } catch (e) {}
  }

  function scanAll() {
    try {
      scanRoot(document);
      scanFrames();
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
    // Also watch same-origin frames: the observer above is bound to THIS
    // document, so a <video> created inside an iframe never reaches it.
    window.__meowSniffFrameObs = [];
    try {
      var ifs = document.querySelectorAll('iframe');
      for (var fi = 0; fi < ifs.length; fi++) {
        try {
          var fd = ifs[fi].contentDocument;
          if (!fd || !fd.documentElement) continue;
          window.__meowSniffFrameObs.push(mo);
          mo.observe(fd.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['src', 'data-src', 'srcset', 'data-video', 'data-url'] });
        } catch (e) {}
      }
    } catch (e) {}
  } catch (e) {}

  // Periodic DOM re-scan (lazy players / SPA content). The MutationObserver
  // above catches most insertions live; this is a backstop for players built
  // lazily, so it can run less often without missing them.
  setInterval(scanAll, 5000);
  scanAll();

  // Hook video.play()/pause() to record whether the player actually
  // tries to play, and whether play() resolves or rejects.
  try {
    var _vp = HTMLMediaElement.prototype.play;
    HTMLMediaElement.prototype.play = function() {
      window.__meowPlayCalls = (window.__meowPlayCalls || 0) + 1;
      var p = _vp.apply(this, arguments);
      try {
        if (p && p.then) {
          p.then(function() { window.__meowPlayResult = 'resolved'; },
                 function(e) { window.__meowPlayResult = 'rejected:' + (e && e.name ? e.name : e); });
        }
      } catch (e) {}
      return p;
    };
    var _vpa = HTMLMediaElement.prototype.pause;
    HTMLMediaElement.prototype.pause = function() {
      window.__meowPauseCalls = (window.__meowPauseCalls || 0) + 1;
      return _vpa.apply(this, arguments);
    };
  } catch (e) {}

  // Auto-rescue: DPlayer's play() promise gets AbortError on ArkWeb (src is
  // re-set during Hls attach), and its catch() calls pause(), so the video
  // never starts. Watch for a loaded-but-paused video and retry play() a few
  // times until it sticks.
  try {
    var _rescueTried = 0;
    setInterval(function() {
      try {
        var v = document.querySelector('video');
        if (!v) return;
        if (v.paused && v.readyState >= 2 && v.currentTime === 0 && _rescueTried < 12) {
          _rescueTried++;
          var p = v.play();
          if (p && p.catch) p.catch(function() {});
        }
      } catch (e) {}
    }, 1500);
  } catch (e) {}

  // Debug probe: report MSE / video playback state so the ArkTS side
  // can log why a video may be stuck.
  setInterval(function() {
    try {
      var v = document.querySelector('video');
      var info = {
        hasVideo: !!v,
        nVideo: document.querySelectorAll('video').length,
        nIframe: document.querySelectorAll('iframe').length,
        ms: !!(self.MediaSource || self.WebKitMediaSource),
        hls: !!(window.Hls && window.Hls.isSupported && window.Hls.isSupported()),
        src: v ? String(v.currentSrc || v.src || '').slice(0, 120) : '',
        rs: v ? v.readyState : -1,
        paused: v ? v.paused : null,
        ct: v ? v.currentTime : -1,
        dur: v ? v.duration : -1,
        err: v && v.error ? (v.error.code + ':' + (v.error.message || '')) : null
      };
      info.playCalls = window.__meowPlayCalls || 0;
      info.pauseCalls = window.__meowPauseCalls || 0;
      info.playResult = window.__meowPlayResult || null;
      // MSE state: whether a MediaSource is attached and what it feeds.
      try {
        info.msActive = !!(v && v.media && v.media.readyState);
        info.msType = v && v.media && v.media.sourceBuffer ? 'sb' : '';
      } catch (e) {}
      // Dig into the captured Hls instance to read its state.
      try {
        var hlsInst = window.__meowHls || null;
        if (hlsInst) {
          info.hlsStarted = hlsInst.started;
          info.hlsManifest = window.__meowHlsManifest || 0;
          info.hlsLevel = window.__meowHlsLevel || 0;
          info.hlsFrag = window.__meowHlsFrag || 0;
          info.hlsErr = window.__meowHlsErr || null;
          try {
            var b = hlsInst.media ? hlsInst.media.buffered : null;
            if (b && b.length) {
              var out = [];
              for (var i = 0; i < b.length; i++) out.push(b.start(i).toFixed(1) + '-' + b.end(i).toFixed(1));
              info.buffered = out.join(',');
            } else info.buffered = 'empty';
          } catch (e) { info.buffered = 'ERR'; }
          try {
            info.levels = hlsInst.levels ? hlsInst.levels.length : -1;
            info.curLevel = hlsInst.currentLevel;
          } catch (e) {}
        } else {
          info.hlsInst = 'none';
        }
      } catch (e) { info.dpErr = e.message; }
      window.__meowVideoProbe = JSON.stringify(info);
    } catch (e) { window.__meowVideoProbe = 'ERR:' + e.message; }
  }, 4000);

  // Hook window.Hls so we can capture the instance the player creates and
  // log its events / errors (Hls.js console output doesn't reach hilog).
  try {
    var _Hls = window.Hls;
    if (_Hls) {
      var Wrapped = function(cfg) {
        var inst = new _Hls(cfg);
        window.__meowHls = inst;
        try {
          inst.on(_Hls.Events.ERROR, function(_e, data) {
            window.__meowHlsErr = (data && data.details ? data.details : '?') +
              ' fatal=' + (data && data.fatal) +
              ' msg=' + (data && data.reason ? String(data.reason).slice(0, 120) : '');
          });
          inst.on(_Hls.Events.MANIFEST_PARSED, function() { window.__meowHlsManifest = 1; });
          inst.on(_Hls.Events.LEVEL_LOADED, function() { window.__meowHlsLevel = 1; });
          inst.on(_Hls.Events.FRAG_BUFFERED, function() { window.__meowHlsFrag = 1; });
        } catch (e) {}
        return inst;
      };
      Wrapped.prototype = _Hls.prototype;
      Wrapped.isSupported = _Hls.isSupported;
      window.Hls = Wrapped;
    }
  } catch (e) {}
})();
`;
}

/**
 * The media bridge injected into the in-page video player's own Web.
 *
 * The player overlay is a plain `Web({ src: mediaUrl })`: ArkWeb builds a
 * native video control around it, whose progress bar can be clicked anywhere
 * but barely follows a finger drag. So the overlay draws its own slider and
 * this script keeps it in sync with the real <video> element:
 *  - polls currentTime / duration / paused (250ms) and publishes them to
 *    `window.__meowMediaState`, which the ArkTS side reads via runJavaScript;
 *  - exposes `window.__meowMediaSeek(t)` so a slider drag can jump instantly
 *    (sets currentTime right away, then reports back).
 *
 * NOTE: only the FIRST <video> in the document is used. The player Web loads
 * a bare media URL, so there is exactly one video element in practice.
 */
export function videoMediaBridgeScript(): string {
  return `
(function() {
  if (window.__meowMediaBridgeInstalled) return;
  window.__meowMediaBridgeInstalled = true;

  function getVideo() {
    try { return document.querySelector('video'); } catch (e) { return null; }
  }

  function publish() {
    try {
      var v = getVideo();
      // Return the OBJECT, not JSON.stringify: ArkWeb serializes objects
      // natively, and a pre-stringified string arrives double-quoted, which
      // makes the ArkTS-side JSON.parse fail silently.
      window.__meowMediaState = {
        t: v ? v.currentTime : 0,
        d: v && isFinite(v.duration) ? v.duration : 0,
        p: v ? v.paused : true,
        r: v ? v.playbackRate : 1
      };
    } catch (e) {
      window.__meowMediaState = { t: 0, d: 0, p: true, r: 1 };
    }
  }

  window.__meowMediaSeek = function(t) {
    try {
      var v = getVideo();
      if (!v) return false;
      v.currentTime = t;
      publish();
      return true;
    } catch (e) { return false; }
  };

  window.__meowMediaToggle = function() {
    try {
      var v = getVideo();
      if (!v) return false;
      if (v.paused) {
        var p = v.play();
        if (p && p.catch) p.catch(function() {});
      } else {
        v.pause();
      }
      publish();
      return true;
    } catch (e) { return false; }
  };

  // Playback rate mirror: the transport bar's speed button cycles through
  // the supported rates and sets this on the <video> element.
  window.__meowMediaRate = function(r) {
    try {
      var v = getVideo();
      if (!v) return false;
      v.playbackRate = Math.min(16, Math.max(0.0625, r));
      return true;
    } catch (e) { return false; }
  };

  // Volume mirror: the right-half pan gesture in MeowVideoPlayer drives this,
  // which sets the <video> element's volume (0..1).
  window.__meowMediaVolume = function(v) {
    try {
      var el = getVideo();
      if (!el) return false;
      el.volume = Math.min(1, Math.max(0, v));
      return true;
    } catch (e) { return false; }
  };

  // Frame grabber for the progress-bar long-press preview. Uses a hidden,
  // muted preview <video> (same src) so grabbing a frame does not disturb the
  // playing video. Returns a dataURL via the callback, or null on failure.
  var previewVideo = null;
  function ensurePreview() {
    if (previewVideo) return previewVideo;
    var src = getVideo() ? getVideo().currentSrc : '';
    if (!src) return null;
    previewVideo = document.createElement('video');
    previewVideo.src = src;
    previewVideo.muted = true;
    previewVideo.preload = 'auto';
    previewVideo.crossOrigin = 'anonymous';
    previewVideo.style.position = 'fixed';
    previewVideo.style.right = '0';
    previewVideo.style.bottom = '0';
    previewVideo.style.width = '32px';
    previewVideo.style.height = '18px';
    previewVideo.style.zIndex = '-1';
    previewVideo.style.pointerEvents = 'none';
    document.body.appendChild(previewVideo);
    return previewVideo;
  }

  // Returns a Promise resolving to a dataURL (or null). ArkWeb serialises the
  // resolved value back to the ArkTS .then() callback.
  window.__meowMediaFrame = function(t) {
    return new Promise(function(resolve) {
      try {
        var pv = ensurePreview();
        if (!pv) { resolve(null); return; }
        var grab = function() {
          try {
            var canvas = document.createElement('canvas');
            canvas.width = pv.videoWidth || 320;
            canvas.height = pv.videoHeight || 180;
            var ctx = canvas.getContext('2d');
            ctx.drawImage(pv, 0, 0, canvas.width, canvas.height);
            var url = canvas.toDataURL('image/jpeg', 0.7);
            // Preview variant: 320x180 JPEG. ArkUI Image() renders a PixelMap
            // built from these bytes (not a runtime dataURL string), and the
            // larger frame keeps the long-press preview readable mid-drag.
            var small = '';
            try {
              var sc = document.createElement('canvas');
              sc.width = 320; sc.height = 180;
              sc.getContext('2d').drawImage(pv, 0, 0, 320, 180);
              small = sc.toDataURL('image/jpeg', 0.85);
              // Pure base64 body: ArkUI Image() renders a PixelMap built from
              // these bytes, but not a runtime dataURL string.
              window.__meowFrameB64 = small.split(',')[1] || '';
            } catch (e) { small = ''; }
            window.__meowFrameResult = url;
            window.__meowFrameSmall = small;
            window.__meowFrameDiag = 'rs=' + pv.readyState + ' vw=' + pv.videoWidth +
              ' ct=' + pv.currentTime.toFixed(2) + ' len=' + url.length +
              ' slen=' + small.length + ' pre=' + url.slice(0, 40);
            resolve(url);
          } catch (e) { window.__meowFrameDiag = 'ERR:' + e.message; resolve(null); }
        };
        var seekTo = function() {
          if (Math.abs(pv.currentTime - t) < 0.05 && pv.readyState >= 2) {
            grab();
          } else {
            pv.onseeked = function() {
              // Give the decoder one frame to paint before drawing.
              setTimeout(grab, 60);
            };
            pv.currentTime = t;
          }
        };
        // The preview video loads asynchronously; wait for it to be ready
        // before seeking, otherwise onseeked may never fire.
        if (pv.readyState >= 2) {
          seekTo();
        } else {
          pv.onloadeddata = seekTo;
        }
      } catch (e) { resolve(null); }
    });
  };

  // A plain timer covers every case: duration arriving late (HLS / progressive
  // download), seeks made from the NATIVE control bar, and play/pause made
  // from it. Event listeners would miss the native bar entirely.
  setInterval(publish, 250);
  publish();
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