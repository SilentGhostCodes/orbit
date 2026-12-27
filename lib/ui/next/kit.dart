import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/ui/next/palette.dart';
import 'package:orbit/ui/next/winter_bits.dart';

/// The building blocks of the new interface, sized as in the design: pages, groups, rows,
/// switches, chips, fields, buttons, sheets and windows. All take their colours from
/// [NextPalette], so the New Year interface is the same widgets in winter colours.

const _fast = Duration(milliseconds: 200);

bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

Duration motion(BuildContext context, Duration d) => reduceMotion(context) ? Duration.zero : d;

/// Which garland hangs over a winter page.
enum PageGarland { small, big }

/// An inner page: 58 dp header with a 44 × 44 back arrow and a 22/800 title, fields of 16.
/// In winter, the night sky and a garland along the top.
class NPage extends ConsumerWidget {
  const NPage({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 28),
    this.compact = false,
    this.garland = PageGarland.small,
    this.behind,
    this.body,
  });

  final String title;
  final List<Widget> actions;
  final List<Widget> children;
  final EdgeInsets padding;

  /// A smaller title (18/700), on the pages that are one long list.
  final bool compact;
  final PageGarland garland;

  /// In winter, over the sky and under the page: falling snow.
  final Widget? behind;

  /// Instead of [children] in a list, for pages that scroll their own way.
  final Widget? body;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final header = Padding(
      padding: EdgeInsets.fromLTRB(6, compact ? 16 : 14, 10, 0),
      child: Row(
        children: [
          NIconButton(
            icon: Icons.arrow_back_ios_new_rounded,
            size: 19,
            label: 'Назад',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: compact ? ns(18, FontWeight.w700, p.text) : ns(22, FontWeight.w800, p.text, spacing: -.22),
            ),
          ),
          ...actions,
        ],
      ),
    );
    final view = MediaQuery.of(context);
    // a status bar taller than the space above the arrow pushes the page down
    final top = math.max(0.0, view.viewPadding.top - 6);
    // the list goes under the navigation bar and can be scrolled clear of it
    final content =
        body ??
        ListView(
          padding: padding + EdgeInsets.only(bottom: view.viewPadding.bottom),
          children: children,
        );
    return Scaffold(
      backgroundColor: p.background,
      body: Stack(
        children: [
          if (p.winter) const Positioned.fill(child: WinterSky()),
          if (p.winter && behind != null) Positioned.fill(child: behind!),
          if (p.winter)
            Positioned(
              left: 0,
              right: 0,
              top: top,
              child: GarlandTop(
                style: ref.watch(settingsProvider.select((s) => s.garland)),
                big: garland == PageGarland.big,
              ),
            ),
          Padding(
            padding: EdgeInsets.only(top: top),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    removeBottom: true,
                    child: content,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class NIconButton extends StatelessWidget {
  const NIconButton({super.key, required this.icon, required this.onPressed, this.label, this.size = 22, this.color});

  final IconData icon;
  final VoidCallback? onPressed;
  final String? label;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: InkResponse(
      onTap: onPressed,
      radius: 22,
      child: SizedBox.square(
        dimension: 44,
        child: Icon(icon, size: size, color: color ?? (onPressed == null ? context.np.text3 : context.np.text)),
      ),
    ),
  );
}

/// «Подключение», «Сеть»: 12.5/700 in text2, 6 dp in.
class NGroupTitle extends StatelessWidget {
  const NGroupTitle(this.text, {super.key, this.trailing, this.gap = 9});

  final String text;
  final Widget? trailing;

  /// To the card under it.
  final double gap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: 6, right: 6, bottom: gap),
    child: Row(
      children: [
        Expanded(child: Text(text, style: ns(12.5, FontWeight.w700, context.np.text2))),
        ?trailing,
      ],
    ),
  );
}

/// A rounded card (18, surface); in winter with snow on it when [cap].
class NCard extends StatelessWidget {
  const NCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.cap = false,
    this.seed = 1,
    this.color,
    this.border,
    this.radius = 18,
    this.kind = CapKind.group,
  });

  final Widget child;
  final EdgeInsets padding;
  final bool cap;
  final CapKind kind;
  final int seed;
  final Color? color;
  final BorderSide? border;
  final double radius;

  @override
  Widget build(BuildContext context) => Capped(
    enabled: cap,
    seed: seed,
    kind: kind,
    // a Material of its own, or the ripples of the rows inside would be painted under the colour
    child: Material(
      color: color ?? context.np.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: border ?? BorderSide.none),
      child: Padding(
        // room for the snow hanging over the first row
        padding: cap && kind == CapKind.group && context.np.winter ? padding + const EdgeInsets.only(top: 9) : padding,
        child: child,
      ),
    ),
  );
}

