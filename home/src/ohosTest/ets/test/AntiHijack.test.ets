import { describe, it, expect, Level } from '@ohos/hypium';
import { antiHijackDocumentStartScript, isScriptInjection, meowOwnScriptTable, setAntiHijackDomReadyForTest, setAntiHijackRememberedForTest } from '../../../main/ets/hosts/app/tabs/scripts/antiHijack';

/**
 * Pure-logic tests for the anti-hijack script blocker.
 *
 * The regression these cover: a same-domain script the page itself declares
 * (smile.wolfsexuno.buzz's webloader/loader-v2.js, which renders the whole
 * page via document.write) was blocked because the declaration table had not
 * been filled yet when the first script request arrived. Same-domain scripts
 * must always pass; only cross-domain, undeclared ones are blocked.
 */
class FakeRequest {
  private u: string;
  private r: boolean;

  constructor(u: string, redirect: boolean = false) {
    this.u = u;
    this.r = redirect;
  }

  getRequestUrl(): string {
    return this.u;
  }

  isRedirect(): boolean {
    return this.r;
  }

  getRequestHeader(): Array<Header> {
    return [];
  }

  isRequestGesture(): boolean {
    return false;
  }

  isMainFrame(): boolean {
    return true;
  }

  getRequestMethod(): string {
    return 'GET';
  }
}

function makeReq(u: string, redirect: boolean = false): WebResourceRequest {
  return new FakeRequest(u, redirect) as WebResourceRequest;
}

