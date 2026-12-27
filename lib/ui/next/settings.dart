import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/core/libxray.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/theme/orbit_theme.dart';
import 'package:orbit/ui/next/kit.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/ui/next/palette.dart';
import 'package:orbit/ui/next/qwdtt.dart';
import 'package:orbit/ui/next/subs.dart';
import 'package:orbit/ui/next/winter_bits.dart';
import 'package:orbit/ui/next/winter_home.dart';
import 'package:orbit/util/errors.dart';
import 'package:orbit/util/log_lines.dart';
import 'package:orbit/widgets/orbit_button.dart';
import 'package:orbit/widgets/orbit_widgets.dart';
import 'package:orbit/widgets/power_button.dart';

/// Настройки of the new interface: one page with search and quick tiles, and the pages it opens.

const _routingColor = Color(0xFF6FA8F5);
const _appsColor = Color(0xFF9D8CF0);
const _dnsColor = Color(0xFF5EC8D8);
const _fragmentColor = Color(0xFFF0906A);
const _qwdttColor = Color(0xFF6FA8F5);
const _formatsColor = Color(0xFF7BD389);
const _lookColor = Color(0xFFF07167);
const _greyColor = Color(0xFFB8B9BE);

// --- shared actions ---

/// Switches the interface. To or from the classic one, back to the first screen first (the pages
/// open belong to the other interface); to the classic one, a 6 s «Вернуть».
Future<void> applyUiStyle(BuildContext context, WidgetRef ref, UiStyle style) async {
  final before = ref.read(settingsProvider).uiStyle;
  if (style == before) return;
  final crosses = (before == UiStyle.classic) != (style == UiStyle.classic);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final p = context.np;
  if (crosses) Navigator.of(context).popUntil((r) => r.isFirst);
  await ref.read(settingsProvider.notifier).change((s) => s.withStyle(style));
  if (style == UiStyle.classic && messenger != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
          backgroundColor: p.surfaceHighest,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          content: Text('Включён классический интерфейс', style: ns(14, FontWeight.w600, p.text)),
          action: SnackBarAction(
            label: 'Вернуть',
            textColor: OrbitColors.accent,
            onPressed: () => ref.read(settingsProvider.notifier).change((s) => s.withStyle(before)),
          ),
        ),
      );
  }
}

Future<bool> confirmRoutingOff(BuildContext context) async =>
    await showNDialog<bool>(
      context,
      title: 'Отключить роутинг подписки?',
      text:
          'Правила, которые прислала подписка, перестанут действовать — Orbit будет направлять трафик '
          'по своей настройке «Маршрутизация». Некоторые сервисы снова могут жаловаться на VPN или '
          'открываться медленнее.',
      actions: const [
        (label: 'Оставить', value: false, danger: false),
        (label: 'Отключить', value: true, danger: true),
      ],
    ) ??
    false;

Future<void> explainKillSwitch(BuildContext context, bool enabled) async {
  final open = await showNDialog<bool>(
    context,
    title: enabled ? 'Включите в Android' : 'Выключите в Android',
    text: enabled
        ? 'Kill Switch на Android включается в системе: Настройки → VPN → Orbit → «Постоянная VPN» и '
              '«Блокировать соединения без VPN». Тогда интернет пропадёт, если туннель упадёт.'
        : 'Отключите «Блокировать соединения без VPN» для Orbit в системных настройках VPN.',
    actions: const [
      (label: 'Позже', value: false, danger: false),
      (label: 'Открыть настройки', value: true, danger: false),
    ],
  );
  if (open ?? false) await Native.openVpnSettings();
}

String appsValue(OrbitSettings s) => switch (s.appsMode) {
  AppsMode.all => 'Все',
  AppsMode.include => 'Только ${s.apps.length}',
  AppsMode.exclude => 'Кроме ${s.apps.length}',
};

// --- the page ---

class NextSettingsPage extends ConsumerStatefulWidget {
  const NextSettingsPage({super.key});

  @override
  ConsumerState<NextSettingsPage> createState() => _NextSettingsPageState();
}

class _Entry {
  const _Entry(this.group, this.words, this.build);

  final String group;

  /// Lower-case words the search looks in.
  final String words;
  final Widget Function(bool last) build;
}

