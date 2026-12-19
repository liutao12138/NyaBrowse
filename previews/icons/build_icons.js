/**
 * build_icons.js — regenerate the whole icon set from the two SVG sources.
 *
 * Run from anywhere:  node previews/icons/build_icons.js
 * (requires `sharp`, installed in the parent workspace)
 *
 * Sources
 *   logo.svg        — full icon: squircle background + mark
 *   logo_mark.svg   — mark only, transparent canvas, already inset to the
 *                     ~62% safe zone the HarmonyOS layered-icon mask expects
 *
 * Outputs
 *   AppScope/resources/base/media/background.png   1024  solid deep green
 *   AppScope/resources/base/media/foreground.png   1024  transparent + mark
 *   home/src/main/resources/base/media/background.png   (copy)
 *   home/src/main/resources/base/media/foreground.png   (copy)
 *   home/src/main/resources/base/media/startIcon.png 512  splash / shortcut fallback
 *   previews/icons/out/*.png   16..512 exports for docs, stores and favicons
 */
const path = require('path');
const fs = require('fs');
const sharp = require('sharp');

const ICONS = __dirname;
const REPO = path.resolve(ICONS, '..', '..');

const SVG_FULL = path.join(ICONS, 'logo.svg');
const SVG_MARK = path.join(ICONS, 'logo_mark.svg');

// The layered background is a flat tone matching the squircle's mid-green,
// not the gradient: the launcher composites it under the mark at any size and
// a gradient banding would show through the mask edge.
const BG = '#243A2D';
const LAYER_SIZE = 1024;

const MODULE_MEDIA = path.join(REPO, 'home/src/main/resources/base/media');
const APP_SCOPE_MEDIA = path.join(REPO, 'AppScope/resources/base/media');
const OUT = path.join(ICONS, 'out');

// Sizes worth keeping: launcher densities, store listings, and favicon staples.
const EXPORT_SIZES = [16, 24, 32, 48, 64, 96, 128, 192, 256, 512];

async function main() {
  fs.mkdirSync(OUT, { recursive: true });

  // ── Layered icon: background layer ──
  const bgPng = await sharp({
    create: { width: LAYER_SIZE, height: LAYER_SIZE, channels: 4, background: BG },
  })
    .png()
    .toBuffer();

  // ── Layered icon: foreground layer ──
  // logo_mark.svg already carries the inset transform, so render 1:1.
  const fgPng = await sharp(SVG_MARK, { density: 96 })
    .resize(LAYER_SIZE, LAYER_SIZE)
    .png()
    .toBuffer();

  // Sanity check: the mark must stay inside the safe zone. Measure the opaque
  // bounding box and warn if it grows past the mask instead of failing silently.
  const { data, info } = await sharp(fgPng).raw().toBuffer({ resolveWithObject: true });
  let minX = Infinity, minY = Infinity, maxX = -1, maxY = -1;
  for (let y = 0; y < info.height; y++) {
    for (let x = 0; x < info.width; x++) {
      if (data[(y * info.width + x) * info.channels + 3] > 128) {
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
  }
  const ratio = Math.max(maxX - minX, maxY - minY) / info.height;
  console.log(`foreground safe zone: content ${Math.round(ratio * 100)}% of canvas` +
    (ratio > 0.68 ? '  ⚠ may be clipped by the launcher mask' : '  ✓'));

  // ── Write both module copies ──
  for (const dir of [APP_SCOPE_MEDIA, MODULE_MEDIA]) {
    await sharp(bgPng).toFile(path.join(dir, 'background.png'));
    await sharp(fgPng).toFile(path.join(dir, 'foreground.png'));
    console.log(`  layered → ${path.relative(REPO, dir)}`);
  }

  // ── Splash / shortcut fallback icon ──
  // meowTabInfo.pathOfShortcutIcon() reads $r('app.media.startIcon') and feeds
  // it to the desktop shortcut API, so this one must be the full squircle.
  await sharp(SVG_FULL, { density: 96 })
    .resize(512, 512)
    .png()
    .toFile(path.join(MODULE_MEDIA, 'startIcon.png'));
  console.log('  startIcon.png 512x512 → home module');

  // ── Exports for docs / stores ──
  for (const size of EXPORT_SIZES) {
    await sharp(SVG_FULL, { density: 96 })
      .resize(size, size)
      .png()
      .toFile(path.join(OUT, `nya_${size}.png`));
  }
  // Mark-only variants, for places that supply their own background.
  for (const size of [128, 256, 512]) {
    await sharp(SVG_MARK, { density: 96 })
      .resize(size, size)
      .png()
      .toFile(path.join(OUT, `nya_mark_${size}.png`));
  }
  // A single composite preview of the layered icon as the launcher draws it.
  const layered = await sharp(bgPng).composite([{ input: fgPng, blend: 'over' }]).png().toBuffer();
  await sharp(layered).resize(512, 512).png().toFile(path.join(OUT, 'nya_layered_preview.png'));
  console.log(`  ${EXPORT_SIZES.length + 4} exports → previews/icons/out/`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});