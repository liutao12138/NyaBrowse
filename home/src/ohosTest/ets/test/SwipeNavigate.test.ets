import { describe, it, expect, Level } from '@ohos/hypium';
import { swipeNavigateDecision, SwipeNavDecision, SWIPE_NAVIGATE_THRESHOLD } from '../../../main/ets/hosts/app/tabs/scripts/swipeNavigate';

/**
 * Regression tests for swipe-to-navigate.
 *
 * The Web component uses parallelGesture for the horizontal swipe so taps
 * and vertical scrolls still reach the page; this pure decision guards the
 * navigation half: left past threshold goes back, right goes forward,
 * vertical-dominant or short swipes never navigate.
 */
export default function swipeNavigateTest() {
  describe('SwipeNavigateTest', () => {
    it('disabledNeverNavigates', Level.LEVEL1, () => {
      expect(swipeNavigateDecision(-200, 0, false, true, true)).assertEqual(SwipeNavDecision.NONE);
      expect(swipeNavigateDecision(200, 0, false, true, true)).assertEqual(SwipeNavDecision.NONE);
    });

    it('verticalDominantNeverNavigates', Level.LEVEL1, () => {
      // A page scroll (mostly vertical) must not trigger navigation.
      expect(swipeNavigateDecision(-90, 120, true, true, true)).assertEqual(SwipeNavDecision.NONE);
      expect(swipeNavigateDecision(90, -120, true, true, true)).assertEqual(SwipeNavDecision.NONE);
    });

    it('belowThresholdNeverNavigates', Level.LEVEL1, () => {
      expect(swipeNavigateDecision(-(SWIPE_NAVIGATE_THRESHOLD - 1), 0, true, true, true)).assertEqual(SwipeNavDecision.NONE);
      expect(swipeNavigateDecision(SWIPE_NAVIGATE_THRESHOLD - 1, 0, true, true, true)).assertEqual(SwipeNavDecision.NONE);
    });

    it('leftSwipeGoesBackRightSwipeGoesForward', Level.LEVEL1, () => {
      expect(swipeNavigateDecision(-SWIPE_NAVIGATE_THRESHOLD, 0, true, true, true)).assertEqual(SwipeNavDecision.BACK);
      expect(swipeNavigateDecision(SWIPE_NAVIGATE_THRESHOLD, 0, true, true, true)).assertEqual(SwipeNavDecision.FORWARD);
      expect(swipeNavigateDecision(-300, 10, true, true, true)).assertEqual(SwipeNavDecision.BACK);
      expect(swipeNavigateDecision(300, -10, true, true, true)).assertEqual(SwipeNavDecision.FORWARD);
    });

    it('noHistoryMeansNoNavigation', Level.LEVEL1, () => {
      expect(swipeNavigateDecision(-200, 0, true, false, true)).assertEqual(SwipeNavDecision.NONE);
      expect(swipeNavigateDecision(200, 0, true, true, false)).assertEqual(SwipeNavDecision.NONE);
    });
  });
}
