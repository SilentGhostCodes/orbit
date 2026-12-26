import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/theme/orbit_theme.dart';
import 'package:orbit/ui/next/kit.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/ui/next/palette.dart';
import 'package:orbit/ui/next/winter_bits.dart';
import 'package:orbit/widgets/orbit_button.dart';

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
    final svg = text.replaceAll('var(--accent)', _hex(accent)).replaceAll('#0E8F66', _hex(deep));
    return SvgPicture.string(svg, fit: widget.fit, width: widget.width, height: widget.height);
  }
}

/// The logo in a Santa hat, 27 dp.
class SantaLogo extends StatelessWidget {
  const SantaLogo({super.key});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size.square(27), painter: _SantaPainter(context.np.accent));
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

// --- snow ---

/// Falling snow: 36 small flakes at 22 dp/s and 17 big ones at 39 dp/s. Stops off screen (the
/// ticker follows TickerMode) and stands still when animations are off.
class SnowFall extends StatefulWidget {
  const SnowFall({super.key, this.dense = true});

  /// The whole set; fewer flakes behind pages.
  final bool dense;

  @override
  State<SnowFall> createState() => _SnowFallState();
}

class _SnowFallState extends State<SnowFall> with SingleTickerProviderStateMixin {
  // a long period so the loop is invisible: positions wrap by the screen height anyway
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(size: Size.infinite, painter: _SnowPainter(_clock, widget.dense ? 1 : .5)),
    ),
  );
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.clock, this.share) : super(repaint: clock);

  final Animation<double> clock;
  final double share;

  static final _small = _flakes(36, 11);
  static final _big = _flakes(17, 23);

  static List<(double, double, double)> _flakes(int n, int seed) {
    final r = math.Random(seed);
    return [for (var i = 0; i < n; i++) (r.nextDouble(), r.nextDouble(), r.nextDouble())];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value * 600;
    void layer(List<(double, double, double)> flakes, double speed, double radius, double alpha) {
      final paint = Paint()..color = Colors.white.withValues(alpha: alpha);
      final count = (flakes.length * share).round();
      for (var i = 0; i < count; i++) {
        final (x, y, phase) = flakes[i];
        final h = size.height + 20;
        final dy = (y * h + t * speed) % h - 10;
        final dx = x * size.width + math.sin(t * .8 + phase * 6.28) * 6;
        canvas.drawCircle(Offset(dx, dy), radius * (.7 + .5 * phase), paint);
      }
    }

    layer(_small, 22, 1.0, .5);
    layer(_big, 39, 1.6, .75);
  }

  @override
  bool shouldRepaint(_SnowPainter old) => old.share != share;
}

// --- the backdrop ---

/// Everything behind the home screen in winter. [sheet] is the sheet's height: the land and the
/// sign stand on it and go up with it.
class WinterBackdrop extends ConsumerWidget {
  const WinterBackdrop({super.key, required this.connected, required this.sheet});

  final bool connected;
  final ValueListenable<double> sheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snow = ref.watch(settingsProvider.select((s) => s.snow));
    final today = ref.watch(todayProvider)();
    final sign = newYearSign(today);
    final appear = motion(context, Duration(milliseconds: connected ? 900 : 600));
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
              top: 60 * k,
              height: 460 * k,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: connected ? 1 : 0,
                  duration: appear,
                  child: Image.asset('assets/winter/aurora.png', fit: BoxFit.fill),
                ),
              ),
            ),
            ValueListenableBuilder<double>(
              valueListenable: sheet,
              builder: (context, h, _) {
                final top = box.maxHeight - h - 183 * k;
                return Positioned(
                  left: 0,
                  width: w,
                  top: top,
                  height: 304 * k,
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: AnimatedCrossFade(
                        duration: appear,
                        crossFadeState: connected ? CrossFadeState.showFirst : CrossFadeState.showSecond,
                        firstChild: WinterSvg('land_on', width: w, height: 304 * k, fit: BoxFit.fill),
                        secondChild: WinterSvg('land_off', width: w, height: 304 * k, fit: BoxFit.fill),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (snow)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: connected ? 1 : 0,
                    duration: appear,
                    child: connected ? const SnowFall() : const SizedBox.shrink(),
                  ),
                ),
              ),
            if (sign != null)
              ValueListenableBuilder<double>(
                valueListenable: sheet,
                builder: (context, h, _) => Positioned(
                  left: w - 116,
                  top: box.maxHeight - h - 83,
                  width: 100,
                  child: _Sign(top: sign.top, big: sign.big, dim: !connected),
                ),
              ),
            if (connected && today.month == 1 && today.day == 1) const Positioned.fill(child: Fireworks()),
            if (connected && today.month == 12 && today.day == 31) const Positioned.fill(child: _MidnightFireworks()),
          ],
        );
      },
    );
  }
}