class _NextSettingsPageState extends ConsumerState<NextSettingsPage> {
  final _search = TextEditingController();
  String _query = '';
  bool _checking = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _checkUpdates() async {
    final boot = ref.read(bootProvider);
    setState(() => _checking = true);
    try {
      final update = await checkForUpdate(build: boot.build, version: boot.version);
      if (!mounted) return;
      if (update == null) {
        toast(context, 'У вас последняя версия');
      } else {
        final open = await showNDialog<bool>(
          context,
          title: 'Есть новая версия',
          text:
              'Orbit ${update.version}${update.beta ? ' (бета)' : ''} уже вышла. Откройте страницу выпуска, чтобы скачать APK.',
          actions: const [
            (label: 'Позже', value: false, danger: false),
            (label: 'Открыть', value: true, danger: false),
          ],
        );
        if ((open ?? false) && !await Native.openUrl(update.url) && mounted) {
          toast(context, 'Не удалось открыть ссылку');
        }
      }
    } on Object catch (e) {
      if (mounted) toast(context, 'Не удалось проверить: $e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final panel = ref.watch(panelRoutingProvider);
    final boot = ref.watch(bootProvider);
    final q = _query.trim().toLowerCase();
    bool match(String words) => q.isEmpty || words.toLowerCase().contains(q);

    Future<void> killSwitch() async {
      final v = !s.killSwitch;
      await notifier.change((s) => s.copyWith(killSwitch: v));
      if (context.mounted) await explainKillSwitch(context, v);
    }

    Future<void> routing() async {
      final v = !s.subscriptionRouting;
      if (!v && !await confirmRoutingOff(context)) return;
      await notifier.change((s) => s.copyWith(subscriptionRouting: v), reconnect: true);
    }

    final tiles = <(String, Widget)>[
      (
        'kill switch без vpn нет интернета',
        _QuickTile(
          icon: Icons.verified_user_outlined,
          title: 'Kill Switch',
          subtitle: 'Без VPN нет интернета',
          value: s.killSwitch,
          onTap: killSwitch,
        ),
      ),
      (
        'автоподключение при открытии приложения',
        _QuickTile(
          icon: Icons.power_settings_new_rounded,
          title: 'Автоподключение',
          subtitle: 'При открытии приложения',
          value: s.autoConnect,
          onTap: () => notifier.change((s) => s.copyWith(autoConnect: !s.autoConnect)),
        ),
      ),
    ];
    final wideTile = (
      'роутинг подписки правила и dns берутся из подписки',
      _QuickTile(
        icon: Icons.rule_rounded,
        title: 'Роутинг подписки',
        subtitle: 'Правила и DNS берутся из подписки',
        value: s.subscriptionRouting,
        wide: true,
        onTap: routing,
      ),
    );

    final entries = <_Entry>[
      _Entry(
        'Подключение',
        'маршрутизация обход ru всё через vpn правила',
        (last) => NRow(
          icon: Icons.route_outlined,
          iconColor: _routingColor,
          title: 'Маршрутизация',
          subtitle: panel.routing ? 'Сейчас — из подписки' : null,
          value: s.routing == RoutingMode.bypassRu ? 'Обход RU' : 'Всё через VPN',
          last: last,
          onTap: () => push<void>(context, const NRoutingPage()),
        ),
      ),
      _Entry(
        'Подключение',
        'приложения через vpn раздельное туннелирование',
        (last) => NRow(
          icon: Icons.grid_view_rounded,
          iconColor: _appsColor,
          title: 'Приложения через VPN',
          value: appsValue(s),
          last: last,
          onTap: () => push<void>(context, const NAppsPage()),
        ),
      ),
      _Entry(
        'Сеть',
        'dns ${s.dnsChoice.label} ${s.dnsChoice.subtitle}',
        (last) => NRow(
          icon: Icons.language_rounded,
          iconColor: _dnsColor,
          title: 'DNS',
          subtitle: panel.dns ? 'Сейчас — из подписки' : null,
          value: s.dnsChoice.label,
          last: last,
          onTap: () => push<void>(context, const NDnsPage()),
        ),
      ),
      _Entry(
        'Сеть',
        'фрагментация tls dpi',
        (last) => NRow(
          icon: Icons.content_cut_rounded,
          iconColor: _fragmentColor,
          title: 'Фрагментация TLS',
          subtitle: 'Помогает, если сервер режет DPI',
          value: s.fragment ? 'Вкл' : 'Выкл',
          last: last,
          onTap: () => push<void>(context, const NFragmentPage()),
        ),
      ),
      _Entry(
        'Сеть',
        'пинг ${s.pingType.label} тайм-аут url-тест',
        (last) => NRow(
          icon: Icons.bolt_rounded,
          iconColor: p.warning,
          title: 'Пинг',
          value: s.pingType.label.replaceFirst('via ', ''),
          last: last,
          onTap: () => push<void>(context, const NPingPage()),
        ),
      ),
      _Entry(
        'Звонки ВК',
        'qwdtt звонки вк вход потоки капча хеши',
        (last) => NRow(
          icon: Icons.call_outlined,
          iconColor: _qwdttColor,
          title: 'qWDTT',
          subtitle: 'Вход, потоки, капча, хеши',
          value: s.qwdttVkAccount ? 'Аккаунт ВК' : 'Анонимно',
          last: last,
          onTap: () => push<void>(context, const NQwdttPage()),
        ),
      ),
      _Entry(
        'Приложение',
        'форматы подписок ссылки json happ incy qwdtt',
        (last) => NRow(
          icon: Icons.link_rounded,
          iconColor: _formatsColor,
          title: 'Форматы подписок',
          subtitle: 'Ссылки, Happ, INCY, qWDTT, Naive',
          trailing: const _Badge('новое'),
          chevron: true,
          last: last,
          onTap: () => push<void>(context, const NFormatsPage()),
        ),
      ),
      _Entry(
        'Приложение',
        'оформление интерфейс цвет кнопка новогодний классический',
        (last) => NRow(
          icon: Icons.contrast_rounded,
          dot: true,
          iconColor: _lookColor,
          title: 'Оформление',
          value: '${s.uiStyle.label} · ${buttonStyleName(s.buttonStyle, s.uiStyle)}',
          last: last,
          onTap: () => push<void>(context, const NLookPage()),
        ),
      ),
      _Entry(
        'Приложение',
        'логи ошибки журнал',
        (last) => NRow(
          icon: Icons.article_outlined,
          iconColor: _greyColor,
          title: 'Логи',
          last: last,
          onTap: () => push<void>(context, const NLogsPage()),
        ),
      ),
      _Entry(
        'Приложение',
        'о приложении версия сборка hwid',
        (last) => NRow(
          icon: Icons.info_outline_rounded,
          iconColor: _greyColor,
          title: 'О приложении',
          value: boot.version,
          last: last,
          onTap: () => push<void>(context, const NAboutPage()),
        ),
      ),
    ];

    final shownTiles = [
      for (final t in tiles)
        if (match(t.$1)) t.$2,
    ];
    final showWide = match(wideTile.$1);
    final groups = <String, List<_Entry>>{};
    for (final e in entries) {
      if (match('${e.group} ${e.words}')) (groups[e.group] ??= []).add(e);
    }

    final winter = p.winter;
    final gap = winter ? 15.0 : 18.0;
    final snow = winter && s.snow && ref.watch(vpnStateProvider) == VpnState.connected;
    return NPage(
      title: 'Настройки',
      garland: PageGarland.big,
      behind: snow ? const SnowFall() : null,
      padding: EdgeInsets.fromLTRB(16, 8, 16, winter && q.isEmpty ? 0 : 28),
      children: [
        NSearch(controller: _search, hint: 'Поиск по настройкам', onChanged: (v) => setState(() => _query = v)),
        if (shownTiles.isNotEmpty || showWide) SizedBox(height: gap),
        if (shownTiles.isNotEmpty)
          // both as tall as the taller one
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, t) in shownTiles.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: t)],
                if (shownTiles.length == 1) ...[const SizedBox(width: 10), const Expanded(child: SizedBox())],
              ],
            ),
          ),
        if (shownTiles.isNotEmpty && showWide) const SizedBox(height: 10),
        if (showWide) wideTile.$2,
        for (final e in groups.entries)
          NGroup(
            title: e.key,
            cap: true,
            top: gap,
            gap: 8,
            children: [for (final (i, entry) in e.value.indexed) entry.build(i == e.value.length - 1)],
          ),
        if (q.isNotEmpty && groups.isEmpty && shownTiles.isEmpty && !showWide)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Text('Ничего не нашлось', textAlign: TextAlign.center, style: ns(14, FontWeight.w400, p.text2)),
          ),
        if (q.isEmpty) ...[
          SizedBox(height: gap + 8),
          Center(child: OrbitLogo(size: 28, color: p.accent)),
          const SizedBox(height: 6),
          Text('Orbit ${boot.version}', textAlign: TextAlign.center, style: ns(13, FontWeight.w700, p.text)),
          const SizedBox(height: 6),
          Center(
            child: SizedBox(
              height: 44,
              child: TextButton(
                onPressed: _checking ? null : _checkUpdates,
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
                child: _checking
                    ? SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: p.accent))
                    : Text('Проверить обновления', style: ns(13, FontWeight.w700, p.accent)),
              ),
            ),
          ),
          if (winter) const _SettingsLand(),
        ],
      ],
    );
  }
}

