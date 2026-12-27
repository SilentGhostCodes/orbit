import 'dart:convert';

import 'package:orbit/data/models.dart';

/// NaiveProxy (github.com/klzgrad/naiveproxy): an HTTPS (HTTP/2) or QUIC proxy whose client is
/// Chrome's own network code, so from outside the traffic is a browser's.
///
/// Xray does not speak it. In Orbit such a server is a [Server] whose proxy outbound is a
/// placeholder, `{"protocol":"socks","settings":{"orbitNaive":true,"naive":{…}}}`: the VPN service
/// starts naive, a separate program, and points the outbound at the port it listens on. TCP only:
/// naive has no UDP.
class NaiveServer {
  const NaiveServer({
    required this.name,
    required this.host,
    this.port = 443,
    this.user = '',
    this.password = '',
    this.quic = false,
    this.sni,
    this.concurrency = 1,
    this.extraHeaders = '',
  });

  final String name;
  final String host;
  final int port;
  final String user;
  final String password;

  /// Over QUIC (HTTP/3) instead of HTTP/2.
  final bool quic;

  /// The name the server is asked for, when it is not [host].
  final String? sni;

  /// Parallel connections, naive's `insecure-concurrency`.
  final int concurrency;

  /// More headers for the proxy, `Name: value` separated by CRLF.
  final String extraHeaders;

  Map<String, dynamic> toJson() => {
    'host': host,
    'port': port,
    'user': user,
    'password': password,
    'quic': quic,
    'sni': ?sni,
    if (concurrency > 1) 'concurrency': concurrency,
    if (extraHeaders.isNotEmpty) 'extraHeaders': extraHeaders,
  };

  Server toServer() => Server(
    name: name,
    outbounds: [
      {
        'tag': 'proxy',
        'protocol': 'socks',
        'settings': {'orbitNaive': true, 'address': host, 'port': port, 'naive': toJson()},
      },
    ],
  );

  /// naive's settings behind [server] (see [toJson]), if it is a NaiveProxy one.
  static Map<String, dynamic>? settingsOf(Server server) {
    final settings = server.proxy['settings'];
    if (settings is! Map || settings['orbitNaive'] != true || settings['naive'] is! Map) return null;
    return Map<String, dynamic>.from(settings['naive'] as Map);
  }
}

/// Where a started naive listens on the phone. Other apps could find the port, hence the password.
typedef NaivePort = ({int port, String user, String pass});

/// The Xray outbound to a naive listening on [local].
Map<String, dynamic> naiveOutbound(NaivePort local) => {
  'tag': 'proxy',
  'protocol': 'socks',
  'settings': {
    'servers': [
      {
        'address': '127.0.0.1',
        'port': local.port,
        'users': [
          {'user': local.user, 'pass': local.pass},
        ],
      },
    ],
  },
};

