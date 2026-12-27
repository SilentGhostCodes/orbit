import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/theme/orbit_theme.dart';
import 'package:orbit/ui/next/kit.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/ui/next/palette.dart';
import 'package:orbit/ui/next/winter_bits.dart';
import 'package:orbit/widgets/orbit_button.dart';
import 'package:vector_graphics/vector_graphics_compat.dart' show RenderingStrategy;

/// The New Year home screen: the night with the aurora, the snowy land riding on the sheet, snow,
/// the sign by the house, fireworks on the first of January, the garland with the ball.

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// An SVG from assets/winter with the accent put in.
class WinterSvg extends StatefulWidget {
  const WinterSvg(this.name, {super.key, this.fit = BoxFit.contain, this.width, this.height});

  final String name;
  final BoxFit fit;
  final double? width;
  final double? height;

  @override
  State<WinterSvg> createState() => _WinterSvgState();
}

class _WinterSvgState extends State<WinterSvg> {
  // the texts, not futures: a future belongs to the zone that made it
  static final _cache = <String, String>{};
  late String? _text = _cache[widget.name];

  @override
  void initState() {
    super.initState();
    if (_text == null) _load();
  }

  @override
  void didUpdateWidget(WinterSvg old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name) {
      _text = _cache[widget.name];
      _load();
    }
  }

  Future<void> _load() async {
    final name = widget.name;
    final cached = _cache[name];
    if (cached != null) {
      if (_text != cached) setState(() => _text = cached);
      return;
    }
    try {
      final text = await rootBundle.loadString('assets/winter/$name.svg');
      _cache[name] = text;
      if (mounted && name == widget.name) setState(() => _text = text);
    } on Object catch (e) {
      debugPrint('winter svg $name: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    if (text == null) return SizedBox(width: widget.width, height: widget.height);
    final accent = OrbitColors.accent;
    final deep = Color.lerp(accent, const Color(0xFF04060C), .45)!;
    var svg = text.replaceAll('var(--accent)', _hex(accent)).replaceAll('#0E8F66', _hex(deep));
    if (svg.contains('#ACCEN')) {
      // the little glass ball on the picture of this interface
      for (final (i, c) in BallPainter.on(accent).take(4).indexed) {
        svg = svg.replaceAll('#ACCEN${i + 1}', _hex(c));
      }
    }
    return SvgPicture.string(
      svg,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      // a picture once drawn: the land and the globe are too much to draw again on every frame
      renderingStrategy: RenderingStrategy.raster,
    );
  }
}

/// The logo in a Santa hat, 27 dp in the home screen's header.
class SantaLogo extends StatelessWidget {
  const SantaLogo({super.key, this.size = 27});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _SantaPainter(context.np.accent));
}

class _SantaPainter extends CustomPainter {
  _SantaPainter(this.accent);

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 26);
    canvas.drawCircle(
      const Offset(12.6, 16),
      7.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1
        ..color = accent,
    );
    canvas.drawCircle(const Offset(12.6, 16), 2.9, Paint()..color = accent);
    canvas.drawCircle(const Offset(19, 20), 3.5, Paint()..color = const Color(0xFF0D152B));
    canvas.drawCircle(const Offset(19, 20), 2.1, Paint()..color = accent);
    canvas.drawPath(
      Path()
        ..moveTo(5.2, 10.4)
        ..cubicTo(5.6, 5.6, 8.6, 2.2, 13, 1.7)
        ..cubicTo(16.8, 1.3, 20.4, 3.4, 22, 7.6)
        ..cubicTo(19.8, 6.4, 18.6, 6.9, 17.6, 8.4)
        ..close(),
      Paint()..color = const Color(0xFFF2575C),
    );
    canvas.drawPath(
      Path()
        ..moveTo(9.3, 4.3)
        ..cubicTo(11.8, 3.4, 15.4, 4, 17.2, 6.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFC93A42),
    );
    canvas.save();
    canvas.translate(11, 10);
    canvas.rotate(-7 * math.pi / 180);
    canvas.translate(-11, -10);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(3.6, 7.9, 15, 4.2), const Radius.circular(2.1)),
      Paint()..color = Colors.white,
    );
    canvas.restore();
    canvas.drawCircle(const Offset(22.2, 8.6), 2.3, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_SantaPainter old) => old.accent != accent;
}

// --- the backdrop ---

/// Everything behind the home screen in winter. [sheet] is the sheet's height, up to the speed: the
/// land and the sign stand on it and go up with it. [top] is how far the status bar pushes the
/// screen down from where the design has it.
class WinterBackdrop extends ConsumerWidget {
  const WinterBackdrop({super.key, required this.connected, required this.sheet, required this.top});

