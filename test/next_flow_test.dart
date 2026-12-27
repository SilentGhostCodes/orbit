// Drives the new interface the way a person does: connects, drags the sheet, opens everything,
// and checks that nothing throws. Run in CI.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/naive.dart';
import 'package:orbit/data/qwdtt.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/main.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/theme/orbit_theme.dart';
import 'package:orbit/ui/next/home.dart';
import 'package:orbit/ui/next/kit.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/ui/next/qwdtt.dart';
import 'package:orbit/ui/next/servers.dart';
import 'package:orbit/ui/next/settings.dart';
import 'package:orbit/ui/next/subs.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _cities = [
  '🇳🇱 Амстердам',
  '🇫🇮 Хельсинки',
  '🇩🇪 Франкфурт CDN',
  '🇸🇪 Стокгольм',
  '🇺🇸 Нью-Йорк',
  '🇹🇷 Стамбул',
];

Server _server(String name) => Server(
  name: name,
  outbounds: [
    {
      'tag': 'proxy',
      'protocol': 'vless',
      'settings': {
        'vnext': [
          {
            'address': '203.0.113.7',
            'port': 443,
            'users': [
              {'id': 'x'},
            ],
          },
        ],
      },
      'streamSettings': {'network': 'raw', 'security': 'reality'},
    },
  ],
);

Subscription _sub(String id, String name, {int servers = 6}) => Subscription(
  id: id,
  name: name,
  url: 'https://sub.example.com/$id',
  updatedAt: DateTime.now(),
  upload: 8 << 30,
  download: 40 << 30,
  total: 100 << 30,
  expire: DateTime.now().add(const Duration(days: 28)),
  supportUrl: 'https://t.me/support',
  servers: [for (var i = 0; i < servers; i++) _server(i < 6 ? _cities[i] : '🇳🇱 Сервер $i')],
);

final _qwdtt = Subscription(
  id: 's9',
  name: 'Звонки',
  updatedAt: DateTime.now(),
  servers: [
    const QwdttProfile(
      name: 'Москва · ВК',
      peer: '203.0.113.24:56000',
      hashes: ['pX3vT8mQ2kLr7nWc', 'hB6yZ1sF9dJt4aGe'],
      password: 'x',
      workers: 16,
      port: 9000,
    ).toServer(),
  ],
);

/// Lists, not the text fields (they scroll too, sideways).
Finder _vertical() => find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);

/// The phone: the VPN's state is pushed from here, the Kotlin side answers with stand-ins.
class Phone {
  Phone(this.tester);

  final WidgetTester tester;
  final status = StreamController<VpnStatus>.broadcast();
  final calls = <String>[];
  int _bytes = 0;

