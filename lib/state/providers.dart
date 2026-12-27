import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/core/direct_ping.dart';
import 'package:orbit/core/libxray.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/core/xray_config.dart';
import 'package:orbit/data/device.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/panel_client.dart';
import 'package:orbit/data/naive.dart';
import 'package:orbit/data/qwdtt.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/data/subscription_parser.dart';
import 'package:orbit/data/subscription_repo.dart';
import 'package:orbit/data/wrapped_link.dart';

/// What main() reads before the first frame.
class Boot {
  const Boot({
    required this.version,
    this.build = '',
    required this.settings,
    required this.subscriptions,
    required this.ruCidrs,
    required this.logPath,
    this.geo = const GeoCodes(),
    this.device,
  });

  /// From pubspec.yaml's `version`, raised with every release.
  final String version;

  /// The CI build number (the run number), which also makes Android's versionCode.
  final String build;
  final OrbitSettings settings;
  final List<Subscription> subscriptions;
  final List<String> ruCidrs;
  final String logPath;

  /// The geo lists shipped in the APK, for the subscription's routing.
  final GeoCodes geo;

  /// HWID and the phone, sent with subscription requests.
  final DeviceInfo? device;

  String get userAgent => 'Orbit/$version (android)';
}

final bootProvider = Provider<Boot>((ref) => throw UnimplementedError('overridden in main'));

/// Whether Orbit is on screen. Anything that ticks on its own (the connection timer, the speed)
/// stops while it is not, so the app does not wake the phone in the background.
final appVisibleProvider = NotifierProvider<AppVisibleNotifier, bool>(AppVisibleNotifier.new);

class AppVisibleNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool visible) => state = visible;
}

// --- settings ---

final settingsProvider = NotifierProvider<SettingsNotifier, OrbitSettings>(SettingsNotifier.new);

class SettingsNotifier extends Notifier<OrbitSettings> {
  @override
  OrbitSettings build() => ref.read(bootProvider).settings;

  /// [reconnect]: the change shapes the tunnel (routing, DNS, apps…), so a running one restarts.
  Future<void> change(OrbitSettings Function(OrbitSettings s) edit, {bool reconnect = false}) async {
    state = edit(state);
    await state.save();
    if (reconnect) await ref.read(connectionProvider.notifier).reconnectIfConnected();
  }

  Future<void> selectServer(String subscriptionId, String? serverName) => change(
    (s) => s.copyWith(
      selectedServers: {
        for (final e in s.selectedServers.entries)
          if (e.key != subscriptionId) e.key: e.value,
        subscriptionId: ?serverName,
      },
    ),
  );
}

// --- subscriptions ---

final subscriptionsProvider = NotifierProvider<SubscriptionsNotifier, List<Subscription>>(SubscriptionsNotifier.new);

/// Subscription ids being downloaded right now.
final updatingProvider = NotifierProvider<UpdatingNotifier, Set<String>>(UpdatingNotifier.new);

class UpdatingNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void set(String id, bool on) => state = on ? {...state, id} : ({...state}..remove(id));
}

class SubscriptionsNotifier extends Notifier<List<Subscription>> {
  @override
  List<Subscription> build() => [
    for (final (i, s) in ref.read(bootProvider).subscriptions.indexed) s.color < 0 ? s.copyWith(color: i % 5) : s,
  ];

  SubscriptionRepo get _repo => SubscriptionRepo(ref.read(bootProvider).userAgent, device: ref.read(bootProvider).device);

  Future<void> _store(List<Subscription> next) async {
    state = next;
    await SubscriptionRepo.save(next);
    final settings = ref.read(settingsProvider);
    if (settings.activeSubscription == null || !next.any((s) => s.id == settings.activeSubscription)) {
      await ref
          .read(settingsProvider.notifier)
          .change((s) => next.isEmpty ? s.copyWith(clearActive: true) : s.copyWith(activeSubscription: next.first.id));
    }
  }

