import { describe, it, expect, Level } from '@ohos/hypium';
import { parseYamlSubscription } from '../../../main/ets/hosts/app/vpn/scripts/subscriptions';
import { vmessWsFrame } from '../../../main/ets/hosts/app/vpn/scripts/meowVpnTunnel';

/**
 * Regression tests for vmess over WebSocket: the ermaozi shopify node ships
 * `network: ws` + `ws-opts.path`, and the tunnel must carry the AEAD frames
 * inside masked WS binary frames instead of writing them raw over TLS.
 */
export default function vpnWsTest() {
  describe('VpnWsTest', () => {
    it('yaml_ws_node', Level.LEVEL1, () => {
      const body = 'proxies:\n' +
        '  - type: vmess\n' +
        '    name: shopify\n' +
        '    server: www.shopify.com\n' +
        '    port: 443\n' +
        '    uuid: 6a89a215-22bf-4bd7-9642-b95b2e09583a\n' +
        '    cipher: auto\n' +
        '    alterId: 0\n' +
        '    tls: true\n' +
        '    servername: guanwang.awsno.com\n' +
        '    network: ws\n' +
        '    ws-opts:\n' +
        '      path: /hls/cctv5phd.m3u8\n' +
        '      headers:\n' +
        '        Host: guanwang.awsno.com\n';
      const nodes = parseYamlSubscription('ermaozi', body);
      expect(nodes.length).assertEqual(1);
      expect(nodes[0].network).assertEqual('ws');
      expect(nodes[0].wsPath).assertEqual('/hls/cctv5phd.m3u8');
      expect(nodes[0].sni).assertEqual('guanwang.awsno.com');
      expect(nodes[0].tls).assertTrue();
    });

    it('yaml_plain_node_no_ws', Level.LEVEL1, () => {
      const body = 'proxies:\n' +
        '  - type: anytls\n' +
        '    name: tw\n' +
        '    server: example.xin\n' +
        '    port: 443\n' +
        '    password: pw\n' +
        '    tls: true\n';
      const nodes = parseYamlSubscription('ermaozi', body);
      expect(nodes.length).assertEqual(1);
      expect(nodes[0].network ?? '').assertEqual('');
      expect(nodes[0].wsPath ?? '').assertEqual('');
    });

    it('ws_frame_small', Level.LEVEL1, () => {
      const payload = new Uint8Array([1, 2, 3, 4, 5]);
      const frame = vmessWsFrame(payload);
      expect(frame[0]).assertEqual(0x82);
      expect(frame[1]).assertEqual(0x80 | 5);
      expect(frame.length).assertEqual(2 + 4 + 5);
      // Unmask with the 4 mask bytes at offset 2.
      for (let i = 0; i < payload.length; i++) {
        expect(frame[6 + i] ^ frame[2 + (i % 4)]).assertEqual(payload[i]);
      }
    });

    it('ws_frame_16bit_length', Level.LEVEL1, () => {
      const payload = new Uint8Array(300);
      for (let i = 0; i < payload.length; i++) {
        payload[i] = i % 256;
      }
      const frame = vmessWsFrame(payload);
      expect(frame[1]).assertEqual(0x80 | 126);
      expect((frame[2] << 8) | frame[3]).assertEqual(300);
      expect(frame.length).assertEqual(4 + 4 + 300);
      for (let i = 0; i < payload.length; i++) {
        expect(frame[8 + i] ^ frame[4 + (i % 4)]).assertEqual(payload[i]);
      }
    });
  });
}
