/**
 * Page-video pause / resume helpers.
 *
 * When a sniffed video opens in the MeowVideoPlayer overlay, the original
 * page's own <video> elements keep playing underneath — two streams at once,
 * double sound and double bandwidth. So opening the overlay pauses every
 * <video> in the page (including same-origin iframes, where most site
 * players live) and remembers which ones were actually playing; closing the
 * overlay resumes exactly those, leaving already-paused videos alone.
 *
 * Both scripts are single IIFE expressions: ArkWeb's runJavaScript returns
 * the value of the last statement, so a bare statement list would lose it.
 * Cross-origin iframes are unreachable (contentDocument throws) and are
 * skipped — their players keep their own state.
 */

/**
 * Pause every <video> in the page, marking `__meowWasPlaying` on each so the
 * resume script can tell apart "was playing" from "already paused".
 * Returns the number of videos that were playing.
 */
export function pageVideoPauseScript(): string {
  return `(function () {
    var paused = 0;
    function visit(doc) {
      if (!doc) return;
      try {
        var videos = doc.querySelectorAll('video');
        for (var i = 0; i < videos.length; i++) {
          var v = videos[i];
          try {
            v.__meowWasPlaying = !v.paused;
            if (!v.paused) { v.pause(); paused++; }
          } catch (e) {}
        }
      } catch (e) {}
      try {
        var frames = doc.querySelectorAll('iframe');
        for (var j = 0; j < frames.length; j++) {
          try { visit(frames[j].contentDocument); } catch (e) {}
        }
      } catch (e) {}
    }
    try { visit(document); } catch (e) {}
    return paused;
  })()`;
}

/**
 * Resume only the videos the pause script marked as playing, then clear the
 * markers. Returns the number resumed.
 */
export function pageVideoResumeScript(): string {
  return `(function () {
    var resumed = 0;
    function visit(doc) {
      if (!doc) return;
      try {
        var videos = doc.querySelectorAll('video');
        for (var i = 0; i < videos.length; i++) {
          var v = videos[i];
          try {
            if (v.__meowWasPlaying) {
              v.__meowWasPlaying = false;
              var p = v.play();
              if (p && p.catch) { p.catch(function () {}); }
              resumed++;
            }
          } catch (e) {}
        }
      } catch (e) {}
      try {
        var frames = doc.querySelectorAll('iframe');
        for (var j = 0; j < frames.length; j++) {
          try { visit(frames[j].contentDocument); } catch (e) {}
        }
      } catch (e) {}
    }
    try { visit(document); } catch (e) {}
    return resumed;
  })()`;
}
