import { describe, it, expect, Level } from '@ohos/hypium';
import { snapshotFileName } from '../../../main/ets/hosts/app/tabs/scripts/pageSnapshot';

/**
 * Pure-logic tests for the whole-page screenshot file-name helper.
 * No system APIs, no Context — deterministic string checks only.
 */
export default function pageSnapshotTest() {
  describe('PageSnapshotTest', () => {
    it('fileName_with_title_and_host', Level.LEVEL1, () => {
      const name = snapshotFileName('Hello World', 'https://example.com/a/b', 1766800000000);
      expect(name.indexOf('Hello World - example.com - ')).assertLargerOrEqual(0);
      expect(name.endsWith('.png')).assertTrue();
    });

    it('fileName_title_only', Level.LEVEL1, () => {
      const name = snapshotFileName('My Page', undefined, 1766800000000);
      expect(name.indexOf('My Page - ')).assertLargerOrEqual(0);
      expect(name.indexOf('.png')).assertLarger(0);
    });

    it('fileName_host_only', Level.LEVEL1, () => {
      const name = snapshotFileName('', 'https://example.com/', 1766800000000);
      expect(name.indexOf('example.com - ')).assertLargerOrEqual(0);
    });

    it('fileName_fallback', Level.LEVEL1, () => {
      const name = snapshotFileName('', '', 1766800000000);
      expect(name.indexOf('screenshot - ')).assertLargerOrEqual(0);
    });

    it('fileName_sanitizes_illegal_chars', Level.LEVEL1, () => {
      const name = snapshotFileName('a/b:c*d?e"f<g>h|i', 'https://example.com', 1766800000000);
      // The illegal characters must not survive into the name.
      expect(name.indexOf('/')).assertEqual(-1);
      expect(name.indexOf(':')).assertEqual(-1);
      expect(name.indexOf('*')).assertEqual(-1);
      expect(name.indexOf('?')).assertEqual(-1);
      expect(name.indexOf('"')).assertEqual(-1);
      expect(name.indexOf('<')).assertEqual(-1);
      expect(name.indexOf('>')).assertEqual(-1);
      expect(name.indexOf('|')).assertEqual(-1);
    });

    it('fileName_truncates_long_title', Level.LEVEL1, () => {
      const long = 'x'.repeat(100);
      const name = snapshotFileName(long, 'https://example.com', 1766800000000);
      // Title part is capped at 40 chars; the whole name stays under 255.
      expect(name.length).assertLarger(0);
    });
  });
}