  final bool connected;
  final ValueListenable<double> sheet;
  final double top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snow = ref.watch(settingsProvider.select((s) => s.snow));
    final today = ref.watch(todayProvider)();
    final sign = newYearSign(today);
    final appear = motion(context, Duration(milliseconds: connected ? 900 : 600));
    final night = connected && today.month == 1 && today.day == 1;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final k = w / 390;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            const Positioned.fill(child: WinterSky()),
            Positioned(
              left: 0,
              right: 0,
              top: 60 + top,
              height: 460 * k,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  // the sky is clear while the fireworks go
                  opacity: connected && !night ? 1 : 0,
                  duration: appear,
                  child: const Aurora(),
                ),
              ),
            ),
            if (snow && connected) const Positioned.fill(child: SnowFall()),
            Positioned.fill(
              child: _OnSheet(
                sheet: sheet,
                child: SizedBox(
                  height: 304 * k,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                const WinterSvg('land_off', fit: BoxFit.fill),
                                AnimatedOpacity(
                                  opacity: connected ? 1 : 0,
                                  duration: appear,
                                  child: const WinterSvg('land_on', fit: BoxFit.fill),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (sign != null)
                        Positioned(
                          left: w - 116,
                          top: 183 * k - 83,
                          width: 100,
                          child: _Sign(top: sign.top, big: sign.big, dim: !connected),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (night) const Positioned.fill(child: Fireworks()),
            if (connected && today.month == 12 && today.day == 31) const Positioned.fill(child: _MidnightFireworks()),
          ],
        );
      },
    );
  }
}

/// The land at the end of Настройки: the same firs and house, as on the home screen.
class WinterLand extends ConsumerWidget {
  const WinterLand({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connected = ref.watch(vpnStateProvider) == VpnState.connected;
    return IgnorePointer(child: WinterSvg(connected ? 'land_on' : 'land_off', fit: BoxFit.fill));
  }
}

/// Keeps [child]'s ground (183/304 of its height) at the top of the sheet: moves it, without
/// building or drawing it again.
class _OnSheet extends StatelessWidget {
  const _OnSheet({required this.sheet, required this.child});

  final ValueListenable<double> sheet;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(delegate: _OnSheetLayout(sheet), child: child);
}

class _OnSheetLayout extends SingleChildLayoutDelegate {
  _OnSheetLayout(this.sheet) : super(relayout: sheet);

  final ValueListenable<double> sheet;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(minWidth: constraints.maxWidth, maxWidth: constraints.maxWidth);

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset(0, size.height - sheet.value - childSize.height * 183 / 304);

  @override
  bool shouldRelayout(_OnSheetLayout old) => old.sheet != sheet;
}

/// The northern lights: a part in the accent and a blue one, blurred beforehand.
class Aurora extends StatelessWidget {
  const Aurora({super.key});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Image.asset('assets/winter/aurora_accent.png', fit: BoxFit.fill, color: OrbitColors.accent),
        Image.asset('assets/winter/aurora_blue.png', fit: BoxFit.fill),
      ],
    ),
  );
}

/// The wooden sign on a post: «До Нового года · 5 дней», «С Новым годом! · 2027».
class _Sign extends StatelessWidget {
  const _Sign({required this.top, required this.big, required this.dim});

  final String top;
  final String big;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final post = dim ? const Color(0xFF30283C) : const Color(0xFF4C3128);
    return IgnorePointer(
      child: SizedBox(
        height: 96,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(left: 46, top: 34, width: 8, height: 62, child: ColoredBox(color: post)),
            Transform.rotate(
              angle: -2 * math.pi / 180,
              alignment: Alignment.topCenter,
              child: Capped(
                kind: CapKind.sign,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: dim
                          ? const [Color(0xFF5C4A5C), Color(0xFF4B3C4F)]
                          : const [Color(0xFF93664B), Color(0xFF7A4F3A)],
                    ),
                    borderRadius: BorderRadius.circular(7),
                    boxShadow: [BoxShadow(color: post, offset: const Offset(0, 3))],
                  ),
                  child: MediaQuery.withNoTextScaling(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(width: 100, height: 13),
                        FittedBox(
                          child: Text(
                            top,
                            style: ns(
                              11,
                              FontWeight.w600,
                              dim ? const Color(0xFFD9D3E2) : const Color(0xFFFFEFD6),
                              height: 1.3,
                            ),
                          ),
                        ),
                        FittedBox(
                          child: Text(
                            big,
                            style: ns(17, FontWeight.w800, dim ? const Color(0xFFF1EDF6) : Colors.white, height: 1.15),
                          ),
                        ),
                        const SizedBox(height: 7),
                      ],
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

// --- fireworks ---

/// Fireworks for about 20 s: five bursts in three volleys every 3.6 s. Shown on the first of
/// January once Orbit opens connected.
class Fireworks extends StatefulWidget {
  const Fireworks({super.key});

  @override
  State<Fireworks> createState() => _FireworksState();
}

class _FireworksState extends State<Fireworks> with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 21600))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed && mounted) setState(() => _done = true);
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _clock.stop();
      _done = true;
    } else if (!_done && !_clock.isAnimating) {
      _clock.forward();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _FireworksPainter(_clock)),
      ),
    );
  }
}

