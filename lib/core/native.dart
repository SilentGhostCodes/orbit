import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:orbit/data/naive.dart';

/// What the VPN service reports. It runs in its own process (":vpn"), so this is all the app
/// learns about it: a state, when it got there, and an error if it stopped on one.
class VpnStatus {
  const VpnStatus(this.state, {this.since, this.error, this.server, this.vk});

  final VpnState state;
  final DateTime? since;
  final String? error;

  /// The server the tunnel was started with.
  final String? server;

  /// What qWDTT waits for the user to do in VK while connecting: "captcha" or "join" (a call the
  /// hidden join could not enter, account mode); [Native.openVkPrompt] shows it.
  final String? vk;

  static const disconnected = VpnStatus(VpnState.disconnected);

  factory VpnStatus.fromMap(Map<dynamic, dynamic> map) {
    final since = map['since'] as int?;
    return VpnStatus(
      VpnState.values.asNameMap()[map['state']] ?? VpnState.disconnected,
      since: since == null || since == 0 ? null : DateTime.fromMillisecondsSinceEpoch(since),
      error: (map['error'] as String?)?.isEmpty ?? true ? null : map['error'] as String,
      server: (map['server'] as String?)?.isEmpty ?? true ? null : map['server'] as String,
      vk: (map['vk'] as String?)?.isEmpty ?? true ? null : map['vk'] as String,
    );
  }
}

enum VpnState { disconnected, connecting, connected, disconnecting }

class InstalledApp {
  const InstalledApp({required this.package, required this.name, required this.system, this.icon});

  final String package;
  final String name;
  final bool system;
  final Uint8List? icon;
}

/// Naives started for a ping: where each server's listens, by the server's name.
typedef NaivePorts = ({int id, Map<String, NaivePort> ports});

/// The Kotlin side: VPN service control, libXray, installed apps.
abstract class Native {
  static const _channel = MethodChannel('orbit/native');
  static const _status = EventChannel('orbit/status');

  /// Asks Android for VPN permission if the app does not have it yet. False when the user declined.
  static Future<bool> prepareVpn() async => await _channel.invokeMethod<bool>('prepareVpn') ?? false;

  /// Starts (or restarts with a new config) the tunnel.
  /// [fallback] is run instead if [xrayConfig] fails to start (the subscription's routing).
  static Future<void> start({required String xrayConfig, required Map<String, dynamic> vpn, String? fallback}) =>
      _channel.invokeMethod('start', {'config': xrayConfig, 'vpn': jsonEncode(vpn), 'fallback': fallback});

  static Future<void> stop() => _channel.invokeMethod('stop');

  static Future<VpnStatus> status() async =>
      VpnStatus.fromMap(await _channel.invokeMethod<Map<dynamic, dynamic>>('status') ?? const {});

  static Stream<VpnStatus> get statusStream =>
      _status.receiveBroadcastStream().map((e) => VpnStatus.fromMap(e as Map<dynamic, dynamic>));

  /// One libXray call (its JSON envelope in and out), run off the main thread. [dns] is the plain
  /// DNS server Xray resolves server names with in this process: Go on Android has none of its own.
  static Future<String> libxray(String request, {required String dns}) async =>
      await _channel.invokeMethod<String>('libxray', {'request': request, 'dns': dns}) ?? '';

  /// Orbit's own ping in libXray (core/libxray): pingBatch with a request method and mode.
  static Future<String> orbitPing(String request, {required String dns}) async =>
      await _channel.invokeMethod<String>('orbitPing', {'request': request, 'dns': dns}) ?? '';

  /// One ICMP echo to [host] through the system's ping, in milliseconds; null if none came back.
  static Future<int?> icmpPing(String host, {required int timeoutSeconds}) async {
    final delay = await _channel.invokeMethod<int>('icmpPing', {'host': host, 'timeout': timeoutSeconds});
    return delay == null || delay < 0 ? null : delay;
  }

  /// Starts naive in the app's process for [servers] (by name, [NaiveServer.toJson]), for a ping;
  /// those that could not be started are left out. [stopNaive] with the id ends it.
  static Future<NaivePorts> startNaive(Map<String, Map<String, dynamic>> servers) async {
    final m = await _channel.invokeMapMethod<String, Object?>('startNaive', {'servers': jsonEncode(servers)});
    return (
      id: (m?['id'] as num?)?.toInt() ?? 0,
      ports: {
        for (final e in (m?['ports'] as Map? ?? const {}).entries)
          if (e.value case final Map<Object?, Object?> p)
            '${e.key}': (port: (p['port']! as num).toInt(), user: '${p['user']}', pass: '${p['pass']}'),
      },
    );
  }

  static Future<void> stopNaive(int id) => _channel.invokeMethod('stopNaive', {'id': id});

  static Future<List<InstalledApp>> installedApps() async {
    final list = await _channel.invokeListMethod<Map<dynamic, dynamic>>('installedApps') ?? const [];
    return [
      for (final m in list)
        InstalledApp(
          package: m['package'] as String,
          name: m['name'] as String,
          system: m['system'] as bool? ?? false,
          icon: m['icon'] as Uint8List?,
        ),
    ];
  }

  /// Android version and phone model, for the subscription's device headers.
  static Future<Map<String, String>> deviceInfo() async =>
      (await _channel.invokeMapMethod<String, String>('deviceInfo')) ?? const {};

  /// Bytes received and sent by Orbit's uid so far (the VPN process's sockets included); null
  /// where Android does not count them.
  static Future<({int rx, int tx})?> traffic() async {
    final m = await _channel.invokeMapMethod<String, Object?>('traffic');
    final rx = (m?['rx'] as num?)?.toInt() ?? -1;
    final tx = (m?['tx'] as num?)?.toInt() ?? -1;
    return rx < 0 || tx < 0 ? null : (rx: rx, tx: tx);
  }

  /// Android's «Поделиться» window with [text].
  static Future<bool> share(String text, {String? subject}) async =>
      await _channel.invokeMethod<bool>('share', {'text': text, 'subject': ?subject}) ?? false;

  /// Opens [url] in the browser (or the app it belongs to, like Telegram).
  static Future<bool> openUrl(String url) async => await _channel.invokeMethod<bool>('openUrl', {'url': url}) ?? false;

  static Future<void> openVpnSettings() => _channel.invokeMethod('openVpnSettings');

  /// What qWDTT waits for in VK ([VpnStatus.vk]): the captcha or the call to join.
  static Future<void> openVkPrompt() => _channel.invokeMethod('openVkPrompt');

  /// VK sign-in for qWDTT's account mode (a WebView in the VPN process).
  static Future<void> vkLogin() => _channel.invokeMethod('vkLogin');

  static Future<void> vkLogout() => _channel.invokeMethod('vkLogout');

  /// Whether there is a VK session for qWDTT's account mode.
  static Future<bool> vkAccount() async => await _channel.invokeMethod<bool>('vkAccount') ?? false;

  static Future<void> requestNotifications() => _channel.invokeMethod('requestNotifications');
}
