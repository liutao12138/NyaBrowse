import { fastbuffer } from "@kit.ArkTS";
import { meow, meowLevel } from "../../../../catstypicalframework/utils/catsLogger";
import { readArrayBuffer, saveHybrid } from "../../../../catstypicalframework/utils/storage";

/**
 * Enhanced ad defense: long-press element removal.
 *
 * The user long-presses an element (image, ad slot, anything) in the web and
 * picks "移除元素". The element is removed from the live page immediately, and
 * a signature of it is persisted to filesDir/element-guard.json. On every
 * later document start the injected script re-hides any element whose
 * signature matches, so the same kind of ad never shows up again.
 *
 * A signature is `tag#originHost|src` (or `tag#href` for anchors): the element
 * tag, the page origin, and the element's src/href. Two ads of the same type
 * on the same site share the signature, so one removal blocks the whole family.
 */

const GUARD_FILE_NAME: string = 'element-guard.json';
const MAX_SIGNATURES: number = 500;

/** In-memory cache of the persisted signatures, loaded once per process. */
let guardSignatures: string[] = [];
let guardLoaded: boolean = false;

/**
 * Loads the persisted signatures from disk. Safe to call repeatedly.
 *
 * @param filesDir The filesDir.
 */
export async function loadElementGuard(filesDir: string): Promise<void> {
  if (guardLoaded) return;
  guardLoaded = true;
  try {
    const buf = await readArrayBuffer(filesDir + '/' + GUARD_FILE_NAME);
    if (!buf) return;
    const text = fastbuffer.from(buf).toString();
    const parsed = JSON.parse(text) as string[];
    if (Array.isArray(parsed)) {
      guardSignatures = parsed;
      meow(`Element guard loaded ${guardSignatures.length} signatures.`, 'elementGuard', meowLevel.INFO);
    }
  } catch (e) {
    meow(`Element guard load failed: ${e}`, 'elementGuard', meowLevel.WARN);
  }
}

/**
 * Persists one signature. Deduplicates and caps the list.
 *
 * @param filesDir The filesDir.
 * @param signature The signature to add.
 */
export async function addElementGuardSignature(filesDir: string, signature: string): Promise<void> {
  if (!signature) return;
  if (guardSignatures.indexOf(signature) >= 0) return;
  guardSignatures.push(signature);
  if (guardSignatures.length > MAX_SIGNATURES) {
    guardSignatures = guardSignatures.slice(guardSignatures.length - MAX_SIGNATURES);
  }
  try {
    await saveHybrid(filesDir + '/' + GUARD_FILE_NAME, JSON.stringify(guardSignatures), true);
    meow(`Element guard saved signature [${signature}] (${guardSignatures.length} total).`, 'elementGuard', meowLevel.INFO);
  } catch (e) {
    meow(`Element guard save failed: ${e}`, 'elementGuard', meowLevel.ERROR);
  }
}

/**
 * The current signature list as JSON, for the virtual feed URL.
 *
 * @returns JSON array of signatures.
 */
export function elementGuardSignaturesJson(): string {
  return JSON.stringify(guardSignatures);
}

/**
 * Builds the document-start script that hides guarded elements. The script
 * fetches the signature list from the app's own element-guard.json (served by
 * the document-start script loader) and caches it in the page; re-runs on DOM
 * mutations so late-injected ads are caught too.
 *
 * @returns The script source.
 */
export function elementGuardDocumentStartScript(): string {
  return `(function () {
  var SIGS = [];
  try { SIGS = JSON.parse(localStorage.getItem('__meowElGuard') || '[]'); } catch (e) { SIGS = []; }
  var SET = {};
  for (var i = 0; i < SIGS.length; i++) SET[SIGS[i]] = true;
  function sigOf(el) {
    var tag = el.tagName ? el.tagName.toLowerCase() : '';
    var host = location.host || '';
    if (tag === 'img' || tag === 'iframe' || tag === 'video' || tag === 'source') {
      var src = el.getAttribute('src') || '';
      if (!src) return '';
      return tag + '#' + host + '|' + src;
    }
    if (tag === 'a') {
      var href = el.getAttribute('href') || '';
      if (!href) return '';
      return 'a#' + host + '|' + href;
    }
    return '';
  }
  function sweep() {
    var all = document.querySelectorAll('img,iframe,video,source,a');
    for (var j = 0; j < all.length; j++) {
      var el = all[j];
      var s = sigOf(el);
      if (s && SET[s] && el.style.display !== 'none') {
        el.style.display = 'none';
      }
    }
  }
  sweep();
  // Debounce: sweep() walks every img/iframe/video/source/a in the document,
  // so firing it per mutation batch made busy pages re-scan constantly.
  var sweepPending = false;
  var mo = new MutationObserver(function () {
    if (sweepPending) { return; }
    sweepPending = true;
    setTimeout(function () { sweepPending = false; sweep(); }, 100);
  });
  mo.observe(document.documentElement, { childList: true, subtree: true });
})();`;
}