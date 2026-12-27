import { describe, it, expect, Level } from '@ohos/hypium';
import { meowPasswordEntry, meowPasswordVault } from '../../../main/ets/hosts/userdata/passwords/classes/meowPasswordVault';

/**
 * Round-trip tests for the password vault: save -> find -> remove -> clear,
 * plus the domain suffix matching rule (a credential saved for example.com
 * must match mail.example.com but not example.org).
 */
export default function passwordVaultTest() {
  describe('PasswordVaultTest', () => {
    it('saveAndFind', Level.LEVEL1, async () => {
      const dir = `${getContext().filesDir}/pwtest`;
      const v = new meowPasswordVault(dir);
      await v.save('example.com', 'me@example.com', 's3cret');
      const e = v.findForDomain('example.com');
      expect(e !== undefined).assertTrue();
      expect(e!.user).assertEqual('me@example.com');
      expect(e!.pass).assertEqual('s3cret');
    });

    it('suffixMatch', Level.LEVEL1, async () => {
      const dir = `${getContext().filesDir}/pwtest`;
      const v = new meowPasswordVault(dir);
      await v.save('example.com', 'u', 'p');
      expect(v.findForDomain('mail.example.com') !== undefined).assertTrue();
      expect(v.findForDomain('example.org')).assertEqual(undefined);
      expect(v.findForDomain('notexample.com')).assertEqual(undefined);
    });

    it('exactBeatsSuffix', Level.LEVEL1, async () => {
      const dir = `${getContext().filesDir}/pwtest`;
      const v = new meowPasswordVault(dir);
      await v.save('example.com', 'a', '1');
      await v.save('mail.example.com', 'b', '2');
      expect(v.findForDomain('mail.example.com')!.user).assertEqual('b');
      expect(v.findForDomain('example.com')!.user).assertEqual('a');
    });

    it('updateReplaces', Level.LEVEL1, async () => {
      const dir = `${getContext().filesDir}/pwtest`;
      const v = new meowPasswordVault(dir);
      await v.save('example.com', 'u', 'old');
      await v.save('example.com', 'u', 'new');
      expect(v.findForDomain('example.com')!.pass).assertEqual('new');
      expect(v.entries.length).assertEqual(1);
    });

    it('removeAndClear', Level.LEVEL1, async () => {
      const dir = `${getContext().filesDir}/pwtest`;
      const v = new meowPasswordVault(dir);
      await v.save('a.com', 'u', 'p');
      await v.save('b.com', 'u', 'p');
      expect(v.remove('a.com')).assertTrue();
      expect(v.entries.length).assertEqual(1);
      expect(v.remove('nope.com')).assertFalse();
      expect(v.clearAll()).assertEqual(1);
      expect(v.entries.length).assertEqual(0);
    });

    it('emptyDomainIgnored', Level.LEVEL1, async () => {
      const dir = `${getContext().filesDir}/pwtest`;
      const v = new meowPasswordVault(dir);
      await v.save('', 'u', 'p');
      expect(v.entries.length).assertEqual(0);
    });
  });
}