  /// A subscription link, or share links / Xray JSON pasted as text.
  Future<Subscription> add(String input, {bool autoUpdate = true, int updateHours = 12}) async {
    var text = input.trim();
    String? givenName;
    // a subscription Happ or INCY hands out goes to that app first
    final client = WrappedLink.clientFor(text);
    // happ://crypt…, incy://crypt1/…, happ://add/…
    final wrapped = await WrappedLink.unwrap(text);
    if (wrapped != null) {
      text = wrapped.url;
      givenName = wrapped.name;
    }
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final Subscription sub;
    // qWDTT: wdtt://, qwdtt://, a profile or a subscription's JSON pasted as text
    final ({String? name, List<QwdttProfile> profiles})? qwdtt;
    try {
      qwdtt = Qwdtt.parse(text);
    } on QwdttException catch (e) {
      throw SubscriptionException(e.message);
    }
    if (qwdtt != null) {
      sub = Subscription(
        id: id,
        name: qwdtt.name ?? (qwdtt.profiles.length == 1 ? qwdtt.profiles.first.name : 'qWDTT'),
        servers: dedupeNames([for (final p in qwdtt.profiles) p.toServer()]),
        updatedAt: DateTime.now(),
        autoUpdate: false,
        color: _nextColor(),
      );
    } else if (text.startsWith('http://') || text.startsWith('https://')) {
      final existing = state.where((s) => s.url == text).firstOrNull;
      if (existing != null) {
        await refresh(existing.id);
        return state.firstWhere((s) => s.id == existing.id);
      }
      final r = await _repo.fetch(text, client: client, retry: client != PanelClient.orbit);
      // a redirect page leads to the real subscription: that one is stored, and may already be here
      final known = state.where((s) => s.url == r.url).firstOrNull;
      if (known != null) {
        await refresh(known.id);
        return state.firstWhere((s) => s.id == known.id);
      }
      sub = Subscription(
        id: id,
        url: r.url,
        name: r.info.title ?? givenName ?? r.fallbackName,
        servers: r.servers,
        updatedAt: DateTime.now(),
        upload: r.info.upload,
        download: r.info.download,
        total: r.info.total,
        expire: r.info.expire,
        autoUpdate: autoUpdate,
        updateHours: updateHours,
        client: r.client,
        retryClients: r.retry,
        supportUrl: r.info.supportUrl,
        color: _nextColor(),
      );
    } else {
      sub = Subscription(
        id: id,
        name: 'Мои серверы',
        servers: await SubscriptionRepo.parseBody(text),
        updatedAt: DateTime.now(),
        autoUpdate: false,
        color: _nextColor(),
      );
    }
    await _store([...state, sub]);
    // a new subscription becomes the one in use
    await ref.read(settingsProvider.notifier).change((s) => s.copyWith(activeSubscription: sub.id));
    return sub;
  }

  /// The first subscription takes the accent, the next ones the other colours in turn.
  int _nextColor() => state.isEmpty ? 0 : (state.last.color + 1) % 5;

  Future<void> refresh(String id) async {
    final sub = state.where((s) => s.id == id).firstOrNull;
    if (sub?.url == null) return;
    final updating = ref.read(updatingProvider.notifier);
    updating.set(id, true);
    try {
      final current = sub!;
      final r = await _repo.fetch(current.url!, client: current.client, retry: current.retryClients);
      await _store([
        for (final s in state)
          if (s.id == id)
            s.copyWith(
              name: r.info.title ?? s.name,
              servers: r.servers,
              updatedAt: DateTime.now(),
              upload: r.info.upload,
              download: r.info.download,
              total: r.info.total,
              expire: r.info.expire,
              clearExpire: r.info.expire == null,
              client: r.client,
              supportUrl: r.info.supportUrl,
              clearSupportUrl: r.info.supportUrl == null,
            )
          else
            s,
      ]);
    } finally {
      updating.set(id, false);
    }
    // The running tunnel keeps its own copy of the server and is never restarted here: an update
    // must not drop the connection (a game, a test). The new config applies on the next connect.
  }

  /// [onlyDue]: just the ones whose auto-update interval has passed. Errors are left out quietly.
  Future<void> refreshAll({bool onlyDue = false}) async {
    for (final s in [...state]) {
      if (s.url == null || (onlyDue && !s.needsUpdate)) continue;
      try {
        await refresh(s.id);
      } on Object {
        // shown on the next manual update instead
      }
    }
  }

  Future<void> remove(String id) async {
    final wasActive = ref.read(settingsProvider).activeSubscription == id;
    await _store([...state.where((s) => s.id != id)]);
    if (wasActive && ref.read(vpnStateProvider) != VpnState.disconnected) {
      await ref.read(connectionProvider.notifier).disconnect();
    }
  }

  /// Replaces [oldName]'s server in subscription [id] (a qWDTT profile edited by hand); a server
  /// the tunnel runs on is reconnected.
  Future<void> updateServer(String id, String oldName, Server server) async {
    final sub = state.where((s) => s.id == id).firstOrNull;
    if (sub == null) return;
    await _store([
      for (final s in state)
        if (s.id == id) s.copyWith(servers: [for (final x in s.servers) x.name == oldName ? server : x]) else s,
    ]);
    if (oldName != server.name && ref.read(settingsProvider).selectedServers[id] == oldName) {
      await ref.read(settingsProvider.notifier).selectServer(id, server.name);
    }
    final running = ref.read(vpnStatusProvider).value?.server;
    if (ref.read(settingsProvider).activeSubscription == id && (running == oldName || running == server.name)) {
      await ref.read(connectionProvider.notifier).reconnectIfConnected();
    }
  }