/// On 31 December: waits for midnight, then the same fireworks.
class _MidnightFireworks extends StatefulWidget {
  const _MidnightFireworks();

  @override
  State<_MidnightFireworks> createState() => _MidnightFireworksState();
}

class _MidnightFireworksState extends State<_MidnightFireworks> {
  Timer? _timer;
  bool _go = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final midnight = DateTime(now.year + 1);
    _timer = Timer(midnight.difference(now), () {
      if (mounted) setState(() => _go = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _go ? const Fireworks() : const SizedBox.shrink();
}

class _FireworksPainter extends CustomPainter {
  _FireworksPainter(this.clock) : super(repaint: clock);

  final Animation<double> clock;

  /// Centre on the 390 × 844 screen, radius, colour, volley.
  static const _bursts = [
    (60.0, 318.0, 50.0, LampColor.gold, 0),
    (336.0, 300.0, 56.0, LampColor.pink, 1),
    (326.0, 452.0, 40.0, LampColor.blue, 2),
    (66.0, 470.0, 42.0, LampColor.green, 0),
    (190.0, 552.0, 30.0, LampColor.red, 1),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value * 21.6;
    for (final (x, y, r, color, volley) in _bursts) {
      final since = t - volley * 1.2;
      // the last volleys do not start over
      if (since < 0 || since >= 3.6 * 5) continue;
      final p = (since % 3.6) / 3.6;
      final eased = Curves.easeOut.transform((p / .55).clamp(0.0, 1.0));
      final scale = p < .55 ? .35 + .65 * eased : 1 + .06 * (p - .55) / .45;
      final alpha = p < .18 ? p / .18 : (p < .55 ? 1.0 : 1 - (p - .55) / .45);
      if (alpha <= 0) continue;
      canvas.save();
      canvas.translate(x * size.width / 390, y * size.height / 844);
      canvas.scale(scale);
      canvas.drawCircle(
        Offset.zero,
        r * 1.25,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            r * 1.25,
            [
              color.glow.withValues(alpha: .5 * alpha),
              color.glow.withValues(alpha: .17 * alpha),
              color.glow.withValues(alpha: 0),
            ],
            const [0, .45, 1],
          ),
      );
      const rays = 14;
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final dot = Paint();
      for (var i = 0; i < rays; i++) {
        final a = 2 * math.pi * i / rays;
        final d = Offset(math.cos(a), math.sin(a));
        final strong = i.isOdd;
        // sparks bend down a little on their way
        final path = Path()
          ..moveTo(d.dx * r * .34, d.dy * r * .34)
          ..quadraticBezierTo(d.dx * r * .66, d.dy * r * .66, d.dx * r * .9, d.dy * r * .9 + r * .07);
        canvas.drawPath(
          path,
          line
            ..strokeWidth = strong ? 1.9 : 1.3
            ..color = color.color.withValues(alpha: (strong ? .95 : .6) * alpha),
        );
        dot.color = color.light.withValues(alpha: alpha);
        canvas.drawCircle(d * r + Offset(0, r * .09), strong ? 2.1 : 1.4, dot);
        final b = a + math.pi / rays;
        dot.color = color.light.withValues(alpha: .8 * alpha);
        canvas.drawCircle(Offset(math.cos(b), math.sin(b)) * (r * .55), 1.1, dot);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_FireworksPainter old) => old.clock != clock;
}

// --- the garland and the ball ---

enum _Lights { off, picking, connecting, waiting, on, error }

/// Where the garland and the ball are, from the top of the space under the subscription.
@immutable
class GarlandSpot {
  const GarlandSpot({required this.edge, required this.middle, required this.center, required this.radius});

  /// The wire's height at the edges of the screen and over the ball.
  final double edge;
  final double middle;

  /// The ball's centre and radius.
  final double center;
  final double radius;

  @override
  bool operator ==(Object other) =>
      other is GarlandSpot &&
      other.edge == edge &&
      other.middle == middle &&
      other.center == center &&
      other.radius == radius;

  @override
  int get hashCode => Object.hash(edge, middle, center, radius);
}

/// The garland across the screen with the ball (or the snowflake) hanging from its middle.
class WinterButton extends ConsumerStatefulWidget {
  const WinterButton({
    super.key,
    required this.state,
    required this.vk,
    required this.failed,
    required this.spot,
    required this.onTap,
  });

  final OrbitButtonState state;

  /// Waiting for the user in VK (captcha or the call).
  final bool vk;
  final bool failed;
  final GarlandSpot spot;
  final VoidCallback? onTap;

  @override
  ConsumerState<WinterButton> createState() => _WinterButtonState();
}

class _WinterButtonState extends ConsumerState<WinterButton> with SingleTickerProviderStateMixin {
  /// Every rhythm here (2.4, 4.8, 2.2, 1.1 and 1.2 s) fits this many times over.
  static const _period = 52.8;

  late final AnimationController _clock;

  /// Which lamps are lit and how brightly, so the garland is drawn again only when it changes: a
  /// couple of times a second, not on every frame.
  final _frame = ValueNotifier<_GarlandFrame>(_GarlandFrame.dark);

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 52800))..addListener(_tick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(WinterButton old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _tick() => _frame.value = _GarlandFrame.at(_lights, _clock.value * _period);

  _Lights get _lights {
    if (widget.state == OrbitButtonState.on) return _Lights.on;
    if (widget.state == OrbitButtonState.busy) {
      if (widget.vk) return _Lights.waiting;
      return ref.read(connectionProvider).picking ? _Lights.picking : _Lights.connecting;
    }
    return widget.failed ? _Lights.error : _Lights.off;
  }

  void _sync() {
    final moving = !reduceMotion(context) && _lights != _Lights.off;
    if (moving && !_clock.isAnimating) {
      _clock.repeat();
    } else if (!moving) {
      _clock.stop();
    }
    // a still picture when nothing moves: every lamp of an open connection lit
    final t = moving ? _clock.value * _period : (_lights == _Lights.connecting ? 1.1 : 0.0);
    final next = _GarlandFrame.at(_lights, t);
    if (next != _frame.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _frame.value = _GarlandFrame.at(_lights, moving ? _clock.value * _period : t);
      });
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(connectionProvider.select((c) => c.picking), (_, _) => _sync());
    final garland = ref.watch(settingsProvider.select((s) => s.garland));
    final style = ref.watch(settingsProvider.select((s) => s.buttonStyle));
    final lights = _lights;
    final spot = widget.spot;
    final k = spot.radius / 73;
    final flake = lights == _Lights.on && style == PowerButtonStyle.flower;
    final label = switch (widget.state) {
      OrbitButtonState.on => 'Отключить',
      OrbitButtonState.busy => 'Остановить подключение',
      OrbitButtonState.off => widget.failed ? 'Подключить снова' : 'Подключить',
    };
    final halo = switch (lights) {
      _Lights.on => (BallPainter.on(OrbitColors.accent)[1], .5, .16),
      _Lights.connecting || _Lights.picking => (BallPainter.on(OrbitColors.accent)[1], .22, .07),
      _Lights.waiting => (context.np.warning, .3, .10),
      _ => null,
    };
    final glass = switch (lights) {
      _Lights.on => BallGlass.on,
      _Lights.connecting || _Lights.picking => BallGlass.busy,
      _Lights.waiting => BallGlass.wait,
      _ => BallGlass.off,
    };
    return LayoutBuilder(
      builder: (context, box) {
        final cx = box.maxWidth / 2;
        final hr = spot.radius * 2.02;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (halo != null)
              Positioned(
                left: cx - hr,
                top: spot.center - hr,
                width: 2 * hr,
                height: 2 * hr,
                child: IgnorePointer(
                  child: FadeTransition(
                    opacity: _clock.drive(_Breathe()),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            halo.$1.withValues(alpha: halo.$2),
                            halo.$1.withValues(alpha: halo.$3),
                            halo.$1.withValues(alpha: 0),
                          ],
                          stops: const [.42, .68, 1],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(painter: _GarlandPainter(_frame, garlandColors(garland), spot)),
                ),
              ),
            ),
            Positioned(
              left: cx - 110 * k,
              top: spot.center - 110 * k,
              width: 220 * k,
              height: 205 * k,
              child: Semantics(
                button: true,
                label: label,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTap == null
                      ? null
                      : () {
                          HapticFeedback.lightImpact();
                          widget.onTap!();
                        },
                  child: RepaintBoundary(
                    child: AnimatedSwitcher(
                      duration: motion(context, const Duration(milliseconds: 350)),
                      child: flake
                          ? const WinterSvg('flake', key: ValueKey('flake'), fit: BoxFit.fill)
                          : CustomPaint(
                              key: ValueKey(glass),
                              size: Size.infinite,
                              painter: BallPainter(glass, OrbitColors.accent, center: 110 / 205, radius: 73 / 220),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The halo's breath over the garland's clock: 1 → .72 → 1 in 4.8 s.
class _Breathe extends Animatable<double> {
  @override
  double transform(double t) => .86 + .14 * math.cos(2 * math.pi * t * 52.8 / 4.8);
}

/// The garland at a moment: for each of 14 lamps (7 from the left edge to the ball, then 7 from
/// the right) dark, lit, or lit with its glow down.
@immutable
class _GarlandFrame {
  const _GarlandFrame(this.lamps, {this.error = false, this.spark = false});

  static const dark = _GarlandFrame('00000000000000');

  /// '0' dark, '1' lit, '2' lit and dimmed.
  final String lamps;

  /// The burnt lamp, and its sparks showing.
  final bool error;
  final bool spark;

  static _GarlandFrame at(_Lights lights, double t) {
    String all(String Function(int side, int i) f) => [
      for (var side = 0; side < 2; side++)
        for (var i = 0; i < 7; i++) f(side, i),
    ].join();
    return switch (lights) {
      _Lights.off => dark,
      _Lights.picking => _GarlandFrame(all((s, i) => ((t / .6).floor() + i + s).isEven ? '1' : '0')),
      _Lights.connecting => _GarlandFrame(all((_, i) => ((t - .17 * i) % 2.2) < 2.2 * .62 ? '1' : '0')),
      _Lights.waiting => _GarlandFrame(all((_, i) => i < 5 ? '1' : '0')),
      _Lights.on => _GarlandFrame(all((s, i) => ((t - .8 * ((i + s) % 3)) % 2.4) < 1.2 ? '1' : '2')),
      _Lights.error => _GarlandFrame(dark.lamps, error: true, spark: t % 1.1 < .55),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is _GarlandFrame && other.lamps == lamps && other.error == error && other.spark == spark;

  @override
  int get hashCode => Object.hash(lamps, error, spark);
}

class _GarlandPainter extends CustomPainter {
  _GarlandPainter(this.frame, this.colors, this.spot) : super(repaint: frame);

  final ValueListenable<_GarlandFrame> frame;
  final List<LampColor> colors;
  final GarlandSpot spot;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final f = frame.value;
    final start = Offset(-8, spot.edge);
    final end = Offset(w / 2, spot.middle);
    final control = Offset(w * .27, spot.edge + (spot.middle - spot.edge) * .694);

    final wire = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy)
      ..quadraticBezierTo(w - control.dx, control.dy, w + 8, start.dy);
    canvas.drawPath(
      wire.shift(const Offset(0, 1.6)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6
        ..color = const Color(0x66070D1C),
    );
    canvas.drawPath(
      wire,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = const Color(0xFF3C7A6C),
    );

    for (var side = 0; side < 2; side++) {
      for (var i = 0; i < 7; i++) {
        final u = (i + .62) / 7.22;
        var at = start * ((1 - u) * (1 - u)) + control * (2 * (1 - u) * u) + end * (u * u);
        if (side == 1) at = Offset(w - at.dx, at.dy);
        final degrees = side == 0 ? (i.isEven ? 4.0 : 10.0) : (i.isEven ? -10.0 : -4.0);
        final burnt = f.error && side == 1 && i == 4;
        if (burnt) {
          paintLamp(canvas, at, LampColor.dead, on: true, degrees: degrees);
          if (f.spark) _sparks(canvas, at + const Offset(1.8, 12));
          continue;
        }
        final lamp = f.lamps[side * 7 + i];
        paintLamp(
          canvas,
          at,
          colors[(i + side * 3) % colors.length],
          on: lamp != '0',
          glow: lamp == '2' ? .35 : 1,
          degrees: degrees,
        );
      }
    }
  }

  void _sparks(Canvas canvas, Offset c) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFFFC2AE);
    for (final deg in const [-165, -205, -245, 65, 25, -15]) {
      final d = Offset.fromDirection(deg * math.pi / 180);
      canvas.drawLine(c + d * 13, c + d * 19, paint);
    }
  }

  @override
  bool shouldRepaint(_GarlandPainter old) => old.frame != frame || old.spot != spot || !sameLamps(old.colors, colors);
}

/// The ball's glass: off, on the way, waiting for the user, connected.
enum BallGlass { off, busy, wait, on }

/// The glass ball on its hanger with the power sign. [center] is the ball's middle as a share of
/// the height, [radius] a share of the width.
class BallPainter extends CustomPainter {
  BallPainter(this.glass, this.accent, {required this.center, required this.radius, this.hanger = 17, this.icon = 1});

  final BallGlass glass;
  final Color accent;
  final double center;
  final double radius;

  /// How long the wire over the ring is, and how big the power sign, both for a ball of 73.
  final double hanger;
  final double icon;

  static const _off = [Color(0xFF7488B8), Color(0xFF41548A), Color(0xFF2C3D6C), Color(0xFF1E2B52), Color(0xFF152042)];
  static const _mintOn = [
    Color(0xFFC9FFEA),
    Color(0xFF5FE8BC),
    Color(0xFF25B585),
    Color(0xFF0F7A5A),
    Color(0xFF0A4D3C),
  ];
  static const _mintBusy = [
    Color(0xFFB5E9DC),
    Color(0xFF4DA596),
    Color(0xFF2F7076),
    Color(0xFF1D4862),
    Color(0xFF13304A),
  ];
  static const _wait = [Color(0xFFFFE9BE), Color(0xFFE9B25A), Color(0xFFB07A2E), Color(0xFF6E4A2A), Color(0xFF3A2A2C)];

  /// The lit glass in the accent: the design's own colours for mint, the same steps for others.
  static List<Color> on(Color accent) {
    if (accent.toARGB32() == OrbitColors.defaultAccent.toARGB32()) return _mintOn;
    const night = Color(0xFF04060C);
    return [
      Color.lerp(accent, Colors.white, .74)!,
      Color.lerp(accent, Colors.white, .22)!,
      Color.lerp(accent, Colors.black, .22)!,
      Color.lerp(accent, night, .5)!,
      Color.lerp(accent, night, .68)!,
    ];
  }

  List<Color> get _colors {
    switch (glass) {
      case BallGlass.off:
        return _off;
      case BallGlass.wait:
        return _wait;
      case BallGlass.on:
        return on(accent);
      case BallGlass.busy:
        if (accent.toARGB32() == OrbitColors.defaultAccent.toARGB32()) return _mintBusy;
        final lit = on(accent);
        return [for (var i = 0; i < 5; i++) Color.lerp(_off[i], lit[i], .5)!];
    }
  }

  static const _dots = [
    (-47.1, -47.5, 55.0, 1.2),
    (-38.7, -46.0, 56.6, 1.5),
    (-27.5, -44.9, 57.9, 1.7),
    (-14.3, -44.2, 58.7, 1.9),
    (0.0, -44.0, 59.0, 1.9),
    (14.3, -44.2, 58.7, 1.9),
    (27.5, -44.9, 57.9, 1.7),
    (38.7, -46.0, 56.6, 1.5),
    (47.1, -47.5, 55.0, 1.2),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final lit = glass == BallGlass.on;
    canvas.save();
    canvas.translate(size.width / 2, size.height * center);
    canvas.scale(size.width * radius / 73);
    // from here on, the ball is 73 around zero, as in the design
    if (!lit) {
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, 7), width: 148, height: 146),
        Paint()..color = const Color(0x59060B18),
      );
    }
    final gold = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(-15, 0),
        const Offset(15, 0),
        lit
            ? const [Color(0xFF9A6A1E), Color(0xFFFFE7A8), Color(0xFFE9B04A), Color(0xFF9A6A1E)]
            : const [Color(0xFF4E4433), Color(0xFFB9A985), Color(0xFF857450), Color(0xFF4E4433)],
        const [0, .35, .6, 1],
      );
    canvas.drawLine(
      Offset(0, -88 - hanger),
      const Offset(0, -88),
      Paint()
        ..color = lit ? const Color(0xFFE9B04A) : const Color(0xFF857450)
        ..strokeWidth = 2,
    );
    canvas.drawCircle(
      const Offset(0, -82.5),
      6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..shader = gold.shader,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-15, -68)
        ..lineTo(-13.5, -77.5)
        ..quadraticBezierTo(0, -81, 13.5, -77.5)
        ..lineTo(15, -68)
        ..close(),
      gold,
    );
    canvas.drawCircle(
      Offset.zero,
      73,
      Paint()..shader = ui.Gradient.radial(const Offset(-20.44, -33.58), 125.56, _colors, const [0, .16, .5, .82, 1]),
    );
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 73)));
    final pattern = lit ? const Color(0xD9FFE2A0) : const Color(0x598F9BC0);
    final band = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = pattern;
    for (final dy in const [-45.0, 35.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(-65.1, dy)
          ..quadraticBezierTo(0, dy + 24.5, 65.1, dy),
        band,
      );
    }
    final dot = Paint()..color = pattern;
    for (final (x, up, low, r) in _dots) {
      canvas.drawCircle(Offset(x, up), r, dot);
      canvas.drawCircle(Offset(x, low), r, dot);
    }
    canvas.restore();
    // the shine
    canvas.save();
    canvas.translate(-27, -37);
    canvas.rotate(-38 * math.pi / 180);
    canvas.scale(1, 12 / 21);
    canvas.drawCircle(
      Offset.zero,
      21,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, 21, [
          Colors.white.withValues(alpha: lit ? .85 : .3),
          Colors.white.withValues(alpha: 0),
        ]),
    );
    canvas.restore();
    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: 65),
      -.21,
      .56,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: lit ? .42 : .16),
    );
    // the power sign
    final sign = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..color = Colors.white;
    canvas.scale(1.75 * icon);
    canvas.translate(-12, -12);
    canvas.drawLine(const Offset(12, 3), const Offset(12, 11), sign);
    canvas.drawPath(
      Path()
        ..moveTo(6.3, 6.8)
        ..arcToPoint(const Offset(17.7, 6.8), radius: const Radius.circular(8), largeArc: true, clockwise: false),
      sign,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(BallPainter old) =>
      old.glass != glass ||
      old.accent != accent ||
      old.center != center ||
      old.radius != radius ||
      old.hanger != hanger ||
      old.icon != icon;
}