/// The wooden sign on a post: «До Нового года · 5 дней», «С Новым годом! · 2027».
class _Sign extends StatelessWidget {
  const _Sign({required this.top, required this.big, required this.dim});

  final String top;
  final String big;
  final bool dim;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox(
      height: 96,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 46, top: 34, width: 8, height: 62, child: const ColoredBox(color: Color(0xFF4C3128))),
          Transform.rotate(
            angle: -2 * math.pi / 180,
            child: Capped(
              seed: 100,
              dim: dim,
              child: Container(
                width: 100,
                padding: const EdgeInsets.fromLTRB(4, 13, 4, 7),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF93664B), Color(0xFF7A4F3A)],
                  ),
                  borderRadius: BorderRadius.circular(7),
                  boxShadow: const [BoxShadow(color: Color(0xFF4C3128), offset: Offset(0, 3))],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(child: Text(top, style: ns(11, FontWeight.w600, const Color(0xFFFFEFD6)))),
                    FittedBox(child: Text(big, style: ns(17, FontWeight.w800, Colors.white, height: 1.15))),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

// --- fireworks ---

/// Fireworks for 20 s: five bursts in three volleys every 3.6 s. Shown on the first of January
/// once Orbit opens connected.
class Fireworks extends StatefulWidget {
  const Fireworks({super.key});

