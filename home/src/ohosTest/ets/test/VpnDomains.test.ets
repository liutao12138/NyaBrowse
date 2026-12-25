import { describe, it, expect, Level } from '@ohos/hypium';
import {
  bareDomainOf,
  parseDomainList,
  normalizeDomain,
  bypassRuleOf,
} from '../../../main/ets/hosts/app/vpn/scripts/domains';

/**
 * Pure-logic tests for the VPN split-tunneling domain helpers.
 * No system APIs, no Context — deterministic host-side assertions.
 */
export default function vpnDomainsTest() {
  describe('VpnDomainsTest', () => {
    // ---- bareDomainOf ----
    it('bareDomainOf_plain', Level.LEVEL1, () => {
      expect(bareDomainOf('example.com')).assertEqual('example.com');
    });
    it('bareDomainOf_uppercase', Level.LEVEL1, () => {
      expect(bareDomainOf('EXAMPLE.COM')).assertEqual('example.com');
    });
    it('bareDomainOf_scheme', Level.LEVEL1, () => {
      expect(bareDomainOf('https://example.com')).assertEqual('example.com');
    });
    it('bareDomainOf_path', Level.LEVEL1, () => {
      expect(bareDomainOf('http://example.com/a/b?c=1')).assertEqual('example.com');
    });
    it('bareDomainOf_port', Level.LEVEL1, () => {
      expect(bareDomainOf('example.com:8443')).assertEqual('example.com');
    });
    it('bareDomainOf_wildcard', Level.LEVEL1, () => {
      expect(bareDomainOf('*.example.com')).assertEqual('example.com');
    });
    it('bareDomainOf_leadingDot', Level.LEVEL1, () => {
      expect(bareDomainOf('.example.com')).assertEqual('example.com');
    });
    it('bareDomainOf_spaces', Level.LEVEL1, () => {
      expect(bareDomainOf('  example.com  ')).assertEqual('example.com');
    });
    it('bareDomainOf_empty', Level.LEVEL1, () => {
      expect(bareDomainOf('')).assertEqual('');
    });
    it('bareDomainOf_noDot', Level.LEVEL1, () => {
      expect(bareDomainOf('localhost')).assertEqual('');
    });
    it('bareDomainOf_subdomain', Level.LEVEL1, () => {
      expect(bareDomainOf('www.example.co.uk')).assertEqual('www.example.co.uk');
    });

    // ---- parseDomainList ----
    it('parseDomainList_basic', Level.LEVEL1, () => {
      const list = parseDomainList('a.com\nb.com');
      expect(list.length).assertEqual(2);
      expect(list[0]).assertEqual('a.com');
      expect(list[1]).assertEqual('b.com');
    });
    it('parseDomainList_dedup', Level.LEVEL1, () => {
      const list = parseDomainList('a.com\nA.COM\na.com');
      expect(list.length).assertEqual(1);
    });
    it('parseDomainList_skipsBlank', Level.LEVEL1, () => {
      const list = parseDomainList('a.com\n\nb.com');
      expect(list.length).assertEqual(2);
    });
    it('parseDomainList_empty', Level.LEVEL1, () => {
      expect(parseDomainList('').length).assertEqual(0);
    });
    it('parseDomainList_order', Level.LEVEL1, () => {
      const list = parseDomainList('z.com\na.com\nm.com');
      expect(list[0]).assertEqual('z.com');
      expect(list[2]).assertEqual('m.com');
    });

    // ---- normalizeDomain ----
    it('normalizeDomain_sameAsBare', Level.LEVEL1, () => {
      expect(normalizeDomain('https://X.com/p')).assertEqual(bareDomainOf('https://X.com/p'));
    });

    // ---- bypassRuleOf ----
    it('bypassRuleOf_domain', Level.LEVEL1, () => {
      expect(bypassRuleOf('example.com')).assertEqual('*.example.com');
    });
    it('bypassRuleOf_withScheme', Level.LEVEL1, () => {
      expect(bypassRuleOf('https://example.com')).assertEqual('*.example.com');
    });
    it('bypassRuleOf_empty', Level.LEVEL1, () => {
      expect(bypassRuleOf('')).assertEqual('');
    });
    it('bypassRuleOf_noDot', Level.LEVEL1, () => {
      expect(bypassRuleOf('localhost')).assertEqual('');
    });
  });
}