  Future<void> start({
    List<Subscription>? subs,
    UiStyle style = UiStyle.modern,
    Size size = const Size(390, 844),
    double bottom = 24,
    bool reduceMotion = false,
    DateTime? today,
    OrbitSettings? settings,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.view.padding = FakeViewPadding(top: 48, bottom: bottom * 2);
    tester.view.viewPadding = FakeViewPadding(top: 48, bottom: bottom * 2);
    if (reduceMotion) {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    }
    addTearDown(tester.view.reset);
    addTearDown(() => OrbitColors.accent = OrbitColors.defaultAccent);
    final m = tester.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('orbit/native'), (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'status' => <String, Object?>{'state': 'disconnected'},
        'prepareVpn' || 'openUrl' || 'share' => true,
        'vkAccount' => false,
        'traffic' => {'rx': _bytes += 3000000, 'tx': _bytes ~/ 10},
        'installedApps' => <Object?>[
          {'package': 'org.telegram.messenger', 'name': 'Telegram', 'system': false, 'icon': null},
          {'package': 'com.android.settings', 'name': 'Настройки', 'system': true, 'icon': null},
        ],
        'libxray' => '{"success":true,"data":"26.10.21"}',
        _ => null,
      };
    });
    m.setMockMethodCallHandler(const MethodChannel('orbit/links'), (call) async => null);
    final files = Directory.systemTemp.createTempSync('orbit-test');
    addTearDown(() => files.deleteSync(recursive: true));
    m.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => files.path);
    m.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    final list = subs ?? [_sub('s1', 'Основная')];
    final boot = Boot(
      version: '1.13.0',
      build: '60',
      settings: (settings ?? const OrbitSettings()).copyWith(
        uiStyle: style,
        activeSubscription: list.isEmpty ? null : list.first.id,
        selectedServers: const {'s1': '🇳🇱 Амстердам'},
      ),
      subscriptions: list,
      ruCidrs: const [],
      logPath: '/tmp/orbit-test-none/xray.log',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootProvider.overrideWithValue(boot),
          vpnStatusProvider.overrideWith((ref) async* {
            yield VpnStatus.disconnected;
            yield* status.stream;
          }),
          todayProvider.overrideWithValue(() => today ?? DateTime(2026, 12, 26)),
        ],
        child: const OrbitApp(),
      ),
    );
    await settle();
  }

  /// A second and a half of frames, checking each. Files are written in between, as on a phone.
  Future<void> settle([int frames = 15]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      if (i.isEven) await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
    }
  }

  Future<void> say(VpnStatus s) async {
    status.add(s);
    await settle();
  }

  Future<void> connected() => say(VpnStatus(VpnState.connected, since: DateTime.now(), server: '🇳🇱 Амстердам'));

  Future<void> tap(Finder f) async {
    expect(f, findsWidgets);
    await tester.ensureVisible(f.first);
    await tester.pump();
    await tester.tap(f.first);
    await settle(8);
  }

  Future<void> tapText(String text) => tap(find.text(text));
  Future<void> tapIcon(IconData icon) => tap(find.byIcon(icon));

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settle(8);
  }

  /// Down to the end of what is on screen and back up, building everything there is.
  Future<void> scrollThrough() async {
    final list = _vertical().last;
    for (final dy in const [-500.0, 500.0]) {
      for (var i = 0; i < 4; i++) {
        await tester.drag(list, Offset(0, dy), warnIfMissed: false);
        await settle(2);
      }
    }
  }

  /// The sheet's height, by its top edge.
  double get sheet =>
      tester.view.physicalSize.height / 2 -
      tester
          .getTopLeft(
            find.descendant(of: find.byType(DraggableScrollableSheet), matching: find.byType(CustomScrollView)),
          )
          .dy;

  Future<void> dragSheet(double dy) async {
    final from = Offset(tester.view.physicalSize.width / 4, tester.view.physicalSize.height / 2 - sheet + 20);
    final g = await tester.startGesture(from);
    for (var i = 0; i < 20; i++) {
      await g.moveBy(Offset(0, dy / 20));
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
    }
    // a pause: let go, not thrown
    await tester.pump(const Duration(milliseconds: 300));
    await g.up();
    await settle();
  }

  Future<void> stop() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
    expect(tester.takeException(), isNull);
    await status.close();
  }

  ProviderContainer get container => ProviderScope.containerOf(tester.element(find.byType(OrbitApp)));

  Future<void> change(OrbitSettings Function(OrbitSettings) edit) async {
    await tester.runAsync(() => container.read(settingsProvider.notifier).change(edit));
    await settle();
  }
}

