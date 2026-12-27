// Renders the new interface's screens in both palettes with stand-in data.
// `flutter test --update-goldens test/next_preview_test.dart` writes them to test/goldens/next/.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/panel_client.dart';
import 'package:orbit/data/qwdtt.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/theme/orbit_theme.dart';
import 'package:orbit/ui/next/home.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/ui/next/palette.dart';
import 'package:orbit/ui/next/qr.dart';
import 'package:orbit/ui/next/qwdtt.dart';
import 'package:orbit/ui/next/servers.dart';
import 'package:orbit/ui/next/settings.dart';
import 'package:orbit/ui/next/subs.dart';

Future<void> _font(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(File(p).readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await loader.load();
}

Server _server(String name, String network, {String security = 'tls', String? flow}) => Server(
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
              {'id': 'x', 'flow': ?flow},
            ],
          },
        ],
      },
      'streamSettings': {'network': network, 'security': security},
    },
  ],
);

Server _qwdtt() => const QwdttProfile(
  name: 'Москва · ВК',
  peer: '203.0.113.24:56000',
  hashes: ['pX3vT8mQ2kLr7nWc', 'hB6yZ1sF9dJt4aGe'],
  password: 'x',
  workers: 16,
  port: 9000,
).toServer();

Subscription _sub({
  String id = 's1',
  String name = 'Основная',
  int days = 29,
  int used = 48,
  int total = 100,
  int color = 0,
  int servers = 7,
}) => Subscription(
  id: id,
  name: name,
  url: 'https://sub.example.com/$id',
  updatedAt: DateTime.now().subtract(const Duration(minutes: 12)),
  upload: 3 << 30,
  download: (used - 3) << 30,
  total: total << 30,
  expire: DateTime.now().add(Duration(days: days, hours: -1)),
  supportUrl: 'https://t.me/support',
  color: color,
  updateHours: 6,
  client: PanelClient.happ,
  servers: [
    _server('🇳🇱 Амстердам', 'raw', security: 'reality', flow: 'xtls-rprx-vision'),
    _server('🇫🇮 Хельсинки', 'raw', security: 'reality'),
    _server('🇩🇪 Франкфурт CDN', 'xhttp'),
    _server('🇸🇪 Стокгольм', 'ws'),
    _server('🇺🇸 Нью-Йорк', 'raw', security: 'reality'),
    _server('🇹🇷 Стамбул', 'grpc'),
    _qwdtt(),
  ].take(servers).toList(),
);

List<Subscription> _three() => [
  _sub(),
  _sub(id: 's2', name: 'Резерв', used: 6, total: 50, days: 68, color: 1, servers: 3),
  _sub(id: 's3', name: 'Рабочая', used: 12, total: 0, days: 3, color: 2, servers: 2),
];

const _logs = """
2026/11/14 14:41:07.120031 [Info] Xray 26.10.21 started
2026/11/14 14:41:07.120031 [Info] tun: 172.19.0.1/30 mtu 1500
2026/11/14 14:41:08.120031 [Warning] dns: 1.1.1.1 timeout, fallback 77.88.8.8
2026/11/14 14:41:09.120031 [Error] proxy/vless: reality verification failed: invalid user id
2026/11/14 14:41:12.120031 [Error] app/observatory: all outbounds failed
2026/11/14 14:41:15.120031 [Info] reconnect in 5s
""";

class _FixedSpeed extends SpeedNotifier {
  @override
  SpeedState build() {
    // the mockup's own curves, bytes per second
    List<double> curve(List<int> y, double last) => [
      for (var i = 0; i < 60; i++)
        () {
          final x = i / 59 * (y.length - 1);
          final a = x.floor(), b = (a + 1).clamp(0, y.length - 1);
          return (64 - (y[a] + (y[b] - y[a]) * (x - a))) / 54 * last;
        }(),
    ];
    return SpeedState(
      down: curve([46, 38, 42, 30, 34, 22, 28, 18, 24, 12, 20, 14, 26, 18, 30, 20, 26, 14, 20, 10], 4.8 * 1024 * 1024),
      up: curve([60, 58, 60, 57, 59, 56, 58, 55, 58, 54, 57, 56, 58, 55, 58, 56, 58, 54, 56, 10], 320 * 1024),
      ready: true,
    );
  }
}

