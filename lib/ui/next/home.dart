import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/ui/app_host.dart';
import 'package:orbit/ui/next/kit.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/ui/next/palette.dart';
import 'package:orbit/ui/next/qr.dart';
import 'package:orbit/ui/next/servers.dart';
import 'package:orbit/ui/next/settings.dart';
import 'package:orbit/ui/next/subs.dart';
import 'package:orbit/ui/next/winter_bits.dart';
import 'package:orbit/ui/next/winter_home.dart';
import 'package:orbit/util/errors.dart';
import 'package:orbit/util/format.dart';
import 'package:orbit/util/server_meta.dart';
import 'package:orbit/widgets/orbit_button.dart';
import 'package:orbit/widgets/orbit_widgets.dart';
import 'package:orbit/widgets/power_button.dart';

/// The new interface: one screen with the subscription, the button and a sheet of servers that
/// rests at the bottom (121 dp), at the speed (259 dp, connected only) or almost full.

/// Once a second for the connection timer, and only while Orbit is on screen.
final _clockProvider = StreamProvider.autoDispose<DateTime>(
  (ref) => ref.watch(appVisibleProvider)
      ? Stream.periodic(const Duration(seconds: 1), (_) => DateTime.now())
      : const Stream<DateTime>.empty(),
);

const _collapsed = 121.0;
const _middle = 259.0;
const _topGap = 40.0;

class NextHome extends ConsumerWidget {
  const NextHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final hasSubs = ref.watch(subscriptionsProvider.select((s) => s.isNotEmpty));
    final sub = ref.watch(activeSubscriptionProvider);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: p.surface,
      ),
      child: Scaffold(
        backgroundColor: p.background,
        body: !hasSubs || sub == null ? const _FirstRun() : _Home(sub: sub),
      ),
    );
  }
}

// --- the header ---

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 10, 0),
      child: Row(
        children: [
          if (p.winter) const SantaLogo() else OrbitLogo(size: 16, color: p.accent),
          const SizedBox(width: 8),
          Expanded(child: Text('Orbit', style: ns(16, FontWeight.w700, p.text))),
          NIconButton(
            icon: Icons.add_rounded,
            size: 24,
            label: 'Добавить подписку',
            onPressed: () => showNextAddSheet(context),
          ),
          NIconButton(
            icon: Icons.tune_rounded,
            label: 'Настройки',
            onPressed: () => push<void>(context, const NextSettingsPage()),
          ),
        ],
      ),
    );
  }
}

// --- the first run ---

class _FirstRun extends ConsumerWidget {
  const _FirstRun();

