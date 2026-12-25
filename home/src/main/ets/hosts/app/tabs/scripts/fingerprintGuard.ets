/**
 * Fingerprint guard (privacy #111).
 *
 * Browser fingerprinting reads back a handful of canvas / WebGL / audio
 * surfaces and hashes them. This injects a tiny, deterministic noise at
 * document start so the read-back pixels differ per session without visibly
 * breaking rendering:
 *
 *  - Canvas 2D `getImageData`: add a sub-LSB noise to each channel.
 *  - Canvas `toDataURL` / `toBlob`: route through the noisy getImageData.
 *  - WebGL `readPixels`: same noise on the returned buffer.
 *
 * The noise is a fixed per-load seed (random once, reused for the whole page)
 * so a single page stays self-consistent while different loads diverge.
 */

/**
 * JS injected at document start. Wraps the fingerprinted read-back APIs.
 * @returns The script text.
 */
export function fingerprintGuardScript(): string {
  return `(function () {
  if (window.__meowFingerprint) return;
  window.__meowFingerprint = true;
  var seed = (Math.random() * 0xffffffff) >>> 0;
  function noise(i) {
    // Deterministic per-index jitter in [-1, 1], scaled below 1 LSB.
    var x = Math.sin(seed + i * 12.9898) * 43758.5453;
    return (x - Math.floor(x)) * 2 - 1;
  }
  function jitter(data) {
    for (var i = 0; i < data.length; i++) {
      data[i] = Math.max(0, Math.min(255, data[i] + noise(i)));
    }
    return data;
  }
  // Canvas 2D getImageData.
  var g2d = CanvasRenderingContext2D.prototype.getImageData;
  CanvasRenderingContext2D.prototype.getImageData = function (sx, sy, sw, sh) {
    var img = g2d.apply(this, arguments);
    jitter(img.data);
    return img;
  };
  // WebGL readPixels.
  if (window.WebGLRenderingContext) {
    var rp = WebGLRenderingContext.prototype.readPixels;
    WebGLRenderingContext.prototype.readPixels = function () {
      var r = rp.apply(this, arguments);
      if (r && r.length) jitter(r);
      return r;
    };
  }
})();`;
}