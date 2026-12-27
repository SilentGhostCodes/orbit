import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/theme/orbit_theme.dart';
import 'package:orbit/ui/next/palette.dart';
import 'package:orbit/ui/next/winter_shapes.dart';

/// Small pieces of the New Year interface used all over it: snow caps on cards, the garlands on
/// pages, the starry sky and the falling snow.

/// A stable seed from any text, so a card keeps its snow on every repaint.
int seedOf(String text) {
  var h = 17;
  for (final c in text.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

// --- snow caps ---

/// Which of the design's snow outlines lies on a card, by what the card is.
enum CapKind {
  /// A group of rows on a page.
  group,

  /// The subscription card on the home screen: thicker.
  card,
  slide,
  dialog,
  sign,

  /// A modal sheet, and the sheet at the bottom of the home screen: past the edges of the screen.
  sheet,
  bottom,
}

/// Snow lying on the top edge of a card: 10 dp above it, hanging in drips below. Drawn as the
/// design draws it, stretched to the card's width.
class SnowCap extends StatelessWidget {
  const SnowCap({super.key, required this.kind, this.seed = 0, this.dim = false});

  final CapKind kind;
  final int seed;

  /// The VPN is off: greyer snow.
  final bool dim;

  /// How far the cap reaches above the card.
  static const rise = 10.0;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        size: const Size(double.infinity, 37),
        painter: _SnowCapPainter(switch (kind) {
          CapKind.group => seed.isEven ? capGroupA : capGroupB,
          CapKind.card => capCard,
          CapKind.slide => capSlide,
          CapKind.dialog => capDialog,
          CapKind.sign => capSign,
          CapKind.sheet => capSheet,
          CapKind.bottom => capBottom,
        }, dim),
      ),
    ),
  );
}

class _SnowCapPainter extends CustomPainter {
  _SnowCapPainter(this.shape, this.dim);

  final CapShape shape;
  final bool dim;

  static const _lit = [Colors.white, Color(0xFFF1F6FF), Color(0xFFC0D1EE)];
  static const _dim = [Color(0xFFDCE6F7), Color(0xFFC6D4EC), Color(0xFF93A8D0)];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final p = shape.points;
    final path = Path()..moveTo(p[0], p[1]);
    for (var i = 2; i + 5 < p.length; i += 6) {
      path.cubicTo(p[i], p[i + 1], p[i + 2], p[i + 3], p[i + 4], p[i + 5]);
    }
    path.close();
    final b = path.getBounds();
    canvas.save();
    canvas.scale(size.width / shape.width, 1);
    canvas.drawPath(
      path,
      Paint()..shader = ui.Gradient.linear(Offset(0, b.top), Offset(0, b.bottom), dim ? _dim : _lit, const [.1, .5, 1]),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SnowCapPainter old) => old.shape != shape || old.dim != dim;
}

/// Puts a [SnowCap] on top of [child] in the winter palette; just [child] otherwise. On the home
/// screen the snow is greyer while the VPN is off; pages, sheets and dialogs are always lit. [handle] is the sheet's bar, which lies on the snow.
class Capped extends ConsumerWidget {
  const Capped({
    super.key,
    required this.child,
    this.seed = 0,
    this.kind = CapKind.group,
    this.enabled = true,
    this.handle = false,
  });