  Future<void> _paste(BuildContext context, String? found) async {
    var text = found;
    if (text == null) {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
      if (text != null && text.isEmpty) text = null;
    }
    if (!context.mounted) return;
    await showNextAddSheet(context, initial: text, submit: text != null);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final clip = ref.watch(clipboardLinkProvider).value;
    return Stack(
      children: [
        if (p.winter) const Positioned.fill(child: WinterSky()),
        if (p.winter) const Positioned.fill(child: SnowFall(dense: false)),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Column(
                  children: [
                    const _Header(),
                    const SizedBox(height: 24),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        children: [
                          SizedBox.square(
                            dimension: box.maxHeight < 640 ? 150 : 220,
                            child: p.winter ? const SnowGlobe() : CustomPaint(painter: _FirstArt(p.accent)),
                          ),
                          const SizedBox(height: 22),
                          Text(
                            'Добавьте первую подписку',
                            textAlign: TextAlign.center,
                            style: ns(24, FontWeight.w800, p.text, spacing: -.24),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Ссылка от вашего VPN-сервиса: обычная, Happ, INCY или qWDTT. Orbit сам поймёт формат.',
                            textAlign: TextAlign.center,
                            style: ns(14, FontWeight.w500, p.text2, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (clip != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: p.accentA(.10),
                                border: Border.all(color: p.accentA(.30)),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('В буфере есть ссылка', style: ns(12, FontWeight.w700, p.accent)),
                                  const SizedBox(height: 2),
                                  Text(clip, maxLines: 1, overflow: TextOverflow.ellipsis, style: nm(12, p.text)),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          NPrimaryButton(
                            label: 'Вставить и добавить',
                            icon: Icons.content_paste_rounded,
                            height: 54,
                            onPressed: () => _paste(context, clip),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: NOutlineButton(
                                  label: 'QR-код',
                                  icon: Icons.qr_code_scanner_rounded,
                                  onPressed: () async {
                                    final scanned = await scanQrNext(context);
                                    if (scanned != null && context.mounted) {
                                      await showNextAddSheet(context, initial: scanned, submit: true);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: NOutlineButton(
                                  label: 'Вручную',
                                  icon: Icons.edit_outlined,
                                  onPressed: () => showNextAddSheet(context),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FirstArt extends CustomPainter {
  _FirstArt(this.accent);

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 220;
    canvas.scale(k);
    const c = Offset(110, 110);
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = accent.withValues(alpha: .12);
    for (var a = 0.0; a < 2 * math.pi; a += 10 / 96) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: 96), a, 3 / 96, false, dash);
    }
    canvas.drawCircle(
      c,
      66,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = accent.withValues(alpha: .28),
    );
    canvas.drawCircle(c, 30, Paint()..color = accent.withValues(alpha: .14));
    canvas.drawCircle(c, 14, Paint()..color = accent);
    canvas.drawCircle(const Offset(166, 76), 7, Paint()..color = accent);
    canvas.drawCircle(const Offset(30, 148), 4, Paint()..color = accent.withValues(alpha: .6));
  }

  @override
  bool shouldRepaint(_FirstArt old) => old.accent != accent;
}

// --- the home screen ---

class _Home extends ConsumerStatefulWidget {
  const _Home({required this.sub});

  final Subscription sub;

  @override
  ConsumerState<_Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<_Home> {
  final _sheet = DraggableScrollableController();

  /// The sheet's height in dp, for everything that moves with it.
  final _height = ValueNotifier<double>(_collapsed);
  double _screen = 800;

  @override
  void dispose() {
    _sheet.dispose();
    _height.dispose();
    super.dispose();
  }

  double get _full => _screen - _topGap;

  Future<void> _to(double dp) async {
    if (!_sheet.isAttached) return;
    await _sheet.animateTo(
      (dp / _screen).clamp(0, 1),
      duration: motion(context, const Duration(milliseconds: 300)),
      curve: Curves.easeOutCubic,
    );
  }

  void _open() => _to(_full);

  void _collapse() => _to(_collapsed);

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final sub = widget.sub;
    final connected = ref.watch(vpnStateProvider) == VpnState.connected;
    ref.listen(serversRequestProvider, (_, _) => WidgetsBinding.instance.addPostFrameCallback((_) => _open()));
    // the speed stop goes with the connection: disconnected, the sheet drops back to the bottom
    ref.listen(vpnStateProvider, (before, now) {
      if (now != VpnState.connected && _height.value > _collapsed + 4 && _height.value < _middle + 24) _collapse();
    });

    return ValueListenableBuilder<double>(
      valueListenable: _height,
      builder: (context, h, child) => PopScope(
        canPop: h <= _middle + 24,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _collapse();
        },
        child: child!,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final pad = MediaQuery.paddingOf(context);
          _screen = box.maxHeight;
          final rest = connected ? [_collapsed, _middle] : [_collapsed];
          final snaps = [for (final r in rest) r / _screen, _full / _screen];
          return Stack(
            children: [
              if (p.winter)
                Positioned.fill(
                  child: WinterBackdrop(connected: connected, sheet: _height),
                ),
              Positioned.fill(
                bottom: _collapsed - 24,
                child: Padding(
                  padding: EdgeInsets.only(top: pad.top),
                  child: Column(
                    children: [
                      const _Header(),
                      const SizedBox(height: 10),
                      _SubscriptionsStrip(active: sub),
                      Expanded(
                        child: _ConnectArea(sheet: _height, onOtherServer: _open),
                      ),
                    ],
                  ),
                ),
              ),
              // the screen dims as the sheet rises over it
              ValueListenableBuilder<double>(
                valueListenable: _height,
                builder: (context, h, _) {
                  final t = ((h - _middle) / (_full - _middle)).clamp(0.0, 1.0);
                  if (t <= 0) return const SizedBox.shrink();
                  return Positioned.fill(
                    child: GestureDetector(
                      onTap: _collapse,
                      child: ColoredBox(color: p.scrim.withValues(alpha: p.scrim.a * t)),
                    ),
                  );
                },
              ),
              NotificationListener<DraggableScrollableNotification>(
                onNotification: (n) {
                  _height.value = n.extent * _screen;
                  return false;
                },
                child: DraggableScrollableSheet(
                  key: ValueKey(connected),
                  controller: _sheet,
                  initialChildSize: (_height.value.clamp(_collapsed, connected ? _full : _collapsed) / _screen).clamp(
                    snaps.first,
                    snaps.last,
                  ),
                  minChildSize: snaps.first,
                  maxChildSize: snaps.last,
                  snap: true,
                  snapSizes: snaps.length > 2 ? [snaps[1]] : null,
                  snapAnimationDuration: motion(context, const Duration(milliseconds: 300)),
                  builder: (context, scroll) => _Sheet(
                    sub: sub,
                    scroll: scroll,
                    height: _height,
                    full: _full,
                    bottomInset: pad.bottom,
                    onOpen: _open,
                    onChosen: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      _collapse();
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// --- the subscription strip ---

class _SubscriptionsStrip extends ConsumerWidget {
  const _SubscriptionsStrip({required this.active});

  final Subscription active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subs = ref.watch(subscriptionsProvider);
    if (subs.length < 2) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: _SingleCard(sub: active),
      );
    }
    return _Carousel(subs: subs, activeId: active.id);
  }
}

/// The traffic bar: the accent connected, grey off, amber running out; candy stripes in winter.
class TrafficBar extends StatelessWidget {
  const TrafficBar({super.key, required this.ratio, required this.color});

  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    if (p.winter) return CandyBar(ratio: ratio, color: color);
    return Container(
      height: 2.5,
      decoration: BoxDecoration(color: p.surfaceHighest, borderRadius: BorderRadius.circular(2)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: ratio.clamp(0, 1),
        child: AnimatedContainer(
          duration: motion(context, const Duration(milliseconds: 400)),
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
        ),
      ),
    );
  }
}

Color _barColor(BuildContext context, SubscriptionSummary s, bool connected) {
  final p = context.np;
  if (s.daysLow || s.ratio >= .9) return p.warning;
  return connected ? p.accent : NextPalette.barOff;
}

class _SingleCard extends ConsumerWidget {
  const _SingleCard({required this.sub});

  final Subscription sub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final connected = ref.watch(vpnStateProvider) == VpnState.connected;
    final updating = ref.watch(updatingProvider).contains(sub.id);
    final s = summarize(sub);
    final expire = sub.expire;
    final ending = expire != null && s.daysLow;
    return Capped(
      seed: seedOf(sub.id),
      child: Material(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => showSubCard(context, sub.id),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 6, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        sub.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ns(14, FontWeight.w700, p.text),
                      ),
                    ),
                    Semantics(
                      button: true,
                      label: 'Все подписки',
                      child: InkResponse(
                        radius: 22,
                        onTap: () => showSubsList(context),
                        child: SizedBox(
                          width: 36,
                          height: 40,
                          child: Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: p.text2),
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (updating)
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: p.text2),
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: TrafficBar(ratio: s.ratio, color: _barColor(context, s, connected)),
                ),
                const SizedBox(height: 10),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: s.traffic),
                      if (s.days != null) ...[
                        const TextSpan(text: ' · '),
                        TextSpan(
                          text: s.days,
                          style: s.daysLow ? TextStyle(color: p.warning, fontWeight: FontWeight.w700) : null,
                        ),
                      ],
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ns(11.5, FontWeight.w500, p.text2),
                ),
                if (ending) ...[
                  const SizedBox(height: 14),
                  Container(
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: p.warning.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.schedule_rounded, size: 18, color: p.warning),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            expire.isBefore(DateTime.now())
                                ? 'Подписка истекла — продлите её или обновите'
                                : 'Подписка закончится ${dayMonth(expire)}',
                            style: ns(12.5, FontWeight.w500, p.text, height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Two or more subscriptions: 304 dp cards side by side. A swipe only scrolls; a tap picks the
/// card's subscription (the tunnel switches to it), a tap on the picked one opens it.
class _Carousel extends ConsumerStatefulWidget {
  const _Carousel({required this.subs, required this.activeId});

  final List<Subscription> subs;
  final String activeId;

  @override
  ConsumerState<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends ConsumerState<_Carousel> {
  PageController? _pages;
  double _fraction = 0;
  final _page = ValueNotifier<double>(0);

  int get _activeIndex => math.max(0, widget.subs.indexWhere((s) => s.id == widget.activeId));

  @override
  void dispose() {
    _pages?.dispose();
    _page.dispose();
    super.dispose();
  }

  PageController _controller(double width) {
    final fraction = (304 + 12) / width;
    if (_pages == null || (fraction - _fraction).abs() > .001) {
      final page = _pages?.hasClients ?? false ? (_pages!.page ?? _activeIndex.toDouble()) : _activeIndex.toDouble();
      _pages?.dispose();
      _fraction = fraction;
      _pages = PageController(viewportFraction: fraction, initialPage: page.round())
        ..addListener(() => _page.value = _pages!.page ?? 0);
      _page.value = page.roundToDouble();
    }
    return _pages!;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final connected = ref.watch(vpnStateProvider) == VpnState.connected;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth - 20;
        final controller = _controller(width);
        return Column(
          children: [
            SizedBox(
              height: 92 + (p.winter ? 12 : 0),
              child: Padding(
                padding: const EdgeInsets.only(left: 20),
                child: PageView.builder(
                  controller: controller,
                  padEnds: false,
                  clipBehavior: Clip.none,
                  itemCount: widget.subs.length,
                  itemBuilder: (context, i) {
                    final s = widget.subs[i];
                    return Align(
                      alignment: Alignment.bottomLeft,
                      child: SizedBox(
                        width: 304,
                        height: 92,
                        child: _CarouselCard(sub: s, active: s.id == widget.activeId, connected: connected),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            ValueListenableBuilder<double>(
              valueListenable: _page,
              builder: (context, page, _) => Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < widget.subs.length; i++)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      height: 5,
                      width: 5 + 11 * (1 - (page - i).abs()).clamp(0.0, 1.0),
                      decoration: BoxDecoration(
                        color: Color.lerp(p.text3, p.accent, (1 - (page - i).abs()).clamp(0.0, 1.0)),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CarouselCard extends ConsumerWidget {
  const _CarouselCard({required this.sub, required this.active, required this.connected});

  final Subscription sub;
  final bool active;
  final bool connected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final s = summarize(sub);
    final line = [s.traffic, ?s.days, if (active) serversLabel(sub.servers.length)].join(' · ');
    return Capped(
      seed: seedOf(sub.id),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: active ? BorderSide(color: p.accent, width: 1.5) : BorderSide(color: p.divider),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: active ? () => showSubCard(context, sub.id) : () => activate(ref, sub),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 10, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SizedBox(
                  height: 30,
                  child: Row(
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(color: subscriptionColor(sub), shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          sub.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ns(14, FontWeight.w700, p.text),
                        ),
                      ),
                      if (active)
                        Semantics(
                          button: true,
                          label: 'Все подписки',
                          child: InkResponse(
                            radius: 20,
                            onTap: () => showSubsList(context),
                            child: SizedBox(
                              width: 32,
                              height: 30,
                              child: Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: p.text2),
                            ),
                          ),
                        ),
                      const Spacer(),
                      if (active) Icon(Icons.check_rounded, size: 18, color: p.accent),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: TrafficBar(
                    ratio: s.ratio,
                    color: active ? _barColor(context, s, connected) : NextPalette.barOff,
                  ),
                ),
                Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: ns(11.5, FontWeight.w500, p.text2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --- the button and the status ---

class _ConnectArea extends ConsumerWidget {
  const _ConnectArea({required this.sheet, required this.onOtherServer});

  final ValueListenable<double> sheet;
  final VoidCallback onOtherServer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final status = ref.watch(vpnStatusProvider).value ?? VpnStatus.disconnected;
    final ui = ref.watch(connectionProvider);
    final style = ref.watch(settingsProvider.select((s) => s.buttonStyle));
    final error = status.state == VpnState.disconnected ? (ui.error ?? status.error) : null;
    final busy = ui.picking || status.state == VpnState.connecting || status.state == VpnState.disconnecting;
    final state = switch (status.state) {
      VpnState.connected => OrbitButtonState.on,
      _ when busy => OrbitButtonState.busy,
      _ => OrbitButtonState.off,
    };
    final controller = ref.read(connectionProvider.notifier);
    final waitingVk = status.state == VpnState.connecting ? status.vk : null;

    final Widget label = switch (status.state) {
      VpnState.connected => const _Connected(key: ValueKey('on')),
      VpnState.connecting when status.vk == 'captcha' => _Status(
        key: const ValueKey('captcha'),
        title: 'ВК просит капчу',
        subtitle: 'Подтвердите, что вы не робот, — и подключение продолжится',
        color: p.warning,
        action: _VkButton(label: 'Пройти капчу', icon: Icons.verified_user_outlined),
      ),
      VpnState.connecting when status.vk == 'join' => _Status(
        key: const ValueKey('join'),
        title: 'Подтвердите вход в звонок',
        subtitle: 'ВК не пустил в звонок сам — откройте и нажмите «Присоединиться»',
        color: p.warning,
        action: _VkButton(label: 'Открыть звонок', icon: Icons.phone_rounded),
      ),
      VpnState.connecting => const _Status(key: ValueKey('connecting'), title: 'Подключение…'),
      VpnState.disconnecting => const _Status(key: ValueKey('disconnecting'), title: 'Отключение…'),
      _ when ui.picking => const _Status(
        key: ValueKey('picking'),
        title: 'Подбираю сервер…',
        subtitle: 'Проверяю пинг',
      ),
      _ when error != null => _ErrorStatus(key: ValueKey('failed:$error'), error: error, onOtherServer: onOtherServer),
      _ => const _Status(key: ValueKey('off'), title: 'Отключено', subtitle: 'Нажмите, чтобы подключиться'),
    };

    return LayoutBuilder(
      builder: (context, box) => ValueListenableBuilder<double>(
        valueListenable: sheet,
        builder: (context, h, _) {
          // the sheet at the speed takes 138 dp more: the button goes from 156 to 135 with it
          final t = ((h - _collapsed) / (_middle - _collapsed)).clamp(0.0, 1.0);
          final lift = (h.clamp(_collapsed, _middle) - _collapsed);
          final statusHeight = error != null || waitingVk != null ? 130.0 : 62.0;
          final room = box.maxHeight - lift - statusHeight;
          final want = 156 - 21 * t;
          // on a low screen the circle gets smaller, never the text
          final factor = p.winter ? WinterButton.heightFactor : 1.9;
          final size = math.max(84.0, math.min(want, (room + 30) / factor));
          final buttonBox = size * factor;
          // up under the card, as the design has it; in winter the garland hangs right below it
          final top = math.max(0.0, math.min((room - buttonBox + 30) / 2, p.winter ? 2.0 : 24.0));
          final onTap = ui.picking ? null : controller.toggle;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: top,
                left: 0,
                right: 0,
                child: Center(
                  child: RepaintBoundary(
                    child: p.winter
                        ? WinterButton(
                            state: state,
                            vk: waitingVk != null,
                            failed: error != null,
                            size: size,
                            onTap: onTap,
                          )
                        : PowerButton(style: style, state: state, size: size, onTap: onTap),
                  ),
                ),
              ),
              Positioned(
                top: top + buttonBox - 30,
                left: 0,
                right: 0,
                child: AnimatedSwitcher(duration: motion(context, const Duration(milliseconds: 250)), child: label),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _VkButton extends StatelessWidget {
  const _VkButton({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => NTonalButton(
    label: label,
    icon: icon,
    iconColor: context.np.warning,
    expand: true,
    color: context.np.surfaceHighest,
    onPressed: () => Native.openVkPrompt(),
  );
}

class _Status extends StatelessWidget {
  const _Status({super.key, required this.title, this.subtitle, this.color, this.action});

  final String title;
  final String? subtitle;
  final Color? color;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, textAlign: TextAlign.center, style: ns(16, FontWeight.w700, color ?? p.text)),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ns(13, FontWeight.w500, p.text2, height: 1.4),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}

class _ErrorStatus extends ConsumerWidget {
  const _ErrorStatus({super.key, required this.error, required this.onOtherServer});

  final String error;
  final VoidCallback onOtherServer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final help = explainError(error);
    final sub = ref.watch(activeSubscriptionProvider);
    final canRefresh = help.refresh && sub?.url != null;
    Widget pill(String label, VoidCallback onTap, {bool primary = false}) => SizedBox(
      height: 44,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: primary ? p.accent : p.surfaceHigh,
          foregroundColor: primary ? p.onAccent : p.text,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: const StadiumBorder(),
          textStyle: ns(14, FontWeight.w700, p.text),
        ),
        child: Text(label),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            help.known ? help.title : 'Не удалось подключиться',
            textAlign: TextAlign.center,
            style: ns(16, FontWeight.w700, p.danger),
          ),
          const SizedBox(height: 6),
          Text(
            help.known ? (help.hint ?? '') : help.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ns(12, FontWeight.w500, p.text2, height: 1.4),
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              pill('Повторить', () => ref.read(connectionProvider.notifier).connect(), primary: true),
              if (canRefresh)
                pill('Обновить подписку', () => refreshWithToast(context, ref, sub!))
              else
                pill('Другой сервер', onOtherServer),
            ],
          ),
        ],
      ),
    );
  }
}

class _Connected extends ConsumerWidget {
  const _Connected({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final since = ref.watch(vpnStatusProvider).value?.since;
    final now = ref.watch(_clockProvider).value ?? DateTime.now();
    final elapsed = since == null ? Duration.zero : now.difference(since);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Подключено', style: ns(16, FontWeight.w700, p.accent)),
        const SizedBox(height: 6),
        Text(formatElapsed(elapsed.isNegative ? Duration.zero : elapsed), style: nm(13, p.text2)),
      ],
    );
  }
}

// --- the sheet ---

class _Sheet extends ConsumerWidget {
  const _Sheet({
    required this.sub,
    required this.scroll,
    required this.height,
    required this.full,
    required this.bottomInset,
    required this.onOpen,
    required this.onChosen,
  });

  final Subscription sub;
  final ScrollController scroll;
  final ValueListenable<double> height;
  final double full;
  final double bottomInset;
  final VoidCallback onOpen;
  final VoidCallback onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final connected = ref.watch(vpnStateProvider) == VpnState.connected;
    return Capped(
      seed: 77,
      child: Material(
        color: p.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: ValueListenableBuilder<double>(
          valueListenable: height,
          builder: (context, h, _) {
            final rest = connected ? _middle : _collapsed;
            final open = ((h - rest) / math.max(1, full - rest)).clamp(0.0, 1.0);
            final speed = connected ? ((h - _collapsed) / (_middle - _collapsed)).clamp(0.0, 1.0) : 0.0;
            final expanded = open > .35;
            return CustomScrollView(
              controller: scroll,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                  sliver: SliverToBoxAdapter(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: expanded ? onChosen : onOpen,
                      child: const SizedBox(
                        height: 14,
                        child: Align(alignment: Alignment.topCenter, child: NHandle()),
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverToBoxAdapter(
                    child: AnimatedSwitcher(
                      duration: motion(context, const Duration(milliseconds: 200)),
                      child: expanded
                          ? ServersHeader(key: const ValueKey('list'), sub: sub)
                          : _Compact(key: const ValueKey('compact'), sub: sub, speed: speed, onOpen: onOpen),
                    ),
                  ),
                ),
                if (expanded)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + bottomInset),
                    sliver: SliverToBoxAdapter(
                      child: ServerList(sub: sub, onChosen: onChosen),
                    ),
                  )
                else
                  SliverToBoxAdapter(child: SizedBox(height: full)),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The sheet at rest: the server in use, the speed when raised to it, «Потяните вверх».
class _Compact extends ConsumerWidget {
  const _Compact({super.key, required this.sub, required this.speed, required this.onOpen});

  final Subscription sub;

  /// How far the speed panel is open, 0..1.
  final double speed;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final current = ref.watch(currentServerProvider);
    final status = ref.watch(vpnStatusProvider).value ?? VpnStatus.disconnected;
    final ui = ref.watch(connectionProvider);
    final connected = status.state == VpnState.connected;
    final failed = status.state == VpnState.disconnected && (ui.error ?? status.error) != null;
    final name = current.name;
    final server = name == null ? null : sub.servers.where((s) => s.name == name).firstOrNull;
    final delay = name == null ? null : ref.watch(pingsProvider).shown(sub.id, name);
    final auto = name == null || ui.picking;

    final String title;
    final String subtitle;
    if (auto) {
      title = 'Авто';
      subtitle = 'Лучший по пингу';
    } else {
      title = current.auto && connected ? 'Авто · ${displayNameOf(name)}' : displayNameOf(name);
      subtitle = server == null ? '' : (server.isQwdtt ? qwdttLine(server) : server.protocol);
    }

    final Widget trailing;
    if (server?.isQwdtt ?? false) {
      trailing = Text('через ВК', style: ns(12, FontWeight.w500, p.text2));
    } else if (failed && !auto) {
      trailing = Text('—', style: nm(13, p.danger));
    } else if (delay != null && !auto) {
      trailing = Text(
        delay < 0 || delay > 65000 ? '—' : '$delay мс',
        style: nm(12, delay < 0 || delay > 65000 ? p.danger : (connected ? p.accent : p.text2)),
      );
    } else {
      trailing = const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                if (auto) const BadgeSquare(icon: Icons.bolt_rounded) else serverBadge(server),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ns(14, FontWeight.w700, p.text)),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ns(11.5, FontWeight.w500, p.text2),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                trailing,
                Opacity(
                  opacity: 1 - speed,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(Icons.keyboard_arrow_up_rounded, size: 20, color: p.text2),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (speed > 0)
          ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: speed,
              child: Opacity(opacity: speed, child: const SpeedPanel()),
            ),
          ),
        const SizedBox(height: 12),
        Text('Потяните вверх — все серверы', textAlign: TextAlign.center, style: ns(12, FontWeight.w500, p.text2)),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// «загрузка» and «отдача» now, and the last minute of both as a chart: a new point each second,
/// the chart sliding left. In winter, a snowy ridge for the download and hills for the upload.
class SpeedPanel extends ConsumerStatefulWidget {
  const SpeedPanel({super.key});

  @override
  ConsumerState<SpeedPanel> createState() => _SpeedPanelState();
}

class _SpeedPanelState extends ConsumerState<SpeedPanel> with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(vsync: this, duration: const Duration(seconds: 1));

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    ref.listen(speedProvider, (_, _) {
      if (!reduceMotion(context)) _slide.forward(from: 0);
    });
    final speed = ref.watch(speedProvider);
    final (down, downUnit) = speedParts(speed.downNow);
    final (up, upUnit) = speedParts(speed.upNow);
    Widget figure(String caption, String value, String unit) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(caption, style: ns(12, FontWeight.w500, p.text2)),
        const SizedBox(height: 2),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: value),
              TextSpan(text: ' $unit', style: nm(13, p.text2)),
            ],
          ),
          style: nm(22, p.text),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: figure('загрузка', down, downUnit)),
              const SizedBox(width: 10),
              Expanded(child: figure('отдача', up, upUnit)),
            ],
          ),
          const SizedBox(height: 14),
          Semantics(
            label: 'Скорость загрузки и отдачи за последнюю минуту',
            child: SizedBox(
              height: 64,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _slide,
                  builder: (context, _) => CustomPaint(
                    size: Size.infinite,
                    painter: p.winter
                        ? MountainChart(down: speed.down, up: speed.up, shift: _slide.value)
                        : _SpeedChart(
                            down: speed.down,
                            up: speed.up,
                            shift: _slide.value,
                            accent: p.accent,
                            second: p.text2,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Points of [values] over [size]: the newest at the right edge, [shift] of a step still to slide.
/// [max] is the value at the top, shared by both lines.
List<Offset> chartPoints(List<double> values, Size size, double top, double shift, double max) {
  const n = SpeedState.window;
  final step = size.width / (n - 2);
  final scale = max <= 0 ? 0.0 : 1 / max;
  return [
    for (var i = 0; i < values.length; i++)
      Offset(
        size.width - (values.length - 1 - i) * step + (1 - shift) * step,
        size.height - 2 - (size.height - 2 - top) * (values[i] * scale),
      ),
  ];
}

class _SpeedChart extends CustomPainter {
  _SpeedChart({required this.down, required this.up, required this.shift, required this.accent, required this.second});

  final List<double> down;
  final List<double> up;
  final double shift;
  final Color accent;
  final Color second;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final max = [...down, ...up].fold<double>(0, math.max);
    final d = chartPoints(down, size, 10, shift, max);
    final u = chartPoints(up, size, 10, shift, max);
    if (d.length >= 2) {
      final line = Path()..addPolygon(d, false);
      final fill = Path()
        ..moveTo(d.first.dx, size.height)
        ..addPolygon(d, false)
        ..lineTo(d.last.dx, size.height)
        ..close();
      canvas.drawPath(fill, Paint()..color = accent.withValues(alpha: .14));
      canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = accent,
      );
    }
    if (u.length >= 2) {
      canvas.drawPath(
        Path()..addPolygon(u, false),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = second,
      );
    }
  }

  @override
  bool shouldRepaint(_SpeedChart old) =>
      old.shift != shift || old.down != down || old.up != up || old.accent != accent || old.second != second;
}
