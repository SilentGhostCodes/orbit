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

/// An inner page: 58 dp header with a 44 × 44 back arrow and a 22/800 title, fields of 16.
/// In winter, the night sky and the garland along the top.
class NPage extends ConsumerWidget {
  const NPage({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 28),
    this.titleSize = 22,
    this.body,
  });

  final String title;
  final List<Widget> actions;
  final List<Widget> children;
  final EdgeInsets padding;
  final double titleSize;

  /// Instead of [children] in a list, for pages that scroll their own way.
  final Widget? body;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final header = SizedBox(
      height: 58,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 10, 0),
        child: Row(
          children: [
            NIconButton(
              icon: Icons.arrow_back_ios_new_rounded,
              size: 20,
              label: 'Назад',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ns(titleSize, FontWeight.w800, p.text, spacing: -.2),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
    final content = body ?? ListView(padding: padding, children: children);
    return Scaffold(
      backgroundColor: p.winter ? Colors.transparent : p.background,
      body: Stack(
        children: [
          if (p.winter) const Positioned.fill(child: WinterSky()),
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                Expanded(child: SafeArea(top: false, child: content)),
              ],
            ),
          ),
          if (p.winter)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: GarlandTop(style: ref.watch(settingsProvider.select((s) => s.garland))),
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
  const NGroupTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 6, right: 6, bottom: 8),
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
  });

  final Widget child;
  final EdgeInsets padding;
  final bool cap;
  final int seed;
  final Color? color;
  final BoxBorder? border;
  final double radius;

  @override
  Widget build(BuildContext context) => Capped(
    enabled: cap,
    seed: seed,
    child: Container(
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color ?? context.np.surface,
        borderRadius: BorderRadius.circular(radius),
        border: border,
      ),
      child: child,
    ),
  );
}

/// A titled group of rows in one card, 18 dp below the previous one.
class NGroup extends StatelessWidget {
  const NGroup({super.key, this.title, required this.children, this.cap = true, this.top = 18, this.trailing});

  final String? title;
  final List<Widget> children;
  final bool cap;
  final double top;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: top),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) NGroupTitle(title!, trailing: trailing),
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

/// A settings row: from 56 dp, an icon square, a 15/600 title with a 12 subtitle, a 13.5 value,
/// and a chevron when it opens something. The line runs under the text only.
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
    this.titleColor,
    this.valueColor,
    this.subtitleLines = 2,
    this.minHeight = 56,
    this.valueWidget,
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
  final Color? titleColor;
  final Color? valueColor;
  final int subtitleLines;
  final double minHeight;
  final Widget? valueWidget;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final lead = leading ?? (icon == null ? null : NIconSquare(icon: icon!, color: iconColor ?? p.accent));
    return Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                if (lead != null) ...[lead, const SizedBox(width: 12)],
                Expanded(
                  child: Container(
                    constraints: BoxConstraints(minHeight: minHeight),
                    padding: const EdgeInsets.symmetric(vertical: 10),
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
                              Text(title, style: ns(15, FontWeight.w600, titleColor ?? p.text, height: 1.3)),
                              if (subtitle != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subtitle!,
                                  maxLines: subtitleLines,
                                  overflow: TextOverflow.ellipsis,
                                  style: ns(12, FontWeight.w500, p.text2, height: 1.35),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (valueWidget != null) ...[const SizedBox(width: 8), valueWidget!],
                        if (value != null) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 170),
                            child: Text(
                              value!,
                              textAlign: TextAlign.end,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: ns(13.5, FontWeight.w500, valueColor ?? p.text2),
                            ),
                          ),
                        ],
                        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
                        if (chevron ?? (onTap != null && trailing == null)) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.chevron_right_rounded, size: 18, color: p.text2),
                        ],
                      ],
                    ),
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
        child: SizedBox(
          width: 44,
          height: 44,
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
    this.icon,
    this.iconColor,
    this.last = false,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final IconData? icon;
  final Color? iconColor;
  final bool last;

  @override
  Widget build(BuildContext context) => NRow(
    title: title,
    subtitle: subtitle,
    icon: icon,
    iconColor: iconColor,
    last: last,
    chevron: false,
    onTap: onChanged == null ? null : () => onChanged!(!value),
    trailing: IgnorePointer(
      child: NSwitch(value: value, onChanged: onChanged),
    ),
  );
}

