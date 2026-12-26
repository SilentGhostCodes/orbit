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
          icon: Icons.lock_outline_rounded,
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
          icon: Icons.alt_route_rounded,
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
          icon: Icons.apps_rounded,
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
          icon: Icons.dns_outlined,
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
          icon: Icons.speed_rounded,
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
          icon: Icons.phone_in_talk_outlined,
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
          subtitle: 'Ссылки, JSON, Happ, INCY, qWDTT',
          trailing: const _NewBadge(),
          last: last,
          onTap: () => push<void>(context, const NFormatsPage()),
        ),
      ),
      _Entry(
        'Приложение',
        'оформление интерфейс цвет кнопка новогодний классический',
        (last) => NRow(
          icon: Icons.palette_outlined,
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
          icon: Icons.receipt_long_outlined,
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

    return NPage(
      title: 'Настройки',
      children: [
        NSearch(controller: _search, hint: 'Поиск по настройкам', onChanged: (v) => setState(() => _query = v)),
        if (shownTiles.isNotEmpty || showWide) ...[
          const SizedBox(height: 18),
          if (shownTiles.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, t) in shownTiles.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: t)],
                if (shownTiles.length == 1) ...[const SizedBox(width: 10), const Expanded(child: SizedBox())],
              ],
            ),
          if (shownTiles.isNotEmpty && showWide) const SizedBox(height: 10),
          if (showWide) wideTile.$2,
        ],
        for (final e in groups.entries)
          NGroup(
            title: e.key,
            children: [for (final (i, entry) in e.value.indexed) entry.build(i == e.value.length - 1)],
          ),
        if (q.isNotEmpty && groups.isEmpty && shownTiles.isEmpty && !showWide)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Text('Ничего не нашлось', textAlign: TextAlign.center, style: ns(14, FontWeight.w500, p.text2)),
          ),
        if (q.isEmpty) ...[
          const SizedBox(height: 26),
          Text(
            'Orbit ${boot.version}${boot.build.isEmpty ? '' : ' · сборка ${boot.build}'}',
            textAlign: TextAlign.center,
            style: ns(12.5, FontWeight.w500, p.text3),
          ),
          const SizedBox(height: 10),
          Center(
            child: NTonalButton(
              label: 'Проверить обновления',
              icon: Icons.system_update_alt_rounded,
              onPressed: _checking ? null : _checkUpdates,
            ),
          ),
        ],
      ],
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

class _NewBadge extends StatelessWidget {
  const _NewBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: context.np.accentA(.16), borderRadius: BorderRadius.circular(6)),
    child: Text('новое', style: ns(11, FontWeight.w700, context.np.accent)),
  );
}

/// A quick tile: on, the accent at 14 % with a 45 % border.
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: ns(14, FontWeight.w700, p.text)),
        const SizedBox(height: 2),
        Text(subtitle, style: ns(11.5, FontWeight.w500, value ? NextPalette.tileOnText : p.text2, height: 1.3)),
      ],
    );
    final iconWidget = Icon(icon, size: 22, color: value ? p.accent : p.text2);
    final switchWidget = IgnorePointer(
      child: NSwitch(value: value, onChanged: (_) {}),
    );
    return Capped(
      seed: seedOf(title),
      child: Semantics(
        toggled: value,
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: AnimatedContainer(
              duration: motion(context, const Duration(milliseconds: 200)),
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              decoration: BoxDecoration(
                color: value ? p.accentA(.14) : p.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: value ? p.accentA(.45) : p.divider),
              ),
              child: wide
                  ? Row(
                      children: [
                        iconWidget,
                        const SizedBox(width: 12),
                        Expanded(child: text),
                        const SizedBox(width: 8),
                        switchWidget,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [iconWidget, const Spacer(), switchWidget]),
                        const SizedBox(height: 10),
                        text,
                      ],
                    ),
            ),
          ),
        ),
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
    return NPage(
      title: 'Оформление',
      children: [
        const NGroupTitle('Интерфейс'),
        InterfacePicker(current: s.uiStyle, onPick: (style) => applyUiStyle(context, ref, style)),
        const SizedBox(height: 8),
        const NNote('Меняется сразу. Подключение и подписки не трогаются.'),
        if (newYear) ...[
          const SizedBox(height: 18),
          const NGroupTitle('Праздник'),
          NCard(
            cap: true,
            seed: 5,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Гирлянда', style: ns(15, FontWeight.w600, p.text)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final g in GarlandColors.values)
                        NChip(
                          label: g.label,
                          selected: s.garland == g,
                          onTap: () => notifier.change((s) => s.copyWith(garland: g)),
                        ),
                    ],
                  ),
                ),
                Divider(height: 1, indent: 14, color: p.divider),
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
          NGroupTitle('Кнопка включения').withTop(18),
          _ButtonStyles(current: s.buttonStyle, newYear: true),
          NGroupTitle('Цвет').withTop(18),
          const AccentPicker(),
        ] else ...[
          NGroupTitle('Цвет').withTop(18),
          const AccentPicker(),
          NGroupTitle('Кнопка включения').withTop(18),
          _ButtonStyles(current: s.buttonStyle, newYear: false),
        ],
      ],
    );
  }
}

