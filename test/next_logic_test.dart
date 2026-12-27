import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/data/subscription_parser.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/util/errors.dart';
import 'package:orbit/util/crash_log.dart';
import 'package:orbit/util/log_lines.dart';

Map<String, Object?> _release(String tag, {bool pre = false, bool draft = false}) => {
  'tag_name': tag,
  'prerelease': pre,
  'draft': draft,
  'html_url': 'https://github.com/SilentGhostCodes/orbit/releases/tag/$tag',
};

void main() {
  group('updates', () {
    final releases = [
      _release('v1.13.0-build60', pre: true),
      _release('v1.12.1-build58'),
      _release('v1.12.0-build57', pre: true),
      _release('v1.11.1-build44'),
      _release('v1.14.0-build70', draft: true),
      _release('nightly'),
    ];

    test('a beta build is offered pre-releases', () {
      final u = newestRelease(releases, 57);
      expect(u?.version, '1.13.0');
      expect(u?.beta, isTrue);
    });

    test('a normal build is offered normal releases only', () {
      final u = newestRelease(releases, 44);
      expect(u?.version, '1.12.1');
      expect(u?.beta, isFalse);
    });

    test('the newest build is offered nothing; drafts never', () {
      expect(newestRelease(releases, 60), isNull);
    });

    test('an unknown build counts as a normal one', () {
      expect(newestRelease(releases, 50)?.version, '1.12.1');
    });
  });

  group('the New Year', () {
    test('the sign: December counts down, 1–14 January greets', () {
      expect(newYearSign(DateTime(2026, 12, 26, 20)), (top: 'До Нового года', big: '6 дней'));
      expect(newYearSign(DateTime(2026, 12, 31, 23, 59)), (top: 'До Нового года', big: '1 день'));
      expect(newYearSign(DateTime(2027, 1, 1)), (top: 'С Новым годом!', big: '2027'));
      expect(newYearSign(DateTime(2027, 1, 14, 23)), isNotNull);
      expect(newYearSign(DateTime(2027, 1, 15)), isNull);
      expect(newYearSign(DateTime(2027, 6, 1)), isNull);
    });

    test('the holidays end on the first 15 January after switching on', () {
      final dec = DateTime(2026, 12, 20);
      expect(holidaysOver(dec, DateTime(2027, 1, 14, 23)), isFalse);
      expect(holidaysOver(dec, DateTime(2027, 1, 15)), isTrue);
      final march = DateTime(2027, 3, 1);
      expect(holidaysOver(march, DateTime(2027, 6, 1)), isFalse);
      expect(holidaysOver(march, DateTime(2028, 1, 15)), isTrue);
      final jan = DateTime(2027, 1, 3);
      expect(holidaysOver(jan, DateTime(2027, 1, 15)), isTrue);
    });

    test('switching to the New Year remembers what was before', () {
      const s = OrbitSettings(uiStyle: UiStyle.classic);
      final ny = s.withStyle(UiStyle.newYear, now: DateTime(2026, 12, 1));
      expect(ny.styleBeforeNewYear, UiStyle.classic);
      expect(ny.newYearSince, DateTime(2026, 12, 1).millisecondsSinceEpoch);
      final back = OrbitSettings.fromJson(ny.toJson()).withStyle(UiStyle.classic);
      expect(back.uiStyle, UiStyle.classic);
      expect(back.newYearSince, 0);
    });
  });

  group('settings', () {
    test('new fields survive a save', () {
      const s = OrbitSettings(
        uiStyle: UiStyle.newYear,
        favorites: {
          's1': ['a', 'b'],
        },
        serverOrder: ServerOrder.subscription,
        garland: GarlandColors.multi,
        snow: false,
        newYearUntilHolidaysEnd: false,
      );
      final r = OrbitSettings.fromJson(s.toJson());
      expect(r.uiStyle, UiStyle.newYear);
      expect(r.isFavorite('s1', 'b'), isTrue);
      expect(r.isFavorite('s2', 'b'), isFalse);
      expect(r.serverOrder, ServerOrder.subscription);
      expect(r.garland, GarlandColors.multi);
      expect(r.snow, isFalse);
      expect(r.newYearUntilHolidaysEnd, isFalse);
    });

    test('everyone gets the new interface by default', () {
      expect(OrbitSettings.fromJson(const {}).uiStyle, UiStyle.modern);
    });
  });

  group('errors', () {
    test('known ones in plain words', () {
      expect(explainError('proxy/vless: reality verification failed: invalid user id').title, 'Сервер отклонил ключ');
      expect(explainError('invalid user id').refresh, isTrue);
      expect(explainError('dial tcp 1.2.3.4:443: i/o timeout').title, 'Сервер не ответил');
      expect(explainError('context deadline exceeded').title, 'Сервер не ответил');
      expect(explainError('connect: connection refused').title, 'Сервер не принял соединение');
      expect(explainError('read: connection reset by peer').title, 'Сервер не принял соединение');
      expect(explainError('lookup x.example: no such host').title, 'Не нашёлся адрес сервера');
      expect(explainError('connect: network is unreachable').title, 'Нет интернета');
    });

    test('anything else as it is', () {
      final e = explainError('Войдите в аккаунт ВК: Настройки → qWDTT → Вход в ВК');
      expect(e.known, isFalse);
      expect(e.title, 'Войдите в аккаунт ВК: Настройки → qWDTT → Вход в ВК');
    });
  });

  test('the chart does not make a mountain of background traffic', () {
    expect(chartMax(const [], const []), 64 * 1024);
    expect(chartMax(const [300, 0], const [900]), 64 * 1024);
    expect(chartMax(const [5e6], const [900]), 5e6);
  });

  group('logs', () {
    test('xray and service lines', () {
      final x = parseLogLine('2026/12/26 14:41:09.123456 [Error] proxy/vless: reality verification failed');
      expect(x.time, '14:41:09');
      expect(x.level, LogLevel.error);
      expect(x.text, 'proxy/vless: reality verification failed');
      final w = parseLogLine('2026/12/26 14:41:08 [Warning] dns: timeout');
      expect(w.level, LogLevel.warning);
      final s = parseLogLine('2026-12-26 14:41:07 qWDTT: запуск, сервер 1.2.3.4, звонков 2');
      expect(s.time, '14:41:07');
      expect(s.level, LogLevel.info);
      expect(parseLogLine('2026-12-26 14:41:07 Не удалось запустить ядро').level, LogLevel.error);
    });

    test('merged by time', () {
      final lines = mergeLogs([
        '2026-12-26 14:41:07 service first\n2026-12-26 14:41:10 service third\n',
        '2026/12/26 14:41:08 [Info] core second\n',
      ]);
      expect(lines.map((l) => l.text), ['service first', 'core second', 'service third']);
    });

    test('newest first, a stack trace in its order', () {
      final lines = mergeLogs([
        '2026-12-26 14:41:07 Ошибка приложения: Bad state\n  #0 first\n  #1 second\n',
        '2026-12-26 14:41:10 service\n',
      ]);
      expect(newestFirst(lines).map((l) => l.text), [
        'service',
        'Ошибка приложения: Bad state',
        '  #0 first',
        '  #1 second',
      ]);
    });

    test('an error of the app is written once', () {
      final dir = Directory.systemTemp.createTempSync('orbit-crash');
      addTearDown(() => dir.deleteSync(recursive: true));
      final log = CrashLog(File('${dir.path}/crash.log'));
      final stack = StackTrace.current;
      log
        ..write('Bad state: no', stack, where: 'while building')
        ..write('Bad state: no', stack, where: 'while building');
      final lines = mergeLogs([log.file.readAsStringSync()]);
      expect(lines.where((l) => l.time.isNotEmpty).single.level, LogLevel.error);
      expect(lines.first.text, 'Ошибка приложения: Bad state: no');
      expect(lines.length, greaterThan(2));
    });
  });

  group('servers', () {
    test('signal bars', () {
      expect(signalOf(38), (bars: 4, slow: false));
      expect(signalOf(40), (bars: 4, slow: false));
      expect(signalOf(99), (bars: 3, slow: false));
      expect(signalOf(249), (bars: 2, slow: true));
      expect(signalOf(250), (bars: 1, slow: true));
    });

    test('order by ping puts silent ones last, ties as in the subscription', () {
      Server s(String n) => Server(
        name: n,
        outbounds: const [
          {'tag': 'proxy', 'protocol': 'vless'},
        ],
      );
      final servers = [s('a'), s('b'), s('c'), s('d')];
      final pings = Pings(delays: {Pings.key('x', 'a'): 120, Pings.key('x', 'b'): null, Pings.key('x', 'c'): 30});
      expect(ordered(servers, ServerOrder.ping, pings, 'x').map((e) => e.name), ['c', 'a', 'd', 'b']);
      expect(ordered(servers, ServerOrder.subscription, pings, 'x').map((e) => e.name), ['a', 'b', 'c', 'd']);
    });

    test('speed in plain units', () {
      expect(speedParts(320 * 1024), ('320', 'КБ/с'));
      expect(speedParts(4.8 * 1024 * 1024), ('4,8', 'МБ/с'));
    });
  });

  group('subscriptions', () {
    test('support-url: only web and Telegram links', () {
      SubscriptionInfo info(String url) => SubscriptionInfo.fromHeaders({'support-url': url});
      expect(info('https://t.me/help').supportUrl, 'https://t.me/help');
      expect(info('tg://resolve?domain=help').supportUrl, 'tg://resolve?domain=help');
      expect(info('javascript:alert(1)').supportUrl, isNull);
    });

    test('a subscription keeps its colour and support link', () {
      final s = Subscription(
        id: 'a',
        name: 'A',
        updatedAt: DateTime(2026),
        servers: const [],
        supportUrl: 'https://t.me/x',
        color: 3,
      );
      final r = Subscription.fromJson(s.toJson());
      expect(r.color, 3);
      expect(r.supportUrl, 'https://t.me/x');
    });

    test('clipboard links that look like subscriptions', () {
      expect(looksLikeSubscription('happ://crypt5/abc'), isTrue);
      expect(looksLikeSubscription('https://sub.example.com/x'), isTrue);
      expect(looksLikeSubscription('привет'), isFalse);
    });
  });
}