/// One choice of several: 52–60 dp, a 22 dp circle with a 10 dp dot.
class NRadioRow extends StatelessWidget {
  const NRadioRow({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.last = false,
    this.mono = false,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final bool last;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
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
                    Text(
                      title,
                      style: mono
                          ? nm(15, selected ? p.accent : p.text, weight: FontWeight.w500)
                          : ns(15, FontWeight.w600, selected ? p.accent : p.text, height: 1.3),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!, style: ns(12, FontWeight.w500, p.text2, height: 1.35)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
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
  const NChip({super.key, required this.label, required this.selected, required this.onTap, this.icon, this.iconColor});

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? iconColor;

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
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: selected ? p.accentA(.16) : Colors.transparent,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: selected ? p.accentA(.40) : p.divider),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 15, color: iconColor ?? (selected ? p.accent : p.text)),
                    const SizedBox(width: 7),
                  ],
                  Text(label, style: ns(13, FontWeight.w600, selected ? p.accent : p.text)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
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
    this.prefixIcon,
    this.highlight = false,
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
  final IconData? prefixIcon;

  /// An accent border when not focused too (a link is in the field).
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final style = mono ? nm(13.5, p.text) : ns(14.5, FontWeight.w500, p.text);
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c, width: w),
    );
    return TextField(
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
        prefixIcon: prefixIcon == null ? null : Icon(prefixIcon, size: 18, color: p.text2),
        prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 44),
        suffixIcon: suffix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        enabledBorder: border(
          error ? p.danger : (highlight ? p.accent : Colors.transparent),
          error || highlight ? 1.4 : 1,
        ),
        focusedBorder: border(error ? p.danger : p.accent, 1.4),
        border: border(Colors.transparent, 1),
      ),
    );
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
        style: ns(14, FontWeight.w500, p.text),
        cursorColor: p.accent,
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: ns(14, FontWeight.w500, p.text2),
          filled: true,
          fillColor: fill ?? p.surface,
          prefixIcon: Icon(Icons.search_rounded, size: 19, color: p.text2),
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
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final enabled = onPressed != null && !loading;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Material(
        color: enabled || loading ? p.accent : p.accentA(.4),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: enabled ? onPressed : null,
          child: Center(
            child: loading
                ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: p.onAccent))
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[Icon(icon, size: 19, color: p.onAccent), const SizedBox(width: 9)],
                      Flexible(
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: ns(15, FontWeight.w800, enabled ? p.onAccent : p.onAccent.withValues(alpha: .7)),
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

/// An outlined button, 50 dp; [danger] for «Удалить подписку».
class NOutlineButton extends StatelessWidget {
  const NOutlineButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.danger = false,
    this.height = 50,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool danger;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final color = danger ? p.danger : p.text;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: danger ? p.danger.withValues(alpha: .4) : p.surfaceHighest),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onPressed,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 19, color: color), const SizedBox(width: 9)],
                Flexible(child: Text(label, style: ns(14.5, FontWeight.w700, color))),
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
    this.color,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? iconColor;
  final double height;
  final bool expand;
  final double radius;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final child = Material(
      color: color ?? p.surfaceHigh,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[Icon(icon, size: 18, color: iconColor ?? p.text), const SizedBox(width: 9)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ns(14, FontWeight.w700, p.text),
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
          child: Icon(icon, size: 17, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: ns(13, FontWeight.w500, context.np.text, height: 1.42))),
      ],
    ),
  );
}

/// A caption under a group: «Запросы идут по DoH через VPN.»
class NNote extends StatelessWidget {
  const NNote(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
    child: Text(text, style: ns(12, FontWeight.w500, color ?? context.np.text2, height: 1.45)),
  );
}

/// The 36 × 4 bar on top of a sheet.
class NHandle extends StatelessWidget {
  const NHandle({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(color: context.np.surfaceHighest, borderRadius: BorderRadius.circular(2)),
    ),
  );
}

/// A modal sheet as the design draws them: radius 24, a handle, 20 dp fields, the screen
/// darkened by 55 % (62 % of night blue in winter), snow on top in winter.
Future<T?> showNSheet<T>(BuildContext context, WidgetBuilder builder, {bool scrollable = true}) {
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
      final body = Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const NHandle(),
                  const SizedBox(height: 18),
                  Flexible(child: builder(context)),
                ],
              ),
            ),
          ),
        ),
      );
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height - 40),
        child: Capped(seed: 31, child: body),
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
            seed: seedOf(title),
            radius: 26,
            color: p.surfaceHigh,
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: ns(18, FontWeight.w700, p.text, height: 1.3)),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Text(text, style: ns(14, FontWeight.w500, p.text.withValues(alpha: .86), height: 1.45)),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    for (final a in actions)
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(a.value),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          foregroundColor: a.danger ? p.danger : p.accent,
                          textStyle: ns(14.5, FontWeight.w700, p.accent),
                        ),
                        child: Text(a.label),
                      ),
                  ],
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
