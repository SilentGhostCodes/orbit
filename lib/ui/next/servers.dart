import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/data/models.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/ui/next/kit.dart';
import 'package:orbit/ui/next/logic.dart';
import 'package:orbit/ui/next/palette.dart';
import 'package:orbit/ui/next/subs.dart';
import 'package:orbit/util/server_meta.dart';
import 'package:orbit/widgets/orbit_widgets.dart';

/// The server list in the raised sheet: search, «Все» / «Избранные», «Авто», favourites first.

/// The list's search and filter, kept while the sheet goes up and down.
class ServerFilter {
  const ServerFilter({this.query = '', this.favorites = false});

  final String query;
  final bool favorites;
}

final serverFilterProvider = NotifierProvider<ServerFilterNotifier, ServerFilter>(ServerFilterNotifier.new);

class ServerFilterNotifier extends Notifier<ServerFilter> {
  @override
  ServerFilter build() => const ServerFilter();

  void query(String q) => state = ServerFilter(query: q, favorites: state.favorites);

  void favorites(bool on) => state = ServerFilter(query: state.query, favorites: on);
}

/// «Серверы» with the subscription under it and the lightning, the search and the two chips.
class ServersHeader extends ConsumerStatefulWidget {
  const ServersHeader({super.key, required this.sub});

  final Subscription sub;

  /// Its height in the sheet, for the cross-fade with the compact server row.
  static const height = 166.0;

  @override
  ConsumerState<ServersHeader> createState() => _ServersHeaderState();
}