/// The winter land the page ends with, from edge to edge of the screen.
class _SettingsLand extends StatelessWidget {
  const _SettingsLand();

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final k = w / 390;
    // the ground goes down past the end of the page, as past the bottom of the screen
    return SizedBox(
      height: 232 * k,
      child: OverflowBox(
        alignment: Alignment.topCenter,
        minWidth: w,
        maxWidth: w,
        minHeight: 304 * k,
        maxHeight: 304 * k,
        child: const WinterLand(),
      ),
    );
  }
}

String buttonStyleName(PowerButtonStyle style, UiStyle ui) => ui == UiStyle.newYear
    ? switch (style) {
        PowerButtonStyle.orbit => 'Шар',
        PowerButtonStyle.flower => 'Снежинка',
      }
    : switch (style) {
        PowerButtonStyle.orbit => 'Орбита',
        PowerButtonStyle.flower => 'Ромашка',
      };

/// «новое», «бета».
class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: context.np.accentA(.14), borderRadius: BorderRadius.circular(6)),
    child: Text(text, style: ns(11, FontWeight.w700, context.np.accent)),
  );
}

/// A quick tile: an icon and a switch over the text, or all in one line when [wide].
class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onTap,
    this.wide = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final VoidCallback onTap;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        wide
            ? Text(title, style: ns(14, FontWeight.w700, p.text))
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(title, maxLines: 1, style: ns(14, FontWeight.w700, p.text)),
              ),
        const SizedBox(height: 2),
        Text(subtitle, style: ns(11.5, FontWeight.w400, value ? p.softText : p.text2, height: 1.3)),
      ],
    );
    final picture = Icon(icon, size: 23, color: value ? p.accent : p.text2);
    final toggle = ExcludeSemantics(child: NSwitch(value: value));
    return NTile(
      value: value,
      onTap: onTap,
      child: wide
          ? Row(
              children: [
                picture,
                const SizedBox(width: 12),
                Expanded(child: text),
                const SizedBox(width: 12),
                toggle,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [picture, const Spacer(), toggle]),
                const SizedBox(height: 10),
                text,
              ],
            ),
    );
  }
}

// --- Оформление ---

class NLookPage extends ConsumerWidget {
  const NLookPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final newYear = s.uiStyle == UiStyle.newYear;
    final p = context.np;
    Widget block(String title, List<Widget> children) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [NGroupTitle(title), ...children]);
    const gap = SizedBox(height: 18);
    final color = block('Цвет', const [AccentPicker()]);
    final button = block('Кнопка включения', [_ButtonStyles(current: s.buttonStyle, newYear: newYear)]);
    return NPage(
      title: 'Оформление',
      garland: PageGarland.big,
      children: [
        block('Интерфейс', [
          InterfacePicker(current: s.uiStyle, onPick: (style) => applyUiStyle(context, ref, style)),
          if (!newYear) ...const [SizedBox(height: 9), NNote('Меняется сразу. Подключение и подписки не трогаются.')],
        ]),
        gap,
        if (newYear) ...[
          block('Праздник', [
            NCard(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Гирлянда', style: ns(15, FontWeight.w600, p.text)),
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      for (final (i, g) in GarlandColors.values.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: _GarlandCard(
                            garland: g,
                            selected: s.garland == g,
                            onTap: () => notifier.change((s) => s.copyWith(garland: g)),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, thickness: 1, color: p.divider),
                  NSwitchRow(
                    title: 'Снег',
                    subtitle: 'Идёт, пока VPN включён',
                    value: s.snow,
                    onChanged: (v) => notifier.change((s) => s.copyWith(snow: v)),
                  ),
                  NSwitchRow(
                    title: 'Убрать после праздников',
                    subtitle: '15 января вернётся прежний интерфейс',
                    value: s.newYearUntilHolidaysEnd,
                    last: true,
                    onChanged: (v) => notifier.change((s) => s.copyWith(newYearUntilHolidaysEnd: v)),
                  ),
                ],
              ),
            ),
          ]),
          gap,
          button,
          gap,
          color,
        ] else ...[
          color,
          gap,
          button,
        ],
      ],
    );
  }
}

/// «Тёплая», «Цветная», «В цвет Orbit»: three lamps of the garland and its name.
class _GarlandCard extends StatelessWidget {
  const _GarlandCard({required this.garland, required this.selected, required this.onTap});

  final GarlandColors garland;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final lamps = garlandColors(garland);
    final shown = switch (garland) {
      GarlandColors.multi => const [LampColor.red, LampColor.blue, LampColor.pink],
      _ => [lamps.first, lamps.first, lamps.first],
    };
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? p.tint : const Color(0xFF121C35),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: selected ? p.accent : p.divider, width: 1.4),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 58,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final (i, lamp) in shown.indexed)
                      Container(
                        width: 9,
                        height: 9,
                        margin: EdgeInsets.only(left: i == 0 ? 0 : 5),
                        decoration: BoxDecoration(
                          color: lamp.color,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: lamp.glow, blurRadius: 8)],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(garland.label, style: ns(12, FontWeight.w700, selected ? p.accent : p.text)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A card of Оформление: a picture and a name with a tick when picked.
class _LookCard extends StatelessWidget {
  const _LookCard({
    required this.selected,
    required this.onTap,
    required this.padding,
    required this.picture,
    required this.name,
    this.hint,
    this.size = 13,
    this.gap = 9,
  });

  final bool selected;
  final VoidCallback onTap;
  final EdgeInsets padding;
  final Widget picture;
  final String name;
  final String? hint;
  final double size;

  /// From the picture to the name.
  final double gap;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? p.tint : p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: selected ? p.accent : p.divider, width: 1.6),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: padding,
            child: Column(
              children: [
                picture,
                SizedBox(height: gap),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      Text(name, style: ns(size, FontWeight.w700, selected ? p.accent : p.text)),
                      if (selected) ...[
                        SizedBox(width: size > 13 ? 5 : 3),
                        Icon(Icons.check_rounded, size: size + 2, color: p.accent),
                      ],
                    ],
                  ),
                ),
                if (hint != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    hint!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ns(11.5, FontWeight.w400, selected ? p.softText : p.text2),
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

/// Three cards with little pictures: Новый, Классический, Новогодний.
class InterfacePicker extends StatelessWidget {
  const InterfacePicker({super.key, required this.current, required this.onPick});

  final UiStyle current;
  final ValueChanged<UiStyle> onPick;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, style) in UiStyle.values.indexed) ...[
        if (i > 0) const SizedBox(width: 9),
        Expanded(
          child: _LookCard(
            selected: style == current,
            onTap: () => onPick(style),
            padding: const EdgeInsets.fromLTRB(5.6, 10.6, 5.6, 12.6),
            name: style.label,
            hint: style.hint,
            picture: FittedBox(
              fit: BoxFit.scaleDown,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: WinterSvg(
                  switch (style) {
                    UiStyle.modern => 'look_modern',
                    UiStyle.classic => 'look_classic',
                    UiStyle.newYear => 'look_winter',
                  },
                  width: 90,
                  height: 150,
                ),
              ),
            ),
          ),
        ),
      ],
    ],
  );
}

