import { describe, it, expect, Level } from '@ohos/hypium';
import { pageVideoPauseScript, pageVideoResumeScript } from '../../../main/ets/hosts/app/tabs/scripts/pageVideoPause';

export default function pageVideoPauseTest() {
  describe('PageVideoPauseTest', () => {
    it('pause_pauses_all_videos_and_marks_state', Level.LEVEL1, () => {
      const s = pageVideoPauseScript();
      expect(s.includes("querySelectorAll('video')")).assertTrue();
      expect(s.includes('v.pause()')).assertTrue();
      expect(s.includes('__meowWasPlaying')).assertTrue();
      // Only videos that were actually playing get paused / counted.
      expect(s.includes('if (!v.paused)')).assertTrue();
    });

    it('pause_descends_into_same_origin_iframes', Level.LEVEL1, () => {
      const s = pageVideoPauseScript();
      expect(s.includes("querySelectorAll('iframe')")).assertTrue();
      expect(s.includes('contentDocument')).assertTrue();
    });

    it('resume_plays_only_marked_videos', Level.LEVEL1, () => {
      const s = pageVideoResumeScript();
      expect(s.includes('v.__meowWasPlaying')).assertTrue();
      expect(s.includes('v.play()')).assertTrue();
      // Markers cleared so a second close does not replay everything.
      expect(s.includes('v.__meowWasPlaying = false')).assertTrue();
    });

    it('resume_descends_into_iframes_and_handles_play_rejection', Level.LEVEL1, () => {
      const s = pageVideoResumeScript();
      expect(s.includes('contentDocument')).assertTrue();
      // play() returns a promise that may reject (autoplay policy).
      expect(s.includes('.catch(')).assertTrue();
    });

    it('both_scripts_are_single_iife_expressions', Level.LEVEL1, () => {
      // ArkWeb runJavaScript returns the last statement's value; a bare
      // statement list would lose the paused/resumed count.
      expect(pageVideoPauseScript().startsWith('(function ()')).assertTrue();
      expect(pageVideoResumeScript().startsWith('(function ()')).assertTrue();
    });
  });
}
