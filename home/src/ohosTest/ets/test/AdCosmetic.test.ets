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

    it('renamedFilesStillBlocked', Level.LEVEL1, () => {
      // Filename is not the discriminator: image extensions match any
      // name, and a year directory accepts letters/underscores too.
      expect(isAdImageRequest('https://wcqp.rhpeda.com/2026/abc123_def.js')).assertTrue();
      expect(isAdImageRequest('https://wcqp.rhpeda.com/2026/30212542271_1.jpg')).assertTrue();
      expect(isAdImageRequest('https://wcqp.rhpeda.com/2027/x9.js')).assertTrue();
      expect(isAdImageRequest('https://wcqp.rhpeda.com/img/random-name.webp')).assertTrue();
      // A plain script outside a year directory is not an ad image.
      expect(isAdImageRequest('https://wcqp.rhpeda.com/js/app.js')).assertFalse();
      expect(isAdImageRequest('https://wcqp.rhpeda.com/2026/common.js', '*/*')).assertTrue();
    });

    it('acceptHeaderMakesFilenameIrrelevant', Level.LEVEL1, () => {
      // <img> requests advertise image/...; scripts send */*.
      expect(isAdImageRequest('https://wcqp.rhpeda.com/anything/random-name.js', 'image/avif,image/webp,image/*,*/*;q=0.8')).assertTrue();
      expect(isAdImageRequest('https://wcqp.rhpeda.com/no-extension-here', 'image/*,*/*;q=0.8')).assertTrue();
      expect(isAdImageRequest('https://wcqp.rhpeda.com/js/app.js', '*/*')).assertFalse();
      expect(isAdImageRequest('https://wcqp.rhpeda.com/js/app.js', 'text/javascript,*/*;q=0.1')).assertFalse();
      // Player paths stay exempt even with an image Accept.
      expect(isAdImageRequest('https://wc.rhpeda.com/script/hls.min.js', 'image/*')).assertFalse();
      expect(isAdImageRequest('https://wc.rhpeda.com/v/63393/index.m3u8', 'image/*')).assertFalse();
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
      // Image sweep is filename-agnostic: any rhpeda image extension
      // (incl. avif) or any .js under a year directory.
      expect(js.indexOf('avif') >= 0).assertTrue();
      expect(js.indexOf('[A-Za-z0-9_-]') >= 0).assertTrue();
    });
  });
}