/// The accent presets and a custom hue.
class AccentPicker extends ConsumerWidget {
  const AccentPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final accent = Color(ref.watch(settingsProvider.select((s) => s.accent)));
    void set(Color c) => ref.read(settingsProvider.notifier).change((s) => s.copyWith(accent: c.toARGB32()));
    final custom = !accentPresets.any((e) => e.$1 == accent);
    return NCard(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var row = 0; row < accentPresets.length; row += 5)
            Row(
              children: [
                for (var i = row; i < row + 5; i++)
                  Expanded(
                    child: i >= accentPresets.length
                        ? const SizedBox(height: 44)
                        : _Swatch(
                            color: accentPresets[i].$1,
                            name: accentPresets[i].$2,
                            selected: accentPresets[i].$1 == accent,
                            onTap: () => set(accentPresets[i].$1),
                          ),
                  ),
              ],
            ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Свой оттенок', style: ns(12, FontWeight.w400, p.text2)),
                _Hue(hue: HSLColor.fromColor(accent).hue, custom: custom, onChanged: (h) => set(accentOfHue(h))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.name, required this.selected, required this.onTap});

  final Color color;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: name,
    selected: selected,
    button: true,
    child: InkResponse(
      onTap: onTap,
      radius: 24,
      child: SizedBox(
        height: 44,
        child: Center(
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: selected
                  ? [BoxShadow(color: color, spreadRadius: 4), BoxShadow(color: context.np.surface, spreadRadius: 2)]
                  : null,
            ),
            child: selected
                ? DecoratedBox(
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    child: Icon(Icons.check_rounded, size: 19, color: context.np.onAccent),
                  )
                : null,
          ),
        ),
      ),
    ),
  );
}

/// The rainbow under «Свой оттенок»: 10 dp to see, 26 to touch.
class _Hue extends StatelessWidget {
  const _Hue({required this.hue, required this.custom, required this.onChanged});

  final double hue;
  final bool custom;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 26,
    child: LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        void pick(Offset local) => onChanged((local.dx / width).clamp(0, 1) * 359);
        return Semantics(
          slider: true,
          label: 'Свой оттенок',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => pick(d.localPosition),
            onHorizontalDragUpdate: (d) => pick(d.localPosition),
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 10,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    gradient: LinearGradient(colors: [for (var h = 0; h <= 360; h += 30) accentOfHue(h % 360.0)]),
                  ),
                ),
                if (custom)
                  Positioned(
                    left: (hue / 359 * width - 11).clamp(0, math.max(0, width - 22)),
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: accentOfHue(hue),
                        shape: BoxShape.circle,
                        border: Border.all(color: context.np.text, width: 2.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _ButtonStyles extends ConsumerWidget {
  const _ButtonStyles({required this.current, required this.newYear});

  final PowerButtonStyle current;
  final bool newYear;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(
    children: [
      for (final (i, style) in PowerButtonStyle.values.indexed) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: _LookCard(
            selected: style == current,
            onTap: () => ref.read(settingsProvider.notifier).change((s) => s.copyWith(buttonStyle: style)),
            padding: const EdgeInsets.fromLTRB(7.6, 5.6, 7.6, 12.6),
            size: 14,
            gap: 2,
            name: buttonStyleName(style, newYear ? UiStyle.newYear : UiStyle.modern),
            picture: SizedBox(
              height: 104,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: newYear
                      ? _MiniBall(flake: style == PowerButtonStyle.flower)
                      : FittedBox(
                          child: PowerButton(style: style, state: OrbitButtonState.on, onTap: null),
                        ),
                ),
              ),
            ),
          ),
        ),
      ],
    ],
  );
}

/// The glass ball or the snowflake, lit, on its card.
class _MiniBall extends StatelessWidget {
  const _MiniBall({required this.flake});

  final bool flake;

  @override
  Widget build(BuildContext context) {
    final glow = BallPainter.on(OrbitColors.accent)[1];
    return SizedBox(
      width: 112,
      height: 104,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 4,
            top: 6,
            width: 104,
            height: 104,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [glow.withValues(alpha: .5), glow.withValues(alpha: .16), glow.withValues(alpha: 0)],
                  stops: const [.42, .68, 1],
                ),
              ),
            ),
          ),
          if (flake)
            const Positioned(left: 1, top: 2.5, width: 110, height: 102.5, child: WinterSvg('flake', fit: BoxFit.fill))
          else
            Positioned.fill(
              child: CustomPaint(
                painter: BallPainter(BallGlass.on, OrbitColors.accent, center: 58 / 104, radius: 34 / 112, hanger: 32),
              ),
            ),
        ],
      ),
    );
  }
}

// --- Маршрутизация, DNS ---

