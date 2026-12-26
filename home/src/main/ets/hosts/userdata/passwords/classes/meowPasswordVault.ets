import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import lazy { meow, meowLevel } from '../../../../catstypicalframework/utils/catsLogger';
import lazy { readArrayBuffer, saveHybridSafe } from '../../../../catstypicalframework/utils/storage';

/**
 * A saved site credential. `user` is the account name (email / username),
 * `pass` the password, both stored encrypted at rest.
 */
export class meowPasswordEntry {
  domain: string;
  user: string;
  pass: string;
  constructor(domain: string, user: string, pass: string) {
    this.domain = domain;
    this.user = user;
    this.pass = pass;
  }
}

/**
 * The on-disk record of a credential (password stored as ciphertext).
 */
class PasswordRecord {
  domain: string;
  user: string;
  pass: string;
  constructor(domain: string, user: string, pass: string) {
    this.domain = domain;
    this.user = user;
    this.pass = pass;
  }
}

/**
 * The local password vault.
 *
 * Storage is `filesDir/passwords.json`: a JSON array of
 * `{domain, user, pass}` where `pass` is AES-256-GCM ciphertext encoded as
 * `base64(iv12).base64(cipher+tag16)`. The key is a per-install random 32-byte
 * key persisted as `filesDir/passwords.key` — the same threat model as Chrome's
 * local key file (protection against casual file reads, not against a rooted
 * device). Encryption is done with cryptoFramework AES-256-GCM, the same
 * pattern the VPN tunnel uses.
 *
 * All mutations go through a debounced `requestSaveToDisk` so a burst of
 * saves writes the file once.
 */
@ObservedV2
export class meowPasswordVault {
  static readonly FILE_NAME = 'passwords.json';
  static readonly KEY_FILE_NAME = 'passwords.key';

  private filesDir: string;
  @Trace entries: meowPasswordEntry[] = [];
  @Trace timeoutIdSave: number | undefined;
  private loaded: boolean = false;

  constructor(filesDir: string) {
    this.filesDir = filesDir;
  }

  // ---- Key management ----

  /**
   * Returns the 32-byte vault key, generating and persisting one on first use.
   */
  private async getKey(): Promise<Uint8Array> {
    const keyPath = `${this.filesDir}/${meowPasswordVault.KEY_FILE_NAME}`;
    const buf = await readArrayBuffer(keyPath);
    if (buf && buf.byteLength === 32) {
      return new Uint8Array(buf);
    }
    const key = new Uint8Array(32);
    for (let i = 0; i < 32; i++) {
      key[i] = Math.floor(Math.random() * 256);
    }
    await saveHybridSafe(keyPath, key.buffer, true);
    meow('Generated a new password vault key.', 'meowPasswordVault][getKey', meowLevel.INFO);
    return key;
  }

  // ---- Crypto ----

