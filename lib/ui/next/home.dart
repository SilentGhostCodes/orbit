import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/settings.dart';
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
/// rests at the bottom (121 dp), at the speed (262 dp, connected only) or almost full.

/// Once a second for the connection timer, and only while Orbit is on screen.
final _clockProvider = StreamProvider.autoDispose<DateTime>(
  (ref) => ref.watch(appVisibleProvider)
      ? Stream.periodic(const Duration(seconds: 1), (_) => DateTime.now())
      : const Stream<DateTime>.empty(),
);

/// What the raised sheet leaves uncovered on top.
const _topGap = 40.0;

/// Where the design's screen starts: its header has 20 dp above it. A status bar taller than 12 dp
/// pushes the whole screen down.
double _screenTop(BuildContext context) => math.max(20.0, MediaQuery.viewPaddingOf(context).top + 8);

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
        // the sheet counts in shares of the screen: the keyboard must not shrink it under the
        // search field, the server list makes room for it instead
        resizeToAvoidBottomInset: false,
        body: !hasSubs || sub == null ? const _FirstRun() : _Home(sub: sub),
      ),
    );
  }
}

// --- the header ---

class _Header extends StatelessWidget {
  const _Header({this.add = true});

  /// The plus; not on the first run, where the whole screen is about adding.
  final bool add;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Padding(
      padding: EdgeInsets.fromLTRB(p.winter ? 18 : 20, 0, 10, 0),
      child: Row(
        children: [
          if (p.winter) const SantaLogo() else OrbitLogo(size: 16, color: p.accent),
          SizedBox(width: p.winter ? 7 : 8),
          Expanded(child: Text('Orbit', style: ns(16, FontWeight.w700, p.text))),
          if (add) ...[
            NIconButton(
              icon: Icons.add_rounded,
              size: 26,
              label: 'Добавить подписку',
              onPressed: () => showNextAddSheet(context),
            ),
            const SizedBox(width: 8),
          ],
          NIconButton(
            icon: Icons.tune_rounded,
            size: 23,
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
    final winter = p.winter;
    return Stack(
      children: [
        if (winter) const Positioned.fill(child: WinterSky()),
        if (winter) Positioned(left: 0, right: 0, top: _screenTop(context) + 42, child: const UnlitGarland()),
        LayoutBuilder(
          builder: (context, box) {
            final inset = MediaQuery.viewPaddingOf(context).bottom;
            final small = box.maxHeight < 700;
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: _screenTop(context)),
                      child: Column(
                        children: [
                          const _Header(add: false),
                          SizedBox(height: small ? 24 : (winter ? 44 : 56)),
                          SizedBox(
                            height: small ? 150 : (winter ? 248 : 220),
                            child: winter
                                ? const SnowGlobe()
                                : AspectRatio(aspectRatio: 1, child: CustomPaint(painter: _FirstArt(p.accent))),
                          ),
                          SizedBox(height: winter ? 16 : 22),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            child: Column(
                              children: [
                                Text(
                                  'Добавьте первую подписку',
                                  textAlign: TextAlign.center,
                                  style: ns(24, FontWeight.w800, p.text, spacing: -.24, height: 1.2),
                                ),
                                SizedBox(height: winter ? 16 : 22),
                                Text(
                                  'Ссылка от вашего VPN-сервиса: обычная, Happ, INCY или qWDTT. Orbit сам поймёт формат.',
                                  textAlign: TextAlign.center,
                                  style: ns(14, FontWeight.w400, p.text2, height: 1.5),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 24, 20, math.max(28, inset + 12)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (clip != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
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
                                  filled: true,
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
                                  filled: true,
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
            );
          },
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

  /// The sheet's height in dp.
  final _height = ValueNotifier<double>(0);

  /// The same, stopping at the speed: what the button and the winter land move with. Past it
  /// they are under the sheet and need not move, or be laid out, at all.
  final _low = ValueNotifier<double>(0);

  /// Above the speed: the server list is out, the back button closes it.
  final _raised = ValueNotifier<bool>(false);

  ScrollController? _scroll;
  double _screen = 0;

  /// The sheet's stops, in dp.
  double _rest = 0;
  double _speed = 0;

  /// The middle stop as the sheet wants it. The same list while nothing changes: a new one makes
  /// the sheet snap again on every rebuild.
  List<double> _snaps = const [];

  @override
  void initState() {
    super.initState();
    _height.addListener(_follow);
  }

  @override
  void dispose() {
    _height.dispose();
    _low.dispose();
    _raised.dispose();
    super.dispose();
    // after the sheet has let go of it
    _sheet.dispose();
  }

  void _follow() {
    _low.value = _height.value.clamp(_rest, _speed);
    _raised.value = _height.value > _speed + 24;
  }

  double get _full => _screen - _topGap;

  Future<void> _to(double dp) async {
    if (!mounted || !_sheet.isAttached || _screen <= 0) return;
    final size = (dp / _screen).clamp(0.0, 1.0);
    if (reduceMotion(context)) {
      _sheet.jumpTo(size);
      return;
    }
    await _sheet.animateTo(size, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
  }

  void _open() => _to(_full);

  void _collapse() {
    FocusManager.instance.primaryFocus?.unfocus();
    // the list back at its top, or the closed sheet would show its middle
    final scroll = _scroll;
    if (scroll != null && scroll.hasClients && scroll.offset > 0) scroll.jumpTo(0);
    _to(_rest);
  }

  /// The stops for this screen; true when they changed.
  void _measure(BuildContext context, double height, {required bool connected}) {
    final rest = _Compact.height(context);
    final speed = rest + SpeedPanel.height(context);
    if (height != _screen || rest != _rest || speed != _speed) {
      _screen = height;
      _rest = rest;
      _speed = speed;
      // the sheet keeps its share of the screen, not its height
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _height.value = _sheet.isAttached ? _sheet.size * _screen : _rest;
        _follow();
      });
    }
    final snaps = connected && _speed < _full ? [_speed / _screen] : const <double>[];
    if (!listEquals(snaps, _snaps)) _snaps = snaps;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final sub = widget.sub;
    final connected = ref.watch(vpnStateProvider) == VpnState.connected;
    ref.listen(serversRequestProvider, (_, _) => WidgetsBinding.instance.addPostFrameCallback((_) => _open()));
    // the speed stop goes with the connection: disconnected, the sheet drops back to the bottom
    ref.listen(vpnStateProvider, (_, now) {
      if (now == VpnState.connected || _raised.value || _height.value <= _rest + 4) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _to(_rest));
    });

    return ValueListenableBuilder<bool>(
      valueListenable: _raised,
      builder: (context, raised, child) => PopScope(
        canPop: !raised,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _collapse();
        },
        child: child!,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final top = _screenTop(context);
          _measure(context, box.maxHeight, connected: connected);
          if (_height.value == 0) {
            // the first layout, before anything listens
            _height.value = _rest;
            _low.value = _rest;
          }
          return Stack(
            children: [
              if (p.winter)
                Positioned.fill(
                  child: WinterBackdrop(connected: connected, sheet: _low, top: top - 20),
                ),
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.only(top: top),
                  child: Column(
                    children: [
                      const _Header(),
                      SizedBox(height: p.winter ? 14 : 10),
                      _SubscriptionsStrip(active: sub),
                      Expanded(
                        child: _ConnectArea(sheet: _low, rest: _rest, speed: _speed, onOtherServer: _open),
                      ),
                    ],
                  ),
                ),
              ),
              // the screen dims as the sheet rises over it
              Positioned.fill(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _raised,
                  builder: (context, raised, child) => IgnorePointer(ignoring: !raised, child: child),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _collapse,
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _DimPainter(_height, p.scrim, from: _speed, to: _full),
                    ),
                  ),
                ),
              ),
              NotificationListener<DraggableScrollableNotification>(
                onNotification: (n) {
                  _height.value = n.extent * _screen;
                  return false;
                },
                // One sheet for the whole life of the screen: a new one on every connect would take
                // the controller away from the old one, and it would never move again.
                child: DraggableScrollableSheet(
                  controller: _sheet,
                  initialChildSize: _rest / _screen,
                  minChildSize: _rest / _screen,
                  maxChildSize: _full / _screen,
                  snap: true,
                  snapSizes: _snaps,
                  snapAnimationDuration: reduceMotion(context)
                      ? const Duration(milliseconds: 1)
                      : const Duration(milliseconds: 300),
                  builder: (context, scroll) {
                    _scroll = scroll;
                    return _Sheet(
                      sub: sub,
                      scroll: scroll,
                      height: _height,
                      rest: _rest,
                      speed: _speed,
                      full: _full,
                      onOpen: _open,
                      onClose: _collapse,
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The dark over the screen under the raised sheet, following [height] without rebuilding.
class _DimPainter extends CustomPainter {
  _DimPainter(this.height, this.color, {required this.from, required this.to}) : super(repaint: height);

  final ValueListenable<double> height;
  final Color color;
  final double from;
  final double to;

  @override
  void paint(Canvas canvas, Size size) {
    final t = to <= from ? 0.0 : ((height.value - from) / (to - from)).clamp(0.0, 1.0);
    if (t > 0) canvas.drawRect(Offset.zero & size, Paint()..color = color.withValues(alpha: color.a * t));
  }

  @override
  bool shouldRepaint(_DimPainter old) => old.height != height || old.color != color || old.from != from || old.to != to;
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
  return connected ? p.accent : _barOff(p);
}

Color _barOff(NextPalette p) => p.winter ? candyOff : NextPalette.barOff;

/// The winter card lets the sky through a little.
Color _cardColor(NextPalette p) => p.winter ? p.surface.withValues(alpha: .9) : p.surface;

/// «Основная ⌄»: the name with the arrow that opens the list of subscriptions.
class _CardName extends StatelessWidget {
  const _CardName({required this.name, required this.padding, this.dot, this.onTap});

  final String name;
  final EdgeInsets padding;
  final Color? dot;

  /// The list; without it there is no arrow, the tap goes to the card.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final row = Padding(
      padding: padding,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ns(14, FontWeight.w700, p.text)),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: p.text2),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      label: 'Все подписки',
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row),
    );
  }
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
      kind: CapKind.card,
      child: Material(
        color: _cardColor(p),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => showSubCard(context, sub.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _CardName(
                        name: sub.name,
                        padding: EdgeInsets.fromLTRB(16, p.winter ? 22 : 14, 16, 10),
                        onTap: () => showSubsList(context),
                      ),
                    ),
                  ),
                  if (updating)
                    Padding(
                      padding: EdgeInsets.only(right: 16, top: p.winter ? 12 : 4),
                      child: SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: p.text2),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TrafficBar(ratio: s.ratio, color: _barColor(context, s, connected)),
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
                      style: ns(11.5, FontWeight.w400, p.text2),
                    ),
                    if (ending) ...[
                      const SizedBox(height: 14),
                      Container(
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
                                style: ns(12.5, FontWeight.w400, p.text, height: 1.35),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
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
  static const _step = 304.0 + 12;

  late final ScrollController _scroll = ScrollController(initialScrollOffset: _activeIndex * _step);

  int get _activeIndex => math.max(0, widget.subs.indexWhere((s) => s.id == widget.activeId));

  @override
  void didUpdateWidget(_Carousel old) {
    super.didUpdateWidget(old);
    if (old.activeId == widget.activeId && old.subs.length == widget.subs.length) return;
    // another subscription picked, here or in the list: its card comes into view
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final to = math.min(_activeIndex * _step, _scroll.position.maxScrollExtent);
      if ((to - _scroll.offset).abs() < 1) return;
      if (reduceMotion(context)) {
        _scroll.jumpTo(to);
      } else {
        _scroll.animateTo(to, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final connected = ref.watch(vpnStateProvider) == VpnState.connected;
    // taller only when the text is made larger
    final height = math.max(
      p.winter ? 101.0 : 92.0,
      (p.winter ? 60 : 52) + lineOf(context, 14) + lineOf(context, 11.5),
    );
    return Column(
      children: [
        SizedBox(
          height: height,
          child: ListView.separated(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            clipBehavior: Clip.none,
            physics: const _CardPhysics(_step),
            itemCount: widget.subs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final s = widget.subs[i];
              return SizedBox(
                width: 304,
                child: _CarouselCard(sub: s, active: s.id == widget.activeId, connected: connected),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        ListenableBuilder(
          listenable: _scroll,
          builder: (context, _) {
            final n = widget.subs.length;
            final at = _scroll.hasClients && _scroll.position.hasContentDimensions
                ? cardAt(_scroll.offset, n, _step, _scroll.position.maxScrollExtent)
                : _activeIndex;
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < n; i++)
                  AnimatedContainer(
                    duration: motion(context, const Duration(milliseconds: 200)),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    height: 5,
                    width: i == at ? 16 : 5,
                    decoration: BoxDecoration(
                      color: i == at ? p.accent : p.text3,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// The card in front at a scroll [offset]: each has a stop every [step], the last ones stop where
/// the row ends ([max]).
int cardAt(double offset, int count, double step, double max) {
  if (max > 0 && offset >= max - 1) return count - 1;
  return (offset / step).round().clamp(0, count - 1);
}

/// A swipe ends with a card at the left edge.
class _CardPhysics extends ScrollPhysics {
  const _CardPhysics(this.step, {super.parent});

  final double step;

  @override
  _CardPhysics applyTo(ScrollPhysics? ancestor) => _CardPhysics(step, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if (position.outOfRange) return super.createBallisticSimulation(position, velocity);
    final tolerance = toleranceFor(position);
    var card = position.pixels / step;
    if (velocity.abs() > tolerance.velocity) card += velocity > 0 ? .5 : -.5;
    final target = math.min(card.roundToDouble() * step, position.maxScrollExtent).clamp(0.0, double.infinity);
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(spring, position.pixels, target, velocity, tolerance: tolerance);
  }

  @override
  bool get allowImplicitScrolling => false;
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
    final low = s.daysLow && s.days != null;
    return Capped(
      kind: CapKind.slide,
      child: Material(
        color: _cardColor(p),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: active ? BorderSide(color: p.accent, width: 1.5) : BorderSide(color: p.divider),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: active ? () => showSubCard(context, sub.id) : () => activate(ref, sub),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _CardName(
                        name: sub.name,
                        dot: subscriptionColor(sub),
                        padding: EdgeInsets.fromLTRB(16, p.winter ? 22 : 14, 12, 8),
                        onTap: active ? () => showSubsList(context) : null,
                      ),
                    ),
                  ),
                  if (active)
                    Padding(
                      padding: EdgeInsets.only(right: 16, top: p.winter ? 14 : 6),
                      child: Icon(Icons.check_rounded, size: 18, color: p.accent),
                    ),
                ],
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TrafficBar(ratio: s.ratio, color: active ? _barColor(context, s, connected) : _barOff(p)),
                      SizedBox(height: p.winter ? 8 : 12),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: s.traffic),
                            if (s.days != null) ...[
                              const TextSpan(text: ' · '),
                              TextSpan(
                                text: s.days,
                                style: low ? TextStyle(color: p.warning, fontWeight: FontWeight.w700) : null,
                              ),
                            ],
                            if (active) TextSpan(text: ' · ${serversLabel(sub.servers.length)}'),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ns(11.5, FontWeight.w400, p.text2),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- the button and the status ---

class _ConnectArea extends ConsumerWidget {
  const _ConnectArea({required this.sheet, required this.rest, required this.speed, required this.onOtherServer});

  /// The sheet's height between its two lower stops, [rest] and [speed].
  final ValueListenable<double> sheet;
  final double rest;
  final double speed;
  final VoidCallback onOtherServer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final status = ref.watch(vpnStatusProvider).value ?? VpnStatus.disconnected;
    final ui = ref.watch(connectionProvider);
    final style = ref.watch(settingsProvider.select((s) => s.buttonStyle));
    final many = ref.watch(subscriptionsProvider.select((s) => s.length > 1));
    final error = status.state == VpnState.disconnected && !ui.picking ? (ui.error ?? status.error) : null;
    final busy = ui.picking || status.state == VpnState.connecting || status.state == VpnState.disconnecting;
    final state = switch (status.state) {
      VpnState.connected => OrbitButtonState.on,
      _ when busy => OrbitButtonState.busy,
      _ => OrbitButtonState.off,
    };
    final controller = ref.read(connectionProvider.notifier);
    final waitingVk = status.state == VpnState.connecting && (status.vk == 'captcha' || status.vk == 'join');

    final Widget label = switch (status.state) {
      VpnState.connected => const _Connected(key: ValueKey('on')),
      VpnState.connecting when status.vk == 'captcha' => _Status(
        key: const ValueKey('captcha'),
        title: 'ВК просит капчу',
        subtitle: 'Подтвердите, что вы не робот, — и подключение продолжится',
        color: p.warning,
        action: const _VkButton(label: 'Пройти капчу', icon: Icons.verified_user_outlined),
      ),
      VpnState.connecting when status.vk == 'join' => _Status(
        key: const ValueKey('join'),
        title: 'Подтвердите вход в звонок',
        subtitle: 'ВК не пустил в звонок сам — откройте и нажмите «Присоединиться»',
        color: p.warning,
        action: const _VkButton(label: 'Открыть звонок', icon: Icons.phone_outlined),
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
    final onTap = ui.picking ? null : controller.toggle;
    final tall = error != null || waitingVk;
    // the status under the button: a title and a line, or also two lines and buttons
    final statusHeight = tall
        ? lineOf(context, 17) + 2 * lineOf(context, 13) + 6 + 20 + 48
        : lineOf(context, 17) + lineOf(context, 13) + 6;

    return LayoutBuilder(
      builder: (context, box) => ValueListenableBuilder<double>(
        valueListenable: sheet,
        builder: (context, h, _) {
          // up at the speed the button is a little smaller and higher
          final t = speed <= rest ? 0.0 : ((h - rest) / (speed - rest)).clamp(0.0, 1.0);
          final room = box.maxHeight - h;
          return p.winter
              ? _winter(
                  context,
                  t,
                  room,
                  statusHeight,
                  box.maxHeight,
                  many,
                  state,
                  waitingVk,
                  error != null,
                  onTap,
                  label,
                )
              : _modern(context, t, room, statusHeight, box.maxHeight, style, state, onTap, label);
        },
      ),
    );
  }

  /// The design: the button 156 across with its middle at 349 (135 and 305 at the speed), the
  /// status 127 under the middle. Where that does not fit, everything moves closer, then shrinks.
  Widget _modern(
    BuildContext context,
    double t,
    double room,
    double statusHeight,
    double height,
    PowerButtonStyle style,
    OrbitButtonState state,
    VoidCallback? onTap,
    Widget label,
  ) {
    final top = _screenTop(context) - 20; // the design's zero
    final areaTop = MediaQuery.sizeOf(context).height - height;
    final scale = 1 - .1346 * t;
    const gap = 21.0;
    final fit = ((room - 8 - gap - statusHeight - 10) / 212).clamp(.4, 1.0);
    final k = math.min(scale, fit);
    final ring = 106 * k;
    final want = top + 349 - 44 * t - areaTop;
    final low = ring + 4;
    final center = math.max(low, math.min(want, room - 10 - statusHeight - gap - ring));
    final size = 156 * k;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          top: center - size * .95,
          left: 0,
          right: 0,
          child: Center(
            child: RepaintBoundary(
              child: PowerButton(style: style, state: state, size: size, onTap: onTap),
            ),
          ),
        ),
        _label(context, center + ring + gap, label),
      ],
    );
  }

  /// The design: the garland right under the card, its middle 72 lower, the ball (73 across its
  /// half) 104 under that and the status 25 below the ball; 61 at the speed.
  Widget _winter(
    BuildContext context,
    double t,
    double room,
    double statusHeight,
    double height,
    bool many,
    OrbitButtonState state,
    bool vk,
    bool failed,
    VoidCallback? onTap,
    Widget label,
  ) {
    final edge = many ? -10.0 : 5.0 - 2 * t;
    final gap = vk || failed ? 19.0 : (24.0 - 3 * t);
    // a taller card over the garland: a smaller ball, so the land stays in sight
    final natural = (1 - (555 - (height - rest)) / 520).clamp(.8, 1.0);
    final scale = natural * (1 - .164 * t);
    // at the speed the land comes up with the sheet: the status stays above the house's roof
    final fit = ((room - edge - 31 - gap - statusHeight - 6 - 92 * t) / (72 + 146)).clamp(.42, 1.0);
    final k = math.min(scale, fit);
    final middle = edge + 72 * k;
    final radius = 73 * k;
    final center = middle + 31 * k + radius;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: WinterButton(
            state: state,
            vk: vk,
            failed: failed,
            spot: GarlandSpot(edge: edge, middle: middle, center: center, radius: radius),
            onTap: onTap,
          ),
        ),
        _label(context, center + radius + gap, label),
      ],
    );
  }

  Widget _label(BuildContext context, double top, Widget label) => Positioned(
    top: top,
    left: 0,
    right: 0,
    child: AnimatedSwitcher(
      duration: motion(context, const Duration(milliseconds: 250)),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [
          // on its way out the old status takes no room and no taps
          for (final w in previous) Positioned(top: 0, left: 0, right: 0, child: IgnorePointer(child: w)),
          ?current,
        ],
      ),
      child: label,
    ),
  );
}

/// In winter the status has the dark sky behind it kept dark where the snow or the trees come close.
TextStyle _onSky(NextPalette p, TextStyle style) => p.winter
    ? style.copyWith(
        shadows: const [
          Shadow(color: Color(0xFF15244A), blurRadius: 5),
          Shadow(color: Color(0xFF15244A), blurRadius: 5),
        ],
      )
    : style;

class _VkButton extends StatelessWidget {
  const _VkButton({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => NTonalButton(
    label: label,
    icon: icon,
    iconColor: context.np.warning,
    expand: false,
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
          Text(
            title,
            textAlign: TextAlign.center,
            style: _onSky(p, ns(p.winter ? 17 : 16, FontWeight.w700, color ?? p.text)),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              // two even lines, not one long and a word
              constraints: BoxConstraints(maxWidth: action == null ? double.infinity : 260),
              child: Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: _onSky(p, ns(13, FontWeight.w400, p.text2, height: action == null ? null : 1.4)),
              ),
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
    Widget pill(String label, VoidCallback onTap, {bool primary = false}) => Material(
      color: primary ? p.accent : p.surfaceHigh,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(label, style: ns(14, FontWeight.w700, primary ? p.onAccent : p.text)),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Не удалось подключиться',
            textAlign: TextAlign.center,
            style: _onSky(p, ns(p.winter ? 17 : 16, FontWeight.w700, p.danger)),
          ),
          const SizedBox(height: 6),
          // the title says what happened; the whole explanation is in the logs
          Text(
            canRefresh ? '${help.title}. Обновите подписку' : help.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _onSky(p, ns(p.winter ? 13 : 12, FontWeight.w400, p.text2, height: 1.4)),
          ),
          SizedBox(height: p.winter ? 14 : 20),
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
        Text('Подключено', style: _onSky(p, ns(p.winter ? 17 : 16, FontWeight.w700, p.accent))),
        const SizedBox(height: 6),
        Text(
          formatElapsed(elapsed.isNegative ? Duration.zero : elapsed),
          style: _onSky(p, nm(13, p.winter ? const Color(0xFFC9D6EE) : p.text2)),
        ),
      ],
    );
  }
}

// --- the sheet ---

class _Sheet extends ConsumerStatefulWidget {
  const _Sheet({
    required this.sub,
    required this.scroll,
    required this.height,
    required this.rest,
    required this.speed,
    required this.full,
    required this.onOpen,
    required this.onClose,
  });

  final Subscription sub;
  final ScrollController scroll;
  final ValueListenable<double> height;
  final double rest;
  final double speed;
  final double full;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  ConsumerState<_Sheet> createState() => _SheetState();
}

class _SheetState extends ConsumerState<_Sheet> {
  /// The list instead of the server in use.
  bool _expanded = false;

  /// How far the speed panel is open, 0..1.
  final _speed = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    widget.height.addListener(_follow);
  }

  @override
  void didUpdateWidget(_Sheet old) {
    super.didUpdateWidget(old);
    if (old.height != widget.height) {
      old.height.removeListener(_follow);
      widget.height.addListener(_follow);
    }
  }

  @override
  void dispose() {
    widget.height.removeListener(_follow);
    _speed.dispose();
    super.dispose();
  }

  /// The sheet moves many times a second; only crossing a stop builds anything here.
  void _follow() {
    final h = widget.height.value;
    _speed.value = widget.speed <= widget.rest ? 0 : ((h - widget.rest) / (widget.speed - widget.rest)).clamp(0.0, 1.0);
    final from = ref.read(vpnStateProvider) == VpnState.connected ? widget.speed : widget.rest;
    final expanded = h > from + (widget.full - from) * .35;
    if (expanded == _expanded || !mounted) return;
    setState(() => _expanded = expanded);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final sub = widget.sub;
    final connected = ref.watch(vpnStateProvider) == VpnState.connected;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Capped(
      kind: CapKind.bottom,
      handle: true,
      child: Material(
        color: p.surface,
        borderRadius: p.winter ? BorderRadius.zero : const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: CustomScrollView(
          controller: widget.scroll,
          // the sheet itself is what is dragged while everything fits
          physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
          slivers: [
            SliverToBoxAdapter(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _expanded ? widget.onClose : widget.onOpen,
                child: SizedBox(
                  height: p.winter ? 30 : 28,
                  child: p.winter ? null : const Padding(padding: EdgeInsets.only(top: 10), child: NHandle()),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(
                child: AnimatedSwitcher(
                  duration: motion(context, const Duration(milliseconds: 200)),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      for (final w in previous) Positioned(top: 0, left: 0, right: 0, child: IgnorePointer(child: w)),
                      ?current,
                    ],
                  ),
                  child: _expanded
                      ? ServersHeader(key: const ValueKey('list'), sub: sub)
                      : _Compact(
                          key: const ValueKey('compact'),
                          sub: sub,
                          speed: _speed,
                          connected: connected,
                          onOpen: widget.onOpen,
                        ),
                ),
              ),
            ),
            if (_expanded) ...[
              ServerSliver(sub: sub, onChosen: widget.onClose),
              SliverToBoxAdapter(child: SizedBox(height: 24 + math.max(bottom, keyboard))),
            ],
          ],
        ),
      ),
    );
  }
}

/// The sheet at rest: the server in use, the speed when raised to it, «Потяните вверх».
class _Compact extends ConsumerWidget {
  const _Compact({super.key, required this.sub, required this.speed, required this.connected, required this.onOpen});

  final Subscription sub;
  final ValueListenable<double> speed;
  final bool connected;
  final VoidCallback onOpen;

  static double _bottom(BuildContext context) =>
      math.max(context.np.winter ? 22.0 : 26.0, MediaQuery.viewPaddingOf(context).bottom + 10);

  static double _row(BuildContext context) => math.max(20.0, lineOf(context, 14) + 2 + lineOf(context, 11.5));

  /// The whole sheet at rest, 121 as designed; more with larger text or a navigation bar.
  static double height(BuildContext context) =>
      ((context.np.winter ? 30 : 28) + _row(context) + 14 + lineOf(context, 12) + _bottom(context)).ceilToDouble();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final current = ref.watch(currentServerProvider);
    final status = ref.watch(vpnStatusProvider).value ?? VpnStatus.disconnected;
    final ui = ref.watch(connectionProvider);
    final failed = status.state == VpnState.disconnected && (ui.error ?? status.error) != null;
    final name = current.name;
    final server = name == null ? null : sub.servers.where((s) => s.name == name).firstOrNull;
    final delay = name == null ? null : ref.watch(pingsProvider.select((x) => x.shown(sub.id, name)));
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

    final dead = delay != null && (delay < 0 || delay > 65000);
    final Widget? trailing;
    if (server?.isQwdtt ?? false) {
      trailing = Text('через ВК', style: ns(12, FontWeight.w400, p.text2));
    } else if (!auto && (failed || dead)) {
      trailing = Text('—', style: nm(13, p.danger));
    } else if (!auto && delay != null) {
      trailing = Text('$delay мс', style: nm(12, connected ? p.accent : p.text2));
    } else {
      trailing = null;
    }

    final arrow = Icon(Icons.keyboard_arrow_up_rounded, size: 20, color: p.text2);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onOpen,
      child: Semantics(
        button: true,
        label: 'Все серверы',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _row(context),
              child: Row(
                children: [
                  if (auto) const BadgeSquare(icon: Icons.bolt_rounded) else serverBadge(server),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: subtitle.isEmpty ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ns(14, FontWeight.w700, p.text),
                        ),
                        if (subtitle.isNotEmpty)
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ns(11.5, FontWeight.w400, p.text2),
                          ),
                      ],
                    ),
                  ),
                  if (trailing != null) ...[const SizedBox(width: 12), trailing],
                  // the arrow goes as the speed opens
                  ValueListenableBuilder<double>(
                    valueListenable: speed,
                    builder: (context, t, _) {
                      final shown = connected ? 1 - t : 1.0;
                      return SizedBox(
                        width: 32 * shown,
                        child: ClipRect(
                          child: Opacity(
                            opacity: shown,
                            child: OverflowBox(
                              maxWidth: 32,
                              minWidth: 32,
                              alignment: Alignment.centerRight,
                              child: arrow,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            if (connected) _SpeedReveal(open: speed),
            const SizedBox(height: 14),
            Text(
              'Потяните вверх — все серверы',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ns(12, FontWeight.w400, p.text2),
            ),
            SizedBox(height: _bottom(context)),
          ],
        ),
      ),
    );
  }
}

/// The speed panel opening with the sheet; not there at all (so nothing polls) while it is closed.
class _SpeedReveal extends StatefulWidget {
  const _SpeedReveal({required this.open});

  final ValueListenable<double> open;

  @override
  State<_SpeedReveal> createState() => _SpeedRevealState();
}

class _SpeedRevealState extends State<_SpeedReveal> {
  late bool _shown = widget.open.value > 0;

  @override
  void initState() {
    super.initState();
    widget.open.addListener(_follow);
  }

  @override
  void didUpdateWidget(_SpeedReveal old) {
    super.didUpdateWidget(old);
    if (old.open != widget.open) {
      old.open.removeListener(_follow);
      widget.open.addListener(_follow);
    }
  }

  @override
  void dispose() {
    widget.open.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    final shown = widget.open.value > 0;
    if (shown != _shown && mounted) setState(() => _shown = shown);
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) return const SizedBox.shrink();
    return ValueListenableBuilder<double>(
      valueListenable: widget.open,
      builder: (context, t, child) => ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: t,
          child: Opacity(opacity: t, child: child),
        ),
      ),
      child: const SpeedPanel(),
    );
  }
}

/// «загрузка» and «отдача» now, and the last minute of both as a chart: a new point each second,
/// the chart sliding left. In winter, mountains for the download and hills for the upload.
class SpeedPanel extends ConsumerStatefulWidget {
  const SpeedPanel({super.key});

  // and one more: a line of text is rounded up to whole pixels
  static double _figures(BuildContext context) =>
      (lineOf(context, 12) + 2 + MediaQuery.textScalerOf(context).scale(22) * 1.32).ceilToDouble() + 1;

  static double _chart(BuildContext context) => context.np.winter ? 88 : 64;

  /// How much the sheet grows to show it, 141 as designed.
  static double height(BuildContext context) => (14 + _figures(context) + 14 + _chart(context)).ceilToDouble();

  @override
  ConsumerState<SpeedPanel> createState() => _SpeedPanelState();
}

class _SpeedPanelState extends ConsumerState<SpeedPanel> with SingleTickerProviderStateMixin {
  late final AnimationController _slide;

  @override
  void initState() {
    super.initState();
    _slide = AnimationController(vsync: this, duration: const Duration(seconds: 1), value: 1);
  }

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
    Widget figure(String caption, String value, String unit, Color dot) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (p.winter) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ns(12, FontWeight.w400, p.text2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '$value '),
                TextSpan(text: unit, style: nm(13, p.text2)),
              ],
            ),
            maxLines: 1,
            style: nm(22, p.text),
          ),
        ),
      ],
    );
    return SizedBox(
      height: SpeedPanel.height(context),
      child: Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: SpeedPanel._figures(context),
              child: Row(
                children: [
                  Expanded(child: figure('загрузка', down, downUnit, p.accent)),
                  const SizedBox(width: 10),
                  Expanded(child: figure('отдача', up, upUnit, const Color(0xFFC9D8F2))),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: Semantics(
                label: 'Скорость загрузки и отдачи за последнюю минуту',
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _slide,
                    builder: (context, _) => CustomPaint(
                      size: Size.infinite,
                      painter: p.winter
                          ? MountainChart(down: speed.down, up: speed.up, shift: _slide.value, accent: p.accent)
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
      ),
    );
  }
}

/// Points of [values] over [size]: the newest at the right edge, [shift] of a step still to slide.
/// [max] is the value at the top, shared by both lines.
List<Offset> chartPoints(List<double> values, Size size, double top, double shift, double max) {
  const n = SpeedState.window;
  final step = size.width / (n - 2);
  return [
    for (var i = 0; i < values.length; i++)
      Offset(
        size.width - (values.length - 1 - i) * step + (1 - shift) * step,
        size.height - 2 - (size.height - 2 - top) * (values[i] / max),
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
    final max = chartMax(down, up);
    final d = chartPoints(down, size, 10, shift, max);
    final u = chartPoints(up, size, 10, shift, max);
    if (d.length >= 2) {
      final line = Path()..addPolygon(d, false);
      final fill = Path()..addPolygon([Offset(d.first.dx, size.height), ...d, Offset(d.last.dx, size.height)], true);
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
