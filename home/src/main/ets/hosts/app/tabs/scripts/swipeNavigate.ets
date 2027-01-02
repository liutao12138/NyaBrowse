/**
 * Swipe-to-navigate decision, kept pure so it can be unit-tested.
 *
 * The Web component's horizontal PanGesture (parallelGesture, so taps and
 * vertical scrolls still reach the page) reports its final offset here; a
 * left swipe past the threshold goes back, a right swipe goes forward.
 * Vertical-dominant gestures are page scrolls and never navigate.
 */

export const SWIPE_NAVIGATE_THRESHOLD: number = 72; // vp

export enum SwipeNavDecision {
  NONE = 0,
  BACK = 1,
  FORWARD = 2,
}

/**
 * @param offsetX Final horizontal offset of the gesture, in vp.
 * @param offsetY Final vertical offset of the gesture, in vp.
 * @param enabled Whether the swipe-to-navigate setting (#98) is on.
 * @param canBack Whether the current tab has a previous page.
 * @param canForward Whether the current tab has a next page.
 * @param threshold Distance in vp required to navigate.
 * @returns The navigation the swipe should trigger, or NONE.
 */
export function swipeNavigateDecision(
  offsetX: number, offsetY: number, enabled: boolean,
  canBack: boolean, canForward: boolean,
  threshold: number = SWIPE_NAVIGATE_THRESHOLD
): SwipeNavDecision {
  if (!enabled) {
    return SwipeNavDecision.NONE;
  }
  // Direction lock: a vertical-ish gesture (page scroll) never navigates.
  if (Math.abs(offsetX) < Math.abs(offsetY)) {
    return SwipeNavDecision.NONE;
  }
  if (Math.abs(offsetX) < threshold) {
    return SwipeNavDecision.NONE;
  }
  if (offsetX < 0 && canBack) {
    return SwipeNavDecision.BACK;
  }
  if (offsetX > 0 && canForward) {
    return SwipeNavDecision.FORWARD;
  }
  return SwipeNavDecision.NONE;
}
