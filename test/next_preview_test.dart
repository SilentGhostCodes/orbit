// Renders the new interface's screens in both palettes with stand-in data.
// `flutter test --update-goldens test/next_preview_test.dart` writes them to test/goldens/next/.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/theme/orbit_theme.dart';
import 'package:orbit/ui/next/home.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/ui/next/palette.dart';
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

Subscription _sub({String id = 's1', String name = 'Основная', int days = 28, int used = 48, int color = 0}) =>
    Subscription(
      id: id,
      name: name,
      url: 'https://sub.example.com/$id',
      updatedAt: DateTime.now().subtract(const Duration(minutes: 12)),
      upload: 8 << 30,
      download: (used - 8) << 30,
      total: 100 << 30,
      expire: DateTime.now().add(Duration(days: days, hours: -1)),
      supportUrl: 'https://t.me/support',
      color: color,
      servers: [
        _server('🇳🇱 Амстердам', 'raw', security: 'reality', flow: 'xtls-rprx-vision'),
        _server('🇫🇮 Хельсинки', 'raw', security: 'reality'),
        _server('🇩🇪 Франкфурт CDN', 'xhttp'),
        _server('🇸🇪 Стокгольм', 'ws'),
        _server('🇺🇸 Нью-Йорк', 'raw', security: 'reality'),
        _server('🇹🇷 Стамбул', 'grpc'),
      ],
    );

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
  OrbitSettings? settings,
  Future<void> Function(WidgetTester tester)? act,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final list = subs ?? [_sub()];
  final base =
      settings ??
      OrbitSettings(
        activeSubscription: list.isEmpty ? null : list.first.id,
        selectedServers: const {'s1': '🇳🇱 Амстердам'},
        favorites: const {
          's1': ['🇳🇱 Амстердам', '🇩🇪 Франкфурт CDN'],
        },
      );
  final boot = Boot(
    version: '1.12.0',
    build: '57',
    settings: winter ? base.copyWith(uiStyle: UiStyle.newYear) : base,
    subscriptions: list,
    ruCidrs: const [],
    logPath: '/tmp/orbit-test/xray.log',
  );
  final pings = Pings(
    delays: {
      for (final (i, s) in _sub().servers.indexed) Pings.key('s1', s.name): [38, 29, 44, 52, 118, -1][i],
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
        todayProvider.overrideWithValue(() => DateTime(2026, 12, 26, 20)),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
          padding: const EdgeInsets.only(top: 24),
        ),
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: theme, home: page),
      ),
    ),
  );
  // the SVGs load from assets asynchronously
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pump(const Duration(milliseconds: 1200));
  if (act != null) {
    await act(tester);
    // let finished transitions drop what they faded out
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/next/$name.png'));
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

VpnStatus _on() => VpnStatus(
  VpnState.connected,
  since: DateTime.now().subtract(const Duration(hours: 1, minutes: 24, seconds: 37)),
  server: '🇳🇱 Амстердам',
);

Future<void> _openSheet(WidgetTester t) async {
  await t.tap(find.text('Амстердам').first);
  await t.pump(const Duration(milliseconds: 400));
  await t.pump(const Duration(milliseconds: 400));
}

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

  for (final winter in [false, true]) {
    final w = winter ? 'ny_' : '';
    testWidgets('${w}home off', (t) => _shoot(t, '${w}home_off', const NextHome(), winter: winter));
    testWidgets('${w}home on', (t) => _shoot(t, '${w}home_on', const NextHome(), winter: winter, status: _on()));
    testWidgets(
      '${w}home connecting',
      (t) => _shoot(
        t,
        '${w}home_connecting',
        const NextHome(),
        winter: winter,
        status: const VpnStatus(VpnState.connecting),
      ),
    );
    testWidgets(
      '${w}home error',
      (t) => _shoot(
        t,
        '${w}home_error',
        const NextHome(),
        winter: winter,
        connection: const ConnectionUi(error: 'proxy/vless: reality verification failed: invalid user id'),
      ),
    );
    testWidgets(
      '${w}home ending',
      (t) => _shoot(t, '${w}home_ending', const NextHome(), winter: winter, subs: [_sub(days: 3, used: 92)]),
    );
    testWidgets('${w}home first', (t) => _shoot(t, '${w}home_first', const NextHome(), winter: winter, subs: const []));
    testWidgets(
      '${w}home captcha',
      (t) => _shoot(
        t,
        '${w}home_captcha',
        const NextHome(),
        winter: winter,
        status: const VpnStatus(VpnState.connecting, vk: 'captcha'),
      ),
    );
    testWidgets(
      '${w}subs swipe',
      (t) => _shoot(
        t,
        '${w}subs_swipe',
        const NextHome(),
        winter: winter,
        status: _on(),
        subs: [
          _sub(),
          _sub(id: 's2', name: 'Резерв', used: 6, color: 1),
          _sub(id: 's3', name: 'Работа', color: 2),
        ],
      ),
    );
    testWidgets('${w}servers', (t) => _shoot(t, '${w}servers', const NextHome(), winter: winter, act: _openSheet));
    testWidgets(
      '${w}home speed',
      (t) => _shoot(
        t,
        '${w}home_speed',
        const NextHome(),
        winter: winter,
        status: _on(),
        act: (t) async {
          await t.drag(find.text('Потяните вверх — все серверы'), const Offset(0, -138));
          await t.pump(const Duration(milliseconds: 400));
          await t.pump(const Duration(milliseconds: 400));
        },
      ),
    );
    testWidgets(
      '${w}server details',
      (t) => _shoot(
        t,
        '${w}server_details',
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showServerDetails(context, 's1', '🇳🇱 Амстердам'),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        winter: winter,
        act: (t) async {
          await t.tap(find.text('open'));
          await t.pump(const Duration(milliseconds: 600));
        },
      ),
    );
    testWidgets(
      '${w}sub card',
      (t) => _shoot(
        t,
        '${w}sub_card',
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => showSubCard(context, 's1'), child: const Text('open')),
            ),
          ),
        ),
        winter: winter,
        act: (t) async {
          await t.tap(find.text('open'));
          await t.pump(const Duration(milliseconds: 600));
        },
      ),
    );
    testWidgets(
      '${w}subs list',
      (t) => _shoot(
        t,
        '${w}subs_list',
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => showSubsList(context), child: const Text('open')),
            ),
          ),
        ),
        winter: winter,
        subs: [
          _sub(),
          _sub(id: 's2', name: 'Резерв', used: 6, days: 2, color: 1),
        ],
        act: (t) async {
          await t.tap(find.text('open'));
          await t.pump(const Duration(milliseconds: 600));
        },
      ),
    );
    testWidgets(
      '${w}sub add',
      (t) => _shoot(
        t,
        '${w}sub_add',
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => showNextAddSheet(context), child: const Text('open')),
            ),
          ),
        ),
        winter: winter,
        act: (t) async {
          await t.tap(find.text('open'));
          await t.pump(const Duration(milliseconds: 600));
        },
      ),
    );
    testWidgets('${w}settings', (t) => _shoot(t, '${w}settings', const NextSettingsPage(), winter: winter));
    testWidgets('${w}look', (t) => _shoot(t, '${w}look', const NLookPage(), winter: winter));
    testWidgets('${w}routing', (t) => _shoot(t, '${w}routing', const NRoutingPage(), winter: winter));
    testWidgets('${w}dns', (t) => _shoot(t, '${w}dns', const NDnsPage(), winter: winter));
    testWidgets('${w}fragment', (t) => _shoot(t, '${w}fragment', const NFragmentPage(), winter: winter));
    testWidgets('${w}ping', (t) => _shoot(t, '${w}ping', const NPingPage(), winter: winter));
    testWidgets('${w}formats', (t) => _shoot(t, '${w}formats', const NFormatsPage(), winter: winter));
    testWidgets('${w}about', (t) => _shoot(t, '${w}about', const NAboutPage(), winter: winter));
    testWidgets('${w}qwdtt', (t) => _shoot(t, '${w}qwdtt', const NQwdttPage(), winter: winter));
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
