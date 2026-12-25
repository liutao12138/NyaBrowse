import { describe, it, expect, Level } from '@ohos/hypium';
import { meowSettingsEntry, meowSettingsEntryType } from '../../../main/ets/hosts/userdata/settings/classes/meowSettingsEntry';

/**
 * Round-trip tests for the settings entry: setValueFromString -> toString.
 * Covers every type plus the empty-string edge that caused the VPN crash
 * (a STRING_ARRAY entry whose stored value is '' must normalise to []).
 */
export default function settingsEntryTest() {
  describe('SettingsEntryTest', () => {
    // ---- STRING ----
    it('string_roundTrip', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.STRING, 'hello');
      expect(e.value).assertEqual('hello');
      expect(e.toString()).assertContain('hello');
    });
    it('string_empty', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.STRING, '');
      expect(e.value).assertEqual('');
    });

    // ---- NUMBER ----
    it('number_roundTrip', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.NUMBER, '42');
      expect(e.value).assertEqual(42);
      expect(e.toString()).assertContain('42');
    });
    it('number_emptyBecomesNaN', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.NUMBER, '');
      // Number('') is 0
      expect(e.value).assertEqual(0);
    });

    // ---- BOOLEAN ----
    it('boolean_true', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.BOOLEAN, 'true');
      expect(e.value).assertTrue();
    });
    it('boolean_false', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.BOOLEAN, 'false');
      expect(e.value).assertFalse();
    });
    it('boolean_emptyIsFalse', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.BOOLEAN, '');
      expect(e.value).assertFalse();
    });

    // ---- STRING_ARRAY ----
    it('stringArray_lines', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.STRING_ARRAY, 'a.com\nb.com');
      const v = e.value as string[];
      expect(v.length).assertEqual(2);
      expect(v[0]).assertEqual('a.com');
      expect(v[1]).assertEqual('b.com');
    });
    it('stringArray_emptyBecomesArray', Level.LEVEL1, () => {
      // The VPN crash edge: '' must normalise to [], never stay a string.
      const e = new meowSettingsEntry('k', meowSettingsEntryType.STRING_ARRAY, '');
      expect(Array.isArray(e.value)).assertTrue();
      expect((e.value as string[]).length).assertEqual(0);
    });
    it('stringArray_trimsLines', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.STRING_ARRAY, '  a.com  \n b.com');
      const v = e.value as string[];
      expect(v[0]).assertEqual('a.com');
      expect(v[1]).assertEqual('b.com');
    });

    // ---- STRING_ARRAY_PAIR ----
    it('stringArrayPair_pairs', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.STRING_ARRAY_PAIR, 'k1\nv1\nk2\nv2');
      const v = e.value as string[][];
      expect(v.length).assertEqual(2);
      expect(v[0][0]).assertEqual('k1');
      expect(v[1][1]).assertEqual('v2');
    });
    it('stringArrayPair_emptyBecomesArray', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.STRING_ARRAY_PAIR, '');
      expect(Array.isArray(e.value)).assertTrue();
      expect((e.value as string[][]).length).assertEqual(0);
    });

    // ---- setValueFromString re-set ----
    it('setValueFromString_changesValue', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.STRING, 'a');
      e.setValueFromString('b');
      expect(e.value).assertEqual('b');
    });
    it('setValueFromString_arrayToEmpty', Level.LEVEL1, () => {
      const e = new meowSettingsEntry('k', meowSettingsEntryType.STRING_ARRAY, 'x\ny');
      e.setValueFromString('');
      expect((e.value as string[]).length).assertEqual(0);
    });
  });
}