import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/core/native.dart';
import 'package:orbit/data/qwdtt.dart';
import 'package:orbit/data/settings.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/ui/next/kit.dart';
import 'package:orbit/ui/next/palette.dart';
import 'package:orbit/util/format.dart';

/// Настройки → qWDTT in the new interface: the same settings as the classic QwdttPage.

const _workerChoices = [0, 4, 8, 16, 24, 32];

String _workersLabel(int n) => '$n ${plural(n, 'поток', 'потока', 'потоков')}';

class NQwdttPage extends ConsumerWidget {
  const NQwdttPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.np;
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final profiles = [
      for (final sub in ref.watch(subscriptionsProvider))
        for (final server in sub.servers)
          if (server.isQwdtt) (sub: sub, server: server),
    ];
    final captcha = QwdttCaptcha.byId(s.qwdttCaptcha);
    final signedIn = ref.watch(vkAccountProvider).value ?? false;

    Future<void> account(bool on) async {
      if (on == s.qwdttVkAccount) return;
      await notifier.change((s) => s.copyWith(qwdttVkAccount: on), reconnect: true);
      if (on && !(ref.read(vkAccountProvider).value ?? false)) await Native.vkLogin();
    }

    Future<void> logout() async {
      final out = await showNDialog<bool>(
        context,
        title: 'Выйти из ВК?',
        text: 'qWDTT в режиме аккаунта не подключится, пока не войдёте снова.',
        actions: const [(label: 'Отмена', value: false, danger: false), (label: 'Выйти', value: true, danger: true)],
      );
      if (out != true) return;
      await Native.vkLogout();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      ref.invalidate(vkAccountProvider);
    }