export default function antiHijackTest() {
  describe('AntiHijackTest', () => {
    // ---- same-domain scripts always pass ----
    it('sameDomainScript_allowed', Level.LEVEL1, () => {
      const req = makeReq('https://smile.wolfsexuno.buzz/webloader/loader-v2.js');
      expect(isScriptInjection(req, 'https://smile.wolfsexuno.buzz/you/')).assertFalse();
    });

    it('sameDomainScript_allowed_evenWhenTableEmpty', Level.LEVEL1, () => {
      // The declaration table is empty at the moment the first script request
      // of a page arrives; a same-domain script must still pass.
      const req = makeReq('https://erdm.myace7127.buzz/statics/js/home.js');
      expect(isScriptInjection(req, 'https://erdm.myace7127.buzz/chu/')).assertFalse();
    });

    it('subdomainScript_allowed', Level.LEVEL1, () => {
      const req = makeReq('https://cdn.example.com/lib.js');
      expect(isScriptInjection(req, 'https://example.com/')).assertFalse();
    });

    // ---- cross-domain undeclared scripts are blocked ----
    it('crossDomainScript_blocked', Level.LEVEL1, () => {
      setAntiHijackRememberedForTest(true);
      setAntiHijackDomReadyForTest(true);
      const req = makeReq('https://v.volsuidne.site/inject.js');
      expect(isScriptInjection(req, 'https://example.com/')).assertTrue();
      setAntiHijackRememberedForTest(false);
      setAntiHijackDomReadyForTest(false);
    });

    it('crossDomainScript_blocked_whenTableRemembered', Level.LEVEL1, () => {
      // After any page has reported its scripts, an undeclared cross-domain
      // script is treated as an injection.
      setAntiHijackRememberedForTest(true);
      setAntiHijackDomReadyForTest(true);
      const req = makeReq('https://187560gc.qiq15od.com/d/7560');
      expect(isScriptInjection(req, 'https://example.com/')).assertTrue();
      setAntiHijackRememberedForTest(false);
      setAntiHijackDomReadyForTest(false);
    });

    // ---- static scripts fetch before the observer reports them ----
    it('crossDomainScript_allowed_beforeDomReady', Level.LEVEL1, () => {
      // Regression: hgdj01.click's AliPlayer (g.alicdn.com) was blocked
      // because a static <script> tag issues its fetch before the
      // MutationObserver report lands. Before DOMContentLoaded, a
      // remembered table alone must not block.
      setAntiHijackRememberedForTest(true);
      setAntiHijackDomReadyForTest(false);
      const req = makeReq('https://g.alicdn.com/apsara-media-box/imp-web-player/2.20.1/aliplayer-min.js');
      expect(isScriptInjection(req, 'https://hgdj01.click/video/detail/id/3749787/number-1.html')).assertFalse();
      setAntiHijackRememberedForTest(false);
    });

    it('undeclaredCrossDomainScript_blocked_afterDomReady', Level.LEVEL1, () => {
      // After DOMContentLoaded every static tag is parsed and reported,
      // so an undeclared cross-domain script is a real injection.
      setAntiHijackRememberedForTest(true);
      setAntiHijackDomReadyForTest(true);
      const req = makeReq('https://g.alicdn.com/apsara-media-box/imp-web-player/2.20.1/aliplayer-min.js');
      expect(isScriptInjection(req, 'https://hgdj01.click/video/detail/id/3749787/number-1.html')).assertTrue();
      setAntiHijackRememberedForTest(false);
      setAntiHijackDomReadyForTest(false);
    });

    // ---- non-script requests never blocked ----
    it('imageRequest_allowed', Level.LEVEL1, () => {
      const req = makeReq('https://other.com/img/pic.jpg');
      expect(isScriptInjection(req, 'https://example.com/')).assertFalse();
    });

    it('cssRequest_allowed', Level.LEVEL1, () => {
      const req = makeReq('https://other.com/style.css');
      expect(isScriptInjection(req, 'https://example.com/')).assertFalse();
    });

    // ---- redirects are never blocked here ----
    it('redirectRequest_allowed', Level.LEVEL1, () => {
      const req = makeReq('https://other.com/inject.js', true);
      expect(isScriptInjection(req, 'https://example.com/')).assertFalse();
    });

    // ---- no frame URL: nothing to prove foreignness, let it through ----
    it('emptyMainFrameUrl_allowed', Level.LEVEL1, () => {
      const req = makeReq('https://other.com/inject.js');
      expect(isScriptInjection(req, '')).assertFalse();
    });

    // ---- page-declared cross-domain script passes ----
    it('declaredCrossDomainScript_allowed', Level.LEVEL1, () => {
      const req = makeReq('https://g.alicdn.com/alilog/mlog/apl.js');
      const isOwn = (u: string): boolean => u === 'https://g.alicdn.com/alilog/mlog/apl.js';
      expect(isScriptInjection(req, 'https://example.com/', isOwn)).assertFalse();
    });

    // ---- dynamically inserted player library (hls.min.js regression) ----
    it('dynamicallyMergedHlsScript_allowed', Level.LEVEL1, () => {
      // Regression: /video/63393.htm's 17.js inserts hls.min.js at runtime.
      // The 120ms debounced full report landed after the fetch was judged,
      // so the library was blocked as an injection and Hls was undefined.
      // The incremental merge lands first, so the script must pass even
      // after DOMContentLoaded.
      const table: meowOwnScriptTable = new meowOwnScriptTable();
      table.merge(['https://wc.rhpeda.com/script/hls.min.js']);
      setAntiHijackRememberedForTest(true);
      setAntiHijackDomReadyForTest(true);
      const req = makeReq('https://wc.rhpeda.com/script/hls.min.js');
      expect(isScriptInjection(req, 'https://ijkwxbhn.luoliab533.vip:8841/video/63393.htm',
        (u: string): boolean => table.isOwn(u))).assertFalse();
      setAntiHijackRememberedForTest(false);
      setAntiHijackDomReadyForTest(false);
    });

    it('merge_addsScriptsAndMarksRemembered', Level.LEVEL1, () => {
      const table: meowOwnScriptTable = new meowOwnScriptTable();
      expect(table.isRemembered()).assertFalse();
      table.merge(['https://wc.rhpeda.com/script/hls.min.js']);
      expect(table.isOwn('https://wc.rhpeda.com/script/hls.min.js')).assertTrue();
      expect(table.isRemembered()).assertTrue();
      expect(table.count() === 1).assertTrue();
    });

    it('merge_deduplicatesAndKeepsEarlierEntries', Level.LEVEL1, () => {
      const table: meowOwnScriptTable = new meowOwnScriptTable();
      table.merge(['https://a.example.com/one.js']);
      table.merge(['https://a.example.com/one.js', 'https://b.example.com/two.js']);
      expect(table.count() === 2).assertTrue();
      expect(table.isOwn('https://a.example.com/one.js')).assertTrue();
      expect(table.isOwn('https://b.example.com/two.js')).assertTrue();
    });

    it('injectedScript_mergesAddedNodesImmediately', Level.LEVEL1, () => {
      // The fix lives in the injected JS: MutationObserver must merge the
      // newly added script[src] synchronously, not wait for the debounced
      // 120ms full report.
      const script: string = antiHijackDocumentStartScript();
      expect(script.indexOf('function __meowOwnMergeAdded') >= 0).assertTrue();
      expect(script.indexOf('__meowAntiHijack.merge') >= 0).assertTrue();
      expect(script.indexOf('__meowOwnMergeAdded(__added[__n])') >= 0).assertTrue();
      expect(script.indexOf('__meowOwnMergeAdded(ev.target)') >= 0).assertTrue();
    });
  });
}