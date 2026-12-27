import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/panel_client.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/ui/next/kit.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/ui/next/palette.dart';
import 'package:orbit/ui/next/qr.dart';
import 'package:orbit/util/format.dart';

/// Subscriptions in the new interface: the list, a subscription's card, adding one, the update
/// interval and deleting.

String clientLabel(PanelClient c, String version) => switch (c) {
  PanelClient.orbit => 'Orbit $version',
  PanelClient.incy => 'INCY 3.3.9',
  PanelClient.happ => 'Happ 3.24.1',
  PanelClient.v2rayng => 'v2rayNG 1.10.16',
};

String clientName(PanelClient c) => switch (c) {
  PanelClient.orbit => 'Orbit',
  PanelClient.incy => 'INCY',
  PanelClient.happ => 'Happ',
  PanelClient.v2rayng => 'v2rayNG',
};

/// Updates [sub] by hand, with a message either way.
Future<void> refreshWithToast(BuildContext context, WidgetRef ref, Subscription sub) async {
  try {
    await ref.read(subscriptionsProvider.notifier).refresh(sub.id);
    if (context.mounted) toast(context, 'Подписка обновлена');
  } on Object catch (e) {
    if (context.mounted) toast(context, 'Не обновилась: $e');
  }
}

// --- the list ---

Future<void> showSubsList(BuildContext context) => showNSheet<void>(context, (_) => const _SubsList());

class _SubsList extends ConsumerStatefulWidget {
  const _SubsList();

  @override
  ConsumerState<_SubsList> createState() => _SubsListState();
}

class _SubsListState extends ConsumerState<_SubsList> {
  bool _updating = false;