class NRoutingPage extends ConsumerWidget {
  const NRoutingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final panel = ref.watch(panelRoutingProvider);
    void set(RoutingMode m) =>
        ref.read(settingsProvider.notifier).change((s) => s.copyWith(routing: m), reconnect: true);
    return NPage(
      title: 'Маршрутизация',
      children: [
        if (panel.routing) ...[
          const NNotice(
            text: 'Сейчас действуют правила подписки. Выбор ниже включится, если выключить «Роутинг подписки».',
          ),
          const SizedBox(height: 16),
        ],
        NCard(
          cap: true,
          child: Column(
            children: [
              NRadioRow(
                roomy: true,
                title: 'Обход RU',
                subtitle: 'Российские сайты и IP напрямую',
                selected: s.routing == RoutingMode.bypassRu,
                onTap: () => set(RoutingMode.bypassRu),
              ),
              NRadioRow(
                roomy: true,
                title: 'Всё через VPN',
                subtitle: 'Без исключений',
                selected: s.routing == RoutingMode.all,
                last: true,
                onTap: () => set(RoutingMode.all),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class NDnsPage extends ConsumerWidget {
  const NDnsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final panel = ref.watch(panelRoutingProvider);
    return NPage(
      title: 'DNS',
      children: [
        if (panel.dns) ...[
          const NNotice(
            text: 'Сейчас действует DNS из подписки. Выбор ниже включится, если выключить «Роутинг подписки».',
          ),
          SizedBox(height: context.np.winter ? 24 : 16),
        ],
        NCard(
          cap: true,
          child: Column(
            children: [
              for (final (i, d) in DnsChoice.all.indexed)
                NRadioRow(
                  roomy: true,
                  title: d.label,
                  subtitle: d.subtitle,
                  selected: s.dns == d.id || (s.dnsChoice.id == d.id),
                  last: i == DnsChoice.all.length - 1,
                  onTap: () =>
                      ref.read(settingsProvider.notifier).change((s) => s.copyWith(dns: d.id), reconnect: true),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const NNote('Запросы идут по DoH через VPN.', height: 1.45),
      ],
    );
  }
}

// --- Фрагментация ---

class NFragmentPage extends ConsumerStatefulWidget {
  const NFragmentPage({super.key});

  @override
  ConsumerState<NFragmentPage> createState() => _NFragmentPageState();
}

class _NFragmentPageState extends ConsumerState<NFragmentPage> {
  late final Fragment _initial = ref.read(settingsProvider).fragmentSettings;
  late final _packets = TextEditingController(text: _initial.packets);
  late final _length = TextEditingController(text: _initial.length);
  late final _interval = TextEditingController(text: _initial.interval);

  static const _presets = {
    'tlshello': 'Только TLS Hello',
    '1-1': 'Первый пакет',
    '1-3': 'Пакеты 1–3',
    '1-5': 'Пакеты 1–5',
  };

  @override
  void dispose() {
    _packets.dispose();
    _length.dispose();
    _interval.dispose();
    super.dispose();
  }

  void _save() {
    final current = ref.read(settingsProvider).fragmentSettings;
    final next = Fragment(
      packets: Fragment.validPackets(_packets.text) ? _packets.text.trim() : current.packets,
      length: Fragment.validRange(_length.text) ? _length.text.trim() : current.length,
      interval: Fragment.validRange(_interval.text) ? _interval.text.trim() : current.interval,
    );
    setState(() {});
    if (next != current) ref.read(settingsProvider.notifier).change((s) => s.copyWith(fragmentSettings: next));
  }

  void _reset() {
    _packets.text = Fragment.defaults.packets;
    _length.text = Fragment.defaults.length;
    _interval.text = Fragment.defaults.interval;
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final s = ref.watch(settingsProvider);
    Widget field(TextEditingController c, String hint, bool valid, String error) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NField(controller: c, hint: hint, mono: true, error: !valid, onChanged: (_) => _save()),
        if (!valid) ...[const SizedBox(height: 6), NNote(error, color: p.danger)],
      ],
    );
    Widget block(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [NGroupTitle(title), ...children]),
    );
    const gap = SizedBox(height: 9);
    final packets = _packets.text.trim();
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped && s.fragment && s.fragmentSettings != _initial) {
          ref.read(connectionProvider.notifier).reconnectIfConnected();
        }
      },
      child: NPage(
        title: 'Фрагментация',
        actions: [
          SizedBox(
            height: 44,
            child: TextButton(
              onPressed: _reset,
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
              child: Text('Сбросить', style: ns(14, FontWeight.w700, p.accent)),
            ),
          ),
        ],
        children: [
          NTile(
            value: s.fragment,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            onTap: () =>
                ref.read(settingsProvider.notifier).change((s) => s.copyWith(fragment: !s.fragment), reconnect: true),
            child: Row(
              children: [
                Icon(Icons.content_cut_rounded, size: 22, color: s.fragment ? p.accent : p.text2),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Фрагментация TLS', style: ns(15, FontWeight.w700, p.text)),
                      const SizedBox(height: 2),
                      Text(
                        'Помогает, если сервер режет DPI',
                        style: ns(12, FontWeight.w400, s.fragment ? p.softText : p.text2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ExcludeSemantics(child: NSwitch(value: s.fragment)),
              ],
            ),
          ),
          gap,
          const NNote(
            'Первые пакеты соединения режутся на куски с паузами, чтобы DPI не увидел имя сайта в TLS Hello '
            'целиком. Если сервер на своей стороне уже настроил фрагментацию, используется его настройка.',
          ),
          AnimatedOpacity(
            duration: motion(context, const Duration(milliseconds: 200)),
            opacity: s.fragment ? 1 : .45,
            child: IgnorePointer(
              ignoring: !s.fragment,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  block('Пакеты', [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in _presets.entries)
                          _Preset(
                            label: e.value,
                            selected: packets == e.key,
                            onTap: () {
                              _packets.text = e.key;
                              _save();
                            },
                          ),
                      ],
                    ),
                    gap,
                    field(
                      _packets,
                      'tlshello',
                      Fragment.validPackets(_packets.text),
                      '«tlshello» или номера пакетов, например 1-3',
                    ),
                    gap,
                    const NNote(
                      'TLS Hello: режется только первое сообщение TLS с именем сайта. Номера пакетов (1-3) режут сами '
                      'первые пакеты соединения, это грубее, но иногда помогает там, где TLS Hello не спасает.',
                    ),
                  ]),
                  block('Длина кусков, байт', [
                    field(
                      _length,
                      '100-200',
                      Fragment.validRange(_length.text),
                      'Число или диапазон, например 100-200',
                    ),
                    gap,
                    const NNote('Каждый кусок берёт случайную длину из диапазона.'),
                  ]),
                  block('Интервал, мс', [
                    field(
                      _interval,
                      '10-20',
                      Fragment.validRange(_interval.text),
                      'Число или диапазон, например 10-20',
                    ),
                    gap,
                    const NNote(
                      'Пауза между кусками. Больше — надёжнее против DPI, но медленнее открываются сайты; 0 — без пауз.',
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «Только TLS Hello»: a preset of the packets field.
class _Preset extends StatelessWidget {
  const _Preset({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? p.tint : p.surface,
        shape: StadiumBorder(side: BorderSide(color: selected ? p.accent : p.divider)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: Center(
              widthFactor: 1,
              child: Text(label, style: ns(13, FontWeight.w600, selected ? p.accent : p.text)),
            ),
          ),
        ),
      ),
    );
  }
}

// --- Пинг ---

class NPingPage extends ConsumerStatefulWidget {
  const NPingPage({super.key});

  @override
  ConsumerState<NPingPage> createState() => _NPingPageState();
}

class _NPingPageState extends ConsumerState<NPingPage> {
  late final _url = TextEditingController(text: ref.read(settingsProvider).pingUrl);
  String? _urlError;

  static const _types = {
    PingType.proxyGet: 'GET-запрос к URL-тесту через сервер',
    PingType.proxyHead: 'То же, но HEAD: без тела ответа',
    PingType.tcp: 'Время подключения к порту сервера, напрямую',
    PingType.icmp: 'Эхо-запрос до адреса сервера, напрямую',
  };

  static const _modes = {
    PingMode.normal: 'Один запрос',
    PingMode.double: 'Два запроса без Keep-Alive, второй быстрее',
    PingMode.keepAlive: 'Второй запрос идёт по готовому соединению',
  };

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  void _saveUrl(String text) {
    final url = text.trim();
    final uri = Uri.tryParse(url);
    final valid = uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
    setState(() => _urlError = valid ? null : 'Нужен адрес вида https://…');
    if (valid && url != ref.read(settingsProvider).pingUrl) {
      ref.read(settingsProvider.notifier).change((s) => s.copyWith(pingUrl: url));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final viaProxy = s.pingType.viaProxy;
    const gap = SizedBox(height: 9);
    return NPage(
      title: 'Пинг',
      children: [
        NGroup(
          title: 'Тип пинга',
          cap: true,
          top: 0,
          children: [
            for (final (i, e) in _types.entries.indexed)
              NRadioRow(
                title: e.key.label,
                subtitle: e.value,
                selected: s.pingType == e.key,
                last: i == _types.length - 1,
                onTap: () => notifier.change((s) => s.copyWith(pingType: e.key)),
              ),
          ],
        ),
        AnimatedOpacity(
          duration: motion(context, const Duration(milliseconds: 200)),
          opacity: viaProxy ? 1 : .45,
          child: IgnorePointer(
            ignoring: !viaProxy,
            child: NGroup(
              title: 'Режим (via Proxy)',
              children: [
                for (final (i, e) in _modes.entries.indexed)
                  NRadioRow(
                    dense: true,
                    title: e.key.label,
                    subtitle: e.value,
                    selected: s.pingMode == e.key,
                    last: i == _modes.length - 1,
                    onTap: () => notifier.change((s) => s.copyWith(pingMode: e.key)),
                  ),
              ],
            ),
          ),
        ),
        gap,
        const NNote('Только для пинга через прокси. Берётся лучший результат из 2 запросов.', height: 1.45),
        const SizedBox(height: 14),
        NGroupTitle('Тайм-аут пинга', gap: 1, trailing: Text('${s.pingTimeout} сек', style: nm(13, p.text))),
        NSlider(
          value: s.pingTimeout,
          min: 5,
          max: 15,
          label: '${s.pingTimeout} сек',
          onChanged: (v) => notifier.change((s) => s.copyWith(pingTimeout: v)),
        ),
        const SizedBox(height: 1),
        const NNote('Сколько ждать ответа от сервера, прежде чем считать его недоступным.', height: 1.45),
        const SizedBox(height: 14),
        const NGroupTitle('Настройки URL-теста'),
        NField(
          controller: _url,
          mono: true,
          size: 13,
          semantics: 'Адрес URL-теста',
          keyboardType: TextInputType.url,
          error: _urlError != null,
          onChanged: _saveUrl,
          suffix: NIconButton(
            label: 'По умолчанию',
            icon: Icons.restart_alt_rounded,
            size: 21,
            color: p.text2,
            onPressed: () {
              _url.text = defaultPingUrl;
              _saveUrl(defaultPingUrl);
            },
          ),
        ),
        if (_urlError != null) ...[const SizedBox(height: 6), NNote(_urlError!, color: p.danger)],
        gap,
        const NNote(
          'Адрес, который запрашивается через сервер при пинге через прокси. Лучше всего подходит быстрый ответ '
          'без содержимого, например код 204.',
          height: 1.45,
        ),
      ],
    );
  }
}

// --- Приложения ---

final _appsProvider = FutureProvider.autoDispose<List<InstalledApp>>((ref) async {
  final apps = await Native.installedApps();
  return apps..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
});

class NAppsPage extends ConsumerStatefulWidget {
  const NAppsPage({super.key});

  @override
  ConsumerState<NAppsPage> createState() => _NAppsPageState();
}

class _NAppsPageState extends ConsumerState<NAppsPage> {
  final _search = TextEditingController();
  String _query = '';
  bool _system = false;
  bool _onlyPicked = false;
  late final Set<String> _pickedAtOpen = {...ref.read(settingsProvider).apps};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _mode(AppsMode m) =>
      ref.read(settingsProvider.notifier).change((s) => s.copyWith(appsMode: m), reconnect: true);

  Future<void> _toggle(String package) => ref
      .read(settingsProvider.notifier)
      .change(
        (s) => s.copyWith(
          apps: s.apps.contains(package) ? ({...s.apps}..remove(package)) : {...s.apps, package},
          appsMode: s.appsMode == AppsMode.all ? AppsMode.include : s.appsMode,
        ),
        reconnect: true,
      );

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final s = ref.watch(settingsProvider);
    final apps = ref.watch(_appsProvider);
    final hint = switch (s.appsMode) {
      AppsMode.all => 'Через VPN идут все приложения. Выберите режим или отметьте приложения ниже.',
      AppsMode.include =>
        'Через VPN пойдут только отмеченные. Остальные приложения работают напрямую, например банки и Госуслуги.',
      AppsMode.exclude => 'Отмеченные работают напрямую, например банки и Госуслуги. Остальные идут через VPN.',
    };
    final q = _query.trim().toLowerCase();
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return NPage(
      title: 'Приложения через VPN',
      compact: true,
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            sliver: SliverList.list(
              children: [
                NSegmented(
                  options: const ['Все', 'Только выбранные', 'Кроме выбранных'],
                  selected: s.appsMode.index,
                  onChanged: (i) => _mode(AppsMode.values[i]),
                ),
                const SizedBox(height: 12),
                Text(hint, style: ns(12.5, FontWeight.w400, p.text2, height: 1.45)),
                const SizedBox(height: 12),
                NSearch(controller: _search, hint: 'Поиск', onChanged: (v) => setState(() => _query = v)),
                const SizedBox(height: 7),
                NChips(
                  children: [
                    NChip(
                      label: 'Выбрано · ${s.apps.length}',
                      height: 34,
                      padding: 14,
                      selected: _onlyPicked,
                      onTap: () => setState(() => _onlyPicked = !_onlyPicked),
                    ),
                    NChip(
                      label: 'Системные',
                      height: 34,
                      padding: 14,
                      selected: _system,
                      onTap: () => setState(() => _system = !_system),
                    ),
                    NChip(
                      label: 'Снять все',
                      height: 34,
                      padding: 14,
                      selected: false,
                      onTap: s.apps.isEmpty
                          ? null
                          : () => ref
                                .read(settingsProvider.notifier)
                                .change((s) => s.copyWith(apps: {}), reconnect: true),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
              ],
            ),
          ),
          switch (apps) {
            AsyncData(value: final list) => () {
              final visible =
                  list
                      .where((a) => _system || !a.system || s.apps.contains(a.package))
                      .where((a) => !_onlyPicked || s.apps.contains(a.package))
                      .where(
                        (a) => q.isEmpty || a.name.toLowerCase().contains(q) || a.package.toLowerCase().contains(q),
                      )
                      .toList()
                    ..sort(
                      (a, b) =>
                          (_pickedAtOpen.contains(b.package) ? 1 : 0) - (_pickedAtOpen.contains(a.package) ? 1 : 0),
                    );
              if (visible.isEmpty) {
                return SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'Ничего не нашлось',
                      textAlign: TextAlign.center,
                      style: ns(14, FontWeight.w400, p.text2),
                    ),
                  ),
                );
              }
              return SliverPadding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 28 + bottom),
                sliver: SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, i) {
                    final app = visible[i];
                    return _AppRow(app: app, checked: s.apps.contains(app.package), onTap: () => _toggle(app.package));
                  },
                ),
              );
            }(),
            AsyncError(:final error) => SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text('Не удалось получить список: $error', style: ns(14, FontWeight.w400, p.text2)),
              ),
            ),
            _ => SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator(color: p.accent)),
              ),
            ),
          },
        ],
      ),
      children: const [],
    );
  }
}

