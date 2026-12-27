import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:orbit/core/native.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/qwdtt.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/theme/orbit_theme.dart';
import 'package:orbit/util/format.dart';

/// What the new interface needs beyond the shared providers: the speed, the last connections,
/// favourites and order, the clipboard on first run, the update check.

// --- speed ---

class SpeedState {
  const SpeedState({this.down = const [], this.up = const [], this.ready = false});

  /// Bytes per second, oldest first, one a second, at most a minute of them.
  final List<double> down;
  final List<double> up;

  /// At least one measure taken.
  final bool ready;

  double get downNow => down.isEmpty ? 0 : down.last;
  double get upNow => up.isEmpty ? 0 : up.last;

  static const window = 60;
}

/// Polls the uid's byte counters once a second, only while Orbit is on screen and the VPN is on,
/// and only while something watches it (the speed panel).
final speedProvider = NotifierProvider.autoDispose<SpeedNotifier, SpeedState>(SpeedNotifier.new);

class SpeedNotifier extends Notifier<SpeedState> {
  ({int rx, int tx})? _last;
  DateTime? _lastAt;

  @override
  SpeedState build() {
    final visible = ref.watch(appVisibleProvider);
    final connected = ref.watch(vpnStateProvider) == VpnState.connected;
    if (!visible || !connected) return const SpeedState();
    _last = null;
    final timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    ref.onDispose(timer.cancel);
    unawaited(_tick());
    return const SpeedState();
  }

  Future<void> _tick() async {
    final ({int rx, int tx})? now;
    try {
      now = await Native.traffic();
    } on Object {
      return; // no counters on this phone: the panel shows zeros
    }
    // disposed while the counters were read: the panel is closed
    if (now == null || !ref.mounted) return;
    final at = DateTime.now();
    final last = _last;
    final lastAt = _lastAt;
    _last = now;
    _lastAt = at;
    if (last == null || lastAt == null) return;
    final seconds = at.difference(lastAt).inMilliseconds / 1000;
    if (seconds <= 0) return;
    double rate(int a, int b) => ((b - a).clamp(0, 1 << 40)) / seconds;
    List<double> push(List<double> list, double v) {
      final next = [...list, v];
      return next.length > SpeedState.window ? next.sublist(next.length - SpeedState.window) : next;
    }

    state = SpeedState(
      down: push(state.down, rate(last.rx, now.rx)),
      up: push(state.up, rate(last.tx, now.tx)),
      ready: true,
    );
  }
}

/// «4,8» and «МБ/с».
(String, String) speedParts(double bytesPerSecond) {
  final kb = bytesPerSecond / 1024;
  if (kb < 1000) return ('${kb.round()}', 'КБ/с');
  final mb = kb / 1024;
  return ((mb < 100 ? mb.toStringAsFixed(1) : mb.round().toString()).replaceAll('.', ','), 'МБ/с');
}

/// The speed at the top of the chart: the fastest of the minute, but at least 64 КБ/с, or a few
/// bytes of background traffic would look like a download.
double chartMax(List<double> down, List<double> up) => [...down, ...up].fold<double>(64 * 1024, math.max);

// --- last connections ---

/// When each server was last connected, and for how long: written by the VPN service
/// (VpnStore.remember) as connections end, read again whenever the state changes.
final lastConnectionsProvider = FutureProvider<Map<String, ({DateTime at, Duration duration})>>((ref) async {
  ref.watch(vpnStateProvider);
  final file = File('${File(ref.read(bootProvider).logPath).parent.path}/last_connections.json');
  try {
    if (!await file.exists()) return const {};
    final json = jsonDecode(await file.readAsString());
    if (json is! Map) return const {};
    return {
      for (final e in json.entries)
        if (e.value is Map && (e.value as Map)['at'] is num)
          '${e.key}': (
            at: DateTime.fromMillisecondsSinceEpoch(((e.value as Map)['at'] as num).toInt()),
            duration: Duration(milliseconds: (((e.value as Map)['duration'] as num?) ?? 0).toInt()),
          ),
    };
  } on Object {
    return const {};
  }
});