// --- the candy bar, the mountains ---

/// The candy bar's colour while the VPN is off; its stripes are greyer too.
const candyOff = Color(0xFF8E9DBC);

/// The traffic bar in winter: candy stripes, 6 high.
class CandyBar extends StatelessWidget {
  const CandyBar({super.key, required this.ratio, required this.color});

  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 6,
    child: CustomPaint(
      size: Size.infinite,
      painter: _CandyPainter(ratio.clamp(0, 1), color, context.np.surfaceHighest),
    ),
  );
}

class _CandyPainter extends CustomPainter {
  _CandyPainter(this.ratio, this.color, this.track);

  final double ratio;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3));
    canvas.drawRRect(r, Paint()..color = track);
    if (ratio <= 0) return;
    final filled = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width * ratio, size.height),
      const Radius.circular(3),
    );
    canvas.save();
    canvas.clipRRect(filled);
    canvas.drawRect(filled.outerRect, Paint()..color = color);
    final stripe = Paint()..color = color == candyOff ? const Color(0xFFC6D2E8) : const Color(0xFFEAFBF4);
    // -55° stripes: 7 colour, 4 white
    const period = 11.0;
    final slant = size.height / math.tan(55 * math.pi / 180);
    for (var x = -slant; x < size.width * ratio + period; x += period) {
      canvas.drawPath(
        Path()
          ..moveTo(x + 7, 0)
          ..lineTo(x + 11, 0)
          ..lineTo(x + 11 + slant, size.height)
          ..lineTo(x + 7 + slant, size.height)
          ..close(),
        stripe,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CandyPainter old) => old.ratio != ratio || old.color != color || old.track != track;
}

