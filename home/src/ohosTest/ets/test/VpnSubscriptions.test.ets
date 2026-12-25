import { describe, it, expect, Level } from '@ohos/hypium';
import { parseSubscription, nodeRule } from '../../../main/ets/hosts/app/vpn/scripts/subscriptions';

/**
 * Pure-logic tests for the subscription parser and the SOCKS rule builder.
 */
export default function vpnSubscriptionsTest() {
  describe('VpnSubscriptionsTest', () => {
    // ---- parseSubscription ----
    it('parseSubscription_fullLine', Level.LEVEL1, () => {
      const nodes = parseSubscription('src', 'node01|vless|1.2.3.4|443|uuid|sni.com|tls');
      expect(nodes.length).assertEqual(1);
      expect(nodes[0].name).assertEqual('node01');
      expect(nodes[0].type).assertEqual('vless');
      expect(nodes[0].server).assertEqual('1.2.3.4');
      expect(nodes[0].port).assertEqual(443);
      expect(nodes[0].credential).assertEqual('uuid');
      expect(nodes[0].sni).assertEqual('sni.com');
      expect(nodes[0].tls).assertTrue();
      expect(nodes[0].sourceId).assertEqual('src');
    });
    it('parseSubscription_minimalFour', Level.LEVEL1, () => {
      const nodes = parseSubscription('s', 'n|ss|9.9.9.9|8388');
      expect(nodes.length).assertEqual(1);
      expect(nodes[0].port).assertEqual(8388);
      expect(nodes[0].tls).assertFalse();
      expect(nodes[0].credential).assertEqual('');
    });
    it('parseSubscription_skipsNoPipe', Level.LEVEL1, () => {
      expect(parseSubscription('s', 'garbage line').length).assertEqual(0);
    });
    it('parseSubscription_skipsBadPort', Level.LEVEL1, () => {
      expect(parseSubscription('s', 'n|ss|1.1.1.1|abc').length).assertEqual(0);
    });
    it('parseSubscription_skipsBlank', Level.LEVEL1, () => {
      const nodes = parseSubscription('s', 'a|ss|1.1.1.1|1\n\nb|ss|2.2.2.2|2');
      expect(nodes.length).assertEqual(2);
    });
    it('parseSubscription_empty', Level.LEVEL1, () => {
      expect(parseSubscription('s', '').length).assertEqual(0);
    });
    it('parseSubscription_tlsFalse', Level.LEVEL1, () => {
      const nodes = parseSubscription('s', 'n|trojan|1.1.1.1|443|pw|sni|none');
      expect(nodes[0].tls).assertFalse();
    });

    // ---- nodeRule ----
    it('nodeRule_withIp', Level.LEVEL1, () => {
      expect(nodeRule('n', 'host.com', 443, '1.2.3.4')).assertEqual('socks://1.2.3.4:443');
    });
    it('nodeRule_fallbackServer', Level.LEVEL1, () => {
      expect(nodeRule('n', 'host.com', 8443, '')).assertEqual('socks://host.com:8443');
    });
    it('nodeRule_port', Level.LEVEL1, () => {
      expect(nodeRule('n', 'h', 1080, '5.5.5.5')).assertContain(':1080');
    });
  });
}