/// «сегодня, 2 ч», «вчера, 15 мин», «12 дек., 3 ч».
String lastConnectionLabel(({DateTime at, Duration duration}) c, {DateTime? now}) {
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  final day = DateUtils.dateOnly(c.at);
  final diff = today.difference(day).inDays;
  final when = switch (diff) {
    0 => 'сегодня',
    1 => 'вчера',
    _ => '${c.at.day} ${monthShort[c.at.month - 1]}',
  };
  final d = c.duration;
  final String length;
  if (d.inMinutes < 1) {
    length = 'меньше минуты';
  } else if (d.inHours < 1) {
    length = '${d.inMinutes} мин';
  } else if (d.inHours < 10 && d.inMinutes % 60 >= 10) {
    length = '${d.inHours} ч ${d.inMinutes % 60} мин';
  } else {
    length = '${(d.inMinutes / 60).round()} ч';
  }
  return '$when, $length';
}

const monthShort = ['янв.', 'февр.', 'марта', 'апр.', 'мая', 'июня', 'июля', 'авг.', 'сент.', 'окт.', 'нояб.', 'дек.'];
const monthGenitive = [
  'января',
  'февраля',
  'марта',
  'апреля',
  'мая',
  'июня',
  'июля',
  'августа',
  'сентября',
  'октября',
  'ноября',
  'декабря',
];

/// «18 ноября».
String dayMonth(DateTime d) => '${d.day} ${monthGenitive[d.month - 1]}';

/// «12 минут назад», «3 часа назад», «вчера», «12.12.2026 14:00».
String agoLabel(DateTime t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'только что';
  if (d.inHours < 1) return '${d.inMinutes} ${plural(d.inMinutes, 'минуту', 'минуты', 'минут')} назад';
  if (d.inDays < 1) return '${d.inHours} ${plural(d.inHours, 'час', 'часа', 'часов')} назад';
  if (d.inDays < 7) return '${d.inDays} ${plural(d.inDays, 'день', 'дня', 'дней')} назад';
  return formatDate(t);
}

// --- servers ---

/// Signal bars for a ping: up to 40 ms four, to 99 three, to 249 two (amber), then one (amber).
({int bars, bool slow}) signalOf(int delay) => switch (delay) {
  <= 40 => (bars: 4, slow: false),
  <= 99 => (bars: 3, slow: false),
  <= 249 => (bars: 2, slow: true),
  _ => (bars: 1, slow: true),
};

/// «qWDTT · 2 звонка · 16 потоков».
String qwdttLine(Server s) {
  final p = QwdttProfile.of(s);
  if (p == null) return 'qWDTT';
  final calls = p.hashes.length;
  return 'qWDTT · $calls ${plural(calls, 'звонок', 'звонка', 'звонков')} · '
      '${p.workers} ${plural(p.workers, 'поток', 'потока', 'потоков')}';
}