    return NPage(
      title: 'qWDTT',
      children: [
        const NNote('WireGuard через звонки ВК — для мобильного интернета с белыми списками.'),
        const SizedBox(height: 18),
        const NGroupTitle('Вход в ВК'),
        NCard(
          cap: true,
          seed: 21,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Откуда брать доступ к звонкам', style: ns(12, FontWeight.w500, p.text2)),
              const SizedBox(height: 10),
              _Segmented(
                options: const ['Анонимно', 'Мой аккаунт'],
                selected: s.qwdttVkAccount ? 1 : 0,
                onChanged: (i) => account(i == 1),
              ),
              if (s.qwdttVkAccount) ...[
                const SizedBox(height: 10),
                Material(
                  color: signedIn ? p.accentA(.12) : p.surfaceHigh,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: signedIn ? logout : () => Native.vkLogin(),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                      child: Row(
                        children: [
                          Icon(
                            signedIn ? Icons.verified_user_outlined : Icons.login_rounded,
                            size: 22,
                            color: signedIn ? p.accent : p.text,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  signedIn ? 'Аккаунт ВК подключён' : 'Войти в ВК',
                                  style: ns(14.5, FontWeight.w700, p.text),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  signedIn ? 'Нажмите, чтобы выйти' : 'Без входа qWDTT не подключится в этом режиме',
                                  style: ns(12, FontWeight.w500, p.text2),
                                ),
                              ],
                            ),
                          ),
                          if (!signedIn) ...[
                            Text('Войти', style: ns(13.5, FontWeight.w700, p.accent)),
                            Icon(Icons.chevron_right_rounded, color: p.accent),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        NGroup(
          title: 'Подключение',
          children: [
            NRow(
              title: 'Потоки',
              subtitle: s.qwdttVkAccount ? 'С аккаунтом ВК — не больше 4 на звонок' : 'Больше — быстрее, но чаще капча',
              value: s.qwdttWorkers == 0 ? 'Из профиля' : '${s.qwdttWorkers}',
              onTap: () => push<void>(context, const _StreamsPage()),
            ),
            NRow(
              title: 'Капча',
              subtitle: captcha.hint,
              value: captcha.label,
              onTap: () => push<void>(context, const _CaptchaPage()),
            ),
            NRow(
              title: 'DNS для ВК',
              subtitle: 'Через него qWDTT находит серверы звонков',
              value: QwdttDns.byId(s.qwdttDns).label,
              last: true,
              onTap: () => push<void>(context, const _DnsPage()),
            ),
          ],
        ),
        if (profiles.isEmpty) ...[
          const SizedBox(height: 18),
          const NGroupTitle('Хеши звонков'),
          NCard(
            padding: const EdgeInsets.all(14),
            child: Text(
              'Профилей qWDTT пока нет: добавьте ссылку qwdtt:// или wdtt:// через «Новая подписка».',
              style: ns(13, FontWeight.w500, p.text2, height: 1.45),
            ),
          ),
        ] else
          NGroup(
            title: 'Хеши звонков',
            children: [
              for (final (i, e) in profiles.indexed)
                NRow(
                  title: e.server.displayName,
                  subtitle: () {
                    final calls = QwdttProfile.of(e.server)?.hashes.length ?? 0;
                    return '${e.sub.name} · $calls ${plural(calls, 'звонок', 'звонка', 'звонков')}';
                  }(),
                  last: i == profiles.length - 1,
                  onTap: () =>
                      push<void>(context, NQwdttProfilePage(subscriptionId: e.sub.id, serverName: e.server.name)),
                ),
            ],
          ),
        const SizedBox(height: 18),
        NOutlineButton(
          label: 'Как получить хеш звонка',
          icon: Icons.help_outline_rounded,
          onPressed: () => showNHashHelp(context),
        ),
      ],
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.options, required this.selected, required this.onChanged});

  final List<String> options;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: p.surfaceHigh, borderRadius: BorderRadius.circular(13)),
      child: Row(
        children: [
          for (final (i, label) in options.indexed)
            Expanded(
              child: Semantics(
                selected: i == selected,
                button: true,
                child: GestureDetector(
                  onTap: () => onChanged(i),
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: motion(context, const Duration(milliseconds: 200)),
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == selected ? p.accent : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      label,
                      style: ns(
                        13.5,
                        i == selected ? FontWeight.w700 : FontWeight.w500,
                        i == selected ? p.onAccent : p.text2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StreamsPage extends ConsumerWidget {
  const _StreamsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(settingsProvider.select((s) => s.qwdttWorkers));
    return NPage(
      title: 'Потоки',
      children: [
        NCard(
          cap: true,
          seed: 22,
          child: Column(
            children: [
              for (final (i, n) in _workerChoices.indexed)
                NRadioRow(
                  title: n == 0 ? 'Из профиля' : _workersLabel(n),
                  subtitle: n == 0 ? 'Сколько указано в ссылке qWDTT' : null,
                  selected: current == n,
                  last: i == _workerChoices.length - 1,
                  onTap: () =>
                      ref.read(settingsProvider.notifier).change((s) => s.copyWith(qwdttWorkers: n), reconnect: true),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const NNote('Больше — быстрее, но чаще капча. С аккаунтом ВК — не больше 4 на звонок.'),
      ],
    );
  }
}

class _CaptchaPage extends ConsumerWidget {
  const _CaptchaPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = QwdttCaptcha.byId(ref.watch(settingsProvider.select((s) => s.qwdttCaptcha)));
    return NPage(
      title: 'Капча ВК',
      children: [
        NCard(
          cap: true,
          seed: 23,
          child: Column(
            children: [
              for (final (i, c) in QwdttCaptcha.values.indexed)
                NRadioRow(
                  title: c.label,
                  subtitle: c.hint,
                  selected: current == c,
                  last: i == QwdttCaptcha.values.length - 1,
                  onTap: () => ref
                      .read(settingsProvider.notifier)
                      .change((s) => s.copyWith(qwdttCaptcha: c.id), reconnect: true),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DnsPage extends ConsumerWidget {
  const _DnsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = QwdttDns.byId(ref.watch(settingsProvider.select((s) => s.qwdttDns)));
    return NPage(
      title: 'DNS для ВК',
      children: [
        NCard(
          cap: true,
          seed: 24,
          child: Column(
            children: [
              for (final (i, d) in QwdttDns.values.indexed)
                NRadioRow(
                  title: d.label,
                  subtitle: d == QwdttDns.yandex ? 'Работает при белых списках' : 'Обычный DNS',
                  selected: current == d,
                  last: i == QwdttDns.values.length - 1,
                  onTap: () =>
                      ref.read(settingsProvider.notifier).change((s) => s.copyWith(qwdttDns: d.id), reconnect: true),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const NNote('Через него qWDTT находит серверы звонков.'),
      ],
    );
  }
}

/// A qWDTT profile: name, call hashes and streams, saved into its subscription.
class NQwdttProfilePage extends ConsumerStatefulWidget {
  const NQwdttProfilePage({super.key, required this.subscriptionId, required this.serverName});

  final String subscriptionId;
  final String serverName;

  @override
  ConsumerState<NQwdttProfilePage> createState() => _NQwdttProfilePageState();
}

class _NQwdttProfilePageState extends ConsumerState<NQwdttProfilePage> {
  late final TextEditingController _name;
  final _hashes = <TextEditingController>[];
  late int _workers;
  String? _error;
  bool _saving = false;
  QwdttProfile? _original;
  bool _fromUrl = false;

  @override
  void initState() {
    super.initState();
    final sub = ref.read(subscriptionsProvider).where((s) => s.id == widget.subscriptionId).firstOrNull;
    final server = sub?.servers.where((s) => s.name == widget.serverName).firstOrNull;
    _original = server == null ? null : QwdttProfile.of(server);
    _fromUrl = sub?.url != null;
    _name = TextEditingController(text: _original?.name ?? widget.serverName);
    for (final h in _original?.hashes ?? const <String>[]) {
      _hashes.add(TextEditingController(text: h));
    }
    if (_hashes.isEmpty) _hashes.add(TextEditingController());
    _workers = _original?.workers ?? QwdttProfile.defaultWorkers;
  }

  @override
  void dispose() {
    _name.dispose();
    for (final c in _hashes) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final original = _original;
    if (original == null || _saving) return;
    final QwdttProfile edited;
    try {
      edited = Qwdtt.validated(
        QwdttProfile(
          name: _name.text.trim().isEmpty ? original.name : _name.text.trim(),
          peer: original.peer,
          hashes: [for (final c in _hashes) c.text],
          password: original.password,
          workers: _workers,
          port: original.port,
        ),
      );
    } on QwdttException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    final sub = ref.read(subscriptionsProvider).where((s) => s.id == widget.subscriptionId).firstOrNull;
    if (sub == null) return;
    if (edited.name != widget.serverName && sub.servers.any((s) => s.name == edited.name)) {
      setState(() => _error = 'В подписке уже есть сервер «${edited.name}»');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(subscriptionsProvider.notifier)
          .updateServer(widget.subscriptionId, widget.serverName, edited.toServer());
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = 'Не сохранилось: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _pickWorkers() {
    final options = {4, 8, 12, 16, 18, 24, 32, _workers}.toList()..sort();
    showNSheet<void>(
      context,
      (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Потоков в профиле', style: ns(18, FontWeight.w700, context.np.text)),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: NCard(
                color: context.np.background,
                child: Column(
                  children: [
                    for (final (i, n) in options.indexed)
                      NRadioRow(
                        title: _workersLabel(n),
                        selected: n == _workers,
                        last: i == options.length - 1,
                        onTap: () {
                          setState(() => _workers = n);
                          Navigator.of(context).pop();
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final original = _original;
    if (original == null) {
      return NPage(
        title: 'Профиль qWDTT',
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Text('Профиль не найден', textAlign: TextAlign.center, style: ns(14, FontWeight.w500, p.text2)),
          ),
        ],
      );
    }
    final globalWorkers = ref.watch(settingsProvider.select((s) => s.qwdttWorkers)) > 0;
    return NPage(
      title: 'Профиль qWDTT',
      children: [
        if (_fromUrl) ...[
          NNotice(
            text: 'Профиль из подписки: при её обновлении правки заменятся тем, что пришлёт сервер.',
            color: p.warning,
            icon: Icons.sync_problem_rounded,
          ),
          const SizedBox(height: 18),
        ],
        const NGroupTitle('Название'),
        NField(controller: _name, hint: original.name, onChanged: (_) => setState(() => _error = null)),
        const SizedBox(height: 14),
        NCard(
          cap: true,
          seed: 25,
          child: NRow(
            title: 'Сервер',
            valueWidget: Text(original.peer, style: nm(13, p.text2)),
            last: true,
          ),
        ),
        const SizedBox(height: 18),
        const NGroupTitle('Хеши звонков'),
        NNote('До ${QwdttProfile.maxHashes}. Хеш или вся ссылка vk.com/call/join/… — Orbit возьмёт хеш сам.'),
        const SizedBox(height: 10),
        for (final (i, c) in _hashes.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: NField(
                    controller: c,
                    hint: 'Хеш звонка ${i + 1}',
                    mono: true,
                    onChanged: (_) => setState(() => _error = null),
                  ),
                ),
                NIconButton(
                  icon: Icons.content_paste_rounded,
                  size: 20,
                  color: p.text2,
                  label: 'Вставить',
                  onPressed: () async {
                    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
                    if (text != null && text.isNotEmpty) setState(() => c.text = text);
                  },
                ),
                if (_hashes.length > 1)
                  NIconButton(
                    icon: Icons.close_rounded,
                    size: 20,
                    color: p.text2,
                    label: 'Убрать',
                    onPressed: () {
                      final removed = _hashes.removeAt(i);
                      setState(() => _error = null);
                      WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
                    },
                  ),
              ],
            ),
          ),
        if (_hashes.length < QwdttProfile.maxHashes)
          Align(
            alignment: Alignment.centerLeft,
            child: NTonalButton(
              label: 'Добавить звонок',
              icon: Icons.add_rounded,
              iconColor: p.accent,
              onPressed: () => setState(() => _hashes.add(TextEditingController())),
            ),
          ),
        NGroup(
          children: [
            NRow(
              title: 'Потоков в профиле',
              subtitle: globalWorkers ? 'Сейчас действует число из настроек qWDTT' : 'Больше — быстрее, но чаще капча',
              value: '$_workers',
              last: true,
              onTap: _pickWorkers,
            ),
          ],
        ),
        if (_error != null) ...[const SizedBox(height: 12), NNote(_error!, color: p.danger)],
        const SizedBox(height: 20),
        NPrimaryButton(label: 'Сохранить', loading: _saving, onPressed: _save),
        const SizedBox(height: 10),
        NOutlineButton(
          label: 'Как получить хеш звонка',
          icon: Icons.help_outline_rounded,
          onPressed: () => showNHashHelp(context),
        ),
      ],
    );
  }
}

Future<void> showNHashHelp(BuildContext context) => showNSheet<void>(context, (context) {
  final p = context.np;
  return SingleChildScrollView(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Как получить хеш звонка', style: ns(18, FontWeight.w700, p.text)),
        const SizedBox(height: 16),
        for (final (i, step) in const [
          'Откройте ВКонтакте (приложение или vk.com) и создайте звонок: «Звонки» → «Создать звонок».',
          'Скопируйте ссылку на звонок — она выглядит как vk.com/call/join/…',
          'Вставьте её целиком в поле хеша: Orbit сам возьмёт часть после join/.',
          'Выходите из звонка кнопкой «Выйти», а не «Завершить для всех» — иначе ссылка перестанет работать.',
          'Лучше 2–4 звонка в профиле: если ВК закроет один, qWDTT возьмёт другой.',
        ].indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: p.accentA(.16), shape: BoxShape.circle),
                  child: Text('${i + 1}', style: ns(12.5, FontWeight.w700, p.accent)),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(step, style: ns(14, FontWeight.w500, p.text, height: 1.45))),
              ],
            ),
          ),
      ],
    ),
  );
});