  Future<void> setAutoUpdate(String id, bool on) async =>
      _store([for (final s in state) s.id == id ? s.copyWith(autoUpdate: on) : s]);

  Future<void> setUpdateHours(String id, int hours) async =>
      _store([for (final s in state) s.id == id ? s.copyWith(updateHours: hours) : s]);
}

final activeSubscriptionProvider = Provider<Subscription?>((ref) {
  final subs = ref.watch(subscriptionsProvider);
  final id = ref.watch(settingsProvider.select((s) => s.activeSubscription));
  return subs.where((s) => s.id == id).firstOrNull ?? subs.firstOrNull;
});

// --- VPN status ---

final vpnStatusProvider = StreamProvider<VpnStatus>((ref) async* {
  yield await Native.status();
  yield* Native.statusStream;
});

final vpnStateProvider = Provider<VpnState>(
  (ref) => ref.watch(vpnStatusProvider).value?.state ?? VpnState.disconnected,
);

// --- pings ---

class Pings {
  const Pings({this.delays = const {}, this.running = const {}, this.error});

  /// Milliseconds by [key]; null for a server that did not answer.
  final Map<String, int?> delays;
  final Set<String> running;

  /// Why the last ping failed as a whole (libXray could not run it), for the server list.
  final String? error;

  static String key(String subscriptionId, String server) => '$subscriptionId|$server';

  /// For [PingLabel]: null when not tested yet, -1 when the server did not answer.
  int? shown(String subscriptionId, String server) {
    final k = key(subscriptionId, server);
    return delays.containsKey(k) ? (delays[k] ?? -1) : null;
  }
}

final pingsProvider = NotifierProvider<PingsNotifier, Pings>(PingsNotifier.new);

class PingsNotifier extends Notifier<Pings> {
  @override
  Pings build() => const Pings();

  /// Pings every server of [sub] the way the Пинг settings say, filling the list in as answers
  /// come. Through the proxy that is [LibXray.pingBatchSize] servers per libXray call; TCP and ICMP
  /// go to all servers at once. The app itself is outside the tunnel, so this is the real round trip
  /// to each server, connected or not.
  Future<Map<String, int?>> pingAll(Subscription sub) async {
    // qWDTT servers answer only through a VK call, which takes a while to set up: not pinged
    final servers = [for (final s in sub.servers) if (!s.isQwdtt) s];
    if (servers.length != sub.servers.length) sub = sub.copyWith(servers: servers);
    final keys = [for (final s in sub.servers) Pings.key(sub.id, s.name)];
    state = Pings(delays: state.delays, running: {...state.running, ...keys});
    final settings = ref.read(settingsProvider);
    final result = <String, int?>{};
    String? error;

    void publish(Map<String, int?> answered) {
      result.addAll(answered);
      state = Pings(
        delays: {...state.delays, for (final e in answered.entries) Pings.key(sub.id, e.key): e.value},
        running: {...state.running}..removeAll([for (final name in answered.keys) Pings.key(sub.id, name)]),
        error: error,
      );
    }

    if (!settings.pingType.viaProxy) {
      final direct = settings.pingType == PingType.tcp ? DirectPing.tcp : DirectPing.icmp;
      await Future.wait([
        for (final s in sub.servers)
          direct(s, timeoutSeconds: settings.pingTimeout).then((delay) => publish({s.name: delay})),
      ]);
      return result;
    }

    LibXray.dns = settings.dnsChoice.ip;
    for (var i = 0; i < sub.servers.length; i += LibXray.pingBatchSize) {
      final batch = sub.servers.skip(i).take(LibXray.pingBatchSize).toList();
      List<int?> delays;
      NaivePorts? naive;
      try {
        // NaiveProxy servers answer through naive, started for as long as the ping takes
        naive = await _startNaive(batch);
        delays = await LibXray.ping(
          [for (final s in batch) pingConfig(s, fragment: settings.fragmentOptions, naive: naive?.ports[s.name])],
          timeoutSeconds: settings.pingTimeout,
          url: settings.pingUrl,
          method: settings.pingType == PingType.proxyHead ? 'HEAD' : 'GET',
          mode: settings.pingMode.id,
        );
      } on Object catch (e) {
        delays = const [];
        error = e.toString();
      } finally {
        if (naive != null) unawaited(Native.stopNaive(naive.id));
      }
      publish({for (final (j, s) in batch.indexed) s.name: j < delays.length ? delays[j] : null});
    }
    return result;
  }