class _AppRow extends StatelessWidget {
  const _AppRow({required this.app, required this.checked, required this.onTap});

  final InstalledApp app;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Semantics(
      checked: checked,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.divider)),
          ),
          child: Row(
            children: [
              _AppIcon(app: app),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      app.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ns(14.5, FontWeight.w600, p.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      app.package,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ns(11.5, FontWeight.w400, p.text2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: checked ? p.accent : null,
                  borderRadius: BorderRadius.circular(7),
                  border: checked ? null : Border.all(color: p.surfaceHighest, width: 2),
                ),
                child: checked ? Icon(Icons.check_rounded, size: 18, color: p.onAccent) : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.app});

  final InstalledApp app;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final icon = app.icon;
    if (icon != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        // decoded at the size shown: a phone has hundreds of these
        child: Image.memory(icon, width: 40, height: 40, cacheWidth: 120, gaplessPlayback: true),
      );
    }
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: p.surfaceHighest, borderRadius: BorderRadius.circular(12)),
      child: Text(
        app.name.isEmpty ? '?' : app.name.characters.first.toUpperCase(),
        style: ns(17, FontWeight.w800, p.text),
      ),
    );
  }
}

// --- Форматы ---

class NFormatsPage extends StatelessWidget {
  const NFormatsPage({super.key});