void main() {
  // the real fonts: the test font is narrower in height and hides overflows
  setUpAll(() async {
    for (final (family, weights) in const [
      ('Manrope', [400, 500, 600, 700, 800]),
      ('JetBrainsMono', [400, 500]),
    ]) {
      final loader = FontLoader(family);
      for (final w in weights) {
        loader.addFont(File('assets/fonts/$family-$w.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      }
      await loader.load();
    }
  });

  for (final style in [UiStyle.modern, UiStyle.newYear]) {
    final n = style.name;
    void flow(String name, Future<void> Function(WidgetTester t, Phone phone) run) =>
        testWidgets('$n: $name', (t) async {
          final phone = Phone(t);
          await run(t, phone);
          await phone.stop();
        });

    flow('connecting and disconnecting keeps the sheet alive', (t, phone) async {
      await phone.start(style: style);
      final rest = phone.sheet;
      for (var i = 0; i < 3; i++) {
        await phone.say(const VpnStatus(VpnState.connecting));
        await phone.connected();
        // a refresh while connected rebuilds the whole screen
        await t.runAsync(() => phone.container.read(subscriptionsProvider.notifier).setUpdateHours('s1', 6 + i));
        await phone.settle();
        await phone.tapText('Амстердам');
        expect(find.text('Серверы'), findsOneWidget);
        await phone.back();
        expect(find.text('Серверы'), findsNothing);
        expect(phone.sheet, closeTo(rest, 1));
        await phone.say(const VpnStatus(VpnState.disconnecting));
        await phone.say(VpnStatus.disconnected);
        expect(phone.sheet, closeTo(rest, 1));
      }
    });

    flow('the sheet stops at the speed and at the list', (t, phone) async {
      await phone.start(style: style);
      final rest = phone.sheet;
      // disconnected there is no speed to stop at
      await phone.dragSheet(-120);
      expect(phone.sheet, closeTo(rest, 1));
      await phone.connected();
      await phone.dragSheet(-120);
      expect(find.text('загрузка'), findsOneWidget);
      final speed = phone.sheet;
      expect(speed, inInclusiveRange(rest + 120, rest + 180));
      await phone.settle(40);
      await phone.dragSheet(-420);
      expect(find.text('Серверы'), findsOneWidget);
      expect(phone.sheet, closeTo(804, 1));
      await phone.back();
      expect(phone.sheet, closeTo(rest, 1));
      // at the speed when the connection drops: down again
      await phone.dragSheet(-120);
      expect(phone.sheet, closeTo(speed, 1));
      await phone.say(const VpnStatus(VpnState.disconnected, error: 'dial tcp: i/o timeout'));
      expect(phone.sheet, closeTo(rest, 1));
      expect(find.text('Не удалось подключиться'), findsOneWidget);
      await phone.tapText('Другой сервер');
      expect(find.text('Серверы'), findsOneWidget);
    });

    flow('the server list: search, favourites, order, details, choosing', (t, phone) async {
      await phone.start(style: style);
      await phone.tapText('Амстердам');
      await t.enterText(find.byType(TextField), 'хельс');
      t.view.viewInsets = const FakeViewPadding(bottom: 600);
      await phone.settle();
      expect(find.text('Хельсинки'), findsOneWidget);
      expect(find.text('Стокгольм'), findsNothing);
      expect(phone.sheet, closeTo(804, 1), reason: 'the keyboard does not move the sheet');
      await t.enterText(find.byType(TextField), 'нет такого');
      await phone.settle();
      expect(find.text('Ничего не нашлось'), findsOneWidget);
      t.view.viewInsets = FakeViewPadding.zero;
      await t.enterText(find.byType(TextField), '');
      await phone.settle();
      await phone.tapIcon(Icons.star_outline_rounded);
      expect(find.text('Остальные'), findsOneWidget);
      await phone.tapText('Избранные');
      await phone.tapText('Все');
      await phone.tap(find.text('по пингу'));
      await phone.back();
      await t.longPress(find.text('Стокгольм').first);
      await phone.settle();
      expect(find.text('Подключиться'), findsOneWidget);
      await phone.back();
      await phone.tapText('Хельсинки');
      await phone.settle();
      expect(find.text('Серверы'), findsNothing);
      expect(phone.container.read(settingsProvider).selectedServers['s1'], contains('Хельсинки'));
    });

    flow('a NaiveProxy server: list, details, choosing', (t, phone) async {
      final sub = _sub('s1', 'Основная');
      await phone.start(
        style: style,
        subs: [
          sub.copyWith(
            servers: [Naive.parseLink('naive+quic://u:p@nl.example.com#Утрехт').toServer(), ...sub.servers.take(2)],
          ),
        ],
      );
      await phone.tapText('Амстердам');
      expect(find.text('NaiveProxy QUIC'), findsOneWidget);
      await t.longPress(find.text('Утрехт'));
      await phone.settle();
      expect(find.text('nl.example.com:443'), findsOneWidget);
      expect(find.text('могут не работать'), findsOneWidget);
      await phone.back();
      await phone.tapText('Утрехт');
      await phone.settle();
      expect(phone.container.read(settingsProvider).selectedServers['s1'], 'Утрехт');
      expect(find.text('NaiveProxy QUIC'), findsOneWidget);
    });

    flow('hundreds of servers: only those on screen are built', (t, phone) async {
      await phone.start(style: style, subs: [_sub('s1', 'Основная', servers: 700)]);
      await phone.connected();
      await phone.tapText('Амстердам');
      expect(find.byType(ServerTile, skipOffstage: false).evaluate().length, inInclusiveRange(5, 25));
      await t.fling(find.text('Франкфурт CDN'), const Offset(0, -600), 4000);
      await phone.settle(30);
      expect(find.byType(ServerTile, skipOffstage: false).evaluate().length, inInclusiveRange(5, 25));
      await phone.back();
      expect(find.text('Амстердам'), findsOneWidget, reason: 'closed, the sheet shows its top again');
      await phone.tapText('Амстердам');
      expect(find.text('Серверы'), findsOneWidget);
    });

    Future<void> page(WidgetTester t, Phone phone, String row, [Future<void> Function()? inside]) async {
      await t.scrollUntilVisible(find.text(row), 200, scrollable: _vertical().last);
      await phone.tapText(row);
      expect(find.byType(NextSettingsPage), findsNothing, reason: '$row is open');
      await inside?.call();
      await phone.scrollThrough();
      await phone.back();
      expect(find.byType(NextSettingsPage), findsOneWidget, reason: 'back from $row');
    }

    flow('the settings and their pages', (t, phone) async {
      await phone.start(style: style);
      await phone.connected();
      await phone.tapIcon(Icons.tune_rounded);
      await phone.tapText('Kill Switch');
      await phone.tapText('Позже');
      await phone.tapText('Автоподключение');
      await phone.tapText('Роутинг подписки');
      await phone.tapText('Отключить');
      expect(phone.container.read(settingsProvider).subscriptionRouting, isFalse);
      await page(t, phone, 'Маршрутизация', () => phone.tapText('Всё через VPN'));
      await page(t, phone, 'Приложения через VPN', () async {
        await phone.tap(find.textContaining('Только'));
        await phone.tapText('Telegram');
        await phone.tapText('Системные');
      });
      await page(t, phone, 'DNS', () => phone.tapText('9.9.9.9'));
      await page(t, phone, 'Фрагментация TLS', () async {
        await phone.tapText('Фрагментация TLS');
        await phone.tapText('Пакеты 1–3');
        await phone.tapText('Сбросить');
      });
      await page(t, phone, 'Пинг', () => phone.tapText('via Proxy HEAD'));
      final s = phone.container.read(settingsProvider);
      expect(
        (s.routing, s.dnsChoice.label, s.fragment, s.pingType),
        (RoutingMode.all, '9.9.9.9', true, PingType.proxyHead),
      );
      expect(s.apps, {'org.telegram.messenger'});
    });

    flow('the rest of the pages, and the search', (t, phone) async {
      await phone.start(style: style);
      await phone.tapIcon(Icons.tune_rounded);
      await page(t, phone, 'Форматы подписок');
      await page(t, phone, 'Оформление', () async {
        await phone.tapText(style == UiStyle.newYear ? 'Снежинка' : 'Орбита');
        await phone.tap(find.bySemanticsLabel('Янтарь'));
      });
      await page(t, phone, 'Логи');
      await page(t, phone, 'О приложении');
      await phone.scrollThrough();
      await t.enterText(find.byType(TextField).first, 'dns');
      await phone.settle();
      expect(find.text('Маршрутизация'), findsNothing);
      await t.enterText(find.byType(TextField).first, 'такого нет');
      await phone.settle();
      expect(find.text('Ничего не нашлось'), findsOneWidget);
    });

    flow('qWDTT', (t, phone) async {
      await phone.start(style: style, subs: [_sub('s1', 'Основная'), _qwdtt]);
      await phone.tapIcon(Icons.tune_rounded);
      await page(t, phone, 'qWDTT', () async {
        await phone.tapText('Мой аккаунт');
        await phone.tapText('Анонимно');
        await phone.tapText('Потоки');
        await phone.tapText('16 потоков');
        await phone.back();
        await phone.tapText('Капча');
        await phone.back();
        await phone.tapText('DNS для ВК');
        await phone.back();
        await phone.tapText('Москва · ВК');
        await phone.tapText('Добавить звонок');
        await phone.tap(find.bySemanticsLabel('Убрать'));
        await phone.tapText('Потоков в профиле');
        await phone.tapText('8 потоков');
        await phone.tapText('Как получить хеш звонка');
        await phone.back();
        await phone.back();
      });
    });

    flow('subscriptions: list, card, hours, adding, deleting to the first run', (t, phone) async {
      await phone.start(style: style);
      await phone.tapIcon(Icons.add_rounded);
      expect(find.text('Новая подписка'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'https://sub.example.com/a8f3');
      t.view.viewInsets = const FakeViewPadding(bottom: 640);
      await phone.settle();
      await phone.tapText('Автообновление');
      t.view.viewInsets = FakeViewPadding.zero;
      await phone.back();
      // the name opens the list, the rest of the card the subscription
      await phone.tapText('Основная');
      expect(find.text('Подписки'), findsOneWidget);
      await phone.tapIcon(Icons.chevron_right_rounded);
      expect(find.text('Удалить подписку'), findsOneWidget);
      await phone.tapText('Частота');
      await phone.tapText('Сохранить');
      await phone.back();
      await phone.tap(find.textContaining('48 из 100 ГБ'));
      await phone.tapText('Удалить подписку');
      await phone.tapText('Отмена');
      await phone.tapText('Удалить подписку');
      await phone.tapText('Удалить');
      await phone.settle();
      expect(find.text('Добавьте первую подписку'), findsOneWidget);
    });

    flow('several subscriptions: a swipe scrolls, a tap picks', (t, phone) async {
      await phone.start(style: style, subs: [_sub('s1', 'Основная'), _sub('s2', 'Резерв'), _sub('s3', 'Рабочая')]);
      String? active() => phone.container.read(activeSubscriptionProvider)?.id;
      await t.drag(find.text('Основная').first, const Offset(-250, 0));
      await phone.settle();
      expect(active(), 's1');
      await phone.tapText('Резерв');
      expect(active(), 's2');
      await t.drag(find.text('Резерв').first, const Offset(-250, 0));
      await phone.settle();
      await phone.tapText('Рабочая');
      expect(active(), 's3');
      await phone.connected();
      // gone while its card is in front
      await t.runAsync(() => phone.container.read(subscriptionsProvider.notifier).remove('s3'));
      await phone.settle();
      await t.runAsync(() => phone.container.read(subscriptionsProvider.notifier).remove('s2'));
      await phone.settle();
      expect(active(), 's1');
    });

    flow('switching interfaces and colours while connected', (t, phone) async {
      await phone.start(style: style);
      await phone.connected();
      for (final to in [UiStyle.classic, UiStyle.newYear, UiStyle.modern, UiStyle.classic, style]) {
        await phone.change((s) => s.copyWith(uiStyle: to));
        expect(find.byType(NextHome), to == UiStyle.classic ? findsNothing : findsOneWidget);
      }
      for (final accent in accentPresets.take(3)) {
        await phone.change((s) => s.copyWith(accent: accent.$1.toARGB32()));
      }
      await phone.tapText('Амстердам');
      expect(find.text('Серверы'), findsOneWidget);
    });

    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(320, 568), 1.5),
      (Size(390, 844), 1.5),
      (Size(844, 390), 1.0),
    ]) {
      for (final cards in const [1, 3]) {
        flow('every state fits ${size.width.round()} × ${size.height.round()}, text × $scale, cards: $cards', (
          t,
          phone,
        ) async {
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          await phone.start(
            style: style,
            size: size,
            subs: [
              _sub('s1', 'Основная с очень длинным названием от провайдера'),
              _sub('s2', 'Резерв'),
              _sub('s3', 'Рабочая'),
            ].take(cards).toList(),
          );
          await phone.say(const VpnStatus(VpnState.connecting));
          await phone.say(const VpnStatus(VpnState.connecting, vk: 'captcha'));
          await phone.say(const VpnStatus(VpnState.connecting, vk: 'join'));
          await phone.connected();
          await phone.dragSheet(-130);
          await phone.back();
          await phone.say(
            const VpnStatus(VpnState.disconnected, error: 'reality verification failed: invalid user id'),
          );
          await phone.say(VpnStatus.disconnected);
        });
      }
    }

    flow('pages fit a small screen with large text', (t, phone) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await phone.start(style: style, size: const Size(320, 640), subs: [_sub('s1', 'Основная'), _qwdtt]);
      for (final page in const <Widget>[
        NextSettingsPage(),
        NLookPage(),
        NRoutingPage(),
        NDnsPage(),
        NFragmentPage(),
        NPingPage(),
        NAppsPage(),
        NFormatsPage(),
        NLogsPage(),
        NAboutPage(),
        NQwdttPage(),
        NQwdttProfilePage(subscriptionId: 's9', serverName: 'Москва · ВК'),
      ]) {
        unawaited(push<void>(t.element(find.byType(NextHome, skipOffstage: false)), page));
        await phone.settle(8);
        await phone.scrollThrough();
        await phone.back();
      }
    });

    flow('sheets fit a small screen with large text', (t, phone) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await phone.start(style: style, size: const Size(320, 640));
      final context = t.element(find.byType(NextHome));
      for (final open in <Future<void> Function()>[
        () => showSubsList(context),
        () => showSubCard(context, 's1'),
        () => showNextAddSheet(context),
        () => showHoursSheet(context, _sub('s1', 'Основная')),
        () => showServerDetails(context, 's1', '🇳🇱 Амстердам'),
        () => showNHashHelp(context),
        () => confirmRoutingOff(context),
        () => explainKillSwitch(context, true),
      ]) {
        unawaited(open());
        await phone.settle(8);
        await phone.back();
      }
    });

    flow('animations off', (t, phone) async {
      await phone.start(style: style, reduceMotion: true);
      await phone.say(const VpnStatus(VpnState.connecting));
      await phone.connected();
      await phone.dragSheet(-120);
      await phone.tapText('Амстердам');
      await phone.back();
      await phone.tapIcon(Icons.tune_rounded);
      await phone.back();
      await phone.say(VpnStatus.disconnected);
    });

    flow('no subscriptions yet', (t, phone) async {
      await phone.start(style: style, subs: const []);
      expect(find.text('Добавьте первую подписку'), findsOneWidget);
      await phone.tapText('Вручную');
      await phone.back();
      await phone.tapIcon(Icons.tune_rounded);
      await phone.back();
      t.view.physicalSize = const Size(640, 1100);
      await phone.settle();
    });
  }

  for (final (day, name) in [
    (DateTime(2027), 'the first of January'),
    (DateTime(2026, 12, 31, 23, 59, 58), 'the last of December'),
    (DateTime(2027, 1, 14), 'after the holidays'),
  ]) {
    testWidgets('newYear: $name', (t) async {
      final phone = Phone(t);
      await phone.start(style: UiStyle.newYear, today: day);
      await phone.connected();
      await phone.settle(60);
      await phone.say(VpnStatus.disconnected);
      await phone.stop();
    });
  }
}