class _FixedPings extends PingsNotifier {
  _FixedPings(this.initial);

  final Pings initial;

  @override
  Pings build() => initial;
}

class _FixedConnection extends ConnectionController {
  _FixedConnection(this.initial);

  final ConnectionUi initial;

  @override
  ConnectionUi build() => initial;
}

Future<void> _shoot(
  WidgetTester tester,
  String name,
  Widget page, {
  bool winter = false,
  VpnStatus? status,
  List<Subscription>? subs,
  ConnectionUi connection = const ConnectionUi(),
  Size size = const Size(390, 844),
  double textScale = 1,
  bool vk = false,
  OrbitSettings Function(OrbitSettings)? settings,
  DateTime? today,
  Future<void> Function(WidgetTester tester)? act,
}) async {
  final m = tester.binding.defaultBinaryMessenger;
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  tester.view.padding = const FakeViewPadding(top: 60);
  tester.view.viewPadding = const FakeViewPadding(top: 60);
  // no camera here
  const camera = 'dev.steenbakker.mobile_scanner/scanner';
  m.setMockMethodCallHandler(const MethodChannel('$camera/method'), (call) async => call.method == 'state' ? 2 : null);
  for (final events in ['$camera/event', '$camera/deviceOrientation']) {
    m.setMockMethodCallHandler(MethodChannel(events), (call) async => null);
  }
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
  m.setMockMethodCallHandler(const MethodChannel('orbit/native'), (call) async {
    return switch (call.method) {
      'installedApps' => <Object?>[
        for (final (name, package) in const [
          ('Telegram', 'org.telegram.messenger'),
          ('YouTube', 'com.google.android.youtube'),
          ('Discord', 'com.discord'),
          ('Сбербанк', 'ru.sberbankmobile'),
          ('Яндекс Карты', 'ru.yandex.yandexmaps'),
          ('Госуслуги', 'ru.rostelecom.gosuslugi'),
        ])
          {'package': package, 'name': name, 'system': false, 'icon': null},
      ],
      _ => null,
    };
  });
  final logs = Directory.systemTemp.createTempSync('orbit-shot');
  addTearDown(() => logs.deleteSync(recursive: true));
  File('${logs.path}/xray.log').writeAsStringSync(_logs);
  final list = subs ?? [_sub()];
  final base = OrbitSettings(
    activeSubscription: list.isEmpty ? null : list.first.id,
    selectedServers: const {'s1': '🇳🇱 Амстердам'},
  );
  final edited = settings?.call(base) ?? base;
  final boot = Boot(
    version: '1.12.1',
    build: '49',
    settings: winter ? edited.copyWith(uiStyle: UiStyle.newYear) : edited,
    subscriptions: list,
    ruCidrs: const [],
    logPath: '${logs.path}/xray.log',
  );
  final pings = Pings(
    delays: {
      for (final (i, s) in _sub(servers: 6).servers.indexed) Pings.key('s1', s.name): [38, 29, 44, 52, 118, -1][i],
    },
  );
  final theme = orbitTheme().copyWith(extensions: [if (winter) NextPalette.snowy else NextPalette.normal]);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        bootProvider.overrideWithValue(boot),
        vpnStatusProvider.overrideWithValue(AsyncData(status ?? VpnStatus.disconnected)),
        pingsProvider.overrideWith(() => _FixedPings(pings)),
        connectionProvider.overrideWith(() => _FixedConnection(connection)),
        speedProvider.overrideWith(_FixedSpeed.new),
        vkAccountProvider.overrideWith((ref) async => vk),
        todayProvider.overrideWithValue(() => today ?? DateTime(2026, 12, 26, 20)),
      ],
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: theme, home: page),
    ),
  );
  // pictures and logs load asynchronously
  Future<void> wait() async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  await wait();
  if (act != null) {
    await act(tester);
    await wait();
  }
  expect(tester.takeException(), isNull);
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/next/$name.png'));
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

