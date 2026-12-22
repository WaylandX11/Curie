import 'dart:convert';

import 'package:curie/src/models/profile.dart';
import 'package:curie/src/services/connection.dart';
import 'package:curie/src/services/outbound_format.dart';
import 'package:curie/src/services/xray_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('flat outbound settings', () {
    test('reads address and port directly from settings', () {
      final details = outboundDetails(const <String, dynamic>{
        'tag': 'node',
        'protocol': 'vless',
        'settings': {
          'address': 'flat.example.com',
          'port': 443,
          'id': 'uuid',
          'encryption': 'none',
          'flow': 'xtls-rprx-vision',
        },
        'streamSettings': {'network': 'xhttp', 'security': 'tls'},
      });

      expect(details.address, 'flat.example.com');
      expect(details.port, 443);
      expect(details.protocol, 'vless');
      expect(details.network, 'xhttp');
      expect(details.security, 'tls');
    });

    test('flattens legacy nested VLESS vnext with user fields', () {
      final flat = flattenOutboundSettings(const <String, dynamic>{
        'tag': 'proxy',
        'protocol': 'vless',
        'settings': {
          'vnext': [
            {
              'address': 'nl.example.com',
              'port': 443,
              'users': [
                {
                  'id': 'uuid-1',
                  'encryption': 'none',
                  'flow': 'xtls-rprx-vision',
                },
              ],
            },
          ],
        },
      });

      expect(flat['tag'], 'proxy');
      expect(flat['settings'], {
        'address': 'nl.example.com',
        'port': 443,
        'id': 'uuid-1',
        'encryption': 'none',
        'flow': 'xtls-rprx-vision',
      });
      expect((flat['settings'] as Map).containsKey('vnext'), isFalse);
      expect((flat['settings'] as Map).containsKey('users'), isFalse);
    });

    test('flattens legacy nested VMess, Shadowsocks, Trojan, SOCKS and HTTP', () {
      final cases = <String, Map<String, dynamic>>{
        'vmess': {
          'settings': {
            'vnext': [
              {
                'address': 'vmess.example.com',
                'port': 443,
                'users': [{'id': 'uuid', 'security': 'auto'}],
              },
            ],
          },
        },
        'shadowsocks': {
          'settings': {
            'servers': [
              {
                'address': 'ss.example.com',
                'port': 8388,
                'method': 'aes-256-gcm',
                'password': 'secret',
              },
            ],
          },
        },
        'trojan': {
          'settings': {
            'servers': [
              {'address': 'tr.example.com', 'port': 443, 'password': 'secret'},
            ],
          },
        },
        'socks': {
          'settings': {
            'auth': 'password',
            'udp': true,
            'servers': [
              {
                'address': 'socks.example.com',
                'port': 1080,
                'users': [{'user': 'alice', 'pass': 'secret'}],
              },
            ],
          },
        },
        'http': {
          'settings': {
            'servers': [
              {
                'address': 'http.example.com',
                'port': 8080,
                'users': [{'user': 'alice', 'pass': 'secret'}],
              },
            ],
          },
        },
      };

      final flattened = <String, Map<String, dynamic>>{};
      for (final entry in cases.entries) {
        final flat = flattenOutboundSettings({
          'tag': 'proxy',
          'protocol': entry.key,
          ...entry.value,
        });
        final settings = flat['settings'] as Map<String, dynamic>;
        flattened[entry.key] = settings;
        expect(settings['address'], contains('example.com'), reason: entry.key);
        expect(settings['port'], isA<int>(), reason: entry.key);
        expect(settings.containsKey('vnext'), isFalse, reason: entry.key);
        expect(settings.containsKey('servers'), isFalse, reason: entry.key);
        expect(settings.containsKey('users'), isFalse, reason: entry.key);
        expect(settings.containsKey('auth'), isFalse, reason: entry.key);
        expect(settings.containsKey('udp'), isFalse, reason: entry.key);
      }

      expect(flattened['vmess']!['id'], 'uuid');
      expect(flattened['vmess']!['security'], 'auto');
      expect(flattened['shadowsocks']!['method'], 'aes-256-gcm');
      expect(flattened['shadowsocks']!['password'], 'secret');
      expect(flattened['trojan']!['password'], 'secret');
      expect(flattened['socks']!['user'], 'alice');
      expect(flattened['socks']!['pass'], 'secret');
      expect(flattened['http']!['user'], 'alice');
    });

    test('already flat settings keep their fields and dns servers stay intact', () {
      const flat = <String, dynamic>{
        'tag': 'proxy',
        'protocol': 'vless',
        'settings': {'address': 'a.example.com', 'port': 443, 'id': 'uuid'},
      };
      expect(flattenOutboundSettings(flat), same(flat));

      const dnsOutbound = <String, dynamic>{
        'tag': 'dns-out',
        'protocol': 'dns',
        'settings': {'servers': ['1.1.1.1']},
      };
      expect(flattenOutboundSettings(dnsOutbound), same(dnsOutbound));
    });

    test('flat fields win when nested and flat coexist', () {
      final flat = flattenOutboundSettings(const <String, dynamic>{
        'protocol': 'vless',
        'settings': {
          'address': 'flat.example.com',
          'port': 443,
          'vnext': [
            {
              'address': 'old.example.com',
              'port': 80,
              'users': [{'id': 'old'}],
            },
          ],
        },
      });
      expect(flat['settings'], {
        'address': 'flat.example.com',
        'port': 443,
        'id': 'old',
      });
    });
  });

  group('generated configs use flat outbounds', () {
    final legacyProxy = <String, dynamic>{
      'tag': 'proxy',
      'protocol': 'vless',
      'settings': {
        'vnext': [
          {
            'address': 'nl.example.com',
            'port': 443,
            'users': [
              {'id': 'uuid', 'encryption': 'none', 'flow': 'xtls-rprx-vision'},
            ],
          },
        ],
      },
      'streamSettings': {'network': 'xhttp', 'security': 'tls'},
    };

    test('buildXrayConfig converts nested settings to flat', () {
      final config = jsonDecode(
        buildXrayConfig(outbounds: [legacyProxy]),
      ) as Map<String, dynamic>;
      final proxy = (config['outbounds'] as List).first as Map<String, dynamic>;
      expect(proxy['settings'], {
        'address': 'nl.example.com',
        'port': 443,
        'id': 'uuid',
        'encryption': 'none',
        'flow': 'xtls-rprx-vision',
      });
    });

    test('adaptConfigForRust converts nested settings to flat', () {
      final rust = jsonDecode(
        adaptConfigForRust(jsonEncode({'outbounds': [legacyProxy]})),
      ) as Map<String, dynamic>;
      final proxy = (rust['outbounds'] as List).first as Map<String, dynamic>;
      expect(proxy['settings']!['address'], 'nl.example.com');
      expect(proxy['settings']!['id'], 'uuid');
      expect((proxy['settings'] as Map).containsKey('vnext'), isFalse);
    });

    test('pingBatchItem converts nested settings to flat', () async {
      final profile = Profile(
        name: 'Node',
        configJson: jsonEncode({'outbounds': [legacyProxy]}),
      );
      final plan = await pingTargetsFor(profile);
      final item = pingBatchItem(plan, plan.targets.single);
      final config = jsonDecode(item['xrayJson'] as String) as Map<String, dynamic>;
      final proxy = (config['outbounds'] as List).first as Map<String, dynamic>;
      expect(proxy['settings']!['address'], 'nl.example.com');
      expect((proxy['settings'] as Map).containsKey('vnext'), isFalse);
    });
  });
}