  @override
  Widget build(BuildContext context) => NPage(
    title: 'Форматы подписок',
    children: [
      const NNote('Вставьте или отсканируйте что угодно из списка — Orbit сам поймёт формат.', size: 13, height: 1.45),
      const SizedBox(height: 14),
      NGroupTitle('Зашифрованные ссылки', gap: context.np.winter ? 16 : 9),
      const _FormatCard(
        cap: true,
        icon: Icons.lock_outline_rounded,
        title: 'Happ',
        subtitle: 'Ссылки из приложения Happ',
        examples: ['crypt', 'crypt2', 'crypt3', 'crypt4', 'crypt5'],
      ),
      SizedBox(height: context.np.winter ? 16 : 9),
      const _FormatCard(
        icon: Icons.lock_outline_rounded,
        title: 'INCY',
        subtitle: 'Ссылки из приложения INCY',
        examples: ['incy://crypt1'],
      ),
      const SizedBox(height: 14),
      const NGroupTitle('Туннель через звонки'),
      const _FormatCard(
        icon: Icons.call_outlined,
        title: 'qWDTT',
        subtitle: 'WireGuard через звонки ВК — для белых списков',
        examples: ['qwdtt://', 'wdtt://', 'JSON', 'подписка'],
        beta: true,
      ),
      const SizedBox(height: 14),
      const NGroupTitle('Маскировка под Chrome'),
      const _FormatCard(
        icon: Icons.public_rounded,
        title: 'NaiveProxy',
        subtitle: 'Со стороны выглядит как обычный Chrome',
        examples: ['naive+https://', 'naive+quic://', 'JSON', 'подписка'],
        beta: true,
      ),
      const NGroup(
        title: 'Обычные',
        children: [
          NRow(title: 'Ссылка на подписку', value: 'https://'),
          NRow(title: 'Ссылка-переадресация', subtitle: 'Страница, которая открывает Happ или INCY', minHeight: 52),
          NRow(title: 'Xray JSON', subtitle: 'Remnawave, Marzban', minHeight: 52),
          NRow(title: 'Ссылки на серверы', subtitle: 'vless, vmess, trojan, ss, hy2', minHeight: 52),
          NRow(title: 'base64', value: 'список ссылок', last: true),
        ],
      ),
    ],
  );
}