/// A titled group of rows in one card, 14 dp below the previous one (18 on Настройки).
class NGroup extends StatelessWidget {
  const NGroup({
    super.key,
    this.title,
    required this.children,
    this.cap = false,
    this.top = 14,
    this.gap = 9,
    this.trailing,
  });

  final String? title;
  final List<Widget> children;
  final bool cap;
  final double top;

  /// From the title to the card; more where snow lies on the card.
  final double gap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: top),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) NGroupTitle(title!, trailing: trailing, gap: cap && context.np.winter ? gap + 7 : gap),
        NCard(
          cap: cap,
          seed: seedOf(title ?? children.length.toString()),
          child: Column(children: children),
        ),
      ],
    ),
  );
}

/// The coloured 34 × 34 square with an icon at the start of a settings row.
class NIconSquare extends StatelessWidget {
  const NIconSquare({super.key, required this.icon, required this.color, this.size = 34});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
    child: Icon(icon, size: size * .56, color: NextPalette.onIcon),
  );
}

/// A settings row: a 15/600 title with a 12 subtitle, a 13.5 value, and a chevron when it opens
/// something. With an icon square, 56 dp and a line under the text only; without, from 46 dp and
/// the line across the card.
class NRow extends StatelessWidget {
  const NRow({
    super.key,
    required this.title,
    this.subtitle,
    this.value,
    this.icon,
    this.iconColor,
    this.leading,
    this.trailing,
    this.onTap,
    this.chevron,
    this.last = false,
    this.subtitleLines = 2,
    this.minHeight,
    this.valueLines = 1,
    this.dot = false,
  });

  final String title;
  final String? subtitle;
  final String? value;
  final IconData? icon;
  final Color? iconColor;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Defaults to whether the row opens something.
  final bool? chevron;
  final bool last;
  final int subtitleLines;
  final double? minHeight;
  final int valueLines;