/// The speed chart in winter: the download as snowy mountains under a line in the accent, the
/// upload as hills with fir trees in front. Both on one scale.
class MountainChart extends CustomPainter {
  MountainChart({required this.down, required this.up, required this.shift, required this.accent});

  final List<double> down;
  final List<double> up;
  final double shift;
  final Color accent;

  static const _snow = Color(0xFFF1F6FF);

  /// Where the valley floor is, from the bottom.
  static const _floor = 18.0;

  List<Offset> _points(List<double> values, Size size, double top, double max) {
    const n = SpeedState.window;
    final step = size.width / (n - 2);
    final base = size.height - _floor;
    return [
      for (var i = 0; i < values.length; i++)
        Offset(
          size.width - (values.length - 1 - i) * step + (1 - shift) * step,
          base - (base - top) * (max <= 0 ? 0 : values[i] / max),
        ),
    ];
  }

  static double _heightAt(List<Offset> line, double x) {
    if (x <= line.first.dx) return line.first.dy;
    for (var i = 1; i < line.length; i++) {
      if (x <= line[i].dx) {
        final a = line[i - 1];
        final b = line[i];
        final d = b.dx - a.dx;
        return d <= 0 ? b.dy : a.dy + (b.dy - a.dy) * (x - a.dx) / d;
      }
    }
    return line.last.dy;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final max = [...down, ...up].fold<double>(0, math.max);
    var d = _points(down, size, 8, max);
    var u = _points(up, size, 8, max);
    // the land is there from the first moment, flat until there is something to show
    final floor = size.height - _floor;
    List<Offset> whole(List<Offset> l) => [
      Offset(-4, l.isEmpty ? floor : l.first.dy),
      ...l,
      if (l.isEmpty) Offset(size.width + 4, floor),
    ];
    d = whole(d);
    u = whole(u);

    final ridge = Path()
      ..moveTo(d.first.dx, size.height)
      ..lineTo(d.first.dx, d.first.dy);
    for (final p in d) {
      ridge.lineTo(p.dx, p.dy);
    }
    ridge
      ..lineTo(d.last.dx, size.height)
      ..close();
    canvas.drawPath(
      ridge,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), const [
          Color(0xFF5D77AE),
          Color(0xFF2D3F6A),
        ]),
    );
    // snow on the peaks
    final snow = Paint()..color = _snow;
    var lastPeak = -100.0;
    for (var i = 2; i < d.length - 1; i++) {
      final p = d[i];
      if (p.dx - lastPeak < 22 || floor - p.dy < 16) continue;
      if (p.dy > d[i - 1].dy || p.dy >= d[i + 1].dy) continue;
      double y(double dx) => math.max(p.dy, _heightAt(d, p.dx + dx));
      if (math.max(y(-12), y(12)) - p.dy < 4) continue;
      lastPeak = p.dx;
      canvas.drawPath(
        Path()
          ..moveTo(p.dx, p.dy)
          ..lineTo(p.dx + 6, y(6))
          ..lineTo(p.dx + 11, y(11) + 1)
          ..lineTo(p.dx + 5, y(5) + 7)
          ..lineTo(p.dx, p.dy + 14)
          ..lineTo(p.dx - 5, y(-5) + 6)
          ..lineTo(p.dx - 11, y(-11) + 1)
          ..lineTo(p.dx - 6, y(-6))
          ..close(),
        snow,
      );
    }
    canvas.drawPath(
      Path()..addPolygon(d, false),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = accent,
    );

    final line = Path()..moveTo(u.first.dx, u.first.dy);
    for (var i = 1; i < u.length; i++) {
      final mid = Offset((u[i - 1].dx + u[i].dx) / 2, (u[i - 1].dy + u[i].dy) / 2);
      line.quadraticBezierTo(u[i - 1].dx, u[i - 1].dy, mid.dx, mid.dy);
    }
    line.lineTo(u.last.dx, u.last.dy);
    canvas.drawPath(
      Path.from(line)
        ..lineTo(u.last.dx, size.height)
        ..lineTo(u.first.dx, size.height)
        ..close(),
      Paint()..color = const Color(0xFF2B3E6C),
    );
    final fir = Paint()..color = const Color(0xFF1E5A52);
    for (final (x, h) in const [(.086, 15.0), (.117, 11.0), (.366, 13.0), (.651, 15.0), (.686, 10.0), (.943, 14.0)]) {
      final at = Offset(x * size.width, _heightAt(u, x * size.width) - 5);
      Path cone(double height) => Path()
        ..moveTo(at.dx, at.dy)
        ..lineTo(at.dx + height * .34, at.dy + height)
        ..lineTo(at.dx - height * .34, at.dy + height)
        ..close();
      canvas.drawPath(cone(h), fir);
      canvas.drawPath(cone(h * .48), snow);
    }
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFC9D8F2),
    );
  }

  @override
  bool shouldRepaint(MountainChart old) =>
      old.shift != shift || old.down != down || old.up != up || old.accent != accent;
}

/// The first run in winter: a snow globe with Orbit inside.
class SnowGlobe extends StatelessWidget {
  const SnowGlobe({super.key});

  @override
  Widget build(BuildContext context) => const WinterSvg('globe');
}
