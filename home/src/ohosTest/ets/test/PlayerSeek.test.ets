import { describe, it, expect, Level } from '@ohos/hypium';
import {
  playerSeekTargetForOffset,
  playerSeekApplyInertia,
  playerSeekSensitivity,
  playerSeekInertiaFactor,
  playerSeekInertiaThreshold,
  playerVerticalValueForOffset,
  playerVerticalSensitivity,
  playerTimeLabel
} from '../../../main/ets/hosts/app/tabs/scripts/playerSeek';

/**
 * Pure-logic tests for the video player's seek gesture mapping. Locks the
 * "drag slowly, read clearly" tuning: a full-width drag sweeps only part of
 * the video, and inertia stays gentle so a flick does not overshoot.
 */
export default function playerSeekTest() {
  describe('PlayerSeekTest', () => {
    // ---- playerSeekTargetForOffset ----
    it('offset_zeroStaysAtStart', Level.LEVEL1, () => {
      expect(playerSeekTargetForOffset(0, 800, 120, 600)).assertEqual(120);
    });
    it('offset_rightAdvances', Level.LEVEL1, () => {
      // 100vp right on an 800vp area with sensitivity 1.4 sweeps
      // 100 / (800 * 1.4) of the duration.
      const got = playerSeekTargetForOffset(100, 800, 120, 600);
      const want = 120 + 600 * (100 / (800 * playerSeekSensitivity));
      expect(got).assertLarger(want - 0.001);
      expect(want + 0.001).assertLarger(got);
    });
    it('offset_leftRewinds', Level.LEVEL1, () => {
      expect(120).assertLarger(playerSeekTargetForOffset(-100, 800, 120, 600));
    });
    it('offset_fullWidthDoesNotSweepAll', Level.LEVEL1, () => {
      // Sensitivity > 1: dragging the full width must not reach the end.
      expect(600).assertLarger(playerSeekTargetForOffset(800, 800, 0, 600));
    });
    it('offset_clampsToDuration', Level.LEVEL1, () => {
      expect(playerSeekTargetForOffset(5000, 800, 590, 600)).assertEqual(600);
    });
    it('offset_clampsToZero', Level.LEVEL1, () => {
      expect(playerSeekTargetForOffset(-5000, 800, 10, 600)).assertEqual(0);
    });
    it('offset_invalidDuration', Level.LEVEL1, () => {
      expect(playerSeekTargetForOffset(100, 800, 120, 0)).assertEqual(0);
      expect(playerSeekTargetForOffset(100, 800, 120, NaN)).assertEqual(0);
    });

    // ---- playerSeekApplyInertia ----
    it('inertia_slowReleaseAddsNothing', Level.LEVEL1, () => {
      expect(playerSeekApplyInertia(120, playerSeekInertiaThreshold - 1, 600))
        .assertEqual(120);
    });
    it('inertia_fastFlickAddsJump', Level.LEVEL1, () => {
      const got = playerSeekApplyInertia(120, 2000, 600);
      expect(got).assertEqual(120 + 2000 * playerSeekInertiaFactor);
    });
    it('inertia_clampsToDuration', Level.LEVEL1, () => {
      expect(playerSeekApplyInertia(590, 5000, 600)).assertEqual(600);
    });
    it('inertia_clampsToZero', Level.LEVEL1, () => {
      expect(playerSeekApplyInertia(10, -5000, 600)).assertEqual(0);
    });
    it('inertia_invalidDuration', Level.LEVEL1, () => {
      expect(playerSeekApplyInertia(120, 2000, 0)).assertEqual(0);
    });
    it('inertia_gentle', Level.LEVEL1, () => {
      // A 2000 vp/s flick must not jump more than 30s.
      expect(30).assertLarger(playerSeekApplyInertia(0, 2000, 600));
    });

    // ---- playerVerticalValueForOffset ----
    it('vertical_zeroOffsetStaysAtStart', Level.LEVEL1, () => {
      expect(playerVerticalValueForOffset(0, 800, 0.5, playerVerticalSensitivity))
        .assertEqual(0.5);
    });
    it('vertical_dragUpRaises', Level.LEVEL1, () => {
      // 100vp up on an 800vp area with sensitivity 2 moves only 1/16 of range.
      const got = playerVerticalValueForOffset(-100, 800, 0.5, playerVerticalSensitivity);
      const want = 0.5 + 100 / (800 * playerVerticalSensitivity);
      expect(got).assertLarger(want - 0.001);
      expect(want + 0.001).assertLarger(got);
    });
    it('vertical_dragDownLowers', Level.LEVEL1, () => {
      expect(0.5).assertLarger(playerVerticalValueForOffset(100, 800, 0.5, playerVerticalSensitivity));
    });
    it('vertical_repeatedUpdatesDoNotCompound', Level.LEVEL1, () => {
      // Regression: the old code re-applied the cumulative offset to the
      // already-updated value on every onActionUpdate, so the same offset
      // must always map to the same result from the gesture-start value.
      const first = playerVerticalValueForOffset(-100, 800, 0.5, playerVerticalSensitivity);
      const second = playerVerticalValueForOffset(-100, 800, 0.5, playerVerticalSensitivity);
      expect(first).assertEqual(second);
      // And a half-height drag must not slam the value to the end.
      expect(1).assertLarger(playerVerticalValueForOffset(-400, 800, 0.5, playerVerticalSensitivity));
    });
    it('vertical_clampsToRange', Level.LEVEL1, () => {
      expect(playerVerticalValueForOffset(-5000, 800, 0.5, playerVerticalSensitivity)).assertEqual(1);
      expect(playerVerticalValueForOffset(5000, 800, 0.5, playerVerticalSensitivity)).assertEqual(0);
    });
    it('vertical_invalidAreaKeepsStart', Level.LEVEL1, () => {
      expect(playerVerticalValueForOffset(-100, 0, 0.5, playerVerticalSensitivity)).assertEqual(0.5);
    });

    // ---- playerTimeLabel ----
    it('timeLabel_minutesSeconds', Level.LEVEL1, () => {
      expect(playerTimeLabel(125)).assertEqual('2:05');
    });
    it('timeLabel_zero', Level.LEVEL1, () => {
      expect(playerTimeLabel(0)).assertEqual('0:00');
    });
    it('timeLabel_nan', Level.LEVEL1, () => {
      expect(playerTimeLabel(NaN)).assertEqual('0:00');
    });
  });
}