  Future<NaivePorts?> _startNaive(List<Server> batch) async {
    final servers = {for (final s in batch) s.name: ?NaiveServer.settingsOf(s)};
    if (servers.isEmpty) return null;
    try {
      return await Native.startNaive(servers);
    } on Object {
      return null; // «нет ответа» for these, the others are pinged
    }
  }
}

// --- connecting ---

class ConnectionUi {
  const ConnectionUi({this.picking = false, this.error});

  /// Pinging to pick the fastest server for "Авто".
  final bool picking;
  final String? error;
}

final connectionProvider = NotifierProvider<ConnectionController, ConnectionUi>(ConnectionController.new);

class ConnectionController extends Notifier<ConnectionUi> {
  @override
  ConnectionUi build() => const ConnectionUi();

  bool get _up => ref.read(vpnStateProvider) != VpnState.disconnected;

  Future<void> toggle() async => _up ? disconnect() : connect();

  Future<void> disconnect() async {
    state = const ConnectionUi();
    await Native.stop();
  }

  Future<void> reconnectIfConnected() async {
    if (ref.read(vpnStateProvider) == VpnState.connected) await connect();
  }

  /// The server to use: the picked one, or under "Авто" the fastest by a fresh ping.
  Future<Server?> _pick(Subscription sub) async {
    final picked = ref.read(settingsProvider).selectedServers[sub.id];
    final server = sub.servers.where((s) => s.name == picked).firstOrNull;
    if (server != null) return server;
    if (sub.servers.length == 1) return sub.servers.first;
    state = const ConnectionUi(picking: true);
    final delays = await ref.read(pingsProvider.notifier).pingAll(sub);
    final best = sub.servers.where((s) => delays[s.name] != null).toList()
      ..sort((a, b) => delays[a.name]!.compareTo(delays[b.name]!));
    return best.firstOrNull ?? sub.servers.firstOrNull;
  }

  bool _connecting = false;

  /// One connect at a time: taps and setting changes that land while one runs are dropped, the
  /// running one already uses the latest settings it read.
  Future<void> connect() async {
    if (_connecting) return;
    _connecting = true;
    try {
      await _connect();
    } finally {
      _connecting = false;
    }
  }

  Future<void> _connect() async {
    final sub = ref.read(activeSubscriptionProvider);
    if (sub == null || sub.servers.isEmpty) {
      state = const ConnectionUi(error: 'Нет серверов');
      return;
    }
    try {
      if (!await Native.prepareVpn()) {
        state = const ConnectionUi(error: 'Нужно разрешение на VPN');
        return;
      }
      await Native.requestNotifications();
      final server = await _pick(sub);
      if (server == null) return;
      state = const ConnectionUi();
      final boot = ref.read(bootProvider);
      final settings = ref.read(settingsProvider);
      final notes = <String>[];
      final config = buildXrayConfig(
        server: server,
        settings: settings,
        logPath: boot.logPath,
        ruCidrs: boot.ruCidrs,
        geo: boot.geo,
        notes: notes,
      );
      final panelRouting = settings.subscriptionRouting && server.routing != null;
      await Native.start(
        xrayConfig: jsonEncode(config),
        vpn: vpnOptions(
          settings,
          serverName: server.name,
          notes: notes,
          qwdtt: QwdttProfile.of(server),
          naive: NaiveServer.settingsOf(server),
          deviceId: boot.device?.hwid,
        ),
        fallback: panelRouting
            ? jsonEncode(
                buildXrayConfig(
                  server: server,
                  settings: settings.copyWith(subscriptionRouting: false),
                  logPath: boot.logPath,
                  ruCidrs: boot.ruCidrs,
                ),
              )
            : null,
      );
    } on Object catch (e) {
      state = ConnectionUi(error: e.toString());
    }
  }

  /// A server tapped in the list: remembered, and switched to at once if the tunnel is up.
  Future<void> choose(Subscription sub, String? serverName) async {
    await ref.read(settingsProvider.notifier).selectServer(sub.id, serverName);
    await reconnectIfConnected();
  }
}

/// The server the tunnel runs on, for the home screen; while disconnected, the one it would use.
final currentServerProvider = Provider<({String? name, bool auto})>((ref) {
  final sub = ref.watch(activeSubscriptionProvider);
  final status = ref.watch(vpnStatusProvider).value;
  final picked = sub == null ? null : ref.watch(settingsProvider.select((s) => s.selectedServers[sub.id]));
  if (status != null && status.state != VpnState.disconnected && status.server != null) {
    return (name: status.server, auto: picked == null);
  }
  return (name: picked, auto: picked == null);
});

/// Whether there is a VK session for qWDTT's account mode; re-read when the app comes back (the
/// sign-in window is another process's).
final vkAccountProvider = FutureProvider<bool>((ref) => Native.vkAccount());
