import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/xray_config.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/naive.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/data/subscription_repo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('links', () {
    test('https, the usual one', () {
      final n = Naive.parseLink(
        'naive+https://user:pass@nl.example.com:8443?padding=true#%F0%9F%87%B3%F0%9F%87%B1%20Дом',
      );
      expect(
        (n.name, n.host, n.port, n.user, n.password, n.quic),
        ('🇳🇱 Дом', 'nl.example.com', 8443, 'user', 'pass', false),
      );
    });

    test('quic, no port, no name', () {
      final n = Naive.parseLink('NAIVE+QUIC://u:p@h.example/');
      expect((n.name, n.host, n.port, n.quic), ('h.example', 'h.example', 443, true));
    });

    test('odd passwords, encoded or not', () {
      final a = Naive.parseLink('naive+https://team%40a%2Bb:pass%3A%20%40%2B%2525@h.example#x');
      expect((a.user, a.password), ('team@a+b', 'pass: @+%25'));
      final b = Naive.parseLink('naive+https://user:p@ss/w?rd%@h.example:443');
      expect((b.user, b.password, b.host, b.port), ('user', 'p@ss/w?rd%', 'h.example', 443));
    });

    test('IPv6, sni, headers, concurrency', () {
      final n = Naive.parseLink(
        'naive+https://u:p@[2001:db8::1]:444?sni=site.example&insecure-concurrency=9&extra-headers=X-A%3A%201%0D%0AX-B%3A%202#n',
      );
      expect(
        (n.host, n.port, n.sni, n.concurrency, n.extraHeaders),
        ('2001:db8::1', 444, 'site.example', 4, 'X-A: 1\r\nX-B: 2'),
      );
    });

    test('broken ones say what is wrong', () {
      expect(() => Naive.parseLink('naive+https://u:p@:443'), throwsA(isA<NaiveException>()));
      expect(() => Naive.parseLink('naive+https://u:p@h.example:99999'), throwsA(isA<NaiveException>()));
      // would reach naive's rules as another rule
      expect(() => Naive.parseLink('naive+https://u:p@a,MAP%20b:443'), throwsA(isA<NaiveException>()));
    });
  });

  test("naive's own config", () {
    final one = Naive.parseConfig('{"listen": "socks://127.0.0.1:1080", "proxy": "https://user:pass@example.com"}')!;
    expect((one.single.host, one.single.user, one.single.quic), ('example.com', 'user', false));
    final two = Naive.parseConfig(
      '{"proxy": ["quic://a:b@one.example", "https://c:d@two.example:8443"], "insecure-concurrency": "2"}',
    )!;
    expect(
      [for (final n in two) (n.host, n.quic, n.concurrency)],
      [('one.example', true, 2), ('two.example', false, 2)],
    );
    expect(Naive.parseConfig('{"outbounds": [], "proxy": {}}'), isNull);
    expect(Naive.parseConfig('not json "proxy"'), isNull);
    expect(() => Naive.parseConfig('{"proxy": "https://a.example,https://b.example"}'), throwsA(isA<NaiveException>()));
  });

  group('subscriptions', () {
    /// libXray: every vless:// line becomes a server, unless [skip] says it could not be read.
    void libXray({bool Function(String line)? skip}) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('orbit/native'),
        (call) async {
          final request = jsonDecode((call.arguments as Map)['request'] as String) as Map;
          final text = (request['payload'] as Map)['text'] as String;
          expect(text, isNot(contains('naive')));
          return jsonEncode({
            'success': true,
            'data': {
              'outbounds': [
                for (final l in text.split('\n'))
                  if (!(skip?.call(l) ?? false))
                    {
                      'tag': Uri.decodeComponent(l.split('#').last),
                      'protocol': 'vless',
                      'settings': {'address': 'v.example', 'port': 443, 'id': 'x'},
                    },
              ],
            },
          });
        },
      );
    }

    const body = 'vless://x@v.example:443#one\nnaive+https://u:p@n.example#two\n\nvless://x@v.example:443#three\n';

    test('mixed with other links, in their order; plain and base64', () async {
      libXray();
      for (final text in [body, base64.encode(utf8.encode(body))]) {
        final servers = await SubscriptionRepo.parseBody(text);
        expect(
          [for (final s in servers) (s.name, s.protocol)],
          [('one', 'VLESS'), ('two', 'NaiveProxy'), ('three', 'VLESS')],
        );
      }
    });

    test('a link nobody can read loses only itself', () async {
      libXray(skip: (l) => l.endsWith('#one'));
      final servers = await SubscriptionRepo.parseBody('$body\nnaive+https://broken@:0');
      expect({for (final s in servers) s.name}, {'two', 'three'});
    });

    test('only NaiveProxy: libXray is not asked', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('orbit/native'),
        (call) async => fail('not needed'),
      );
      final servers = await SubscriptionRepo.parseBody('naive+quic://u:p@n.example#q\nnaive+https://u:p@n.example#q');
      expect([for (final s in servers) s.protocol], ['NaiveProxy QUIC', 'NaiveProxy']);
      expect({for (final s in servers) s.name}, hasLength(2));
      expect(() => SubscriptionRepo.parseBody('naive+https://broken@:0'), throwsA(isA<SubscriptionException>()));
    });
  });

  group('connecting', () {
    final server = Server.fromJson(
      jsonDecode(jsonEncode(Naive.parseLink('naive+https://u:p@n.example:8443#n').toServer().toJson()))
          as Map<String, dynamic>,
    );

    test('survives being stored; the address is known', () {
      expect(server.isNaive, isTrue);
      expect(server.endpoint, (host: 'n.example', port: 8443));
      expect(NaiveServer.settingsOf(server), containsPair('password', 'p'));
    });

    test('the config: a placeholder first, nothing to fragment, UDP refused after everything direct', () {
      final config = buildXrayConfig(
        server: server,
        settings: const OrbitSettings(fragment: true),
        logPath: '/x',
        ruCidrs: const ['1.2.3.0/24'],
      );
      final proxy = (config['outbounds'] as List).first as Map;
      expect((proxy['settings'] as Map)['orbitNaive'], isTrue);
      expect(proxy, isNot(contains('streamSettings')));
      final rules = (config['routing'] as Map)['rules'] as List;
      expect(rules.last, {'network': 'udp', 'outboundTag': 'orbit-block'});
      expect((rules.first as Map)['outboundTag'], 'orbit-dns');
      final options = vpnOptions(const OrbitSettings(), serverName: 'n', naive: NaiveServer.settingsOf(server));
      expect((options['naive'] as Map)['host'], 'n.example');
      expect(vpnOptions(const OrbitSettings(), serverName: 'n'), isNot(contains('naive')));
    });

    test('a ping goes to the naive started for it, never to the server itself', () {
      String address(NaivePort? at) {
        final o = (jsonDecode(pingConfig(server, fragment: null, naive: at)) as Map)['outbounds'] as List;
        final s = ((((o.single as Map)['settings'] as Map)['servers'] as List).single) as Map;
        return '${s['address']}:${s['port']}';
      }

      expect(address((port: 21001, user: 'a', pass: 'b')), '127.0.0.1:21001');
      expect(address(null), '127.0.0.1:1');
    });
  });
}