  @override
  State<Fireworks> createState() => _FireworksState();
}

class _FireworksState extends State<Fireworks> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 20));
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _done = true;
      return;
    }
    if (!_clock.isAnimating && !_done) {
      _clock.forward().whenComplete(() {
        if (mounted) setState(() => _done = true);
      });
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

  static const _colors = [
    Color(0xFFFFC766),
    Color(0xFFFF6B6B),
    Color(0xFF5BE0A8),
    Color(0xFF6FA8F5),
    Color(0xFFFF7AD9),
  ];

  // three volleys a period: two bursts, one, two
  static const _volleys = [(0.0, 2), (0.7, 1), (1.4, 2)];

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value * 20;
    const period = 3.6;
    const life = 1.6;
    for (var cycle = 0; cycle * period < 20; cycle++) {
      for (final (vi, (start, count)) in _volleys.indexed) {
        for (var b = 0; b < count; b++) {
          final age = t - cycle * period - start;
          if (age < 0 || age > life) continue;
          final r = math.Random(cycle * 31 + vi * 7 + b);
          final center = Offset(size.width * (.18 + .64 * r.nextDouble()), size.height * (.08 + .22 * r.nextDouble()));
          final color = _colors[r.nextInt(_colors.length)];
          final p = age / life;
          final radius = 70 * Curves.easeOutCubic.transform(p.clamp(0, 1));
          final alpha = (1 - p).clamp(0.0, 1.0);
          final paint = Paint()..color = color.withValues(alpha: alpha);
          const sparks = 22;
          for (var i = 0; i < sparks; i++) {
            final a = 2 * math.pi * i / sparks + r.nextDouble() * .1;
            final at = center + Offset(math.cos(a), math.sin(a)) * radius + Offset(0, 18 * p * p);
            canvas.drawCircle(at, 2.0 * (1 - p * .5), paint);
          }
          if (p < .25) {
            canvas.drawCircle(
              center,
              14 * (1 - p * 4),
              Paint()
                ..color = Colors.white.withValues(alpha: .6 * (1 - p * 4))
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(_FireworksPainter old) => false;
}

// --- the garland and the ball ---

enum _Lights { off, picking, connecting, waiting, on, error }

/// The garland across the screen with the ball hanging from its middle. The ball's radius is 73
/// at [size] 156 (the modern button's diameter), and it shrinks with it.
class WinterButton extends ConsumerStatefulWidget {
  const WinterButton({
    super.key,
    required this.state,
    required this.vk,
    required this.failed,
    required this.size,
    required this.onTap,
  });

  final OrbitButtonState state;

  /// Waiting for the user in VK (captcha or the call).
  final bool vk;
  final bool failed;
  final double size;
  final VoidCallback? onTap;

  /// The widget's height per dp of [size]: the status text goes 30 dp above its bottom.
  static const heightFactor = 308 / 156;

  @override
  ConsumerState<WinterButton> createState() => _WinterButtonState();
}

class _WinterButtonState extends ConsumerState<WinterButton> with SingleTickerProviderStateMixin {
  // one clock for the lamps and the breathing glow; repeats over the lowest common period
  late final _clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 26400));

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

  _Lights get _lights {
    if (widget.state == OrbitButtonState.on) return _Lights.on;
    if (widget.state == OrbitButtonState.busy) {
      if (widget.vk) return _Lights.waiting;
      return ref.read(connectionProvider).picking ? _Lights.picking : _Lights.connecting;
    }
    return widget.failed ? _Lights.error : _Lights.off;
  }

  void _sync() {
    final moving = !reduceMotion(context) && _lights != _Lights.off && _lights != _Lights.waiting;
    if (moving && !_clock.isAnimating) {
      _clock.repeat();
    } else if (!moving && _clock.isAnimating) {
      _clock.stop();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(connectionProvider.select((c) => c.picking));
    final settings = ref.watch(settingsProvider);
    final colors = garlandColors(settings.garland);
    final lights = _lights;
    final k = widget.size / 156;
    final flake = lights == _Lights.on && settings.buttonStyle == PowerButtonStyle.flower;
    final label = switch (widget.state) {
      OrbitButtonState.on => 'Отключить',
      OrbitButtonState.busy => 'Остановить подключение',
      OrbitButtonState.off => widget.failed ? 'Подключить снова' : 'Подключить',
    };
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final height = widget.size * WinterButton.heightFactor;
        final ballCenter = Offset(w / 2, 180 * k);
        final r = 73 * k;
        return SizedBox(
          width: w,
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _GarlandPainter(
                    clock: _clock,
                    lights: lights,
                    colors: colors,
                    k: k,
                    ball: ballCenter,
                    radius: r,
                    accent: OrbitColors.accent,
                    flake: flake,
                  ),
                ),
              ),
              if (flake)
                Positioned(
                  left: w / 2 - 110 * k,
                  top: 4 * k + (250 - 244 - 4) * k,
                  width: 220 * k,
                  height: 205 * k,
                  child: const IgnorePointer(child: WinterSvg('flake', fit: BoxFit.fill)),
                ),
              Positioned(
                left: ballCenter.dx - r - 6,
                top: ballCenter.dy - r - 6,
                width: 2 * r + 12,
                height: 2 * r + 12,
                child: Semantics(
                  button: true,
                  label: label,
                  child: GestureDetector(
                    onTap: widget.onTap == null
                        ? null
                        : () {
                            HapticFeedback.lightImpact();
                            widget.onTap!();
                          },
                    child: const ColoredBox(color: Colors.transparent),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _GarlandPainter extends CustomPainter {
  _GarlandPainter({
    required this.clock,
    required this.lights,
    required this.colors,
    required this.k,
    required this.ball,
    required this.radius,
    required this.accent,
    required this.flake,
  }) : super(repaint: clock);

  final Animation<double> clock;
  final _Lights lights;
  final List<Color> colors;
  final double k;
  final Offset ball;
  final double radius;
  final Color accent;

  /// The snowflake SVG stands in for the ball.
  final bool flake;

  static const _mint = Color(0xFF3DD6A0);
  static const _offBall = [
    Color(0xFF7488B8),
    Color(0xFF41548A),
    Color(0xFF2C3D6C),
    Color(0xFF1E2B52),
    Color(0xFF152042),
  ];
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
  static const _stops = [0.0, .16, .5, .82, 1.0];

  List<Color> get _on {
    if (accent.toARGB32() == _mint.toARGB32()) return _mintOn;
    const night = Color(0xFF04060C);
    return [
      Color.lerp(accent, Colors.white, .74)!,
      Color.lerp(accent, Colors.white, .22)!,
      Color.lerp(accent, Colors.black, .22)!,
      Color.lerp(accent, night, .5)!,
      Color.lerp(accent, night, .68)!,
    ];
  }

  List<Color> get _busy {
    if (accent.toARGB32() == _mint.toARGB32()) return _mintBusy;
    final on = _on;
    return [for (var i = 0; i < 5; i++) Color.lerp(_offBall[i], on[i], .5)!];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value * 26.4;
    final w = size.width;
    final start = Offset(-8, 4 * k);
    final control = Offset(.27 * w, 54 * k);
    final end = Offset(w / 2, 76 * k);
    Offset at(Offset a, Offset c, Offset b, double u) => a * ((1 - u) * (1 - u)) + c * (2 * (1 - u) * u) + b * (u * u);
    Offset tangent(Offset a, Offset c, Offset b, double u) => (c - a) * (2 * (1 - u)) + (b - c) * (2 * u);

    // the halo behind the ball, breathing over 4.8 s
    final haloColor = switch (lights) {
      _Lights.on => flake ? null : _on[1],
      _Lights.connecting || _Lights.picking => _busy[1],
      _Lights.waiting => _wait[1],
      _ => null,
    };
    if (haloColor != null) {
      final breathe = .86 + .14 * math.cos(2 * math.pi * t / 4.8);
      final hr = 148 * k;
      canvas.drawCircle(
        ball,
        hr,
        Paint()
          ..shader = RadialGradient(
            colors: [
              haloColor.withValues(alpha: .5 * breathe),
              haloColor.withValues(alpha: .16 * breathe),
              haloColor.withValues(alpha: 0),
            ],
            stops: const [.42, .68, 1],
          ).createShader(Rect.fromCircle(center: ball, radius: hr)),
      );
    }

    // the wire, mirrored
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

    // 7 lamps a side; k = 0 at the edge, 6 by the ball
    for (var side = 0; side < 2; side++) {
      for (var i = 0; i < 7; i++) {
        final u = (i + .62) / 7.22;
        var p = at(start, control, end, u);
        var d = tangent(start, control, end, u);
        if (side == 1) {
          p = Offset(w - p.dx, p.dy);
          d = Offset(-d.dx, d.dy);
        }
        final angle = math.atan2(d.dy, d.dx) * (side == 0 ? 1 : -1) * .25;
        final color = colors[(i + side * 3) % colors.length];
        var on = false;
        var glow = 1.0;
        var lamp = color;
        switch (lights) {
          case _Lights.off:
            on = false;
          case _Lights.picking:
            on = ((t / .6).floor() + i) % 2 == 0;
          case _Lights.connecting:
            final phase = t % 2.2;
            on = phase >= .17 * i && phase < .17 * i + .62 * 2.2;
          case _Lights.waiting:
            on = i < 5;
          case _Lights.on:
            on = true;
            final group = (i + side) % 3;
            final wave = math.cos(2 * math.pi * (t - .8 * group) / 2.4);
            glow = .675 + .325 * wave;
          case _Lights.error:
            final burnt = side == 0 && i == 3;
            if (burnt) {
              final spark = (t % 1.1) < .14;
              on = spark;
              lamp = const Color(0xFFFF4D4F);
            } else {
              on = false;
            }
        }
        paintLamp(
          canvas,
          p,
          on ? Color.lerp(const Color(0xFF26355C), lamp, glow)! : lamp,
          on: on,
          scale: k,
          glow: glow,
          angle: angle,
        );
      }
    }

    if (flake) return;

    // the hanger and the ball
    final gold = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF9A6A1E), Color(0xFFFFE7A8), Color(0xFFE9B04A), Color(0xFF9A6A1E)],
        stops: [0, .35, .6, 1],
      ).createShader(Rect.fromLTWH(ball.dx - 15 * k, 0, 30 * k, 10));
    canvas.drawLine(
      end,
      Offset(ball.dx, ball.dy - 88 * k),
      Paint()
        ..color = const Color(0xFFE9B04A)
        ..strokeWidth = 2 * k,
    );
    canvas.drawCircle(
      Offset(ball.dx, ball.dy - 82.5 * k),
      6 * k,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * k
        ..shader = gold.shader,
    );
    canvas.drawPath(
      Path()
        ..moveTo(ball.dx - 15 * k, ball.dy - 68 * k)
        ..lineTo(ball.dx - 13.5 * k, ball.dy - 77.5 * k)
        ..quadraticBezierTo(ball.dx, ball.dy - 81 * k, ball.dx + 13.5 * k, ball.dy - 77.5 * k)
        ..lineTo(ball.dx + 15 * k, ball.dy - 68 * k)
        ..close(),
      gold,
    );
    final glass = switch (lights) {
      _Lights.on => _on,
      _Lights.connecting || _Lights.picking => _busy,
      _Lights.waiting => _wait,
      _ => _offBall,
    };
    final rect = Rect.fromCircle(center: ball, radius: radius);
    canvas.drawCircle(
      ball,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.28, -.46),
          radius: .86 * 2,
          colors: glass,
          stops: _stops,
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipPath(Path()..addOval(rect));
    final band = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * k
      ..color = (lights == _Lights.off || lights == _Lights.error ? const Color(0xFF8FA0C8) : const Color(0xFFFFE2A0))
          .withValues(alpha: .85);
    for (final dy in [-45.0, 35.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(ball.dx - 65.1 * k, ball.dy + dy * k)
          ..quadraticBezierTo(ball.dx, ball.dy + (dy + 24.5) * k, ball.dx + 65.1 * k, ball.dy + dy * k),
        band,
      );
    }
    canvas.restore();
    // the shine
    canvas.save();
    canvas.translate(ball.dx - 27 * k, ball.dy - 37 * k);
    canvas.rotate(-38 * math.pi / 180);
    final shineRect = Rect.fromCenter(center: Offset.zero, width: 42 * k, height: 24 * k);
    canvas.drawOval(
      shineRect,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.white.withValues(alpha: .85), Colors.white.withValues(alpha: 0)],
        ).createShader(shineRect),
    );
    canvas.restore();
    canvas.drawArc(
      Rect.fromCircle(center: ball, radius: 65 * k),
      -.27,
      .55,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * k
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: .42),
    );
    // the power sign
    final icon = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2 * 1.75 * k
      ..strokeCap = StrokeCap.round
      ..color = lights == _Lights.off || lights == _Lights.error ? const Color(0xFFC6D2EE) : Colors.white;
    final s = 1.75 * k;
    final o = ball + Offset(-21 * k, -21 * k);
    canvas.drawLine(o + Offset(12 * s, 3 * s), o + Offset(12 * s, 11 * s), icon);
    canvas.drawArc(
      Rect.fromCircle(center: o + Offset(12 * s, 13 * s), radius: 8 * s),
      -math.pi / 2 + .78,
      2 * math.pi - 1.56,
      false,
      icon,
    );
  }

  @override
  bool shouldRepaint(_GarlandPainter old) =>
      old.lights != lights ||
      old.k != k ||
      old.ball != ball ||
      old.accent != accent ||
      old.flake != flake ||
      old.colors.length != colors.length ||
      !listEquals(old.colors, colors);
}

// --- the candy bar, the mountains ---

/// The traffic bar in winter: candy stripes, 6 high.
class CandyBar extends StatelessWidget {
  const CandyBar({super.key, required this.ratio, required this.color});

  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 6,
    child: CustomPaint(painter: _CandyPainter(ratio.clamp(0, 1), color, context.np.surfaceHighest)),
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
    final stripe = Paint()..color = const Color(0xFFEAFBF4);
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

/// The speed chart in winter: the download as a snowy ridge, the upload as hills in front.
class MountainChart extends CustomPainter {
  MountainChart({required this.down, required this.up, required this.shift});

  final List<double> down;
  final List<double> up;
  final double shift;

  List<Offset> _points(List<double> values, Size size, double top, double max) {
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

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final max = [...down, ...up].fold<double>(0, math.max);
    final d = _points(down, size, 6, max);
    final u = _points(up, size, 30, max);
    if (d.length >= 2) {
      final ridge = Path()
        ..moveTo(d.first.dx, size.height)
        ..addPolygon(d, false)
        ..lineTo(d.last.dx, size.height)
        ..close();
      canvas.drawPath(
        ridge,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF5D77AE), Color(0xFF2D3F6A)],
          ).createShader(Offset.zero & size),
      );
      // snow on the peaks: a white line along the ridge
      canvas.drawPath(
        Path()..addPolygon(d, false),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xFFF1F6FF),
      );
    }
    if (u.length >= 2) {
      final hills = Path()..moveTo(u.first.dx, size.height);
      hills.lineTo(u.first.dx, u.first.dy);
      for (var i = 1; i < u.length; i++) {
        final mid = Offset((u[i - 1].dx + u[i].dx) / 2, (u[i - 1].dy + u[i].dy) / 2);
        hills.quadraticBezierTo(u[i - 1].dx, u[i - 1].dy, mid.dx, mid.dy);
      }
      hills
        ..lineTo(u.last.dx, u.last.dy)
        ..lineTo(u.last.dx, size.height)
        ..close();
      canvas.drawPath(hills, Paint()..color = const Color(0xFF1B2F59));
    }
  }

  @override
  bool shouldRepaint(MountainChart old) => old.shift != shift || old.down != down || old.up != up;
}

/// The first run in winter: a snow globe with Orbit inside.
class SnowGlobe extends StatelessWidget {
  const SnowGlobe({super.key});

  @override
  Widget build(BuildContext context) => const WinterSvg('globe');
}
