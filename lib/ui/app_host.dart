import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/core/deep_links.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/ui/next/home.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/ui/next/subs.dart';
import 'package:orbit/ui/shell.dart';
import 'package:orbit/ui/subscription_sheets.dart';

/// Asks the new interface's home screen to raise the server list (the notification's «Другой
/// сервер»); the number goes up each time.
final serversRequestProvider = NotifierProvider<ServersRequest, int>(ServersRequest.new);

class ServersRequest extends Notifier<int> {
  @override
  int build() => 0;

  void raise() => state++;
}

/// What runs whatever the interface: links Orbit is opened with, auto-connect on opening,
/// subscription updates on coming back, the New Year interface leaving after the holidays. Shows
/// the interface picked under Оформление and swaps it without touching the connection.
class AppHost extends ConsumerStatefulWidget {
  const AppHost({super.key});

  @override
  ConsumerState<AppHost> createState() => _AppHostState();
}

class _AppHostState extends ConsumerState<AppHost> with WidgetsBindingObserver {
  StreamSubscription<void>? _links;
  StreamSubscription<void>? _servers;
  var _openingLink = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onLaunch());
    _links = DeepLinks.available.listen((_) => _openLink());
    _servers = DeepLinks.servers.listen((_) => _openServers());
  }

  @override
  void dispose() {
    _links?.cancel();
    _servers?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed;
    ref.read(appVisibleProvider.notifier).set(visible);
    if (visible) {
      ref.invalidate(vkAccountProvider);
      _holidaysCheck();
      // Subscriptions are updated only here (on opening Orbit), at launch and by hand: never on a
      // timer, in the background or while the app just stays open, and never with a reconnect.
      ref.read(subscriptionsProvider.notifier).refreshAll(onlyDue: true);
    }
  }

  /// «Убрать после праздников»: from 15 January the interface used before comes back.
  void _holidaysCheck() {
    final s = ref.read(settingsProvider);
    if (s.uiStyle != UiStyle.newYear || !s.newYearUntilHolidaysEnd || s.newYearSince <= 0) return;
    final since = DateTime.fromMillisecondsSinceEpoch(s.newYearSince);
    if (!holidaysOver(since, ref.read(todayProvider)())) return;
    final back = s.styleBeforeNewYear == UiStyle.newYear ? UiStyle.modern : s.styleBeforeNewYear;
    ref.read(settingsProvider.notifier).change((s) => s.withStyle(back));
  }

  /// Opens a waiting happ://, incy:// or qWDTT link as a new subscription, adding it straight away.
  Future<void> _openLink() async {
    if (_openingLink) return; // the one being opened takes any newer link after it
    _openingLink = true;
    try {
      while (true) {
        final link = await DeepLinks.take();
        if (link == null || !mounted) break;
        final nav = Navigator.of(context);
        if (ref.read(settingsProvider).uiStyle == UiStyle.classic) {
          ref.read(tabProvider.notifier).go(0);
          await showAddSubscriptionSheet(nav.context, initial: link, submit: true);
        } else {
          nav.popUntil((r) => r.isFirst);
          await showNextAddSheet(nav.context, initial: link, submit: true);
        }
      }
    } finally {
      _openingLink = false;
    }
  }

  /// The notification's «Другой сервер»: the server list, in either interface.
  void _openServers() {
    if (!mounted) return;
    if (ref.read(settingsProvider).uiStyle == UiStyle.classic) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      ref.read(tabProvider.notifier).go(1);
    } else {
      Navigator.of(context).popUntil((r) => r.isFirst);
      ref.read(serversRequestProvider.notifier).raise();
    }
  }

  Future<void> _onLaunch() async {
    _holidaysCheck();
    // opened from «Открыть в приложении»: the link first, auto-connect waits for nothing
    unawaited(_openLink());
    if (await DeepLinks.takeServers()) _openServers();
    final status = await Native.status();
    if (!mounted) return;
    // «При открытии приложения»: at launch only, never on coming back from the background
    if (ref.read(settingsProvider).autoConnect && status.state == VpnState.disconnected) {
      await ref.read(connectionProvider.notifier).connect();
    }
    await ref.read(subscriptionsProvider.notifier).refreshAll(onlyDue: true);
  }

  @override
  Widget build(BuildContext context) {
    final classic = ref.watch(settingsProvider.select((s) => s.uiStyle == UiStyle.classic));
    return AnimatedSwitcher(
      duration: (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      child: classic ? const Shell(key: ValueKey('classic')) : const NextHome(key: ValueKey('next')),
    );
  }
}
