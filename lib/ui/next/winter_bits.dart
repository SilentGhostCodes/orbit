import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/theme/orbit_theme.dart';
import 'package:orbit/ui/next/palette.dart';

/// Small pieces of the New Year interface used all over it: snow caps on cards, the garland along
/// the top of pages, the starry sky behind them.

/// A stable seed from any text, so the snow on a card is the same on every repaint.
int seedOf(String text) {
  var h = 17;
  for (final c in text.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

/// Snow lying on the top edge of a card [width] wide: bumps on top every ≈40 dp (2–10 high),
/// drips below every ≈25 dp (3–8 long), 10 dp above the card and 3–4 dp past its sides.
class SnowCap extends StatelessWidget {
  const SnowCap({super.key, required this.seed, this.dim = false});

  final int seed;

  /// The VPN is off: greyer snow.
  final bool dim;

  /// How far the cap reaches above the card.
  static const rise = 10.0;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(size: const Size(double.infinity, 22), painter: _SnowCapPainter(seed, dim)),
    ),
  );
}

class _SnowCapPainter extends CustomPainter {
  _SnowCapPainter(this.seed, this.dim);

  final int seed;
  final bool dim;

  @override
  void paint(Canvas canvas, Size size) {
    // the card's top edge is at y = rise
    const base = SnowCap.rise;
    final rnd = math.Random(seed);
    final w = size.width;
    const side = 3.5;
    final left = -side;
    final right = w + side;

    // top: bumps every ≈40 dp
    final topCount = math.max(2, ((right - left) / 40).round());
    final top = <Offset>[
      for (var i = 0; i <= topCount; i++)
        Offset(left + (right - left) * i / topCount, base - (i == 0 || i == topCount ? 3 : 2 + rnd.nextDouble() * 8)),
    ];
    // bottom: drips every ≈25 dp
    final bottomCount = math.max(2, ((right - left) / 25).round());
    final bottom = <Offset>[
      for (var i = 0; i <= bottomCount; i++)
        Offset(
          left + (right - left) * i / bottomCount,
          base + (i == 0 || i == bottomCount ? 2 : 3 + rnd.nextDouble() * 5),
        ),
    ];

    final path = Path()..moveTo(top.first.dx, top.first.dy);
    // smooth through the midpoints of the top points
    for (var i = 1; i < top.length; i++) {
      final mid = Offset((top[i - 1].dx + top[i].dx) / 2, (top[i - 1].dy + top[i].dy) / 2);
      path.quadraticBezierTo(top[i - 1].dx, top[i - 1].dy, mid.dx, mid.dy);
    }
    path.lineTo(top.last.dx, top.last.dy);
    // the rounded right end
    path.quadraticBezierTo(right + 2, (top.last.dy + bottom.last.dy) / 2, bottom.last.dx, bottom.last.dy);
    for (var i = bottom.length - 2; i >= 0; i--) {
      final mid = Offset((bottom[i + 1].dx + bottom[i].dx) / 2, (bottom[i + 1].dy + bottom[i].dy) / 2);
      path.quadraticBezierTo(bottom[i + 1].dx, bottom[i + 1].dy, mid.dx, mid.dy);
    }
    path.lineTo(bottom.first.dx, bottom.first.dy);
    path.quadraticBezierTo(left - 2, (top.first.dy + bottom.first.dy) / 2, top.first.dx, top.first.dy);
    path.close();

    final colors = dim
        ? const [Color(0xFFDCE6F7), Color(0xFFC6D4EC), Color(0xFF93A8D0)]
        : const [Colors.white, Color(0xFFF1F6FF), Color(0xFFC0D1EE)];
    final paint = Paint()
      ..shader = ui.Gradient.linear(const Offset(0, 0), Offset(0, base + 8), colors, const [0, .55, 1]);
    // a soft shadow under the snow
    canvas.drawPath(path.shift(const Offset(0, 1.5)), Paint()..color = const Color(0x33000000));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_SnowCapPainter old) => old.seed != seed || old.dim != dim;
}

/// Puts a [SnowCap] on top of [child] in the winter palette; just [child] otherwise.
class Capped extends StatelessWidget {
  const Capped({super.key, required this.child, required this.seed, this.dim = false, this.enabled = true});

  final Widget child;
  final int seed;
  final bool dim;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled || !context.np.winter) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          left: 0,
          right: 0,
          top: -SnowCap.rise,
          child: SnowCap(seed: seed, dim: dim),
        ),
      ],
    );
  }
}

