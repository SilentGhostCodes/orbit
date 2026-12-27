/// Lines of Orbit's logs (service.log of the VPN service, xray.log of the core, crash.log of the app)
/// for the log page.
enum LogLevel { info, warning, error }

class LogLine {
  const LogLine({required this.time, required this.level, required this.text, required this.at});

  /// «14:41:07», or empty when the line has no time (a continuation).
  final String time;
  final LogLevel level;
  final String text;

  /// For merging the two files in order; lines without a time keep the one before them.
  final DateTime? at;

  String get letter => switch (level) {
    LogLevel.info => 'I',
    LogLevel.warning => 'W',
    LogLevel.error => 'E',
  };
}

final _xray = RegExp(r'^(\d{4})/(\d\d)/(\d\d) (\d\d):(\d\d):(\d\d)(?:\.\d+)? (?:from \S+ )?\[(\w+)\]\s*(.*)$');
final _service = RegExp(r'^(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)\s+(.*)$');

LogLevel _guess(String text) {
  final t = text.toLowerCase();
  if (t.contains('error') ||
      t.contains('failed') ||
      t.contains('ошибка') ||
      t.contains('не удалось') ||
      t.contains('refused') ||
      t.contains('panic')) {
    return LogLevel.error;
  }
  if (t.contains('warn') || t.contains('timeout') || t.contains('капч') || t.contains('retry')) return LogLevel.warning;
  return LogLevel.info;
}

LogLine parseLogLine(String line) {
  final x = _xray.firstMatch(line);
  if (x != null) {
    final level = switch (x[7]!.toLowerCase()) {
      'error' => LogLevel.error,
      'warning' => LogLevel.warning,
      _ => LogLevel.info,
    };
    return LogLine(
      time: '${x[4]}:${x[5]}:${x[6]}',
      level: level,
      text: x[8]!,
      at: DateTime(
        int.parse(x[1]!),
        int.parse(x[2]!),
        int.parse(x[3]!),
        int.parse(x[4]!),
        int.parse(x[5]!),
        int.parse(x[6]!),
      ),
    );
  }
  final s = _service.firstMatch(line);
  if (s != null) {
    final text = s[7]!;
    return LogLine(
      time: '${s[4]}:${s[5]}:${s[6]}',
      level: _guess(text),
      text: text,
      at: DateTime(
        int.parse(s[1]!),
        int.parse(s[2]!),
        int.parse(s[3]!),
        int.parse(s[4]!),
        int.parse(s[5]!),
        int.parse(s[6]!),
      ),
    );
  }
  return LogLine(time: '', level: _guess(line), text: line, at: null);
}

/// [lines] newest first; the lines of one entry (a stack trace) stay in their order under it.
List<LogLine> newestFirst(List<LogLine> lines) {
  final entries = <List<LogLine>>[];
  for (final l in lines) {
    if (l.time.isEmpty && entries.isNotEmpty) {
      entries.last.add(l);
    } else {
      entries.add([l]);
    }
  }
  return [for (final e in entries.reversed) ...e];
}

/// The files' lines, oldest first, merged by time; at most [limit] of the newest.
List<LogLine> mergeLogs(List<String> files, {int limit = 600}) {
  final all = <(DateTime, int, LogLine)>[];
  var order = 0;
  for (final content in files) {
    DateTime last = DateTime.fromMillisecondsSinceEpoch(0);
    for (final raw in content.split('\n')) {
      if (raw.trim().isEmpty) continue;
      final line = parseLogLine(raw.trimRight());
      last = line.at ?? last;
      all.add((last, order++, line));
    }
  }
  all.sort((a, b) {
    final c = a.$1.compareTo(b.$1);
    return c != 0 ? c : a.$2.compareTo(b.$2);
  });
  final lines = [for (final e in all) e.$3];
  return lines.length > limit ? lines.sublist(lines.length - limit) : lines;
}
