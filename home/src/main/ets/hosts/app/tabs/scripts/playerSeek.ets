/**
 * Pure helpers for the video player's horizontal seek gesture.
 *
 * Kept free of ArkUI / system APIs so the mapping from finger offset and
 * release velocity to a target playback time can be unit-tested directly
 * (see PlayerSeek.test.ets). MeowVideoPlayer feeds the gesture events in;
 * the sensitivity / inertia tuning lives here.
 */

/**
 * Horizontal seek sensitivity: how much of a full-width horizontal drag maps
 * to a full 0..duration sweep. 1.4 means a full screen width sweeps only
 * ~71% of the video, so a small drag moves the playhead slowly and the user
 * can land on a precise position.
 */
export const playerSeekSensitivity = 1.4;

/**
 * Inertia: a fast flick adds an extra jump on release. The added amount is
 * the release velocity (vp/s) times this factor, in seconds of playback.
 * A flick of ~2000 vp/s therefore adds ~2000 * 0.01 = 20s.
 */
export const playerSeekInertiaFactor = 0.01;

/**
 * Below this release velocity (vp/s) no inertia is added — a slow drag just
 * lands where it was dragged to.
 */
export const playerSeekInertiaThreshold = 600;

/**
 * Map a horizontal drag offset (vp, relative to the gesture area) to a seek
 * target. Dragging right advances, dragging left rewinds; the offset is
 * scaled by the gesture-area width and the sensitivity, then added to the
 * position the gesture started from, clamped to 0..duration.
 */
export function playerSeekTargetForOffset(offsetX: number, areaWidthVp: number,
  startSeconds: number, duration: number): number {
  if (!isFinite(duration) || duration <= 0) return 0;
  const frac = offsetX / (areaWidthVp * playerSeekSensitivity);
  return Math.min(duration, Math.max(0, startSeconds + frac * duration));
}

/**
 * Add the inertia jump for a release velocity to a seek target, clamped to
 * 0..duration. Velocities below the threshold add nothing.
 */
export function playerSeekApplyInertia(target: number, velocityX: number,
  duration: number): number {
  if (!isFinite(duration) || duration <= 0) return 0;
  if (Math.abs(velocityX) <= playerSeekInertiaThreshold) return target;
  const withInertia = target + velocityX * playerSeekInertiaFactor;
  return Math.min(duration, Math.max(0, withInertia));
}

/**
 * Vertical-gesture sensitivity: how many screen heights of vertical drag map
 * to a full 0..1 sweep of volume / brightness. 2 means a full-height drag
 * moves the value by only half the range, so a thumb-sized drag nudges by a
 * few percent instead of snapping to the end.
 */
export const playerVerticalSensitivity = 2;

/**
 * Map a vertical drag offset (vp, relative to the gesture area) to a new
 * volume / brightness value. Dragging up (negative offsetY) raises the
 * value, dragging down lowers it. The result is always derived from the
 * value captured when the gesture started — never from the value of the
 * previous update — so repeated onActionUpdate events do not compound the
 * offset (the old code re-applied the cumulative offset on every update,
 * which slammed the value to 0 / 1 after a couple of finger moves).
 * Clamped to 0..1.
 */
export function playerVerticalValueForOffset(offsetY: number, areaHeightVp: number,
  startValue: number, sensitivity: number): number {
  if (!isFinite(areaHeightVp) || areaHeightVp <= 0 || !isFinite(sensitivity) || sensitivity <= 0) {
    return Math.min(1, Math.max(0, startValue));
  }
  const frac = offsetY / (areaHeightVp * sensitivity);
  return Math.min(1, Math.max(0, startValue - frac));
}

/**
 * Format seconds as m:ss (falls back to 0:00 for NaN / Infinity).
 */
export function playerTimeLabel(seconds: number): string {
  if (!isFinite(seconds) || seconds < 0) seconds = 0;
  const total = Math.floor(seconds);
  const m = Math.floor(total / 60);
  const s = total % 60;
  return `${m}:${s < 10 ? '0' : ''}${s}`;
}