  Future<void> _updateAll() async {
    setState(() => _updating = true);
    final notifier = ref.read(subscriptionsProvider.notifier);
    var failed = 0;
    for (final s in ref.read(subscriptionsProvider)) {
      if (s.url == null) continue;
      try {
        await notifier.refresh(s.id);
      } on Object {
        failed++;
      }
    }
    if (!mounted) return;
    setState(() => _updating = false);
    toast(context, failed == 0 ? 'Подписки обновлены' : 'Не обновилось: $failed');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final subs = ref.watch(subscriptionsProvider);
    final activeId = ref.watch(activeSubscriptionProvider)?.id;
    final updating = ref.watch(updatingProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Подписки', style: ns(18, FontWeight.w700, p.text))),
            if (_updating)
              SizedBox.square(
                dimension: 44,
                child: Center(
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
                  ),
                ),
              )
            else
              NIconButton(
                icon: Icons.sync_rounded,
                label: 'Обновить все',
                size: 23,
                color: p.text2,
                onPressed: _updateAll,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Flexible(
          child: ListView(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [
              for (final (i, s) in subs.indexed)
                _SubRow(
                  sub: s,
                  active: s.id == activeId,
                  updating: updating.contains(s.id),
                  last: i == subs.length - 1,
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        NOutlineButton(
          label: 'Добавить подписку',
          icon: Icons.add_rounded,
          onPressed: () {
            final nav = Navigator.of(context);
            nav.pop();
            showNextAddSheet(nav.context);
          },
        ),
      ],
    );
  }
}

class _SubRow extends ConsumerWidget {
  const _SubRow({required this.sub, required this.active, required this.updating, required this.last});

  final Subscription sub;
  final bool active;
  final bool updating;
  final bool last;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final summary = summarize(sub);
    return InkWell(
      onTap: () async {
        Navigator.of(context).pop();
        await activate(ref, sub);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: p.divider)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sub.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ns(15, FontWeight.w700, active ? p.accent : p.text),
                  ),
                  const SizedBox(height: 3),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: summary.traffic),
                        if (summary.days != null) ...[
                          const TextSpan(text: ' · '),
                          TextSpan(
                            text: summary.days,
                            style: summary.daysLow ? TextStyle(color: p.warning, fontWeight: FontWeight.w700) : null,
                          ),
                        ],
                        TextSpan(text: ' · ${serversLabel(sub.servers.length)}'),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ns(12, FontWeight.w400, p.text2),
                  ),
                ],
              ),
            ),
            if (updating)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
                ),
              )
            else if (active)
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Icon(Icons.check_rounded, color: p.accent, size: 21),
              ),
            // at the very edge, with room to touch around it
            Transform.translate(
              offset: const Offset(13, 0),
              child: NIconButton(
                icon: Icons.chevron_right_rounded,
                label: 'Подробнее о подписке',
                size: 18,
                color: p.text2,
                onPressed: () {
                  final nav = Navigator.of(context);
                  nav.pop();
                  showSubCard(nav.context, sub.id);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- a subscription's card ---

Future<void> showSubCard(BuildContext context, String id) => showNSheet<void>(context, (_) => _SubCard(id: id));

class _SubCard extends ConsumerWidget {
  const _SubCard({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final sub = ref.watch(subscriptionsProvider).where((s) => s.id == id).firstOrNull;
    if (sub == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text('Подписка удалена', style: ns(14, FontWeight.w400, p.text2)),
      );
    }
    final active = ref.watch(activeSubscriptionProvider)?.id == sub.id;
    final updating = ref.watch(updatingProvider).contains(sub.id);
    final summary = summarize(sub);
    final link = sub.url != null;
    final version = ref.watch(bootProvider).version;

    Widget row(String title, Widget value, {VoidCallback? onTap, bool chevron = true, bool last = false}) => InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 43),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: p.divider)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text(title, style: ns(13.5, FontWeight.w400, p.text2))),
            const SizedBox(width: 12),
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: value),
                  if (onTap != null && chevron) ...[
                    const SizedBox(width: 3),
                    Icon(Icons.chevron_right_rounded, size: 18, color: p.text2),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final strong = ns(13.5, FontWeight.w600, p.text);

    final expire = sub.expire;
    final String expireText;
    Color expireColor = p.text;
    if (expire == null) {
      expireText = 'без срока';
    } else if (expire.isBefore(DateTime.now())) {
      expireText = 'истекла';
      expireColor = p.warning;
    } else {
      expireText = '${dayMonth(expire)} · ${summary.days}';
      if (summary.daysLow) expireColor = p.warning;
    }

    final actions = <(IconData, String, VoidCallback?)>[
      if (link) (Icons.refresh_rounded, 'Обновить', updating ? null : () => refreshWithToast(context, ref, sub)),
      if (link) (Icons.copy_rounded, 'Копировать', () => copyText(context, sub.url!, 'Ссылка скопирована')),
      if (sub.supportUrl != null)
        (
          Icons.chat_bubble_outline_rounded,
          'Поддержка',
          () async {
            if (!await Native.openUrl(sub.supportUrl!) && context.mounted) toast(context, 'Не удалось открыть ссылку');
          },
        ),
      if (link)
        (
          Icons.share_outlined,
          'Поделиться',
          () async {
            if (!await Native.share(sub.url!, subject: sub.name) && context.mounted) {
              toast(context, 'Не удалось открыть «Поделиться»');
            }
          },
        ),
    ];

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TrafficRing(sub: sub),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sub.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ns(20, FontWeight.w800, p.text),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        serversLabel(sub.servers.length),
                        if (link && sub.client != PanelClient.orbit) 'через ${clientName(sub.client)}',
                      ].join(' · '),
                      style: ns(12.5, FontWeight.w400, p.text2),
                    ),
                    const SizedBox(height: 8),
                    if (active)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(color: p.accentA(.14), borderRadius: BorderRadius.circular(11)),
                        child: Text('активна', style: ns(11.5, FontWeight.w700, p.accent)),
                      )
                    else
                      SizedBox(
                        height: 36,
                        child: FilledButton(
                          onPressed: () async {
                            Navigator.of(context).pop();
                            await activate(ref, sub);
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: p.accent,
                            foregroundColor: p.onAccent,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            textStyle: ns(13.5, FontWeight.w800, p.onAccent),
                          ),
                          child: const Text('Выбрать'),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 22),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (icon, label, onTap) in actions)
                  Expanded(
                    child: InkWell(
                      onTap: onTap,
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: p.surfaceHighest,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: label == 'Обновить' && updating
                                  ? Center(
                                      child: SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
                                      ),
                                    )
                                  : Icon(icon, size: 23, color: p.text),
                            ),
                            const SizedBox(height: 7),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(label, maxLines: 1, style: ns(11.5, FontWeight.w600, p.text)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          row('Действует до', Text(expireText, style: strong.copyWith(color: expireColor))),
          row('Скачано / отдано', Text('${_gb(sub.download)} / ${_gb(sub.upload)} ГБ', style: strong), last: !link),
          if (link) ...[
            row('Обновлена', Text(agoLabel(sub.updatedAt), style: strong)),
            row(
              'Автообновление',
              NSwitch(value: sub.autoUpdate),
              chevron: false,
              onTap: () => ref.read(subscriptionsProvider.notifier).setAutoUpdate(sub.id, !sub.autoUpdate),
            ),
            if (sub.autoUpdate)
              row(
                'Частота',
                Text(everyHoursLabel(sub.updateHours), style: strong),
                onTap: () => showHoursSheet(context, sub),
              ),
            row('Клиент для подписки', Text(clientLabel(sub.client, version), style: strong), last: true),
          ],
          const SizedBox(height: 14),
          NOutlineButton(
            label: 'Удалить подписку',
            danger: true,
            height: 48,
            radius: 14,
            onPressed: () async {
              final ok = await confirmDelete(context, sub);
              if (!ok) return;
              await ref.read(subscriptionsProvider.notifier).remove(sub.id);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }

  static String _gb(int bytes) {
    final gb = bytes / (1024 * 1024 * 1024);
    if (gb >= 100) return gb.round().toString();
    return gb.toStringAsFixed(1).replaceAll('.', ',');
  }
}

Future<bool> confirmDelete(BuildContext context, Subscription sub) async =>
    await showNDialog<bool>(
      context,
      title: 'Удалить подписку?',
      text: '«${sub.name}» и её серверы пропадут.',
      actions: const [(label: 'Отмена', value: false, danger: false), (label: 'Удалить', value: true, danger: true)],
    ) ??
    false;

/// The ring of traffic used, with the gigabytes in it; grey and «из ∞» when unlimited. In winter,
/// 25 lamps on a wire, the used share of them lit.
class TrafficRing extends StatelessWidget {
  const TrafficRing({super.key, required this.sub});

  final Subscription sub;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final unlimited = sub.total <= 0;
    final summary = summarize(sub);
    final used = gigabytes(sub.used);
    final size = p.winter ? 120.0 : 112.0;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(
          ratio: unlimited ? 0 : summary.ratio,
          color: summary.daysLow ? p.warning : p.accent,
          track: p.surfaceHighest,
          lamps: p.winter,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: size * .62),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(used, style: ns(22, FontWeight.w800, p.text)),
                  Text(unlimited ? 'из ∞' : 'из ${formatSize(sub.total)}', style: ns(11, FontWeight.w400, p.text2)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.ratio, required this.color, required this.track, required this.lamps});

  final double ratio;
  final Color color;
  final Color track;
  final bool lamps;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final k = size.width / (lamps ? 120 : 112);
    if (lamps) {
      canvas.drawCircle(
        c,
        48 * k,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8 * k
          ..color = const Color(0xFF3C7A6C),
      );
      const n = 25;
      final lit = ratio <= 0 ? 0 : (ratio.clamp(0, 1) * n).ceil();
      Offset at(int i) => c + Offset.fromDirection(-math.pi / 2 + 2 * math.pi * i / n, 48 * k);
      const glow = Color(0xFFFFB64D);
      for (var i = 0; i < lit; i++) {
        canvas.drawCircle(
          at(i),
          11 * k,
          Paint()
            ..shader = RadialGradient(
              colors: [glow.withValues(alpha: .75), glow.withValues(alpha: .25), glow.withValues(alpha: 0)],
              stops: const [0, .5, 1],
            ).createShader(Rect.fromCircle(center: at(i), radius: 11 * k)),
        );
      }
      for (var i = 0; i < n; i++) {
        if (i < lit) {
          canvas.drawCircle(at(i), 4.3 * k, Paint()..color = const Color(0xFFFFD27A));
          canvas.drawCircle(at(i) - Offset(1.1, 1.2) * k, 1.4 * k, Paint()..color = const Color(0xFFFFF8E3));
        } else {
          canvas.drawCircle(at(i), 3.9 * k, Paint()..color = const Color(0xFF3A4C78));
          canvas.drawCircle(
            at(i),
            3.9 * k,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = k
              ..color = const Color(0xFF50649A),
          );
        }
      }
      return;
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9 * k
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(c, 44 * k, stroke..color = track);
    if (ratio > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: 44 * k),
        -math.pi / 2,
        2 * math.pi * ratio.clamp(0, 1),
        false,
        stroke..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.ratio != ratio || old.color != color || old.track != track || old.lamps != lamps;
}

// --- adding ---

/// [submit]: start adding [initial] at once (a link Orbit was opened with).
Future<void> showNextAddSheet(BuildContext context, {String? initial, bool submit = false}) =>
    showNSheet<void>(context, (_) => NextAddSheet(initial: initial, submit: submit));

class NextAddSheet extends ConsumerStatefulWidget {
  const NextAddSheet({super.key, this.initial, this.submit = false});

  final String? initial;
  final bool submit;

  @override
  ConsumerState<NextAddSheet> createState() => _NextAddSheetState();
}

class _NextAddSheetState extends ConsumerState<NextAddSheet> {
  late final _controller = TextEditingController(text: widget.initial);
  bool _autoUpdate = true;
  int _updateHours = 12;
  bool _adding = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (_error != null) setState(() => _error = null);
    });
    if (widget.submit && (widget.initial?.trim().isNotEmpty ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _adding) return;
    setState(() => _adding = true);
    try {
      final sub = await ref
          .read(subscriptionsProvider.notifier)
          .add(text, autoUpdate: _autoUpdate, updateHours: _updateHours);
      ref.invalidate(clipboardLinkProvider);
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      toast(nav.context, '«${sub.name}»: ${serversLabel(sub.servers.length)}');
    } on Object catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final empty = _controller.text.trim().isEmpty;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Новая подписка', style: ns(18, FontWeight.w700, p.text)),
          const SizedBox(height: 18),
          Text('Ссылка', style: ns(12, FontWeight.w400, p.text2)),
          const SizedBox(height: 8),
          NField(
            controller: _controller,
            hint: 'https://sub.example.com/…',
            mono: true,
            size: 13,
            semantics: 'Ссылка',
            maxLines: 3,
            fill: p.background,
            autofocus: widget.initial == null,
            keyboardType: TextInputType.url,
            error: _error != null,
            highlight: !empty,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              maxLines: 8,
              overflow: TextOverflow.ellipsis,
              style: ns(12.5, FontWeight.w400, p.danger, height: 1.4),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: NTonalButton(
                  label: 'Вставить',
                  icon: Icons.content_paste_rounded,
                  onPressed: () async {
                    final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
                    if (mounted && clip != null && clip.isNotEmpty) setState(() => _controller.text = clip);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: NTonalButton(
                  label: 'QR-код',
                  icon: Icons.qr_code_scanner_rounded,
                  onPressed: () async {
                    final scanned = await scanQrNext(context);
                    if (scanned != null && mounted) setState(() => _controller.text = scanned);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          InkWell(
            onTap: () => setState(() => _autoUpdate = !_autoUpdate),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Автообновление', style: ns(15, FontWeight.w600, p.text)),
                      const SizedBox(height: 2),
                      Text(
                        _autoUpdate ? everyHoursLabel(_updateHours) : 'Выключено',
                        style: ns(12, FontWeight.w400, p.text2),
                      ),
                    ],
                  ),
                ),
                ExcludeSemantics(child: NSwitch(value: _autoUpdate)),
              ],
            ),
          ),
          AnimatedSize(
            duration: motion(context, const Duration(milliseconds: 200)),
            alignment: Alignment.topCenter,
            child: _autoUpdate
                ? Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: HoursSlider(hours: _updateHours, onChanged: (h) => setState(() => _updateHours = h)),
                  )
                : const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 18),
          NPrimaryButton(label: 'Добавить', loading: _adding, onPressed: empty ? null : _submit),
        ],
      ),
    );
  }
}

