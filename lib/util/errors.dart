/// Connection errors in plain words, the same on the home screen and in the logs.
class ErrorHelp {
  const ErrorHelp({required this.title, this.hint, this.refresh = false, this.known = true});

  /// «Сервер отклонил ключ», or the error itself when it is not one Orbit knows.
  final String title;

  /// What it usually means and what to do.
  final String? hint;

  /// Updating the subscription may help: the key is wrong or gone.
  final bool refresh;

  /// One of the errors explained below.
  final bool known;
}

ErrorHelp explainError(String error) {
  final e = error.toLowerCase();
  bool has(List<String> words) => words.any(e.contains);
  if (has(['invalid user id', 'reality verification failed', 'invalid user', 'failed to verify'])) {
    return const ErrorHelp(
      title: 'Сервер отклонил ключ',
      hint:
          'Обычно это значит, что подписка устарела или кончилась. Обновите её, а если не поможет — '
          'напишите в поддержку сервиса.',
      refresh: true,
    );
  }
  if (has(['i/o timeout', 'deadline exceeded', 'context deadline'])) {
    return const ErrorHelp(title: 'Сервер не ответил', hint: 'Попробуйте ещё раз или выберите другой сервер.');
  }
  if (has(['connection refused', 'connection reset'])) {
    return const ErrorHelp(title: 'Сервер не принял соединение', hint: 'Попробуйте другой сервер.');
  }
  if (has(['no such host'])) {
    return const ErrorHelp(title: 'Не нашёлся адрес сервера', hint: 'Проверьте интернет или DNS.');
  }
  if (has(['network is unreachable'])) {
    return const ErrorHelp(title: 'Нет интернета', hint: 'Проверьте Wi-Fi или мобильные данные.');
  }
  return ErrorHelp(title: error.trim(), known: false);
}