  final Widget child;
  final int seed;
  final CapKind kind;
  final bool enabled;
  final bool handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!enabled || !context.np.winter) return child;
    final home = switch (kind) {
      CapKind.card || CapKind.slide || CapKind.bottom || CapKind.sign => true,
      _ => false,
    };
    final dim = home && ref.watch(vpnStateProvider) != VpnState.connected;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          left: 0,
          right: 0,
          top: -SnowCap.rise,
          child: SnowCap(kind: kind, seed: seed, dim: dim),
        ),
        if (handle)
          Positioned(
            left: 0,
            right: 0,
            top: -1,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: dim ? const Color(0xFF6E84B2) : const Color(0xFF93A9D2),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// --- lamps ---

/// A lamp's glass, from its middle to the edge, and its glow.
@immutable
class LampColor {
  const LampColor(this.light, this.color, this.edge, this.glow);

  /// Shades of one colour, for the garland in the accent.
  factory LampColor.of(Color c) => LampColor(
    Color.lerp(c, Colors.white, .88)!,
    Color.lerp(c, Colors.white, .18)!,
    Color.lerp(c, const Color(0xFF04060C), .22)!,
    c,
  );

  final Color light;
  final Color color;
  final Color edge;
  final Color glow;

  static const gold = LampColor(Color(0xFFFFF8E3), Color(0xFFFFD27A), Color(0xFFF2A33A), Color(0xFFFFB64D));
  static const red = LampColor(Color(0xFFFFE9E4), Color(0xFFFF7B72), Color(0xFFDB3F45), Color(0xFFFF5A55));
  static const green = LampColor(Color(0xFFE9FFF5), Color(0xFF5FE6B0), Color(0xFF1FA878), Color(0xFF3DD6A0));
  static const blue = LampColor(Color(0xFFEEF7FF), Color(0xFF7CC0FF), Color(0xFF3E86E0), Color(0xFF5AA8FF));
  static const pink = LampColor(Color(0xFFFFEFF8), Color(0xFFFF9BD0), Color(0xFFE0569F), Color(0xFFFF7ABF));
  static const dead = LampColor(Color(0xFFFFE3DC), Color(0xFFFF5F5A), Color(0xFFA32632), Color(0xFFFF4B4B));
  static const off = LampColor(Color(0xFF5B6D98), Color(0xFF3A4C78), Color(0xFF2A3A62), Color(0xFF3A4C78));

  @override
  bool operator ==(Object other) =>
      other is LampColor && other.light == light && other.color == color && other.edge == edge && other.glow == glow;

  @override
  int get hashCode => Object.hash(light, color, edge, glow);
}

/// Lamp colours of the garland, in the order they hang.
List<LampColor> garlandColors(GarlandColors style) => switch (style) {
  GarlandColors.warm => const [LampColor.gold],
  GarlandColors.multi => const [LampColor.red, LampColor.gold, LampColor.green, LampColor.blue, LampColor.pink],
  GarlandColors.accent => [
    if (OrbitColors.accent.toARGB32() == OrbitColors.defaultAccent.toARGB32())
      LampColor.green
    else
      LampColor.of(OrbitColors.accent),
  ],
};

final _bulb = Path()
  ..moveTo(0, 3.4)
  ..cubicTo(4.9, 4.8, 6.4, 9.4, 5.4, 13.2)
  ..cubicTo(4.6, 16.6, 2.1, 18.9, 0, 20.4)
  ..cubicTo(-2.1, 18.9, -4.6, 16.6, -5.4, 13.2)
  ..cubicTo(-6.4, 9.4, -4.9, 4.8, 0, 3.4)
  ..close();

/// One lamp hanging at [at] from the wire, turned by [degrees]; dark blue glass when not [on].
/// Only the glow twinkles ([glow] 0..1). No blurs: this is drawn on every frame of the garland.
void paintLamp(
  Canvas canvas,
  Offset at,
  LampColor lamp, {
  required bool on,
  double scale = 1,
  double glow = 1,
  double degrees = 0,
}) {
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(degrees * math.pi / 180);
  canvas.scale(scale);
  if (on && glow > 0) {
    canvas.drawCircle(
      const Offset(0, 12),
      19,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(0, 12),
          19,
          [
            lamp.glow.withValues(alpha: .6 * glow),
            lamp.glow.withValues(alpha: .2 * glow),
            lamp.glow.withValues(alpha: 0),
          ],
          const [0, .45, 1],
        ),
    );
  }
  canvas.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(-2.7, -1, 5.4, 5.6), const Radius.circular(1.3)),
    Paint()..color = const Color(0xFF2A5C54),
  );
  final c = on ? lamp : LampColor.off;
  canvas.drawPath(
    _bulb,
    Paint()..shader = ui.Gradient.radial(const Offset(-.9, 11.9), 9.6, [c.light, c.color, c.edge], const [0, .5, 1]),
  );
  canvas.drawOval(
    Rect.fromCenter(center: const Offset(-2, 9.4), width: 2.2, height: 5),
    Paint()..color = Colors.white.withValues(alpha: on ? .9 : .22),
  );
  canvas.restore();
}

/// The garland on inner pages. [big]: larger lamps on a wire across the right half, as on
/// Настройки, Оформление and qWDTT; otherwise small ones along the top edge.
class GarlandTop extends StatelessWidget {
  const GarlandTop({super.key, required this.style, this.big = false});

  final GarlandColors style;
  final bool big;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, big ? 60 : 28),
        painter: _GarlandTopPainter(garlandColors(style), big),
      ),
    ),
  );
}

class _GarlandTopPainter extends CustomPainter {
  _GarlandTopPainter(this.colors, this.big);

  final List<LampColor> colors;
  final bool big;