class NaiveException implements Exception {
  const NaiveException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class Naive {
  static final _scheme = RegExp(r'^naive(?:\+(https|quic))?://', caseSensitive: false);
  static final _anyLink = RegExp(r'(?:^|\s)naive(?:\+(?:https|quic))?://', caseSensitive: false);

  static bool isLink(String text) => _scheme.hasMatch(text.trim());

  /// `naive+https://user:pass@host:port?…#name`, `naive+quic://…`; the port is 443 if left out.
  static NaiveServer parseLink(String link) {
    final text = link.trim();
    final scheme = _scheme.firstMatch(text);
    if (scheme == null) throw const NaiveException('Это не ссылка NaiveProxy');
    var rest = text.substring(scheme.end);

    // cut by hand: passwords come with characters a strict URI has no place for
    String? name;
    final hash = rest.indexOf('#');
    if (hash >= 0) {
      name = _decode(rest.substring(hash + 1), plus: false).trim();
      rest = rest.substring(0, hash);
    }
    final at = rest.lastIndexOf('@');
    var end = rest.indexOf(RegExp('[/?]'), at < 0 ? 0 : at);
    if (end < 0) end = rest.length;
    final question = rest.indexOf('?', end);
    final query = question < 0 ? const <String, String>{} : _query(rest.substring(question + 1));
    final (host, port) = _hostPort(rest.substring(at + 1, end));
    final (user, password) = _identity(at < 0 ? '' : rest.substring(0, at));
    final sni = query['sni']?.trim() ?? '';
    return NaiveServer(
      name: name == null || name.isEmpty ? host : name,
      host: host,
      port: port,
      user: user,
      password: password,
      quic: scheme[1]?.toLowerCase() == 'quic',
      sni: sni.isEmpty || sni == host ? null : sni,
      concurrency: _concurrency(query['insecure-concurrency']),
      extraHeaders: query['extra-headers']?.trim() ?? '',
    );
  }

  /// naive's own config.json, `{"listen": …, "proxy": "https://user:pass@host"}`; several proxies
  /// are several servers. Null when [text] is something else.
  static List<NaiveServer>? parseConfig(String text) {
    final t = text.trim();
    if (!t.startsWith('{') || !t.contains('"proxy"')) return null;
    final Object? json;
    try {
      json = jsonDecode(t);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final uris = switch (json['proxy']) {
      final String one => [one],
      final List<dynamic> many => many.whereType<String>().toList(),
      _ => const <String>[],
    };
    final scheme = RegExp('^(https|quic)://', caseSensitive: false);
    if (uris.isEmpty || !uris.every(scheme.hasMatch)) return null;
    final concurrency = _concurrency(json['insecure-concurrency']);
    final headers = '${json['extra-headers'] ?? ''}'.trim();
    return [
      for (final uri in uris)
        () {
          if (uri.contains(',')) throw const NaiveException('Цепочки серверов NaiveProxy не поддерживаются');
          final s = parseLink('naive+$uri');
          return NaiveServer(
            name: s.name,
            host: s.host,
            port: s.port,
            user: s.user,
            password: s.password,
            quic: s.quic,
            concurrency: concurrency,
            extraHeaders: headers,
          );
        }(),
    ];
  }

  /// The lines of a list of share links (plain or base64), if there are NaiveProxy ones among them;
  /// null otherwise.
  static List<String>? linesWithNaive(String body) {
    var text = body.trim();
    if (!_anyLink.hasMatch(text)) {
      if (text.contains('://') || text.startsWith('{') || text.startsWith('[')) return null;
      try {
        final compact = text.replaceAll(RegExp(r'\s'), '').replaceAll('-', '+').replaceAll('_', '/');
        text = utf8.decode(base64.decode(base64.normalize(compact)), allowMalformed: true);
      } on FormatException {
        return null;
      }
      if (!_anyLink.hasMatch(text)) return null;
    }
    return [
      for (final l in const LineSplitter().convert(text))
        if (l.trim().isNotEmpty) l.trim(),
    ];
  }

  static (String, int) _hostPort(String text) {
    var host = text;
    int? port = 443;
    final bracket = text.lastIndexOf(']');
    final colon = text.lastIndexOf(':');
    if (colon > bracket) {
      host = text.substring(0, colon);
      port = colon == text.length - 1 ? 443 : int.tryParse(text.substring(colon + 1));
    }
    host = host.replaceAll(RegExp(r'^\[|\]$'), '');
    if (host.isEmpty || RegExp(r'[\s,%"\\]').hasMatch(host)) {
      throw const NaiveException('В ссылке NaiveProxy нет адреса сервера');
    }
    if (port == null || port < 1 || port > 65535) {
      throw const NaiveException('В ссылке NaiveProxy неверный порт');
    }
    return (host, port);
  }

  static (String, String) _identity(String text) {
    final colon = text.indexOf(':');
    return colon < 0
        ? (_decode(text, plus: false), '')
        : (_decode(text.substring(0, colon), plus: false), _decode(text.substring(colon + 1), plus: false));
  }

  static Map<String, String> _query(String text) => {
    for (final pair in text.split('&'))
      if (pair.contains('='))
        pair.substring(0, pair.indexOf('=')).toLowerCase(): _decode(pair.substring(pair.indexOf('=') + 1), plus: true),
  };

  /// Percent decoding that leaves alone what was never encoded: «100%», names in Russian.
  static String _decode(String text, {required bool plus}) {
    final bytes = utf8.encode(plus ? text.replaceAll('+', ' ') : text);
    int? hex(int i) =>
        i + 3 <= bytes.length ? int.tryParse(String.fromCharCodes(bytes, i + 1, i + 3), radix: 16) : null;
    final out = <int>[];
    for (var i = 0; i < bytes.length; i++) {
      final code = bytes[i] == 0x25 ? hex(i) : null;
      out.add(code ?? bytes[i]);
      if (code != null) i += 2;
    }
    return utf8.decode(out, allowMalformed: true);
  }

  /// naive warns against more than 4.
  static int _concurrency(Object? value) => (int.tryParse('$value') ?? 1).clamp(1, 4);
}
