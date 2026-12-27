import 'package:flutter/material.dart';
import 'package:orbit/theme/orbit_theme.dart';

/// Colours of the new interface: the same names as [OrbitColors], in two sets, the usual one and
/// the winter one of the New Year interface. Read with `context.np`; the accent stays
/// [OrbitColors.accent], which the user picks.
@immutable
class NextPalette extends ThemeExtension<NextPalette> {
  const NextPalette({
    required this.winter,
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.surfaceHighest,
    required this.divider,
    required this.text,
    required this.text2,
    required this.text3,
    required this.warning,
    required this.danger,
    required this.scrim,
  });

  /// The New Year interface: snow caps, a garland, a night sky behind the pages.
  final bool winter;

  final Color background;
  final Color surface;
  final Color surfaceHigh;
  final Color surfaceHighest;
  final Color divider;
  final Color text;
  final Color text2;
  final Color text3;
  final Color warning;
  final Color danger;

  /// What darkens the screen under a sheet or a window.
  final Color scrim;

  static const normal = NextPalette(
    winter: false,
    background: OrbitColors.background,
    surface: OrbitColors.surface,
    surfaceHigh: OrbitColors.surfaceHigh,
    surfaceHighest: OrbitColors.surfaceHighest,
    divider: OrbitColors.divider,
    text: OrbitColors.textPrimary,
    text2: OrbitColors.textSecondary,
    text3: OrbitColors.textTertiary,
    warning: OrbitColors.warning,
    danger: OrbitColors.danger,
    scrim: Color(0x8C000000),
  );

  static const snowy = NextPalette(
    winter: true,
    background: Color(0xFF0F1830),
    surface: Color(0xFF17223C),
    surfaceHigh: Color(0xFF223258),
    surfaceHighest: Color(0xFF2D3F6A),
    divider: Color(0xFF28385D),
    text: Color(0xFFF3F6FC),
    text2: Color(0xFFA3B3D1),
    text3: Color(0xFF8C9DC0),
    warning: Color(0xFFFFC766),
    danger: Color(0xFFFF7A7C),
    scrim: Color(0x9E060B18),
  );

  /// The winter screen's sky, top to bottom.
  static const winterSky = [Color(0xFF0B1224), Color(0xFF111D3B), Color(0xFF1D3159)];

  static const flower = OrbitColors.flowerLight;

  /// The blue notice ("Сейчас действуют правила подписки") and its icon.
  static const info = Color(0xFF6FA8F5);

  /// The subtitle on a tile that is on, and the text of a window: a little lighter than [text2].
  Color get softText => winter ? const Color(0xFFB9C8E2) : const Color(0xFFAEAFB4);

  /// The traffic bar while the VPN is off.
  static const barOff = Color(0xFF8A8B90);

  /// Icon colour on the coloured squares of settings rows.
  static const onIcon = Color(0xFF111214);

  Color get accent => OrbitColors.accent;
  Color get onAccent => OrbitColors.onAccent;

  /// The accent at [alpha] (0..1), for the tinted backgrounds and borders of the design.
  Color accentA(double alpha) => OrbitColors.accent.withValues(alpha: alpha);

  /// Behind what is on or selected: the accent at 14 %. In winter over the card's own colour, or
  /// the stars would show through.
  Color get tint => winter ? Color.alphaBlend(accentA(.15), surface) : accentA(.14);

  static NextPalette of(BuildContext context) => Theme.of(context).extension<NextPalette>() ?? normal;

  @override
  NextPalette copyWith({bool? winter}) => winter == null ? this : (winter ? snowy : normal);

  @override
  NextPalette lerp(NextPalette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return NextPalette(
      winter: t < .5 ? winter : other.winter,
      background: l(background, other.background),
      surface: l(surface, other.surface),
      surfaceHigh: l(surfaceHigh, other.surfaceHigh),
      surfaceHighest: l(surfaceHighest, other.surfaceHighest),
      divider: l(divider, other.divider),
      text: l(text, other.text),
      text2: l(text2, other.text2),
      text3: l(text3, other.text3),
      warning: l(warning, other.warning),
      danger: l(danger, other.danger),
      scrim: l(scrim, other.scrim),
    );
  }
}

extension NextPaletteContext on BuildContext {
  NextPalette get np => NextPalette.of(this);
}

/// Manrope at a size, weight and colour, as the design writes them (fs-14 fw-700 …). The line
/// height is the font's own and there is no letter spacing: left null, both would come from the
/// Material theme (1.43 and .25) and stretch every text.
TextStyle ns(double size, FontWeight weight, Color color, {double? height, double? spacing}) => TextStyle(
  fontFamily: OrbitFonts.sans,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height ?? kTextHeightNone,
  leadingDistribution: TextLeadingDistribution.even,
  letterSpacing: spacing ?? 0,
);

/// JetBrains Mono: pings, times, speeds, links.
TextStyle nm(double size, Color color, {FontWeight weight = FontWeight.w500, double? height}) => TextStyle(
  fontFamily: OrbitFonts.mono,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height ?? kTextHeightNone,
  leadingDistribution: TextLeadingDistribution.even,
  letterSpacing: 0,
);

/// The height of one line of [ns] text at [size]: Manrope's own.
double lineOf(BuildContext context, double size) => MediaQuery.textScalerOf(context).scale(size) * 1.366;