class _ServersHeaderState extends ConsumerState<ServersHeader> {
  late final _search = TextEditingController(text: ref.read(serverFilterProvider).query);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final sub = widget.sub;
    final pings = ref.watch(pingsProvider);
    final filter = ref.watch(serverFilterProvider);
    final pinging = sub.servers.any((s) => pings.running.contains(Pings.key(sub.id, s.name)));
    return SizedBox(
      height: ServersHeader.height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Серверы', style: ns(18, FontWeight.w700, p.text)),
                    const SizedBox(height: 2),
                    InkWell(
                      onTap: () => showSubsList(context),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              sub.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ns(12, FontWeight.w500, p.text2),
                            ),
                          ),
                          Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: p.text2),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (pinging)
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
                  icon: Icons.bolt_rounded,
                  label: 'Проверить пинг',
                  onPressed: () => ref.read(pingsProvider.notifier).pingAll(sub),
                ),
            ],
          ),
          const SizedBox(height: 12),
          NSearch(
            controller: _search,
            hint: 'Город, страна или протокол',
            fill: p.background,
            onChanged: (v) {
              setState(() {});
              ref.read(serverFilterProvider.notifier).query(v);
            },
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              NChip(
                label: 'Все',
                selected: !filter.favorites,
                onTap: () => ref.read(serverFilterProvider.notifier).favorites(false),
              ),
              const SizedBox(width: 8),
              NChip(
                label: 'Избранные',
                icon: Icons.star_rounded,
                iconColor: p.warning,
                selected: filter.favorites,
                onTap: () => ref.read(serverFilterProvider.notifier).favorites(true),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Everything under the header: «Авто», then «Избранные» and «Остальные», or one list.
class ServerList extends ConsumerWidget {
  const ServerList({super.key, required this.sub, required this.onChosen});

  final Subscription sub;

  /// After a server is picked: the sheet goes down.
  final VoidCallback onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final settings = ref.watch(settingsProvider);
    final pings = ref.watch(pingsProvider);
    final filter = ref.watch(serverFilterProvider);
    final picked = settings.selectedServers[sub.id];
    final q = filter.query.trim().toLowerCase();
    bool matches(Server s) =>
        q.isEmpty ||
        s.displayName.toLowerCase().contains(q) ||
        s.name.toLowerCase().contains(q) ||
        s.protocol.toLowerCase().contains(q) ||
        (s.country != null && _countryNames[s.country!]?.toLowerCase().contains(q) == true);
    final all = ordered(sub.servers, settings.serverOrder, pings, sub.id).where(matches).toList();
    final favorites = [
      for (final s in all)
        if (settings.isFavorite(sub.id, s.name)) s,
    ];
    final rest = [
      for (final s in all)
        if (!settings.isFavorite(sub.id, s.name)) s,
    ];
    final controller = ref.read(connectionProvider.notifier);

    Future<void> choose(String? name) async {
      onChosen();
      await controller.choose(sub, name);
    }

    // the fastest answering server gets the star on its tree in winter
    int? fastest;
    for (final s in sub.servers) {
      final d = pings.shown(sub.id, s.name);
      if (d != null && d >= 0 && d <= 65000 && !s.isQwdtt && (fastest == null || d < fastest)) fastest = d;
    }

    Widget tile(Server s, {required bool last}) => ServerTile(
      fastest: fastest != null && pings.shown(sub.id, s.name) == fastest,
      sub: sub,
      server: s,
      selected: picked == s.name,
      delay: pings.shown(sub.id, s.name),
      favorite: settings.isFavorite(sub.id, s.name),
      last: last,
      onTap: () => choose(s.name),
      onLongPress: () => showServerDetails(context, sub.id, s.name),
    );

    final orderButton = InkWell(
      onTap: () => _pickOrder(context, ref, settings.serverOrder),
      child: SizedBox(
        height: 32,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(settings.serverOrder.label, style: ns(12, FontWeight.w500, p.text2)),
            Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: p.text2),
          ],
        ),
      ),
    );

    final children = <Widget>[];
    if (q.isEmpty && !filter.favorites) {
      children.add(_AutoTile(selected: picked == null, last: false, onTap: () => choose(null)));
    }
    if (filter.favorites) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(children: [const Spacer(), orderButton]),
        ),
      );
      if (favorites.isEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Text(
              'Звезда у сервера добавляет его сюда',
              textAlign: TextAlign.center,
              style: ns(13, FontWeight.w500, p.text2),
            ),
          ),
        );
      }
      for (final (i, s) in favorites.indexed) {
        children.add(tile(s, last: i == favorites.length - 1));
      }
    } else if (favorites.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [const Spacer(), orderButton]),
        ),
      );
      for (final (i, s) in rest.indexed) {
        children.add(tile(s, last: i == rest.length - 1));
      }
    } else {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Text('Избранные', style: ns(12, FontWeight.w500, p.text2)),
              const Spacer(),
              orderButton,
            ],
          ),
        ),
      );
      for (final (i, s) in favorites.indexed) {
        children.add(tile(s, last: i == favorites.length - 1));
      }
      if (rest.isNotEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 2),
            child: Text('Остальные', style: ns(12, FontWeight.w500, p.text2)),
          ),
        );
        for (final (i, s) in rest.indexed) {
          children.add(tile(s, last: i == rest.length - 1));
        }
      }
    }
    if (sub.servers.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: Text('В подписке нет серверов', textAlign: TextAlign.center, style: ns(13, FontWeight.w500, p.text2)),
        ),
      );
    } else if (all.isEmpty && q.isNotEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: Text('Ничего не нашлось', textAlign: TextAlign.center, style: ns(13, FontWeight.w500, p.text2)),
        ),
      );
    }
    if (pings.error != null && !sub.servers.any((s) => pings.running.contains(Pings.key(sub.id, s.name)))) {
      children.insert(
        0,
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Пинг не удался: ${pings.error}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: ns(12, FontWeight.w500, p.danger),
          ),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  static void _pickOrder(BuildContext context, WidgetRef ref, ServerOrder current) => showNSheet<void>(
    context,
    (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Порядок серверов', style: ns(18, FontWeight.w700, context.np.text)),
        const SizedBox(height: 12),
        NCard(
          color: context.np.background,
          child: Column(
            children: [
              for (final (i, o) in ServerOrder.values.indexed)
                NRadioRow(
                  title: switch (o) {
                    ServerOrder.ping => 'По пингу',
                    ServerOrder.subscription => 'Как в подписке',
                  },
                  subtitle: switch (o) {
                    ServerOrder.ping => 'Быстрые сверху',
                    ServerOrder.subscription => 'В том порядке, в каком их прислала подписка',
                  },
                  selected: o == current,
                  last: i == ServerOrder.values.length - 1,
                  onTap: () {
                    ref.read(settingsProvider.notifier).change((s) => s.copyWith(serverOrder: o));
                    Navigator.of(context).pop();
                  },
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Russian country names, for searching «Нидерланды» and finding Amsterdam.
const _countryNames = {
  'NL': 'Нидерланды',
  'FI': 'Финляндия',
  'DE': 'Германия',
  'SE': 'Швеция',
  'US': 'США',
  'TR': 'Турция',
  'GB': 'Великобритания',
  'FR': 'Франция',
  'PL': 'Польша',
  'LV': 'Латвия',
  'EE': 'Эстония',
  'LT': 'Литва',
  'RU': 'Россия',
  'KZ': 'Казахстан',
  'JP': 'Япония',
  'SG': 'Сингапур',
  'HK': 'Гонконг',
  'CH': 'Швейцария',
  'AT': 'Австрия',
  'CZ': 'Чехия',
  'IT': 'Италия',
  'ES': 'Испания',
  'NO': 'Норвегия',
  'DK': 'Дания',
  'CA': 'Канада',
  'AE': 'ОАЭ',
  'GE': 'Грузия',
  'AM': 'Армения',
  'RO': 'Румыния',
  'BG': 'Болгария',
  'UA': 'Украина',
  'RS': 'Сербия',
  'MD': 'Молдова',
};

String? countryName(String? code) => code == null ? null : _countryNames[code];

/// The 28 × 20 square standing in for a flag: «Авто» with a bolt, qWDTT with a phone.
class BadgeSquare extends StatelessWidget {
  const BadgeSquare({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 28,
    height: 20,
    decoration: BoxDecoration(color: context.np.surfaceHighest, borderRadius: BorderRadius.circular(4)),
    child: Icon(icon, size: 13, color: context.np.accent),
  );
}

/// The flag, or the square for «Авто» and qWDTT.
Widget serverBadge(Server? s, {bool auto = false}) {
  if (auto || s == null) return const BadgeSquare(icon: Icons.bolt_rounded);
  if (s.isQwdtt) return const BadgeSquare(icon: Icons.phone_rounded);
  return FlagBadge(countryCode: s.country, size: 28);
}

class _AutoTile extends StatelessWidget {
  const _AutoTile({required this.selected, required this.onTap, required this.last});

  final bool selected;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.divider)),
        ),
        child: Row(
          children: [
            const BadgeSquare(icon: Icons.bolt_rounded),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('Авто', style: ns(14, FontWeight.w600, selected ? p.accent : p.text)),
                      if (selected) ...[const SizedBox(width: 6), Icon(Icons.check_rounded, size: 16, color: p.accent)],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text('Лучший по пингу', style: ns(11.5, FontWeight.w500, p.text2)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One server: flag, name (accent with a tick when picked), protocol, signal and ping, star.
class ServerTile extends ConsumerWidget {
  const ServerTile({
    super.key,
    required this.sub,
    required this.server,
    required this.selected,
    required this.delay,
    required this.favorite,
    required this.onTap,
    required this.onLongPress,
    this.last = false,
    this.fastest = false,
  });

  final bool fastest;
  final Subscription sub;
  final Server server;
  final bool selected;
  final int? delay;
  final bool favorite;
  final bool last;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: p.divider)),
        ),
        child: Row(
          children: [
            serverBadge(server),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          server.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ns(14, FontWeight.w600, selected ? p.accent : p.text),
                        ),
                      ),
                      if (selected) ...[const SizedBox(width: 6), Icon(Icons.check_rounded, size: 16, color: p.accent)],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    server.isQwdtt ? qwdttLine(server) : server.protocol,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ns(11.5, FontWeight.w500, p.text2),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (server.isQwdtt)
              Text('через ВК', style: ns(12, FontWeight.w500, p.text2))
            else
              PingSignal(delay: delay, star: fastest),
            Semantics(
              button: true,
              label: favorite ? 'Убрать из избранного' : 'В избранное',
              child: InkResponse(
                onTap: () => toggleFavorite(ref, sub.id, server.name),
                radius: 22,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Icon(
                      favorite ? Icons.star_rounded : Icons.star_outline_rounded,
                      size: 20,
                      color: favorite ? p.warning : p.text2,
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

/// Signal bars over the ping; a red dash when the server did not answer, nothing before a ping.
/// In winter, little fir trees instead of bars: three tiers to 40 ms, two to 99, one amber after.
class PingSignal extends StatelessWidget {
  const PingSignal({super.key, required this.delay, this.star = false});

  final int? delay;

  /// The fastest server in winter: a star on its tree.
  final bool star;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final d = delay;
    if (d == null) return const SizedBox(width: 20);
    if (d < 0 || d > 65000) return Text('—', style: nm(13, p.danger));
    final sig = signalOf(d);
    final color = sig.slow ? p.warning : p.accent;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        CustomPaint(
          size: const Size(20, 19),
          painter: p.winter
              ? _TreePainter(d <= 40 ? 3 : (d <= 99 ? 2 : 1), color, star)
              : _BarsPainter(sig.bars, color, p.surfaceHighest),
        ),
        const SizedBox(height: 3),
        Text('$d мс', style: nm(11, color)),
      ],
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.bars, this.color, this.off);

  final int bars;
  final Color color;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 4; i++) {
      final h = 5.0 + 3.5 * i;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(i * 5.0, size.height - h, 3.4, h), const Radius.circular(1)),
        Paint()..color = i < bars ? color : off,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.bars != bars || old.color != color || old.off != off;
}

class _TreePainter extends CustomPainter {
  _TreePainter(this.tiers, this.color, this.star);

  final int tiers;
  final Color color;
  final bool star;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final paint = Paint()..color = color;
    canvas.drawRect(Rect.fromLTWH(cx - 1.2, size.height - 3, 2.4, 3), Paint()..color = const Color(0xFF8B5A3C));
    for (var i = 0; i < tiers; i++) {
      final bottom = size.height - 3 - i * 4.6;
      final half = 6.5 - i * 1.4;
      canvas.drawPath(
        Path()
          ..moveTo(cx - half, bottom)
          ..lineTo(cx + half, bottom)
          ..lineTo(cx, bottom - 7)
          ..close(),
        paint,
      );
    }
    if (star) {
      final top = size.height - 3 - (tiers - 1) * 4.6 - 8;
      final s = Path();
      for (var i = 0; i < 10; i++) {
        final r = i.isEven ? 3.4 : 1.4;
        final a = -1.5708 + i * 0.6283;
        final pt = Offset(cx + r * math.cos(a), top + r * math.sin(a));
        i == 0 ? s.moveTo(pt.dx, pt.dy) : s.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(s..close(), Paint()..color = const Color(0xFFFFD45E));
    }
  }

  @override
  bool shouldRepaint(_TreePainter old) => old.tiers != tiers || old.color != color || old.star != star;
}

/// A server's details: protocol chips, ping, address, routing, last connection; «Подключиться».
Future<void> showServerDetails(BuildContext context, String subscriptionId, String serverName) =>
    showNSheet<void>(context, (_) => _ServerDetails(subscriptionId: subscriptionId, serverName: serverName));

class _ServerDetails extends ConsumerWidget {
  const _ServerDetails({required this.subscriptionId, required this.serverName});

  final String subscriptionId;
  final String serverName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final sub = ref.watch(subscriptionsProvider).where((s) => s.id == subscriptionId).firstOrNull;
    final server = sub?.servers.where((s) => s.name == serverName).firstOrNull;
    if (sub == null || server == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text('Сервера больше нет в подписке', style: ns(14, FontWeight.w500, p.text2)),
      );
    }
    final settings = ref.watch(settingsProvider);
    final pings = ref.watch(pingsProvider);
    final delay = pings.shown(sub.id, server.name);
    final pinging = pings.running.contains(Pings.key(sub.id, server.name));
    final favorite = settings.isFavorite(sub.id, server.name);
    final last = ref.watch(lastConnectionsProvider).value?[server.name];
    final endpoint = server.endpoint;
    final panelRouting = settings.subscriptionRouting && server.routing != null;
    final country = countryName(server.country);

    Widget row(String title, Widget value, {bool lastRow = false}) => Container(
      constraints: const BoxConstraints(minHeight: 46),
      decoration: BoxDecoration(
        border: lastRow ? null : Border(bottom: BorderSide(color: p.divider)),
      ),
      child: Row(
        children: [
          Text(title, style: ns(14, FontWeight.w500, p.text2)),
          const SizedBox(width: 12),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: value),
          ),
        ],
      ),
    );
    final valueStyle = ns(14, FontWeight.w700, p.text);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (server.isQwdtt)
                Container(
                  width: 42,
                  height: 30,
                  decoration: BoxDecoration(color: p.surfaceHighest, borderRadius: BorderRadius.circular(6)),
                  child: Icon(Icons.phone_rounded, size: 18, color: p.accent),
                )
              else
                FlagBadge(countryCode: server.country, size: 42),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(server.displayName, style: ns(20, FontWeight.w800, p.text)),
                    const SizedBox(height: 2),
                    Text([sub.name, ?country].join(' · '), style: ns(12.5, FontWeight.w500, p.text2)),
                  ],
                ),
              ),
              NIconButton(
                icon: favorite ? Icons.star_rounded : Icons.star_outline_rounded,
                color: favorite ? p.warning : p.text2,
                label: favorite ? 'Убрать из избранного' : 'В избранное',
                onPressed: () => toggleFavorite(ref, sub.id, server.name),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final chip in protocolChips(server))
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: chip == 'Finalmask' ? p.accentA(.16) : p.surfaceHigh,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(chip, style: ns(12.5, FontWeight.w700, chip == 'Finalmask' ? p.accent : p.text)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (!server.isQwdtt)
            row(
              'Пинг',
              delay == null
                  ? Text('не проверен', style: ns(14, FontWeight.w500, p.text2))
                  : delay < 0 || delay > 65000
                  ? Text('нет ответа', style: ns(14, FontWeight.w700, p.danger))
                  : Text('$delay мс', style: nm(14, signalOf(delay).slow ? p.warning : p.accent)),
            )
          else
            row('Пинг', Text('через ВК', style: ns(14, FontWeight.w500, p.text2))),
          row(
            'Адрес',
            Text(
              endpoint == null || server.isQwdtt
                  ? (server.isQwdtt ? 'звонки ВК' : 'скрыт панелью')
                  : '${endpoint.host}:${endpoint.port}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: endpoint == null || server.isQwdtt ? valueStyle : nm(13, p.text),
            ),
          ),
          row(
            'Маршрутизация',
            Text(
              panelRouting ? 'из подписки' : (settings.routing == RoutingMode.bypassRu ? 'Обход RU' : 'всё через VPN'),
              style: valueStyle,
            ),
            lastRow: last == null,
          ),
          if (last != null)
            row('Последнее подключение', Text(lastConnectionLabel(last), style: valueStyle), lastRow: true),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: NPrimaryButton(
                  label: 'Подключиться',
                  onPressed: () async {
                    Navigator.of(context).pop();
                    if (ref.read(activeSubscriptionProvider)?.id != sub.id) {
                      await ref.read(settingsProvider.notifier).change((s) => s.copyWith(activeSubscription: sub.id));
                    }
                    await ref.read(settingsProvider.notifier).selectServer(sub.id, server.name);
                    await ref.read(connectionProvider.notifier).connect();
                  },
                ),
              ),
              if (!server.isQwdtt) ...[
                const SizedBox(width: 10),
                SizedBox(
                  width: 52,
                  height: 52,
                  child: Material(
                    color: p.surfaceHigh,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: pinging
                          ? null
                          : () => ref.read(pingsProvider.notifier).pingAll(sub.copyWith(servers: [server])),
                      child: Center(
                        child: pinging
                            ? SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
                              )
                            : Icon(Icons.bolt_rounded, color: p.text, semanticLabel: 'Проверить пинг'),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// «VLESS», «Reality», «TCP · Vision», «Finalmask»: what the outbound's settings say.
List<String> protocolChips(Server s) {
  if (s.isQwdtt) return const ['qWDTT', 'WireGuard', 'звонки ВК'];
  final proxy = s.proxy;
  final protocol = protocolLabel('${proxy['protocol'] ?? ''}').split(' ').first;
  final stream = proxy['streamSettings'] is Map ? proxy['streamSettings'] as Map : const {};
  final chips = <String>[if (protocol.isNotEmpty) protocol];
  final security = '${stream['security'] ?? ''}';
  if (security == 'reality') chips.add('Reality');
  if (security == 'tls') chips.add('TLS');
  final network = '${stream['network'] ?? 'tcp'}'.toLowerCase();
  final transport = switch (network) {
    'raw' || 'tcp' => 'TCP',
    'xhttp' || 'splithttp' => 'XHTTP',
    'ws' => 'WS',
    'grpc' => 'gRPC',
    'httpupgrade' => 'HTTPUpgrade',
    'h2' || 'http' => 'H2',
    'kcp' || 'mkcp' => 'mKCP',
    'quic' => 'QUIC',
    'hysteria' => 'QUIC',
    _ => network.toUpperCase(),
  };
  final settings = proxy['settings'] is Map ? proxy['settings'] as Map : const {};
  String? flow;
  for (final list in [settings['vnext'], settings['servers']]) {
    if (list is List && list.isNotEmpty && list.first is Map) {
      final users = (list.first as Map)['users'];
      final f = users is List && users.isNotEmpty && users.first is Map
          ? (users.first as Map)['flow']
          : (list.first as Map)['flow'];
      if (f is String && f.contains('vision')) flow = 'Vision';
    }
  }
  if (protocol != 'Hysteria2' && protocol != 'WireGuard') chips.add(flow == null ? transport : '$transport · $flow');
  if (stream['finalmask'] != null || stream['finalMask'] != null || proxy['finalmask'] != null) chips.add('Finalmask');
  return chips;
}
