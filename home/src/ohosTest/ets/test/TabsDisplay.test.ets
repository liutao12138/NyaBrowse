import { describe, it, expect, Level } from '@ohos/hypium';
import { meowTabsBunch } from '../../../main/ets/hosts/app/tabs/classes/meowTabsBunch';
import { meowTabInfo } from '../../../main/ets/hosts/app/tabs/classes/meowTabInfo';

/**
 * Pure-logic tests for the tab display order / filter computation
 * (meowTabsBunch.computeDisplayTabs): pinned-first ordering and the
 * title / url / group search filter. No UIContext, no system APIs.
 */
function mkTab(title: string, url: string, group: string, pinned: boolean): meowTabInfo {
  const t = new meowTabInfo(undefined as ESObject);
  t.title = title;
  t.url = url;
  t.group = group;
  t.pinned = pinned;
  return t;
}

export default function tabsDisplayTest() {
  describe('TabsDisplayTest', () => {
    it('no_filter_keeps_order', Level.LEVEL1, () => {
      const a = mkTab('A', 'a.com', '', false);
      const b = mkTab('B', 'b.com', '', false);
      const res = meowTabsBunch.computeDisplayTabs([a, b], '');
      expect(res.length).assertEqual(2);
      expect(res[0]).assertEqual(a);
      expect(res[1]).assertEqual(b);
    });

    it('pinned_floats_to_top', Level.LEVEL1, () => {
      const a = mkTab('A', 'a.com', '', false);
      const p = mkTab('P', 'p.com', '', true);
      const b = mkTab('B', 'b.com', '', false);
      const res = meowTabsBunch.computeDisplayTabs([a, p, b], '');
      expect(res[0]).assertEqual(p);
      expect(res[1]).assertEqual(a);
      expect(res[2]).assertEqual(b);
    });

    it('filter_by_title', Level.LEVEL1, () => {
      const a = mkTab('Cats', 'a.com', '', false);
      const b = mkTab('Dog', 'b.com', '', false);
      const res = meowTabsBunch.computeDisplayTabs([a, b], 'cat');
      expect(res.length).assertEqual(1);
      expect(res[0]).assertEqual(a);
    });

    it('filter_by_url_case_insensitive', Level.LEVEL1, () => {
      const a = mkTab('A', 'HTTPS://Example.COM/x', '', false);
      const b = mkTab('B', 'b.com', '', false);
      const res = meowTabsBunch.computeDisplayTabs([a, b], 'example');
      expect(res.length).assertEqual(1);
      expect(res[0]).assertEqual(a);
    });

    it('filter_by_group', Level.LEVEL1, () => {
      const a = mkTab('A', 'a.com', 'Work', false);
      const b = mkTab('B', 'b.com', 'Fun', false);
      const res = meowTabsBunch.computeDisplayTabs([a, b], 'work');
      expect(res.length).assertEqual(1);
      expect(res[0]).assertEqual(a);
    });

    it('filter_no_match_returns_empty', Level.LEVEL1, () => {
      const a = mkTab('A', 'a.com', '', false);
      const res = meowTabsBunch.computeDisplayTabs([a], 'zzz');
      expect(res.length).assertEqual(0);
    });

    it('filter_then_pinned_order', Level.LEVEL1, () => {
      const a = mkTab('Cats', 'a.com', '', false);
      const p = mkTab('CatsPin', 'p.com', '', true);
      const b = mkTab('Dog', 'b.com', '', false);
      const res = meowTabsBunch.computeDisplayTabs([a, p, b], 'cats');
      expect(res.length).assertEqual(2);
      expect(res[0]).assertEqual(p); // pinned first among matches
      expect(res[1]).assertEqual(a);
    });
  });
}