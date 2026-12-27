import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:orbit/core/libxray.dart';
import 'package:orbit/data/device.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/naive.dart';
import 'package:orbit/data/panel_client.dart';
import 'package:orbit/data/qwdtt.dart';
import 'package:orbit/data/subscription_parser.dart';
import 'package:orbit/data/wrapped_link.dart';
import 'package:path_provider/path_provider.dart';

class SubscriptionException implements Exception {
  SubscriptionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The panel answered, but not with servers: worth asking again as another app.
class _NoServers extends SubscriptionException {
  _NoServers(super.message);
}

/// Remnawave's answer to an app it has no format for: its subscription page's data.
class _UnknownApp extends _NoServers {
  _UnknownApp() : super('Панель не отдаёт серверы этому приложению');
}

typedef FetchResult = ({
  List<Server> servers,
  SubscriptionInfo info,
  String fallbackName,
  String url,
  PanelClient client,
  bool retry,
});

/// Downloads, parses and stores subscriptions.
class SubscriptionRepo {
  SubscriptionRepo(this.userAgent, {this.device, http.Client Function()? httpClient})
    : _httpClient = httpClient ?? http.Client.new;

  /// Starts with "Orbit/" so a panel rule (Remnawave: `^(?:…|orbit)` → XRAY_JSON) can pick the format.
  final String userAgent;

  /// Sent as Remnawave's device headers (HWID), the same whichever app Orbit introduces itself as.
  final DeviceInfo? device;

  final http.Client Function() _httpClient;

  static Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/subscriptions.json');

  static Future<List<Subscription>> load() async {
    final file = await _file();
    if (!await file.exists()) return [];
    try {
      final list = jsonDecode(await file.readAsString()) as List;
      return [for (final s in list) Subscription.fromJson(s as Map<String, dynamic>)];
    } on Object {
      return [];
    }
  }

  static List<Subscription>? _next;
  static bool _saving = false;

  /// One write at a time: several subscriptions refresh at once, and two writes would fight over
  /// the file. What comes during a write is written right after it, only the newest of it.
  static Future<void> save(List<Subscription> subscriptions) async {
    _next = subscriptions;
    if (_saving) return;
    _saving = true;
    try {
      for (var list = _next; list != null; list = _next) {
        _next = null;
        await _save(list);
      }
    } finally {
      _saving = false;
    }
  }