extension on Widget {
  Widget withTop(double top) => Padding(
    padding: EdgeInsets.only(top: top),
    child: this,
  );
}

/// Three cards with little pictures: Новый, Классический, Новогодний.
class InterfacePicker extends StatelessWidget {
  const InterfacePicker({super.key, required this.current, required this.onPick});

  final UiStyle current;
  final ValueChanged<UiStyle> onPick;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, style) in UiStyle.values.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              selected: style == current,
              button: true,
              child: Material(
                color: p.surface,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => onPick(style),
                  child: AnimatedContainer(
                    duration: motion(context, const Duration(milliseconds: 200)),
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: style == current ? p.accent : p.divider,
                        width: style == current ? 1.6 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        AspectRatio(
                          aspectRatio: .72,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: CustomPaint(painter: _MiniPainter(style, p.accent)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            style.label,
                            maxLines: 1,
                            style: ns(13.5, FontWeight.w700, style == current ? p.accent : p.text),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          style.hint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ns(11, FontWeight.w500, p.text2),
                        ),
                      ],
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
}

/// A little phone with each interface's home screen.
class _MiniPainter extends CustomPainter {
  _MiniPainter(this.style, this.accent);

  final UiStyle style;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final winter = style == UiStyle.newYear;
    final bg = winter ? const Color(0xFF0F1830) : const Color(0xFF111214);
    final surface = winter ? const Color(0xFF17223C) : const Color(0xFF1C1D20);
    final high = winter ? const Color(0xFF2D3F6A) : const Color(0xFF2A2B2F);
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    if (winter) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: NextPalette.winterSky,
            stops: [0, .45, 1],
          ).createShader(Offset.zero & size),
      );
    }
    // the subscription card
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * .1, h * .1, w * .8, h * .14), const Radius.circular(5)),
      Paint()..color = surface,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * .16, h * .19, w * .4, 2), const Radius.circular(1)),
      Paint()..color = accent,
    );
    final c = Offset(w / 2, h * .46);
    final r = w * .17;
    if (winter) {
      final wire = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF3C7A6C);
      canvas.drawPath(
        Path()
          ..moveTo(0, h * .28)
          ..quadraticBezierTo(w * .27, h * .34, w / 2, c.dy - r - 4)
          ..quadraticBezierTo(w * .73, h * .34, w, h * .28),
        wire,
      );
      const lamps = [Color(0xFFFFC766), Color(0xFFFF6B6B), Color(0xFF5BE0A8), Color(0xFF6FA8F5)];
      for (var i = 0; i < 4; i++) {
        final t = (i + .6) / 4.4;
        final x = w / 2 * t;
        final y = h * .28 + (c.dy - r - 4 - h * .28) * t * t + 4 * t * (1 - t);
        canvas.drawCircle(Offset(x, y + 2), 1.8, Paint()..color = lamps[i]);
        canvas.drawCircle(Offset(w - x, y + 2), 1.8, Paint()..color = lamps[(i + 2) % 4]);
      }
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-.28, -.46),
            radius: 1.2,
            colors: [Color.lerp(accent, Colors.white, .6)!, accent, Color.lerp(accent, Colors.black, .5)!],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
      // snow on the ground
      canvas.drawPath(
        Path()
          ..moveTo(0, h * .78)
          ..quadraticBezierTo(w * .4, h * .72, w, h * .77)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close(),
        Paint()..color = const Color(0xFFC0D1EE),
      );
    } else {
      canvas.drawCircle(c, r * 1.35, Paint()..color = accent.withValues(alpha: .12));
      canvas.drawCircle(c, r, Paint()..color = high);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = accent,
      );
    }
    if (style == UiStyle.classic) {
      // the tab bar
      canvas.drawRect(Rect.fromLTWH(0, h * .88, w, h * .12), Paint()..color = surface);
      for (var i = 0; i < 3; i++) {
        canvas.drawCircle(Offset(w * (.22 + .28 * i), h * .94), 2.4, Paint()..color = i == 0 ? accent : high);
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(w * .1, h * .7, w * .8, h * .1), const Radius.circular(5)),
        Paint()..color = surface,
      );
    } else {
      // the sheet
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(0, h * .8, w, h * .2),
          topLeft: const Radius.circular(8),
          topRight: const Radius.circular(8),
        ),
        Paint()..color = winter ? const Color(0xFF17223C) : surface,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(w * .42, h * .82, w * .16, 2), const Radius.circular(1)),
        Paint()..color = high,
      );
    }
  }

  @override
  bool shouldRepaint(_MiniPainter old) => old.style != style || old.accent != accent;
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
      cap: true,
      seed: 9,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final perRow = math.max(1, ((box.maxWidth + 6) / 50).floor());
              final gap = perRow > 1 ? (box.maxWidth - perRow * 44) / (perRow - 1) : 0.0;
              return Wrap(
                spacing: gap,
                runSpacing: 6,
                children: [
                  for (final (color, name) in accentPresets)
                    Semantics(
                      label: name,
                      selected: color == accent,
                      button: true,
                      child: InkResponse(
                        onTap: () => set(color),
                        radius: 24,
                        child: AnimatedContainer(
                          duration: motion(context, const Duration(milliseconds: 180)),
                          width: 44,
                          height: 44,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: color == accent ? color : Colors.transparent, width: 2),
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                            child: color == accent
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 20,
                                    color: HSLColor.fromColor(color).withLightness(.12).toColor(),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('Свой оттенок', style: ns(12.5, FontWeight.w600, p.text2)),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: _Hue(hue: HSLColor.fromColor(accent).hue, custom: custom, onChanged: (h) => set(accentOfHue(h))),
          ),
        ],
      ),
    );
  }
}