class _FormatCard extends StatelessWidget {
  const _FormatCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.examples,
    this.beta = false,
    this.cap = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<String> examples;
  final bool beta;
  final bool cap;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return NCard(
      cap: cap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: p.tint, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 21, color: p.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(title, style: ns(15, FontWeight.w700, p.text)),
                        if (beta) ...[const SizedBox(width: 8), const _Badge('бета')],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: ns(12, FontWeight.w400, p.text2, height: 1.35)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in examples)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: p.surfaceHighest, borderRadius: BorderRadius.circular(8)),
                  child: Text(e, style: nm(11, p.text, weight: FontWeight.w400)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// --- Логи ---

enum _LogFilter { all, errors, warnings }

class NLogsPage extends ConsumerStatefulWidget {
  const NLogsPage({super.key});

  @override
  ConsumerState<NLogsPage> createState() => _NLogsPageState();
}

class _NLogsPageState extends ConsumerState<NLogsPage> {
  List<LogLine> _lines = const [];
  _LogFilter _filter = _LogFilter.all;
  bool _loaded = false;

  List<File> get _files {
    final xray = File(ref.read(bootProvider).logPath);
    final dir = xray.parent.path;
    return [File('$dir/crash.log'), File('$dir/service.log'), xray];
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final texts = <String>[];
    for (final f in _files) {
      try {
        if (!await f.exists()) continue;
        final content = await f.readAsString();
        texts.add(content.length > 65536 ? content.substring(content.length - 65536) : content);
      } on Object catch (e) {
        texts.add('Не удалось прочитать ${f.uri.pathSegments.last}: $e');
      }
    }
    if (mounted) {
      setState(() {
        _lines = mergeLogs(texts);
        _loaded = true;
      });
    }
  }

  String get _plain => _lines.map((l) => l.time.isEmpty ? l.text : '${l.time} ${l.letter} ${l.text}').join('\n');

  Future<void> _clear() async {
    for (final f in _files) {
      try {
        if (await f.exists()) await f.writeAsString('');
      } on Object {
        // the service may hold it; what could be cleared is cleared
      }
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final debug = ref.watch(settingsProvider.select((s) => s.debugLog));
    final errors = _lines.where((l) => l.level == LogLevel.error).toList();
    final warnings = _lines.where((l) => l.level == LogLevel.warning).length;
    final shown = newestFirst(switch (_filter) {
      _LogFilter.all => _lines,
      _LogFilter.errors => errors,
      _LogFilter.warnings => _lines.where((l) => l.level == LogLevel.warning).toList(),
    });
    final known = errors.reversed.map((l) => (l, explainError(l.text))).where((e) => e.$2.known).firstOrNull;
    final sub = ref.watch(activeSubscriptionProvider);
    final errorText = known?.$2.hint;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return NPage(
      title: 'Логи',
      compact: true,
      actions: [
        NIconButton(icon: Icons.refresh_rounded, label: 'Обновить', size: 23, onPressed: _load),
        NIconButton(
          icon: Icons.copy_rounded,
          label: 'Скопировать',
          size: 21,
          onPressed: _lines.isEmpty ? null : () => copyText(context, _plain, 'Логи скопированы'),
        ),
        NIconButton(
          icon: Icons.send_rounded,
          label: 'Поделиться логами',
          size: 21,
          onPressed: _lines.isEmpty
              ? null
              : () async {
                  if (!await Native.share(_plain, subject: 'Логи Orbit') && context.mounted) {
                    toast(context, 'Не удалось открыть «Поделиться»');
                  }
                },
        ),
        NIconButton(icon: Icons.delete_outline_rounded, label: 'Очистить', size: 23, onPressed: _clear),
      ],
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 5, 20, 0),
            sliver: SliverList.list(
              children: [
                NChips(
                  children: [
                    for (final (filter, label) in [
                      (_LogFilter.all, 'Все'),
                      (_LogFilter.errors, errors.isEmpty ? 'Ошибки' : 'Ошибки · ${errors.length}'),
                      (_LogFilter.warnings, warnings == 0 ? 'Предупреждения' : 'Предупреждения · $warnings'),
                    ])
                      NChip(
                        label: label,
                        height: 34,
                        padding: 14,
                        selected: _filter == filter,
                        onTap: () => setState(() => _filter = filter),
                      ),
                  ],
                ),
                const SizedBox(height: 7),
                if (known != null) ...[
                  NCard(
                    radius: 16,
                    color: Color.alphaBlend(p.danger.withValues(alpha: .10), p.winter ? p.surface : p.background),
                    padding: const EdgeInsets.all(14),
                    border: BorderSide(color: p.danger.withValues(alpha: .35)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.error_outline_rounded, size: 19, color: p.danger),
                            const SizedBox(width: 8),
                            Expanded(child: Text(known.$2.title, style: ns(14, FontWeight.w800, p.text))),
                          ],
                        ),
                        if (errorText != null) ...[
                          const SizedBox(height: 8),
                          Text(errorText, style: ns(12.5, FontWeight.w400, p.text2, height: 1.45)),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (known.$2.refresh && sub?.url != null)
                              _LogPill(
                                label: 'Обновить подписку',
                                primary: true,
                                onTap: () => refreshWithToast(context, ref, sub!),
                              ),
                            _LogPill(
                              label: 'Подробнее',
                              onTap: () => showNDialog<void>(
                                context,
                                title: known.$2.title,
                                text: '${known.$1.time} ${known.$1.text}',
                                actions: const [(label: 'Закрыть', value: null, danger: false)],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                NCard(
                  radius: 16,
                  child: NSwitchRow(
                    title: 'Подробные логи',
                    titleSize: 14,
                    subtitle: 'Применится при следующем подключении',
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    value: debug,
                    last: true,
                    onChanged: (v) =>
                        ref.read(settingsProvider.notifier).change((s) => s.copyWith(debugLog: v), reconnect: true),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
          if (_loaded && shown.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  _lines.isEmpty ? 'Логи пусты' : 'Таких записей нет',
                  textAlign: TextAlign.center,
                  style: ns(14, FontWeight.w400, p.text2),
                ),
              ),
            )
          else if (shown.isNotEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 28 + bottom),
              sliver: DecoratedSliver(
                decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(16)),
                sliver: SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  sliver: SliverList.builder(
                    itemCount: shown.length,
                    itemBuilder: (context, i) => _LogRow(line: shown[i]),
                  ),
                ),
              ),
            ),
        ],
      ),
      children: const [],
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.line});

  final LogLine line;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final color = switch (line.level) {
      LogLevel.error => p.danger,
      LogLevel.warning => p.warning,
      LogLevel.info => p.text2,
    };
    TextStyle style(Color c, {FontWeight weight = FontWeight.w400}) => nm(11, c, weight: weight, height: 1.45);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (line.time.isNotEmpty) ...[Text(line.time, style: style(p.text2)), const SizedBox(width: 8)],
          Text(line.letter, style: style(color, weight: FontWeight.w700)),
          const SizedBox(width: 8),
          Expanded(child: SelectableText(line.text, style: style(line.level == LogLevel.info ? p.text2 : p.text))),
        ],
      ),
    );
  }
}

class _LogPill extends StatelessWidget {
  const _LogPill({required this.label, required this.onTap, this.primary = false});

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Material(
      color: primary ? p.accent : p.surfaceHighest,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: ns(13, primary ? FontWeight.w800 : FontWeight.w700, primary ? p.onAccent : p.text),
            ),
          ),
        ),
      ),
    );
  }
}

// --- О приложении ---

final _xrayVersionProvider = FutureProvider.autoDispose<String>((ref) => LibXray.version());

class NAboutPage extends ConsumerWidget {
  const NAboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final boot = ref.watch(bootProvider);
    final build = boot.build.isEmpty ? null : boot.build;
    final xray = ref.watch(_xrayVersionProvider).value;
    final device = boot.device;
    return NPage(
      title: 'О приложении',
      children: [
        const SizedBox(height: 2),
        Center(child: p.winter ? const SantaLogo(size: 84) : OrbitLogo(size: 76, color: p.accent)),
        const SizedBox(height: 10),
        Text('Orbit', textAlign: TextAlign.center, style: ns(24, FontWeight.w800, p.text)),
        const SizedBox(height: 6),
        Text(
          'Версия ${boot.version}${build == null ? '' : ' · сборка $build'}',
          textAlign: TextAlign.center,
          style: ns(12.5, FontWeight.w400, p.text2),
        ),
        const SizedBox(height: 2),
        NGroup(
          cap: true,
          children: [
            NRow(title: 'Версия приложения', value: boot.version),
            if (build != null) NRow(title: 'Сборка', value: build),
            NRow(title: 'Ядро', value: xray == null ? 'Xray-core' : 'Xray-core $xray', last: true),
          ],
        ),
        const NGroup(
          children: [
            NRow(title: 'Протоколы', value: 'VLESS, VMess, Trojan, Shadowsocks, Hysteria2, NaiveProxy', valueLines: 3),
            NRow(title: 'Подписки', value: 'Xray JSON, ссылки, base64, incy://, happ://, qWDTT, NaiveProxy', valueLines: 3),
            NRow(
              title: 'qWDTT',
              subtitle: 'Клиент github.com/kostfuciy/qWDTT, GPL-3.0',
              value: 'отдельная программа',
            ),
            NRow(
              title: 'NaiveProxy',
              subtitle: 'Клиент github.com/klzgrad/naiveproxy, BSD-3-Clause',
              value: 'отдельная программа',
              last: true,
            ),
          ],
        ),
        if (device != null)
          NGroup(
            children: [
              NRow(
                title: 'Устройство',
                subtitle: 'Android ${device.osVersion}'.trim(),
                value: device.model.isEmpty ? null : device.model,
              ),
              NRow(
                title: 'HWID',
                subtitle: device.hwid,
                last: true,
                trailing: Icon(Icons.copy_rounded, size: 18, color: p.text2),
                onTap: () => copyText(context, device.hwid, 'HWID скопирован'),
              ),
            ],
          ),
      ],
    );
  }
}