  static Future<void> _save(List<Subscription> subscriptions) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final s in subscriptions) s.toJson()]));
    await tmp.rename(file.path);
  }

  /// The servers in a subscription body: Xray JSON as it is, anything else through libXray's share
  /// link parser (plain links, base64, Xray node lists).
  static Future<List<Server>> parseBody(String body) async {
    // a qWDTT subscription: {"subscriptionName":…, "profiles":[…]}
    if (body.contains('"profiles"')) {
      try {
        final qwdtt = Qwdtt.parse(body);
        if (qwdtt != null) return dedupeNames([for (final p in qwdtt.profiles) p.toServer()]);
      } on QwdttException catch (e) {
        throw SubscriptionException(e.message);
      }
    }
    final xray = parseXrayJson(body);
    if (xray != null) return dedupeNames(xray);
    try {
      final naive = Naive.parseConfig(body);
      if (naive != null) return dedupeNames([for (final n in naive) n.toServer()]);
      final lines = Naive.linesWithNaive(body);
      if (lines != null) return dedupeNames(await _mixedLinks(lines));
      return dedupeNames(serversFromLinkOutbounds(await LibXray.convertShareLinks(body.trim())));
    } on NaiveException catch (e) {
      throw SubscriptionException(e.message);
    } on LibXrayException {
      throw SubscriptionException('В подписке не нашлось серверов');
    }
  }

  /// Share links with NaiveProxy ones among them, which libXray does not know: the rest goes to it,
  /// and the servers come out in the list's order where that can be told.
  static Future<List<Server>> _mixedLinks(List<String> lines) async {
    final naive = <int, Server>{};
    final rest = <String>[];
    NaiveException? broken;
    for (final (i, line) in lines.indexed) {
      if (!Naive.isLink(line)) {
        if (line.contains('://')) rest.add(line);
        continue;
      }
      try {
        naive[i] = Naive.parseLink(line).toServer();
      } on NaiveException catch (e) {
        broken = e; // one bad link does not spoil the list
      }
    }
    var others = const <Server>[];
    if (rest.isNotEmpty) {
      try {
        others = serversFromLinkOutbounds(await LibXray.convertShareLinks(rest.join('\n')));
      } on LibXrayException {
        if (naive.isEmpty) rethrow;
      }
    }
    if (naive.isEmpty && others.isEmpty && broken != null) throw broken;
    // libXray skips what it cannot read: then nobody knows which line a server came from
    if (others.length != rest.length) return [...naive.values, ...others];
    final left = others.iterator;
    return [
      for (final (i, line) in lines.indexed)
        if (naive[i] case final Server s) s else if (!Naive.isLink(line) && line.contains('://') && left.moveNext()) left.current,
    ];
  }

  static const _timeout = Duration(seconds: 25);
  static const _maxRedirects = 5;

  /// How many wrapped links (pages → happ:// → URL → …) one fetch follows before giving up.
  static const _maxUnwraps = 3;

  /// Downloads [url] as [client], strictly unless [retry]: then, if the panel answers without
  /// servers, as the others in [PanelClient.retryOrder] too. Redirect pages are followed through:
  /// an HTTP redirect to `happ://…`, or a web page that opens Happ with an encrypted link, lead to
  /// the subscription inside, asked for as that link's app with [retry]. In the result, `url` is
  /// the one to store and refresh ([url] itself, or the subscription a wrapped link held), `client`
  /// the app that worked and `retry` whether its refreshes may try the others.
  Future<FetchResult> fetch(String url, {PanelClient client = PanelClient.orbit, bool retry = false, int unwraps = 0}) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      throw SubscriptionException('Это не ссылка на подписку');
    }
    final order = [
      client,
      if (retry)
        for (final c in PanelClient.retryOrder)
          if (c != client) c,
    ];
    _NoServers? first;
    for (var i = 0; i < order.length; i++) {
      try {
        return await _fetchAs(url.trim(), uri, order[i], retry, unwraps);
      } on _NoServers catch (e) {
        first ??= e; // the first app's answer explains it best
        // A plain link stays with Orbit, except when the panel says outright that it does not
        // know Orbit (Remnawave's page data): then it is asked as the apps panels do know.
        if (!retry && i == 0 && e is _UnknownApp) {
          order.addAll([for (final c in PanelClient.unknownAppOrder) if (c != client) c]);
        }
      }
    }
    throw SubscriptionException(first!.message);
  }

  Future<FetchResult> _fetchAs(String url, Uri uri, PanelClient client, bool retry, int unwraps) async {
    final headers = {...client.headers(userAgent), 'Accept': '*/*', ...?device?.headers};

    final connection = _httpClient();
    late http.Response response;
    var current = uri;
    try {
      for (var hop = 0; ; hop++) {
        final request = http.Request('GET', current)
          ..followRedirects = false
          ..headers.addAll(headers);
        try {
          response = await http.Response.fromStream(await connection.send(request).timeout(_timeout)).timeout(_timeout);
        } on Object catch (e) {
          // unreachable is unreachable as any app: no point asking again
          throw SubscriptionException('Не удалось загрузить подписку: $e');
        }
        final location = response.headers['location'];
        if (!const {301, 302, 303, 307, 308}.contains(response.statusCode) || location == null) break;

        final Uri next;
        try {
          next = current.resolve(location.trim());
        } on FormatException {
          throw SubscriptionException('Панель переадресовала на неверный адрес');
        }
        if (next.scheme != 'http' && next.scheme != 'https') {
          // straight into an app: happ://crypt…, incy://… or happ://add/…
          return await _fetchWrapped(location.trim(), unwraps);
        }
        if (hop >= _maxRedirects) throw SubscriptionException('Слишком много переадресаций');
        current = next;
      }
    } finally {
      connection.close();
    }

    if (response.statusCode != 200) {
      throw _NoServers('Панель ответила ${response.statusCode}');
    }
    // some panels put a byte order mark in front of the JSON
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).replaceFirst('\uFEFF', '');

    final type = response.headers['content-type']?.toLowerCase() ?? '';
    if (type.contains('html') || body.trimLeft().startsWith('<')) {
      final inner = WrappedLink.findIn(body);
      if (inner != null) return _fetchWrapped(inner, unwraps);
      throw _NoServers('По ссылке открылась веб-страница, а не подписка');
    }
    if (_isAccountInfo(body)) throw _UnknownApp();

    final List<Server> servers;
    try {
      servers = await parseBody(body);
    } on SubscriptionException catch (e) {
      // a page served as plain text
      final inner = WrappedLink.findIn(body);
      if (inner == null) throw _NoServers(e.message);
      return _fetchWrapped(inner, unwraps);
    }
    if (servers.isEmpty) throw _NoServers('В подписке не нашлось серверов');
    return (
      servers: servers,
      info: SubscriptionInfo.fromHeaders(response.headers),
      fallbackName: _nameFromDisposition(response.headers['content-disposition']) ?? current.host,
      // plain HTTP redirects are followed again on every refresh; only wrapped links are replaced
      url: url,
      client: client,
      retry: retry,
    );
  }

  /// Remnawave's answer to an app it has no format for: the subscription page's data, no servers.
  static bool _isAccountInfo(String body) {
    final t = body.trimLeft();
    if (!t.startsWith('{') || !t.contains('"isFound"')) return false;
    try {
      final json = jsonDecode(t);
      return json is Map && json.containsKey('isFound') && !json.containsKey('outbounds');
    } on FormatException {
      return false;
    }
  }

  Future<FetchResult> _fetchWrapped(String link, int unwraps) async {
    if (unwraps >= _maxUnwraps) throw SubscriptionException('Слишком много вложенных ссылок');
    final inner = await WrappedLink.unwrap(link);
    if (inner == null) throw SubscriptionException('Панель переадресовала на неизвестную ссылку');
    // a subscription Happ or INCY hands out (also from a redirect page) goes to that app first
    final client = WrappedLink.clientFor(link);
    return fetch(inner.url, client: client, retry: client != PanelClient.orbit, unwraps: unwraps + 1);
  }

  static String? _nameFromDisposition(String? header) {
    if (header == null) return null;
    final m = RegExp(r'''filename\*?=(?:UTF-8'')?"?([^";]+)"?''', caseSensitive: false).firstMatch(header);
    if (m == null) return null;
    final name = Uri.decodeComponent(m.group(1)!).replaceAll(RegExp(r'\.(txt|json|yaml)$'), '').trim();
    return name.isEmpty ? null : name;
  }
}