class _Hue extends StatelessWidget {
  const _Hue({required this.hue, required this.custom, required this.onChanged});

  final double hue;
  final bool custom;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth;
      void pick(Offset local) => onChanged((local.dx / width).clamp(0, 1) * 359);
      return Semantics(
        slider: true,
        label: 'Свой оттенок',
        child: GestureDetector(
          onTapDown: (d) => pick(d.localPosition),
          onHorizontalDragUpdate: (d) => pick(d.localPosition),
          child: SizedBox(
            height: 44,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 14,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7),
                    gradient: LinearGradient(colors: [for (var h = 0; h <= 360; h += 30) accentOfHue(h % 360.0)]),
                  ),
                ),
                if (custom)
                  Positioned(
                    left: (hue / 359 * width - 13).clamp(0, math.max(0, width - 26)),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: accentOfHue(hue),
                        shape: BoxShape.circle,
                        border: Border.all(color: context.np.text, width: 3),
                      ),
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

class _ButtonStyles extends ConsumerWidget {
  const _ButtonStyles({required this.current, required this.newYear});

  final PowerButtonStyle current;
  final bool newYear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    return Row(
      children: [
        for (final (i, style) in PowerButtonStyle.values.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: Material(
              color: p.surface,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => ref.read(settingsProvider.notifier).change((s) => s.copyWith(buttonStyle: style)),
                child: AnimatedContainer(
                  duration: motion(context, const Duration(milliseconds: 200)),
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: style == current ? p.accent : p.divider,
                      width: style == current ? 1.6 : 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 96,
                        child: IgnorePointer(
                          child: FittedBox(
                            child: newYear
                                ? _MiniBall(flake: style == PowerButtonStyle.flower)
                                : PowerButton(style: style, state: OrbitButtonState.on, onTap: null),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        buttonStyleName(style, newYear ? UiStyle.newYear : UiStyle.modern),
                        style: ns(14, FontWeight.w700, style == current ? p.accent : p.text),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _MiniBall extends StatelessWidget {
  const _MiniBall({required this.flake});

  final bool flake;

  @override
  Widget build(BuildContext context) =>
      SizedBox.square(dimension: 120, child: CustomPaint(painter: _MiniBallPainter(OrbitColors.accent, flake)));
}

class _MiniBallPainter extends CustomPainter {
  _MiniBallPainter(this.accent, this.flake);

  final Color accent;
  final bool flake;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width * .36;
    if (flake) {
      final arm = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFE6EEFF);
      for (var i = 0; i < 6; i++) {
        final a = i * math.pi / 3 - math.pi / 2;
        final end = c + Offset(math.cos(a), math.sin(a)) * r * 1.3;
        canvas.drawLine(c, end, arm);
        for (final side in [-1, 1]) {
          final mid = c + Offset(math.cos(a), math.sin(a)) * r * .85;
          final b = a + side * .7;
          canvas.drawLine(mid, mid + Offset(math.cos(b), math.sin(b)) * r * .35, arm..strokeWidth = 5);
        }
        arm.strokeWidth = 7;
      }
      canvas.drawCircle(c, r * .62, Paint()..color = const Color(0xFFE6EEFF));
      canvas.drawCircle(
        c,
        r * .5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = accent.withValues(alpha: .5),
      );
      return;
    }
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.28, -.46),
          radius: 1.7,
          colors: [
            Color.lerp(accent, Colors.white, .74)!,
            Color.lerp(accent, Colors.white, .22)!,
            Color.lerp(accent, Colors.black, .22)!,
            Color.lerp(accent, const Color(0xFF04060C), .5)!,
            Color.lerp(accent, const Color(0xFF04060C), .68)!,
          ],
          stops: const [0, .16, .5, .82, 1],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    final band = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xD9FFE2A0);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    for (final dy in [-.6, .45]) {
      canvas.drawPath(
        Path()
          ..moveTo(c.dx - r, c.dy + dy * r)
          ..quadraticBezierTo(c.dx, c.dy + (dy + .33) * r, c.dx + r, c.dy + dy * r),
        band,
      );
    }
    canvas.restore();
    canvas.drawRect(
      Rect.fromCenter(center: c - Offset(0, r + 5), width: 16, height: 9),
      Paint()..color = const Color(0xFFE9B04A),
    );
  }

  @override
  bool shouldRepaint(_MiniBallPainter old) => old.accent != accent || old.flake != flake;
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
          const SizedBox(height: 18),
        ],
        NCard(
          cap: true,
          seed: 11,
          child: Column(
            children: [
              NRadioRow(
                title: 'Обход RU',
                subtitle: 'Российские сайты и IP напрямую',
                selected: s.routing == RoutingMode.bypassRu,
                onTap: () => set(RoutingMode.bypassRu),
              ),
              NRadioRow(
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
          const SizedBox(height: 18),
        ],
        NCard(
          cap: true,
          seed: 12,
          child: Column(
            children: [
              for (final (i, d) in DnsChoice.all.indexed)
                NRadioRow(
                  title: d.label,
                  subtitle: d.subtitle,
                  mono: d.label.contains('.'),
                  selected: s.dns == d.id || (s.dnsChoice.id == d.id),
                  last: i == DnsChoice.all.length - 1,
                  onTap: () =>
                      ref.read(settingsProvider.notifier).change((s) => s.copyWith(dns: d.id), reconnect: true),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const NNote('Запросы идут по DoH через VPN.'),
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
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped && s.fragment && s.fragmentSettings != _initial) {
          ref.read(connectionProvider.notifier).reconnectIfConnected();
        }
      },
      child: NPage(
        title: 'Фрагментация',
        actions: [
          TextButton(
            onPressed: _reset,
            style: TextButton.styleFrom(foregroundColor: p.accent, minimumSize: const Size(44, 44)),
            child: Text('Сбросить', style: ns(14, FontWeight.w700, p.accent)),
          ),
        ],
        children: [
          NCard(
            cap: true,
            seed: 13,
            child: NSwitchRow(
              title: 'Фрагментация TLS',
              subtitle: 'Помогает, если сервер режет DPI',
              value: s.fragment,
              last: true,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).change((s) => s.copyWith(fragment: v), reconnect: true),
            ),
          ),
          const SizedBox(height: 8),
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
                  NGroupTitle('Пакеты').withTop(18),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final e in _presets.entries)
                        NChip(
                          label: e.value,
                          selected: _packets.text.trim() == e.key,
                          onTap: () {
                            _packets.text = e.key;
                            _save();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  field(
                    _packets,
                    'tlshello',
                    Fragment.validPackets(_packets.text),
                    '«tlshello» или номера пакетов, например 1-3',
                  ),
                  const SizedBox(height: 8),
                  const NNote(
                    'TLS Hello: режется только первое сообщение TLS с именем сайта. Номера пакетов (1-3) режут сами '
                    'первые пакеты соединения, это грубее, но иногда помогает там, где TLS Hello не спасает.',
                  ),
                  NGroupTitle('Длина кусков, байт').withTop(18),
                  field(_length, '100-200', Fragment.validRange(_length.text), 'Число или диапазон, например 100-200'),
                  const SizedBox(height: 8),
                  const NNote('Каждый кусок берёт случайную длину из диапазона.'),
                  NGroupTitle('Интервал, мс').withTop(18),
                  field(_interval, '10-20', Fragment.validRange(_interval.text), 'Число или диапазон, например 10-20'),
                  const SizedBox(height: 8),
                  const NNote(
                    'Пауза между кусками. Больше — надёжнее против DPI, но медленнее открываются сайты; 0 — без пауз.',
                  ),
                ],
              ),
            ),
          ),
        ],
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
    return NPage(
      title: 'Пинг',
      children: [
        const NGroupTitle('Тип пинга'),
        NCard(
          cap: true,
          seed: 14,
          child: Column(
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
        ),
        NGroupTitle('Режим (via Proxy)').withTop(18),
        AnimatedOpacity(
          duration: motion(context, const Duration(milliseconds: 200)),
          opacity: viaProxy ? 1 : .45,
          child: IgnorePointer(
            ignoring: !viaProxy,
            child: NCard(
              child: Column(
                children: [
                  for (final (i, e) in _modes.entries.indexed)
                    NRadioRow(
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
        ),
        const SizedBox(height: 8),
        const NNote('Только для пинга через прокси. Берётся лучший результат из 2 запросов.'),
        NGroupTitle('Тайм-аут пинга').withTop(18),
        NCard(
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
          child: Row(
            children: [
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: p.accent,
                    inactiveTrackColor: p.surfaceHighest,
                    thumbColor: p.accent,
                    trackHeight: 3,
                  ),
                  child: Slider(
                    value: s.pingTimeout.toDouble(),
                    min: 5,
                    max: 15,
                    divisions: 10,
                    label: '${s.pingTimeout} сек',
                    onChanged: (v) => notifier.change((s) => s.copyWith(pingTimeout: v.round())),
                  ),
                ),
              ),
              SizedBox(
                width: 56,
                child: Text('${s.pingTimeout} сек', textAlign: TextAlign.end, style: nm(13.5, p.text)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const NNote('Сколько ждать ответа от сервера, прежде чем считать его недоступным.'),
        NGroupTitle('Настройки URL-теста').withTop(18),
        NField(
          controller: _url,
          mono: true,
          keyboardType: TextInputType.url,
          error: _urlError != null,
          onChanged: _saveUrl,
          suffix: IconButton(
            tooltip: 'По умолчанию',
            icon: Icon(Icons.restart_alt_rounded, size: 20, color: p.text2),
            onPressed: () {
              _url.text = defaultPingUrl;
              _saveUrl(defaultPingUrl);
            },
          ),
        ),
        if (_urlError != null) ...[const SizedBox(height: 6), NNote(_urlError!, color: p.danger)],
        const SizedBox(height: 8),
        const NNote(
          'Адрес, который запрашивается через сервер при пинге через прокси. Лучше всего подходит быстрый ответ '
          'без содержимого, например код 204.',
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
    return NPage(
      title: 'Приложения через VPN',
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverList.list(
              children: [
                NCard(
                  cap: true,
                  seed: 15,
                  child: Column(
                    children: [
                      for (final (i, m) in AppsMode.values.indexed)
                        NRadioRow(
                          title: switch (m) {
                            AppsMode.all => 'Все',
                            AppsMode.include => 'Только выбранные',
                            AppsMode.exclude => 'Кроме выбранных',
                          },
                          selected: s.appsMode == m,
                          last: i == AppsMode.values.length - 1,
                          onTap: () => _mode(m),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                NNote(hint),
                const SizedBox(height: 14),
                NSearch(controller: _search, hint: 'Поиск приложений', onChanged: (v) => setState(() => _query = v)),
                const SizedBox(height: 4),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      NChip(
                        label: 'Выбрано · ${s.apps.length}',
                        selected: _onlyPicked,
                        onTap: () => setState(() => _onlyPicked = !_onlyPicked),
                      ),
                      const SizedBox(width: 8),
                      NChip(label: 'Системные', selected: _system, onTap: () => setState(() => _system = !_system)),
                      const SizedBox(width: 8),
                      NChip(
                        label: 'Снять все',
                        selected: false,
                        onTap: s.apps.isEmpty
                            ? null
                            : () => ref
                                  .read(settingsProvider.notifier)
                                  .change((s) => s.copyWith(apps: {}), reconnect: true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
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
                      style: ns(14, FontWeight.w500, p.text2),
                    ),
                  ),
                );
              }
              return SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                sliver: SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, i) {
                    final app = visible[i];
                    final checked = s.apps.contains(app.package);
                    return Material(
                      color: p.surface,
                      borderRadius: BorderRadius.vertical(
                        top: i == 0 ? const Radius.circular(18) : Radius.zero,
                        bottom: i == visible.length - 1 ? const Radius.circular(18) : Radius.zero,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: NRow(
                        title: app.name,
                        subtitle: app.package,
                        subtitleLines: 1,
                        last: i == visible.length - 1,
                        chevron: false,
                        leading: _AppIcon(app: app),
                        onTap: () => _toggle(app.package),
                        trailing: Checkbox(
                          value: checked,
                          onChanged: (_) => _toggle(app.package),
                          activeColor: p.accent,
                          checkColor: p.onAccent,
                          side: BorderSide(color: p.text3, width: 1.6),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                        ),
                      ),
                    );
                  },
                ),
              );
            }(),
            AsyncError(:final error) => SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text('Не удалось получить список: $error', style: ns(14, FontWeight.w500, p.text2)),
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

class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.app});

  final InstalledApp app;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    if (app.icon != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.memory(app.icon!, width: 34, height: 34, gaplessPlayback: true),
      );
    }
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: p.surfaceHighest, borderRadius: BorderRadius.circular(10)),
      child: Text(
        app.name.isEmpty ? '?' : app.name.characters.first.toUpperCase(),
        style: ns(15, FontWeight.w700, p.text),
      ),
    );
  }
}

// --- Форматы ---

class NFormatsPage extends StatelessWidget {
  const NFormatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    Widget chips(List<String> items) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final c in items)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: p.surfaceHigh, borderRadius: BorderRadius.circular(7)),
              child: Text(c, style: nm(12, p.text)),
            ),
        ],
      ),
    );
    Widget item(String title, String subtitle, List<String> examples, {bool beta = false, bool last = false}) =>
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            border: last ? null : Border(bottom: BorderSide(color: p.divider)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(title, style: ns(15, FontWeight.w600, p.text)),
                  if (beta) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: p.warning.withValues(alpha: .16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('бета', style: ns(11, FontWeight.w700, p.warning)),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: ns(12, FontWeight.w500, p.text2)),
              chips(examples),
            ],
          ),
        );
    return NPage(
      title: 'Форматы подписок',
      children: [
        const NNotice(text: 'Вставьте или отсканируйте что угодно из списка — Orbit сам поймёт формат.'),
        NGroup(
          title: 'Зашифрованные ссылки',
          children: [
            item('Happ', 'Ссылки из приложения Happ', const ['crypt', 'crypt2', 'crypt3', 'crypt4', 'crypt5']),
            item('INCY', 'Ссылки из приложения INCY', const ['incy://crypt1'], last: true),
          ],
        ),
        NGroup(
          title: 'Туннель через звонки',
          children: [
            item(
              'qWDTT',
              'WireGuard через звонки ВК — для белых списков',
              const ['qwdtt://', 'wdtt://', 'JSON', 'подписка'],
              beta: true,
              last: true,
            ),
          ],
        ),
        NGroup(
          title: 'Обычные',
          children: [
            item('Ссылка на подписку', 'Обычная ссылка от сервиса', const ['https://']),
            item('Ссылка-переадресация', 'Страница, которая открывает Happ или INCY', const ['https://…/t/…']),
            item('Xray JSON', 'Remnawave, Marzban', const ['JSON']),
            item('Ссылки на серверы', 'vless, vmess, trojan, ss, hy2', const [
              'vless://',
              'vmess://',
              'trojan://',
              'ss://',
              'hy2://',
            ]),
            item('base64', 'список ссылок', const ['base64'], last: true),
          ],
        ),
      ],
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
    return [File('${xray.parent.path}/service.log'), xray];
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
    final shown = switch (_filter) {
      _LogFilter.all => _lines,
      _LogFilter.errors => errors,
      _LogFilter.warnings => _lines.where((l) => l.level == LogLevel.warning).toList(),
    };
    final known = errors.reversed.map((l) => (l, explainError(l.text))).where((e) => e.$2.known).firstOrNull;
    final sub = ref.watch(activeSubscriptionProvider);
    return NPage(
      title: 'Логи',
      actions: [
        NIconButton(icon: Icons.refresh_rounded, label: 'Обновить', onPressed: _load),
        NIconButton(
          icon: Icons.copy_rounded,
          label: 'Скопировать',
          size: 20,
          onPressed: _lines.isEmpty ? null : () => copyText(context, _plain, 'Логи скопированы'),
        ),
        NIconButton(
          icon: Icons.share_outlined,
          label: 'Поделиться',
          size: 20,
          onPressed: _lines.isEmpty
              ? null
              : () async {
                  if (!await Native.share(_plain, subject: 'Логи Orbit') && context.mounted) {
                    toast(context, 'Не удалось открыть «Поделиться»');
                  }
                },
        ),
        NIconButton(icon: Icons.delete_outline_rounded, label: 'Очистить', size: 21, onPressed: _clear),
      ],
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverList.list(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      NChip(
                        label: 'Все',
                        selected: _filter == _LogFilter.all,
                        onTap: () => setState(() => _filter = _LogFilter.all),
                      ),
                      const SizedBox(width: 8),
                      NChip(
                        label: errors.isEmpty ? 'Ошибки' : 'Ошибки · ${errors.length}',
                        selected: _filter == _LogFilter.errors,
                        onTap: () => setState(() => _filter = _LogFilter.errors),
                      ),
                      const SizedBox(width: 8),
                      NChip(
                        label: warnings == 0 ? 'Предупреждения' : 'Предупреждения · $warnings',
                        selected: _filter == _LogFilter.warnings,
                        onTap: () => setState(() => _filter = _LogFilter.warnings),
                      ),
                    ],
                  ),
                ),
                if (known != null) ...[
                  const SizedBox(height: 10),
                  NCard(
                    cap: true,
                    seed: 16,
                    padding: const EdgeInsets.all(14),
                    border: Border.all(color: p.danger.withValues(alpha: .35)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.error_outline_rounded, size: 20, color: p.danger),
                            const SizedBox(width: 8),
                            Expanded(child: Text(known.$2.title, style: ns(15, FontWeight.w700, p.text))),
                          ],
                        ),
                        if (known.$2.hint != null) ...[
                          const SizedBox(height: 6),
                          Text(known.$2.hint!, style: ns(13, FontWeight.w500, p.text2, height: 1.4)),
                        ],
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (known.$2.refresh && sub?.url != null)
                              NTonalButton(
                                label: 'Обновить подписку',
                                icon: Icons.refresh_rounded,
                                onPressed: () => refreshWithToast(context, ref, sub!),
                              ),
                            NTonalButton(
                              label: 'Подробнее',
                              onPressed: () => showNDialog<void>(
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
                ],
                const SizedBox(height: 10),
                NCard(
                  child: NSwitchRow(
                    title: 'Подробные логи',
                    subtitle: 'Применится при следующем подключении',
                    value: debug,
                    last: true,
                    onChanged: (v) =>
                        ref.read(settingsProvider.notifier).change((s) => s.copyWith(debugLog: v), reconnect: true),
                  ),
                ),
                const SizedBox(height: 10),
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
                  style: ns(14, FontWeight.w500, p.text2),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              sliver: SliverList.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) {
                  final l = shown[shown.length - 1 - i];
                  final color = switch (l.level) {
                    LogLevel.error => p.danger,
                    LogLevel.warning => p.warning,
                    LogLevel.info => p.text2,
                  };
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 60, child: Text(l.time, style: nm(11.5, p.text3))),
                        SizedBox(
                          width: 16,
                          child: Text(l.letter, style: nm(11.5, color, weight: FontWeight.w700)),
                        ),
                        Expanded(
                          child: SelectableText(
                            l.text,
                            style: nm(11.5, l.level == LogLevel.info ? p.text : color).copyWith(height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
      children: const [],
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
        const SizedBox(height: 12),
        Center(child: OrbitLogo(size: 64, color: p.accent)),
        const SizedBox(height: 14),
        Text('Orbit', textAlign: TextAlign.center, style: ns(24, FontWeight.w800, p.text)),
        const SizedBox(height: 4),
        Text(
          'Версия ${boot.version}${build == null ? '' : ' · сборка $build'}',
          textAlign: TextAlign.center,
          style: ns(13, FontWeight.w500, p.text2),
        ),
        NGroup(
          children: [
            NRow(title: 'Версия приложения', value: boot.version),
            if (build != null) NRow(title: 'Сборка', value: build),
            NRow(title: 'Ядро', value: xray == null ? 'Xray-core' : 'Xray-core $xray'),
            const NRow(title: 'Протоколы', subtitle: 'VLESS, VMess, Trojan, Shadowsocks, Hysteria2'),
            const NRow(title: 'Подписки', subtitle: 'Xray JSON, ссылки, base64, incy://, happ://, qWDTT'),
            NRow(
              title: 'qWDTT',
              subtitle: 'Клиент github.com/kostfuciy/qWDTT, GPL-3.0',
              value: 'отдельная программа',
              last: device == null,
            ),
            if (device != null) ...[
              NRow(
                title: 'Устройство',
                subtitle: 'Android ${device.osVersion}'.trim(),
                value: device.model.isEmpty ? null : device.model,
              ),
              NRow(
                title: 'HWID',
                subtitle: device.hwid,
                last: true,
                chevron: false,
                trailing: Icon(Icons.copy_rounded, size: 18, color: p.text2),
                onTap: () => copyText(context, device.hwid, 'HWID скопирован'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