  /// The accent as a dot before the value: «Оформление».
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final lead = leading ?? (icon == null ? null : NIconSquare(icon: icon!, color: iconColor ?? p.accent));
    final line = last ? null : Border(bottom: BorderSide(color: p.divider));
    final gap = lead == null ? 10.0 : 8.0;
    final content = Row(
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: ns(15, FontWeight.w600, p.text)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  maxLines: subtitleLines,
                  overflow: TextOverflow.ellipsis,
                  style: ns(12, FontWeight.w400, p.text2, height: lead == null ? 1.35 : null),
                ),
              ],
            ],
          ),
        ),
        if (dot) ...[
          SizedBox(width: gap),
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: p.accent,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: p.accentA(.25), spreadRadius: 3)],
            ),
          ),
        ],
        if (value != null) ...[
          SizedBox(width: gap),
          ConstrainedBox(
            // 190 of 390
            constraints: BoxConstraints(maxWidth: math.min(190, MediaQuery.sizeOf(context).width * .487)),
            child: Text(
              value!,
              textAlign: TextAlign.end,
              maxLines: valueLines,
              overflow: TextOverflow.ellipsis,
              style: ns(13.5, FontWeight.w400, p.text2, height: valueLines > 1 ? 1.35 : null),
            ),
          ),
        ],
        if (trailing != null) ...[SizedBox(width: gap), trailing!],
        if (chevron ?? (onTap != null && trailing == null)) ...[
          SizedBox(width: gap - 2),
          Icon(Icons.chevron_right_rounded, size: 18, color: p.text2),
        ],
      ],
    );
    return Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: lead == null
            ? Container(
                constraints: BoxConstraints(minHeight: minHeight ?? 46),
                padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
                decoration: BoxDecoration(border: line),
                alignment: Alignment.center,
                child: content,
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    lead,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(
                        constraints: BoxConstraints(minHeight: minHeight ?? 56),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(border: line),
                        alignment: Alignment.center,
                        child: content,
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// 36 × 20 with a 14 dp knob.
class NSwitch extends StatelessWidget {
  const NSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final d = motion(context, _fast);
    return Semantics(
      toggled: value,
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 36,
          height: onChanged == null ? 20 : 44,
          child: Center(
            child: AnimatedContainer(
              duration: d,
              width: 36,
              height: 20,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: value ? p.accent : p.surfaceHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: AnimatedAlign(
                duration: d,
                curve: Curves.easeOutCubic,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: AnimatedContainer(
                  duration: d,
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(color: value ? p.onAccent : p.text2, shape: BoxShape.circle),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row with a switch; the whole row toggles.
class NSwitchRow extends StatelessWidget {
  const NSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.last = false,
    this.titleSize = 15,
    this.padding = const EdgeInsets.symmetric(vertical: 11),
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool last;
  final double titleSize;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Semantics(
      toggled: value,
      button: true,
      child: InkWell(
        onTap: () => onChanged(!value),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: padding,
          decoration: BoxDecoration(
            border: last ? null : Border(bottom: BorderSide(color: p.divider)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: ns(titleSize, FontWeight.w600, p.text)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!, style: ns(12, FontWeight.w400, p.text2)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ExcludeSemantics(child: NSwitch(value: value)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tile with a switch: the quick ones on Настройки, «Фрагментация TLS». On, tinted with the
/// accent and with a 45 % border.
class NTile extends StatelessWidget {
  const NTile({
    super.key,
    required this.value,
    required this.onTap,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(14, 12, 12, 12),
  });

  final bool value;
  final VoidCallback onTap;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Semantics(
      toggled: value,
      button: true,
      child: AnimatedContainer(
        duration: motion(context, _fast),
        decoration: BoxDecoration(
          color: value ? p.tint : p.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: value ? p.accentA(.45) : p.divider),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// One choice of several: 52 dp ([dense], 50; [roomy], 60), a 22 dp circle with a 10 dp dot.
class NRadioRow extends StatelessWidget {
  const NRadioRow({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.last = false,
    this.dense = false,
    this.roomy = false,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final bool last;
  final bool dense;
  final bool roomy;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: roomy && subtitle != null ? 60 : (dense ? 50 : 52)),
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: roomy ? 9 : 6),
          decoration: BoxDecoration(
            border: last ? null : Border(bottom: BorderSide(color: p.divider)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: ns(15, FontWeight.w600, selected ? p.accent : p.text)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!, style: ns(12, FontWeight.w400, p.text2, height: 1.4)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 14),
              NRadio(selected: selected),
            ],
          ),
        ),
      ),
    );
  }
}

class NRadio extends StatelessWidget {
  const NRadio({super.key, required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return AnimatedContainer(
      duration: motion(context, _fast),
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? p.accent : p.surfaceHighest, width: 2),
      ),
      child: Center(
        child: AnimatedContainer(
          duration: motion(context, _fast),
          width: selected ? 10 : 0,
          height: selected ? 10 : 0,
          decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

/// A 36 dp pill in a 44 dp touch area: tinted when selected.
class NChip extends StatelessWidget {
  const NChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.iconColor,
    this.height = 36,
    this.padding = 16,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? iconColor;
  final double height;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: motion(context, _fast),
              height: height,
              padding: EdgeInsets.symmetric(horizontal: padding),
              decoration: BoxDecoration(
                color: selected ? p.accentA(.16) : p.accentA(0),
                borderRadius: BorderRadius.circular(height / 2),
                border: Border.all(color: selected ? p.accentA(.40) : p.divider),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 17, color: iconColor ?? (selected ? p.accent : p.text)),
                    const SizedBox(width: 6),
                  ],
                  Text(label, style: ns(13, FontWeight.w600, selected ? p.accent : (onTap == null ? p.text3 : p.text))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row of chips that scrolls sideways when it does not fit, up to the edges of the screen.
class NChips extends StatelessWidget {
  const NChips({super.key, required this.children, this.edge = 20});

  final List<Widget> children;

  /// The page's side field, which the row scrolls over.
  final double edge;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SizedBox(
      height: 44,
      child: OverflowBox(
        minWidth: box.maxWidth + edge * 2,
        maxWidth: box.maxWidth + edge * 2,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: edge),
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                for (final (i, c) in children.indexed) ...[if (i > 0) const SizedBox(width: 8), c],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Two or three choices side by side, the selected one filled with the accent.
class NSegmented extends StatelessWidget {
  const NSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.height = 38,
    this.radius = 14,
    this.fontSize = 12.5,
  });

  final List<String> options;
  final int selected;
  final ValueChanged<int> onChanged;
  final double height;
  final double radius;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(radius)),
      child: Row(
        children: [
          for (final (i, label) in options.indexed) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Semantics(
                selected: i == selected,
                button: true,
                child: GestureDetector(
                  onTap: () => onChanged(i),
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: motion(context, _fast),
                    height: height,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: i == selected ? p.accent : p.accentA(0),
                      borderRadius: BorderRadius.circular(radius - 4),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label.replaceFirst(' выбранн', '\nвыбранн'),
                        textAlign: TextAlign.center,
                        style: ns(fontSize, FontWeight.w700, i == selected ? p.onAccent : p.text),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A slider drawn as in the design: a 4 dp track and a 20 dp thumb, 9 dp in from the sides. It is
/// 36 dp high to be easy to touch: 8 dp of the gaps above and below are its own.
class NSlider extends StatelessWidget {
  const NSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.onChanged,
  });

  final int value;
  final int min;
  final int max;
  final String label;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return SizedBox(
      height: 36,
      child: SliderTheme(
        data: SliderThemeData(
          trackHeight: 4,
          activeTrackColor: p.accent,
          inactiveTrackColor: p.surfaceHighest,
          thumbColor: p.accent,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          trackShape: const _FullTrack(),
          overlayShape: SliderComponentShape.noOverlay,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10, elevation: 0, pressedElevation: 0),
          tickMarkShape: SliderTickMarkShape.noTickMark,
          showValueIndicator: ShowValueIndicator.onDrag,
          valueIndicatorColor: p.surfaceHighest,
          valueIndicatorTextStyle: ns(12, FontWeight.w700, p.text),
        ),
        child: Slider(
          value: value.clamp(min, max).toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: max - min,
          label: label,
          onChanged: (v) => onChanged(v.round()),
        ),
      ),
    );
  }
}

/// The track from edge to edge, without the shorter ends Material leaves for the thumb.
class _FullTrack extends RoundedRectSliderTrackShape {
  const _FullTrack();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) => Rect.fromLTWH(offset.dx, offset.dy + (parentBox.size.height - 4) / 2, parentBox.size.width, 4);

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) => super.paint(
    context,
    offset,
    parentBox: parentBox,
    sliderTheme: sliderTheme,
    enableAnimation: enableAnimation,
    textDirection: textDirection,
    thumbCenter: thumbCenter,
    secondaryOffset: secondaryOffset,
    isDiscrete: isDiscrete,
    isEnabled: isEnabled,
    additionalActiveTrackHeight: 0,
  );
}

/// A 46 dp field, radius 14; 1.4 dp accent border in focus.
class NField extends StatelessWidget {
  const NField({
    super.key,
    required this.controller,
    this.hint,
    this.mono = false,
    this.onChanged,
    this.onSubmitted,
    this.error = false,
    this.fill,
    this.suffix,
    this.keyboardType,
    this.autofocus = false,
    this.maxLines = 1,
    this.highlight = false,
    this.size,
    this.semantics,
  });

  final TextEditingController controller;
  final String? hint;
  final bool mono;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool error;
  final Color? fill;
  final Widget? suffix;
  final TextInputType? keyboardType;
  final bool autofocus;
  final int maxLines;

  /// An accent border when not focused too (a link is in the field).
  final bool highlight;

  /// Of the text; 14 when [mono], else 15.
  final double? size;

  /// What the field is, for a screen reader.
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final style = mono ? nm(size ?? 14, p.text) : ns(size ?? 15, FontWeight.w400, p.text);
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c, width: w),
    );
    final field = TextField(
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      autofocus: autofocus,
      keyboardType: keyboardType,
      minLines: 1,
      maxLines: maxLines,
      style: style,
      cursorColor: p.accent,
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: style.copyWith(color: p.text2),
        filled: true,
        fillColor: fill ?? p.surface,
        constraints: const BoxConstraints(minHeight: 46),
        suffixIcon: suffix,
        suffixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        enabledBorder: border(error ? p.danger : (highlight ? p.accent : p.divider), error || highlight ? 1.4 : 1),
        focusedBorder: border(error ? p.danger : p.accent, 1.4),
        border: border(p.divider, 1),
      ),
    );
    return semantics == null ? field : Semantics(label: semantics, child: field);
  }
}

/// Search: a 44 dp field with a magnifier.
class NSearch extends StatelessWidget {
  const NSearch({super.key, required this.controller, required this.hint, required this.onChanged, this.fill});

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return SizedBox(
      height: 44,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: ns(14, FontWeight.w400, p.text),
        cursorColor: p.accent,
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: ns(14, FontWeight.w400, p.text2),
          filled: true,
          fillColor: fill ?? p.surface,
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 13, right: 9),
            child: Icon(Icons.search_rounded, size: 20, color: p.text2),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 44),
          suffixIcon: controller.text.isEmpty
              ? null
              : NIconButton(
                  icon: Icons.close_rounded,
                  size: 18,
                  label: 'Очистить',
                  color: p.text2,
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          contentPadding: EdgeInsets.zero,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        ),
      ),
    );
  }
}

/// The main button: 52 dp, radius 16, 15/800 on the accent.
class NPrimaryButton extends StatelessWidget {
  const NPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
    this.height = 52,
    this.radius = 16,
    this.gap = 10,
    this.iconSize = 21,
    this.weight = FontWeight.w800,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final double height;
  final double radius;
  final double gap;
  final double iconSize;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final enabled = onPressed != null && !loading;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Material(
        color: enabled || loading ? p.accent : p.accentA(.4),
        borderRadius: BorderRadius.circular(radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: enabled ? onPressed : null,
          child: Center(
            child: loading
                ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: p.onAccent))
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[Icon(icon, size: iconSize, color: p.onAccent), SizedBox(width: gap)],
                      Flexible(
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: ns(15, weight, enabled ? p.onAccent : p.onAccent.withValues(alpha: .7)),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// An outlined button, 50 dp; [danger] for «Удалить подписку», [filled] on the first run.
class NOutlineButton extends StatelessWidget {
  const NOutlineButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.danger = false,
    this.filled = false,
    this.height = 50,
    this.radius = 16,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool danger;
  final bool filled;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final color = danger ? p.danger : p.text;
    final shape = BorderRadius.circular(radius);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Material(
        color: filled ? p.surface : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: BorderSide(color: danger ? p.danger.withValues(alpha: .4) : (filled ? p.divider : p.surfaceHighest)),
        ),
        child: InkWell(
          borderRadius: shape,
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: filled ? 21 : 20, color: color),
                  SizedBox(width: filled ? 8 : 9),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ns(14, FontWeight.w700, color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A dark button with an icon: «Вставить», «QR-код», «Пройти капчу». 46 dp.
class NTonalButton extends StatelessWidget {
  const NTonalButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconColor,
    this.height = 46,
    this.expand = true,
    this.radius = 14,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? iconColor;
  final double height;
  final bool expand;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final child = Material(
      color: p.surfaceHighest,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[Icon(icon, size: 19, color: iconColor ?? p.text), const SizedBox(width: 8)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ns(13.5, FontWeight.w700, p.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return SizedBox(height: height, width: expand ? double.infinity : null, child: child);
  }
}

/// The blue notice: «Сейчас действуют правила подписки…». [color] for the amber one.
class NNotice extends StatelessWidget {
  const NNotice({super.key, required this.text, this.color = NextPalette.info, this.icon = Icons.info_outline_rounded});

  final String text;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: ns(12.5, FontWeight.w400, context.np.text, height: 1.45))),
      ],
    ),
  );
}

/// A caption under a group: «Запросы идут по DoH через VPN.»
class NNote extends StatelessWidget {
  const NNote(this.text, {super.key, this.color, this.size = 12, this.height = 1.4});

  final String text;
  final Color? color;
  final double size;
  final double height;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Text(text, style: ns(size, FontWeight.w400, color ?? context.np.text2, height: height)),
  );
}

/// The 36 × 4 bar on top of a sheet.
class NHandle extends StatelessWidget {
  const NHandle({super.key});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(color: context.np.surfaceHighest, borderRadius: BorderRadius.circular(2)),
    ),
  );
}

/// A modal sheet as the design draws them: radius 24, a handle, 20 dp fields, the screen
/// darkened by 55 % (62 % of night blue in winter), snow on top in winter.
Future<T?> showNSheet<T>(BuildContext context, WidgetBuilder builder) {
  final p = context.np;
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: p.scrim,
    builder: (context) {
      final p = context.np;
      final view = MediaQuery.of(context);
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: view.size.height - math.max(40, view.viewPadding.top + 16)),
        child: Capped(
          kind: CapKind.sheet,
          handle: true,
          child: Material(
            color: p.surface,
            clipBehavior: Clip.antiAlias,
            borderRadius: p.winter ? BorderRadius.zero : const BorderRadius.vertical(top: Radius.circular(24)),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                p.winter ? 30 : 10,
                20,
                math.max(p.winter ? 22 : 24, view.viewPadding.bottom + 12) + view.viewInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!p.winter) ...[const NHandle(), const SizedBox(height: 22)],
                  Flexible(child: builder(context)),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// A window: 326 wide, radius 26, an 18/700 title, 14 text and text buttons.
Future<T?> showNDialog<T>(
  BuildContext context, {
  required String title,
  required String text,
  required List<({String label, T value, bool danger})> actions,
}) {
  final p = context.np;
  return showDialog<T>(
    context: context,
    barrierColor: p.scrim,
    builder: (context) {
      final p = context.np;
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 326),
          child: NCard(
            cap: true,
            kind: CapKind.dialog,
            radius: 26,
            color: p.winter ? p.surface : p.surfaceHigh,
            padding: EdgeInsets.fromLTRB(22, p.winter ? 30 : 22, 22, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: ns(18, FontWeight.w700, p.text, height: 1.3)),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Text(text, style: ns(14, FontWeight.w400, p.softText, height: 1.45)),
                  ),
                ),
                const SizedBox(height: 12),
                Transform.translate(
                  offset: const Offset(8, 0),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 2,
                    children: [
                      for (final a in actions)
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(a.value),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            foregroundColor: a.danger ? const Color(0xFFFF7A7C) : p.accent,
                            textStyle: ns(14, FontWeight.w700, p.accent),
                          ),
                          child: Text(a.label),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

void toast(BuildContext context, String text, {String? action, VoidCallback? onAction, Duration? duration}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final p = context.np;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: p.surfaceHighest,
        behavior: SnackBarBehavior.floating,
        duration: duration ?? const Duration(seconds: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        content: Text(text, style: ns(14, FontWeight.w600, p.text)),
        action: action == null
            ? null
            : SnackBarAction(label: action, textColor: p.accent, onPressed: onAction ?? () {}),
      ),
    );
}

Future<void> copyText(BuildContext context, String text, String done) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) toast(context, done);
}

/// Opens [page] as an inner page of the new interface.
Future<T?> push<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));