  static const _big = [
    (195.2, 10.0, 5.0),
    (226.4, 23.9, -6.0),
    (260.0, 32.7, 5.0),
    (296.2, 36.4, -6.0),
    (334.9, 35.0, 5.0),
    (376.1, 28.4, -6.0),
  ];
  static const _small = [
    (7.1, -4.7, 4.0),
    (31.1, -2.8, 10.0),
    (54.5, -1.1, 4.0),
    (77.3, .5, 10.0),
    (99.6, 2.0, 4.0),
    (121.4, 3.4, 10.0),
    (142.5, 4.5, 4.0),
    (163.2, 5.6, 10.0),
    (183.2, 6.5, 4.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 390;
    final wire = Paint()
      ..color = const Color(0xFF3C7A6C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = big ? 2 : 1.6;
    if (big) {
      canvas.drawPath(
        Path()
          ..moveTo(168 * k, -8)
          ..quadraticBezierTo(258 * k, 62, 402 * k, 22),
        wire,
      );
      for (final (i, (x, y, a)) in _big.indexed) {
        paintLamp(canvas, Offset(x * k, y), colors[i % colors.length], on: true, scale: .66, degrees: a);
      }
      return;
    }
    canvas.drawPath(
      Path()
        ..moveTo(-8 * k, -6)
        ..quadraticBezierTo(105.3 * k, 3.5, 195 * k, 7)
        ..quadraticBezierTo(284.7 * k, 3.5, 398 * k, -6),
      wire,
    );
    for (final (i, (x, y, a)) in _small.indexed) {
      paintLamp(canvas, Offset(x * k, y), colors[i % colors.length], on: true, scale: .52, degrees: a);
      paintLamp(
        canvas,
        Offset(size.width - x * k, y),
        colors[(i + 2) % colors.length],
        on: true,
        scale: .52,
        degrees: a - 14,
      );
    }
  }

  @override
  bool shouldRepaint(_GarlandTopPainter old) => old.big != big || !sameLamps(old.colors, colors);
}

/// The garland on the first run: across the whole screen, its lamps not lit yet.
class UnlitGarland extends StatelessWidget {
  const UnlitGarland({super.key});

  @override
  Widget build(BuildContext context) => const IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(size: Size(double.infinity, 40), painter: _UnlitPainter()),
    ),
  );
}

class _UnlitPainter extends CustomPainter {
  const _UnlitPainter();

  static const _lamps = [
    (11.3, 3.1, 4.0),
    (41.7, 7.7, 10.0),
    (71.1, 11.7, 4.0),
    (99.7, 15.0, 10.0),
    (127.3, 17.8, 4.0),
    (154.1, 19.9, 10.0),
    (179.9, 21.4, 4.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 390;
    canvas.drawPath(
      Path()
        ..moveTo(-8 * k, 0)
        ..quadraticBezierTo(105.3 * k, 19, 195 * k, 22)
        ..quadraticBezierTo(284.7 * k, 19, 398 * k, 0),
      Paint()
        ..color = const Color(0xFF3C7A6C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    for (final (x, y, a) in _lamps) {
      paintLamp(canvas, Offset(x * k, y), LampColor.off, on: false, scale: .7, degrees: a);
      paintLamp(canvas, Offset(size.width - x * k, y), LampColor.off, on: false, scale: .7, degrees: a - 14);
    }
  }

  @override
  bool shouldRepaint(_UnlitPainter old) => false;
}

bool sameLamps(List<LampColor> a, List<LampColor> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// --- the sky ---

/// The winter night: the sky gradient and still stars.
class WinterSky extends StatelessWidget {
  const WinterSky({super.key});

  @override
  Widget build(BuildContext context) => const RepaintBoundary(
    child: CustomPaint(painter: _SkyPainter(), size: Size.infinite),
  );
}

class _SkyPainter extends CustomPainter {
  const _SkyPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, NextPalette.winterSky, const [0, .45, 1]),
    );
    final dot = Paint();
    for (final (x, y, r, a) in starDots) {
      dot.color = const Color(0xFFDCE8FF).withValues(alpha: a);
      canvas.drawCircle(Offset(x * size.width / 390, y * size.height / 844), r, dot);
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) => false;
}

/// Falling snow: 36 small flakes at 22 dp/s and 17 big ones at 39 dp/s, straight down. Stops off
/// screen (the ticker follows TickerMode) and stands still when animations are off.
class SnowFall extends StatefulWidget {
  const SnowFall({super.key});

  @override
  State<SnowFall> createState() => _SnowFallState();
}

class _SnowFallState extends State<SnowFall> with SingleTickerProviderStateMixin {
  late final AnimationController _clock;

  @override
  void initState() {
    super.initState();
    // 34 falls of the big flakes and 19 of the small: both are back where they were at the end
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 34 * 19),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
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
      child: ClipRect(
        child: CustomPaint(size: Size.infinite, painter: _SnowPainter(_clock)),
      ),
    ),
  );
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.clock) : super(repaint: clock);

  final Animation<double> clock;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value * 34 * 19;
    // the design's tile, as tall as the screen when the screen is taller
    final tile = math.max(740.0, size.height + 12);
    void layer(List<(double, double, double, double)> flakes, double period) {
      final paint = Paint();
      final shift = (t % period) / period * tile;
      for (final (x, y, r, a) in flakes) {
        final dy = (y / 740 * tile + shift) % tile - 6;
        if (dy > size.height + 6) continue;
        paint.color = Colors.white.withValues(alpha: a);
        canvas.drawCircle(Offset(x / 390 * size.width, dy), r, paint);
      }
    }

    layer(farFlakes, 34);
    layer(nearFlakes, 19);
  }

  @override
  bool shouldRepaint(_SnowPainter old) => old.clock != clock;
}
