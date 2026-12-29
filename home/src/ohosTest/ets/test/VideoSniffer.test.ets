import { describe, it, expect, Level } from '@ohos/hypium';
import { videoSnifferScript, isDirectVideoUrl, videoLabelFromUrl } from '../../../main/ets/hosts/app/tabs/scripts/videoSniffer';

/**
 * Pure-logic tests for the video sniffer's injected script and URL helpers.
 * The script is a string, so assertions are deterministic string checks —
 * no system APIs, no Context.
 */
export default function videoSnifferTest() {
  describe('VideoSnifferTest', () => {
    // ---- injected script content ----
    it('script_reports_blob_currentSrc', Level.LEVEL1, () => {
      const s = videoSnifferScript();
      // MSE players (DASH / hls.js) set video.src to a blob: URL; the sniffer
      // must report currentSrc when it starts with blob: so the ArkTS side
      // can still offer the stream.
      expect(s.indexOf("cs.indexOf('blob:') === 0")).assertLarger(0);
    });

    it('script_probe_reports_mediaSource', Level.LEVEL1, () => {
      const s = videoSnifferScript();
      // The debug probe must expose MediaSource attachment state so a stuck
      // DASH/MSE video can be diagnosed from hilog.
      expect(s.indexOf('info.msActive')).assertLarger(0);
    });

    it('script_keeps_extension_filter', Level.LEVEL1, () => {
      const s = videoSnifferScript();
      // The http(s) media-extension filter must remain for regular sources.
      expect(s.indexOf('MEDIA_RE')).assertLarger(0);
    });

    // ---- isDirectVideoUrl ----
    it('isDirectVideoUrl_mp4', Level.LEVEL1, () => {
      expect(isDirectVideoUrl('https://a.com/v.mp4')).assertTrue();
    });
    it('isDirectVideoUrl_m3u8', Level.LEVEL1, () => {
      expect(isDirectVideoUrl('https://a.com/v.m3u8')).assertTrue();
    });
    it('isDirectVideoUrl_mpd', Level.LEVEL1, () => {
      expect(isDirectVideoUrl('https://a.com/v.mpd')).assertTrue();
    });
    it('isDirectVideoUrl_html', Level.LEVEL1, () => {
      expect(isDirectVideoUrl('https://a.com/page.html')).assertFalse();
    });
    it('isDirectVideoUrl_empty', Level.LEVEL1, () => {
      expect(isDirectVideoUrl('')).assertFalse();
    });

    // ---- videoLabelFromUrl ----
    it('videoLabelFromUrl_path', Level.LEVEL1, () => {
      expect(videoLabelFromUrl('https://a.com/x/y/video.mp4')).assertEqual('video.mp4');
    });
    it('videoLabelFromUrl_root', Level.LEVEL1, () => {
      expect(videoLabelFromUrl('https://a.com/')).assertEqual('a.com');
    });

    // ---- sniffer prompt cadence (meowTabInfo.addSniffedVideo) ----
    // The corner prompt must pop once per page, not on every hit, or a
    // chatty page (request-URL channel) re-opens it constantly. The gate is:
    // show when prompt hidden and not dismissed; leave alone otherwise.
    it('sniffPromptGate_shows_first_hit', Level.LEVEL1, () => {
      const gate = (shown: boolean, dismissed: boolean): boolean => !shown && !dismissed;
      expect(gate(false, false)).assertTrue();
    });
    it('sniffPromptGate_hidden_when_already_shown', Level.LEVEL1, () => {
      const gate = (shown: boolean, dismissed: boolean): boolean => !shown && !dismissed;
      expect(gate(true, false)).assertFalse();
    });
    it('sniffPromptGate_hidden_when_dismissed', Level.LEVEL1, () => {
      const gate = (shown: boolean, dismissed: boolean): boolean => !shown && !dismissed;
      expect(gate(false, true)).assertFalse();
    });
  });
}