VpnStatus _on() => VpnStatus(
  VpnState.connected,
  since: DateTime.now().subtract(const Duration(hours: 1, minutes: 24, seconds: 37)),
  server: '🇳🇱 Амстердам',
);

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f.first);
  await t.pump(const Duration(milliseconds: 100));
  await t.tap(f.first);
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(milliseconds: 500));
}

Future<void> _openSheet(WidgetTester t) => _tap(t, find.text('Амстердам'));

Future<void> Function(WidgetTester) _open(void Function(BuildContext context) show) => (t) async {
  show(t.element(find.byType(Scaffold).first));
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(milliseconds: 500));
};

void main() {
  setUpAll(() async {
    await _font('Manrope', [
      for (final w in [400, 500, 600, 700, 800]) 'assets/fonts/Manrope-$w.ttf',
    ]);
    await _font('JetBrainsMono', ['assets/fonts/JetBrainsMono-400.ttf', 'assets/fonts/JetBrainsMono-500.ttf']);
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root != null) {
      await _font('MaterialIcons', ['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    }
  });

  // Named after the mockups' screens.
  for (final winter in [false, true]) {
    void shot(
      String id,
      Widget page, {
      VpnStatus? status,
      List<Subscription>? subs,
      ConnectionUi connection = const ConnectionUi(),
      bool vk = false,
      OrbitSettings Function(OrbitSettings)? settings,
      DateTime? today,
      Future<void> Function(WidgetTester tester)? act,
    }) {
      final name = winter ? 'ny-$id' : id;
      testWidgets(
        name,
        (t) => _shoot(
          t,
          name,
          page,
          winter: winter,
          status: status,
          subs: subs,
          connection: connection,
          vk: vk,
          settings: settings,
          today: today,
          act: act,
        ),
      );
    }

    const home = NextHome();
    shot('home-off', home);
    shot(winter ? 'home-on' : 'live', home, status: _on());
    shot('home-picking', home, connection: const ConnectionUi(picking: true));
    shot('home-connecting', home, status: const VpnStatus(VpnState.connecting));
    shot('home-error', home, connection: const ConnectionUi(error: 'dial tcp: i/o timeout'));
    shot('home-ending', home, subs: [_sub(days: 3, used: 92)]);
    shot('home-first', home, subs: const []);
    shot('home-captcha', home, status: const VpnStatus(VpnState.connecting, vk: 'captcha'));
    shot('home-join', home, status: const VpnStatus(VpnState.connecting, vk: 'join'));
    shot(
      'home-speed',
      home,
      status: _on(),
      act: (t) async {
        await t.drag(find.text('Потяните вверх — все серверы'), const Offset(0, -138));
        await t.pump(const Duration(milliseconds: 400));
      },
    );
    if (winter) {
      shot(
        'home-on-flake',
        home,
        status: _on(),
        settings: (s) => s.copyWith(buttonStyle: PowerButtonStyle.flower),
      );
      shot('home-midnight', home, status: _on(), today: DateTime(2027, 1, 1, 0, 0, 5));
    } else {
      shot(
        'home-on-orbit',
        home,
        status: _on(),
        settings: (s) => s.copyWith(buttonStyle: PowerButtonStyle.orbit),
      );
      shot(
        'home-on-flower',
        home,
        status: _on(),
        settings: (s) => s.copyWith(buttonStyle: PowerButtonStyle.flower),
      );
      shot('qr', const QrPage());
    }
    shot('subs-swipe', home, status: _on(), subs: _three());
    shot(
      'servers',
      home,
      status: _on(),
      settings: (s) => s.copyWith(
        favorites: const {
          's1': ['🇳🇱 Амстердам', '🇫🇮 Хельсинки'],
        },
      ),
      act: _openSheet,
    );
    shot('server-details', home, act: _open((c) => showServerDetails(c, 's1', '🇳🇱 Амстердам')));
    shot('subs-list', home, subs: _three(), act: _open(showSubsList));
    shot('sub-card', home, act: _open((c) => showSubCard(c, 's1')));
    shot('sub-add', home, act: _open(showNextAddSheet));
    shot('sub-hours', home, act: _open((c) => showHoursSheet(c, _sub())));
    shot('sub-delete', home, act: _open((c) => confirmDelete(c, _sub())));
    const settings = NextSettingsPage();
    shot('settings', settings, status: _on());
    shot(
      'settings-bottom',
      settings,
      status: _on(),
      act: (t) async {
        await t.drag(find.text('Kill Switch'), const Offset(0, -1500));
        await t.pump(const Duration(milliseconds: 400));
      },
    );
    shot('kill-switch', settings, status: _on(), act: _open((c) => explainKillSwitch(c, true)));
    shot('routing-off', settings, status: _on(), act: _open(confirmRoutingOff));
    shot('look', const NLookPage());
    shot('routing', const NRoutingPage());
    shot('dns', const NDnsPage());
    shot('fragment', const NFragmentPage(), settings: (s) => s.copyWith(fragment: true));
    shot('ping', const NPingPage());
    shot(
      'apps',
      const NAppsPage(),
      settings: (s) => s.copyWith(
        appsMode: AppsMode.include,
        apps: const {'org.telegram.messenger', 'com.google.android.youtube', 'com.discord'},
      ),
    );
    shot('formats', const NFormatsPage());
    shot('logs', const NLogsPage(), act: (t) => _tap(t, find.textContaining('Ошибки')));
    shot('about', const NAboutPage());
    const q = NQwdttPage();
    shot('q', q);
    shot('q-signed', q, vk: true, settings: (s) => s.copyWith(qwdttVkAccount: true));
    shot(
      'q-logout',
      q,
      vk: true,
      settings: (s) => s.copyWith(qwdttVkAccount: true),
      act: (t) => _tap(t, find.text('Аккаунт ВК подключён')),
    );
    shot('q-streams', q, act: (t) => _tap(t, find.text('Потоки')));
    shot('q-captcha', q, act: (t) => _tap(t, find.text('Капча')));
    shot('q-dns', q, act: (t) => _tap(t, find.text('DNS для ВК')));
    shot('q-hash', q, act: _open(showNHashHelp));
    shot('q-profile', const NQwdttProfilePage(subscriptionId: 's1', serverName: 'Москва · ВК'));
    if (!winter) shot('q-empty', q, subs: [_sub(servers: 6)]);
  }

  testWidgets(
    'home small screen',
    (t) => _shoot(t, 'small_home_on', const NextHome(), status: _on(), size: const Size(360, 640)),
  );
  testWidgets(
    'home small, error',
    (t) => _shoot(
      t,
      'small_home_error',
      const NextHome(),
      size: const Size(360, 640),
      connection: const ConnectionUi(error: 'dial tcp: i/o timeout'),
    ),
  );
  testWidgets(
    'home large',
    (t) => _shoot(t, 'large_home_on', const NextHome(), status: _on(), size: const Size(412, 915)),
  );
  testWidgets(
    'home large font',
    (t) => _shoot(t, 'font_home_off', const NextHome(), size: const Size(360, 640), textScale: 1.3),
  );
  testWidgets('settings large font', (t) => _shoot(t, 'font_settings', const NextSettingsPage(), textScale: 1.3));
  testWidgets('home lavender', (t) async {
    OrbitColors.accent = const Color(0xFF9B8CFF);
    addTearDown(() => OrbitColors.accent = OrbitColors.defaultAccent);
    await _shoot(t, 'lavender_home_on', const NextHome(), status: _on());
  });
  testWidgets('winter lavender', (t) async {
    OrbitColors.accent = const Color(0xFF9B8CFF);
    addTearDown(() => OrbitColors.accent = OrbitColors.defaultAccent);
    await _shoot(t, 'lavender_ny_home_on', const NextHome(), status: _on(), winter: true);
  });
}