/// [servers] in the order picked: as in the subscription, or by ping (no answer and qWDTT last).
List<Server> ordered(List<Server> servers, ServerOrder order, Pings pings, String subscriptionId) {
  if (order == ServerOrder.subscription) return servers;
  int rank(Server s) {
    if (s.isQwdtt) return 1 << 30;
    final d = pings.shown(subscriptionId, s.name);
    if (d == null) return (1 << 30) - 2;
    if (d < 0 || d > 65000) return (1 << 30) - 1;
    return d;
  }

  final indexed = servers.indexed.toList()
    ..sort((a, b) {
      final c = rank(a.$2).compareTo(rank(b.$2));
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}

Future<void> toggleFavorite(WidgetRef ref, String subscriptionId, String server) =>
    ref.read(settingsProvider.notifier).change((s) {
      final list = [...?s.favorites[subscriptionId]];
      list.contains(server) ? list.remove(server) : list.add(server);
      return s.copyWith(
        favorites: {
          for (final e in s.favorites.entries)
            if (e.key != subscriptionId) e.key: e.value,
          if (list.isNotEmpty) subscriptionId: list,
        },
      );
    });

/// Makes [sub] the one in use; a running tunnel switches to it, as the classic list does.
Future<void> activate(WidgetRef ref, Subscription sub) async {
  if (ref.read(activeSubscriptionProvider)?.id == sub.id) return;
  await ref.read(settingsProvider.notifier).change((s) => s.copyWith(activeSubscription: sub.id));
  await ref.read(connectionProvider.notifier).reconnectIfConnected();
}

/// The subscription's dot: the accent first, then amber, sky, lavender, fuchsia.
Color subscriptionColor(Subscription s) => switch (s.color % 5) {
  0 => OrbitColors.accent,
  1 => const Color(0xFFF2B84B),
  2 => const Color(0xFF6FA8F5),
  3 => const Color(0xFF9D8CF0),
  _ => const Color(0xFFFF5FA2),
};

/// Whether the panel's routing (and DNS) is what routes right now.
final panelRoutingProvider = Provider<({bool routing, bool dns})>((ref) {
  final on = ref.watch(settingsProvider.select((s) => s.subscriptionRouting));
  final sub = ref.watch(activeSubscriptionProvider);
  final routing = on && (sub?.servers.any((x) => x.routing != null) ?? false);
  return (routing: routing, dns: routing && (sub?.servers.any((x) => x.dns != null) ?? false));
});

// --- clipboard on the first run ---

/// A subscription link in the clipboard, read once when the first-run screen opens (Android 12+
/// shows a notice on every read).
final clipboardLinkProvider = FutureProvider.autoDispose<String?>((ref) async {
  try {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (text == null || text.isEmpty || text.length > 20000) return null;
    return looksLikeSubscription(text) ? text : null;
  } on Object {
    return null;
  }
});

bool looksLikeSubscription(String text) {
  final t = text.trim().toLowerCase();
  const schemes = [
    'https://',
    'http://',
    'happ://',
    'incy://',
    'qwdtt://',
    'wdtt://',
    'naive+https://',
    'naive+quic://',
    'naive://',
    'vless://',
    'vmess://',
    'trojan://',
    'ss://',
    'hy2://',
    'hysteria2://',
  ];
  return schemes.any(t.startsWith);
}

// --- updates ---

class UpdateInfo {
  const UpdateInfo({required this.version, required this.url, required this.beta});

  final String version;
  final String url;
  final bool beta;
}

/// Asks GitHub for releases newer than this build: tags look like `v1.12.0-build57`, the build
/// number decides. A normal version is offered normal releases only; a beta (its own release is a
/// pre-release) is offered everything. Null when this is the newest; throws when GitHub can't be
/// reached.
Future<UpdateInfo?> checkForUpdate({required String build, required String version, http.Client? client}) async {
  final current = int.tryParse(build) ?? 0;
  final c = client ?? http.Client();
  try {
    final response = await c
        .get(
          Uri.parse('https://api.github.com/repos/SilentGhostCodes/orbit/releases?per_page=40'),
          headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Orbit/$version'},
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw HttpException('GitHub ответил ${response.statusCode}');
    final list = jsonDecode(response.body);
    if (list is! List) throw const FormatException('GitHub прислал не то');
    return newestRelease(list, current);
  } finally {
    if (client == null) c.close();
  }
}

UpdateInfo? newestRelease(List<dynamic> releases, int currentBuild) {
  final pattern = RegExp(r'^v?([\d.]+)-build(\d+)$');
  final parsed = [
    for (final r in releases)
      if (r is Map && r['draft'] != true)
        if (pattern.firstMatch('${r['tag_name']}') case final m?)
          (version: m[1]!, build: int.parse(m[2]!), pre: r['prerelease'] == true, url: '${r['html_url'] ?? ''}'),
  ];
  final mine = parsed.where((r) => r.build == currentBuild).firstOrNull;
  final beta = mine?.pre ?? false;
  final newer = parsed.where((r) => r.build > currentBuild && (beta || !r.pre)).toList()
    ..sort((a, b) => b.build.compareTo(a.build));
  final best = newer.firstOrNull;
  if (best == null || best.url.isEmpty) return null;
  return UpdateInfo(version: best.version, url: best.url, beta: best.pre);
}

// --- the New Year ---

/// The local date the New Year interface goes by; a provider so tests can fix it.
final todayProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// What the sign by the house says: «До Нового года · 5 дней» in December, «С Новым годом! · 2027»
/// on 1–14 January, nothing otherwise.
({String top, String big})? newYearSign(DateTime now) {
  if (now.month == 12) {
    final left = DateTime(now.year + 1).difference(DateUtils.dateOnly(now)).inDays;
    return (top: 'До Нового года', big: daysLabel(left));
  }
  if (now.month == 1 && now.day <= 14) return (top: 'С Новым годом!', big: '${now.year}');
  return null;
}

/// «Убрать после праздников»: the first 15 January after the New Year interface was switched on
/// ([since]) has come. Switched on in March, it stays until the next January's holidays end.
bool holidaysOver(DateTime since, DateTime now) {
  final year = since.month == 1 && since.day < 15 ? since.year : since.year + 1;
  return !now.isBefore(DateTime(year, 1, 15));
}
