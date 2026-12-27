import 'dart:io';

import 'package:flutter/foundation.dart';

/// Writes Orbit's own errors into crash.log next to the other logs, so the log page tells what
/// went wrong. Kotlin's CrashLog adds what Dart cannot see: crashes of the processes and Android
/// closing them. Nothing leaves the phone unless the user shares the logs.
class CrashLog {
  CrashLog(this.file);

  final File file;

  static const _limit = 64 * 1024;

  /// An error repeats with every frame: each is written once a launch.
  final _seen = <String>{};

  void install() {
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      write(details.exceptionAsString(), details.stack, where: details.context?.toDescription());
      (report ?? FlutterError.presentError)(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      write('$error', stack);
      return false;
    };
  }

  void write(String error, StackTrace? stack, {String? where}) {
    final trace = (stack ?? StackTrace.empty).toString().split('\n').where((l) => l.trim().isNotEmpty).take(16);
    if (_seen.length >= 50 || !_seen.add('$error${trace.firstOrNull}')) return;
    final now = DateTime.now().toString().substring(0, 19);
    final text = [
      '$now Ошибка приложения: ${error.trim().split('\n').take(6).join('\n  ')}',
      if (where != null) '  $where',
      for (final l in trace) '  $l',
      '',
    ].join('\n');
    try {
      if (file.existsSync() && file.lengthSync() > _limit) file.deleteSync();
      file.writeAsStringSync(text, mode: FileMode.append);
    } on FileSystemException {
      // no space or no access: nothing to be done about it here
    }
  }
}