/// 1 to 24 hours, with the marks under the track, each under its place.
class HoursSlider extends StatelessWidget {
  const HoursSlider({super.key, required this.hours, required this.onChanged});

  final int hours;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      NSlider(value: hours, min: 1, max: 24, label: '$hours ч', onChanged: onChanged),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: LayoutBuilder(
          builder: (context, box) => SizedBox(
            height: lineOf(context, 11),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final h in const [1, 6, 12, 18, 24])
                  Positioned(
                    left: box.maxWidth * (h - 1) / 23 - 30,
                    width: 60,
                    child: Text('$h ч', textAlign: TextAlign.center, style: ns(11, FontWeight.w400, context.np.text2)),
                  ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

// --- the update interval ---

Future<void> showHoursSheet(BuildContext context, Subscription sub) =>
    showNSheet<void>(context, (_) => _HoursSheet(sub: sub));

class _HoursSheet extends ConsumerStatefulWidget {
  const _HoursSheet({required this.sub});

  final Subscription sub;

  @override
  ConsumerState<_HoursSheet> createState() => _HoursSheetState();
}

class _HoursSheetState extends ConsumerState<_HoursSheet> {
  late int _hours = widget.sub.updateHours.clamp(1, 24);

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Частота обновления', style: ns(18, FontWeight.w700, p.text)),
        const SizedBox(height: 4),
        Text(
          '${widget.sub.name} · ${everyHoursLabel(_hours).toLowerCase()}',
          style: ns(12.5, FontWeight.w400, p.text2),
        ),
        const SizedBox(height: 10),
        HoursSlider(hours: _hours, onChanged: (h) => setState(() => _hours = h)),
        const SizedBox(height: 18),
        NPrimaryButton(
          label: 'Сохранить',
          onPressed: () async {
            await ref.read(subscriptionsProvider.notifier).setUpdateHours(widget.sub.id, _hours);
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}