/// Lamp colours of the garland.
List<Color> garlandColors(GarlandColors style) => switch (style) {
  GarlandColors.warm => const [Color(0xFFFFC766), Color(0xFFFFB347), Color(0xFFFFD98A)],
  GarlandColors.multi => const [
    Color(0xFFFF6B6B),
    Color(0xFFFFC766),
    Color(0xFF5BE0A8),
    Color(0xFF6FA8F5),
    Color(0xFFFF7AD9),
  ],
  GarlandColors.accent => [OrbitColors.accent, Color.lerp(OrbitColors.accent, Colors.white, .35)!],
};

/// One lamp: a small capped bulb hanging from the wire, glowing when [on].
void paintLamp(
  Canvas canvas,
  Offset at,
  Color color, {
  required bool on,
  double scale = 1,
  double glow = 1,
  double angle = 0,
}) {
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(angle);
  canvas.scale(scale);
  if (on && glow > 0) {
    canvas.drawCircle(
      const Offset(0, 9),
      11,
      Paint()
        ..color = color.withValues(alpha: .45 * glow)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
  }
  // the cap
  canvas.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTWH(-2.2, 0, 4.4, 3.6), const Radius.circular(1)),
    Paint()..color = const Color(0xFF3B4A6B),
  );
  final bulb = Path()
    ..moveTo(0, 3)
    ..cubicTo(4.2, 3.4, 4.6, 9.5, 2.6, 12.6)
    ..quadraticBezierTo(0, 15.2, -2.6, 12.6)
    ..cubicTo(-4.6, 9.5, -4.2, 3.4, 0, 3)
    ..close();
  final fill = on ? color : Color.lerp(color, const Color(0xFF26355C), .78)!;
  canvas.drawPath(bulb, Paint()..color = fill);
  if (on) {
    canvas.drawCircle(const Offset(-1.1, 6.6), 1.1, Paint()..color = Colors.white.withValues(alpha: .7));
  }
  canvas.restore();
}

/// The thin garland along the top of inner pages: a sagging wire with small lamps, lit.
class GarlandTop extends StatelessWidget {
  const GarlandTop({super.key, required this.style});

  final GarlandColors style;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(size: const Size(double.infinity, 34), painter: _GarlandTopPainter(garlandColors(style))),
    ),
  );
}

class _GarlandTopPainter extends CustomPainter {
  _GarlandTopPainter(this.colors);

  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    const spans = 3;
    final wire = Paint()
      ..color = const Color(0xFF2F5A4E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    final path = Path()..moveTo(-4, 2);
    final lamps = <Offset>[];
    for (var s = 0; s < spans; s++) {
      final x0 = -4 + (w + 8) * s / spans;
      final x1 = -4 + (w + 8) * (s + 1) / spans;
      final c = Offset((x0 + x1) / 2, 22);
      path.quadraticBezierTo(c.dx, c.dy, x1, 2);
      // lamps along this span
      const n = 7;
      for (var k = 1; k < n; k++) {
        final t = k / n;
        final x = (1 - t) * (1 - t) * x0 + 2 * (1 - t) * t * c.dx + t * t * x1;
        final y = (1 - t) * (1 - t) * 2 + 2 * (1 - t) * t * c.dy + t * t * 2;
        lamps.add(Offset(x, y));
      }
    }
    canvas.drawPath(path, wire);
    for (final (i, p) in lamps.indexed) {
      paintLamp(canvas, p, colors[i % colors.length], on: true, scale: .62, glow: .8);
    }
  }

  @override
  bool shouldRepaint(_GarlandTopPainter old) => !_same(old.colors, colors);
}

bool _same(List<Color> a, List<Color> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The winter night behind a page: the sky gradient and still stars.
class WinterSky extends StatelessWidget {
  const WinterSky({super.key, this.stars = 46, this.seed = 7});

  final int stars;
  final int seed;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _SkyPainter(stars, seed), size: Size.infinite),
  );
}

class _SkyPainter extends CustomPainter {
  _SkyPainter(this.stars, this.seed);

  final int stars;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, NextPalette.winterSky, const [0, .45, 1]),
    );
    final rnd = math.Random(seed);
    final dot = Paint();
    for (var i = 0; i < stars; i++) {
      final p = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      final r = .6 + rnd.nextDouble() * 1.1;
      dot.color = Colors.white.withValues(alpha: .25 + rnd.nextDouble() * .5);
      canvas.drawCircle(p, r, dot);
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) => old.stars != stars || old.seed != seed;
}
