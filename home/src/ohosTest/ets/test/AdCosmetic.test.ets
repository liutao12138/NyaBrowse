import { describe, it, expect, Level } from '@ohos/hypium';
import { adCosmeticDocumentStartScript, adCosmeticSelectors, isAdImageRequest } from '../../../main/ets/hosts/app/tabs/scripts/adCosmetic';

/**
 * Regression tests for the cosmetic ad filter.
 *
 * The rhpeda-style sites render gambling cards and full-screen popups
 * from same-origin data (`.tanchuang` / `.tc_content` / `.zhezhao`),
 * so network rules alone never hide them; ad images come from the
 * wcqp.rhpeda.com CDN. The filter must hide those containers and block
 * the ad images without touching player scripts (hls.min.js) or streams.
 */
export default function adCosmeticTest() {
  describe('AdCosmeticTest', () => {
    // ---- isAdImageRequest ----
    it('adImageFromWcqpBlocked', Level.LEVEL1, () => {
      expect(isAdImageRequest('https://wcqp.rhpeda.com/2026/pic/1.gif?x=1')).assertTrue();
      expect(isAdImageRequest('https://wcqp.rhpeda.com/img/a.jpg')).assertTrue();
      expect(isAdImageRequest('https://sub.rhpeda.com/a.png')).assertTrue();
      // Ad assets disguised as scripts: /2026/30212542271.js is an <img>.
      expect(isAdImageRequest('https://wcqp.rhpeda.com/2026/30212542271.js?123')).assertTrue();
    });

    it('playerScriptsAndStreamsPass', Level.LEVEL1, () => {
      expect(isAdImageRequest('https://wc.rhpeda.com/script/hls.min.js')).assertFalse();
      expect(isAdImageRequest('https://wcqp.rhpeda.com/script/hls.min.js')).assertFalse();
      expect(isAdImageRequest('https://wc.rhpeda.com/v/63393/index.m3u8')).assertFalse();
      expect(isAdImageRequest('https://wc.rhpeda.com/v/63393/0015.ts')).assertFalse();
      expect(isAdImageRequest('https://example.com/a.gif')).assertFalse();
      expect(isAdImageRequest('')).assertFalse();
    });

    // ---- selector list ----
    it('popupSelectorsPresent', Level.LEVEL1, () => {
      const sels = adCosmeticSelectors();
      expect(sels.indexOf('.tanchuang') >= 0).assertTrue();
      expect(sels.indexOf('.tc_content') >= 0).assertTrue();
      expect(sels.indexOf('.zhezhao') >= 0).assertTrue();
      expect(sels.indexOf('[id^="tanchuang"]') >= 0).assertTrue();
    });

    it('playerNeverInSelectorList', Level.LEVEL1, () => {
      const sels = adCosmeticSelectors();
      expect(sels.indexOf('video') < 0).assertTrue();
      expect(sels.indexOf('#player') < 0).assertTrue();
      for (const s of sels) {
        expect(/player|video/i.test(s)).assertFalse();
      }
    });

    // ---- generated script ----
    it('scriptContainsGuardAndObserver', Level.LEVEL1, () => {
      const js = adCosmeticDocumentStartScript();
      expect(js.indexOf('__meowAdCosmeticInstalled') >= 0).assertTrue();
      expect(js.indexOf('MutationObserver') >= 0).assertTrue();
      expect(js.indexOf('.tanchuang') >= 0).assertTrue();
      expect(js.indexOf("setProperty('display'") >= 0).assertTrue();
      expect(js.indexOf("closest('a')") >= 0).assertTrue();
    });
  });
}