  /**
   * Encrypts `plain` with AES-256-GCM. Returns `b64(iv).b64(cipher+tag)`.
   */
  private async encrypt(plain: string, key: Uint8Array): Promise<string> {
    const gen = cryptoFramework.createSymKeyGenerator('AES256');
    const symKey = await gen.convertKey({ data: key });
    const iv = new Uint8Array(12);
    for (let i = 0; i < 12; i++) {
      iv[i] = Math.floor(Math.random() * 256);
    }
    const gcm: cryptoFramework.GcmParamsSpec = {
      iv: { data: iv },
      aad: { data: new Uint8Array(0) },
      authTag: { data: new Uint8Array(16) },
      algName: 'GcmParamsSpec',
    };
    const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, gcm);
    const out = await cipher.doFinal({ data: new util.TextEncoder().encodeInto(plain) });
    const cipherBytes = out ? out.data : new Uint8Array(0);
    return `${meowPasswordVault.b64(iv)}.${meowPasswordVault.b64(cipherBytes)}`;
  }

  /**
   * Decrypts a `b64(iv).b64(cipher+tag)` string. Returns '' on any failure.
   */
  private async decrypt(payload: string, key: Uint8Array): Promise<string> {
    const dot = payload.indexOf('.');
    if (dot < 0) {
      return '';
    }
    try {
      const iv = meowPasswordVault.unb64(payload.substring(0, dot));
      const body = meowPasswordVault.unb64(payload.substring(dot + 1));
      if (!iv || !body || body.length < 16) {
        return '';
      }
      const gen = cryptoFramework.createSymKeyGenerator('AES256');
      const symKey = await gen.convertKey({ data: key });
      const gcm: cryptoFramework.GcmParamsSpec = {
        iv: { data: iv },
        aad: { data: new Uint8Array(0) },
        authTag: { data: body.subarray(body.length - 16) },
        algName: 'GcmParamsSpec',
      };
      const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
      await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, gcm);
      const out = await cipher.doFinal({ data: body.subarray(0, body.length - 16) });
      return out ? util.TextDecoder.create().decodeToString(out.data) : '';
    } catch (e) {
      meow(`decrypt failed: ${e}`, 'meowPasswordVault][decrypt', meowLevel.WARN);
      return '';
    }
  }

  // ---- Base64 (pure ArkTS, no util.Base64Helper quirks) ----

  private static readonly B64_CHARS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

  private static b64(bytes: Uint8Array): string {
    const chars = meowPasswordVault.B64_CHARS;
    let out = '';
    for (let i = 0; i < bytes.length; i += 3) {
      const b0 = bytes[i];
      const b1 = i + 1 < bytes.length ? bytes[i + 1] : 0;
      const b2 = i + 2 < bytes.length ? bytes[i + 2] : 0;
      out += chars.charAt(b0 >> 2);
      out += chars.charAt(((b0 & 3) << 4) | (b1 >> 4));
      out += i + 1 < bytes.length ? chars.charAt(((b1 & 15) << 2) | (b2 >> 6)) : '=';
      out += i + 2 < bytes.length ? chars.charAt(b2 & 63) : '=';
    }
    return out;
  }

  private static unb64(s: string): Uint8Array | undefined {
    if (!s) {
      return undefined;
    }
    const clean = s.replace(/=+$/, '');
    const out = new Uint8Array(Math.floor(clean.length * 3 / 4));
    let o = 0;
    let acc = 0;
    let accBits = 0;
    for (let i = 0; i < clean.length; i++) {
      const v = meowPasswordVault.B64_CHARS.indexOf(clean.charAt(i));
      if (v < 0) {
        return undefined;
      }
      acc = (acc << 6) | v;
      accBits += 6;
      if (accBits >= 8) {
        accBits -= 8;
        out[o++] = (acc >> accBits) & 255;
      }
    }
    return out.subarray(0, o);
  }

  // ---- Persistence ----

  /**
   * Loads the vault from disk. Missing file = empty vault (not an error).
   */
  async loadFromDisk(): Promise<void> {
    this.loaded = true;
    const buf = await readArrayBuffer(`${this.filesDir}/${meowPasswordVault.FILE_NAME}`);
    if (!buf) {
      this.entries = [];
      return;
    }
    try {
      const text = util.TextDecoder.create().decodeToString(new Uint8Array(buf));
      const parsed = JSON.parse(text) as PasswordRecord[];
      const key = await this.getKey();
      const out: meowPasswordEntry[] = [];
      for (const p of parsed) {
        if (!p || !p.domain) {
          continue;
        }
        const pass = await this.decrypt(p.pass || '', key);
        out.push(new meowPasswordEntry(p.domain, p.user || '', pass));
      }
      this.entries = out;
      meow(`Loaded ${out.length} password(s) from disk.`, 'meowPasswordVault][loadFromDisk', meowLevel.INFO);
    } catch (e) {
      meow(`loadFromDisk failed: ${e}`, 'meowPasswordVault][loadFromDisk', meowLevel.ERROR);
      this.entries = [];
    }
  }

  /**
   * Persists the vault (debounced, 300 ms).
   */
  requestSaveToDisk(timeout: number = 300): void {
    clearTimeout(this.timeoutIdSave);
    this.timeoutIdSave = setTimeout(() => {
      this.timeoutIdSave = undefined;
      this.saveToDisk();
    }, timeout);
  }

  private async saveToDisk(): Promise<void> {
    try {
      const key = await this.getKey();
      const out: PasswordRecord[] = [];
      for (const e of this.entries) {
        out.push(new PasswordRecord(e.domain, e.user, await this.encrypt(e.pass, key)));
      }
      await saveHybridSafe(`${this.filesDir}/${meowPasswordVault.FILE_NAME}`, JSON.stringify(out), true);
      meow(`Saved ${out.length} password(s) to disk.`, 'meowPasswordVault][saveToDisk', meowLevel.INFO);
    } catch (e) {
      meow(`saveToDisk failed: ${e}`, 'meowPasswordVault][saveToDisk', meowLevel.ERROR);
    }
  }

  // ---- Operations ----

  /**
   * Looks up the entry for a domain. Exact host match wins; otherwise the
   * longest stored domain that is a suffix of `domain` (e.g. saved for
   * `example.com` matches `mail.example.com`).
   */
  findForDomain(domain: string): meowPasswordEntry | undefined {
    if (!domain) {
      return undefined;
    }
    const d = domain.toLowerCase();
    let exact: meowPasswordEntry | undefined;
    let best: meowPasswordEntry | undefined;
    for (const e of this.entries) {
      const ed = e.domain.toLowerCase();
      if (ed === d) {
        exact = e;
        break;
      }
      if (d.endsWith('.' + ed) && (!best || ed.length > best.domain.length)) {
        best = e;
      }
    }
    return exact || best;
  }

  /**
   * Saves (or updates) the credential for a domain. Same-domain saves replace
   * the previous entry.
   */
  async save(domain: string, user: string, pass: string): Promise<void> {
    if (!domain || !pass) {
      return;
    }
    const d = domain.toLowerCase();
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].domain.toLowerCase() === d) {
        this.entries[i] = new meowPasswordEntry(d, user, pass);
        this.requestSaveToDisk();
        return;
      }
    }
    this.entries.push(new meowPasswordEntry(d, user, pass));
    this.requestSaveToDisk();
  }

  /**
   * Removes the entry of a domain. Returns true when something was removed.
   */
  remove(domain: string): boolean {
    const d = domain.toLowerCase();
    const before = this.entries.length;
    this.entries = this.entries.filter((e) => e.domain.toLowerCase() !== d);
    if (this.entries.length !== before) {
      this.requestSaveToDisk();
      return true;
    }
    return false;
  }

  /**
   * Removes every entry. Returns the number removed.
   */
  clearAll(): number {
    const n = this.entries.length;
    this.entries = [];
    if (n > 0) {
      this.requestSaveToDisk();
    }
    return n;
  }
}