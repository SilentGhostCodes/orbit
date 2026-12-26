import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:orbit/state/providers.dart';
import 'package:orbit/theme/orbit_theme.dart';
import 'package:orbit/ui/home_page.dart';
import 'package:orbit/ui/servers_page.dart';
import 'package:orbit/ui/settings_page.dart';

final tabProvider = NotifierProvider<TabNotifier, int>(TabNotifier.new);

class TabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void go(int index) => state = index;
}

/// The three tabs: Главная, Серверы, Настройки.
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  static const _tabs = [
    (icon: Icons.shield_outlined, selected: Icons.shield_rounded, label: 'Главная'),
    (icon: Icons.language_rounded, selected: Icons.language_rounded, label: 'Серверы'),
    (icon: Icons.tune_rounded, selected: Icons.tune_rounded, label: 'Настройки'),
  ];

  // Links, auto-connect and subscription updates on opening live in AppHost, for every interface.

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(tabProvider);
    final hasSubscriptions = ref.watch(subscriptionsProvider).isNotEmpty;
    // the first run screen has no tabs
    final showNav = hasSubscriptions || index != 0;

    return PopScope(
      canPop: index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(tabProvider.notifier).go(0);
      },
      child: Scaffold(
        body: IndexedStack(
          index: index,
          children: [
            // a hidden tab's animations (the connect button's orbit) stop instead of drawing unseen
            for (final (i, page) in const [HomePage(), ServersPage(), SettingsPage()].indexed)
              TickerMode(enabled: i == index, child: page),
          ],
        ),
        bottomNavigationBar: showNav
            ? _NavBar(
                tabs: _tabs,
                index: index,
                onTap: (i) {
                  if (i == index) return;
                  HapticFeedback.selectionClick();
                  ref.read(tabProvider.notifier).go(i);
                },
              )
            : null,
      ),
    );
  }
}

/// The tab bar: a pill slides under the tab you go to, and its icon and label fade into the
/// selected colours, instead of jumping.
class _NavBar extends StatelessWidget {
  const _NavBar({required this.tabs, required this.index, required this.onTap});

  final List<({IconData icon, IconData selected, String label})> tabs;
  final int index;
  final ValueChanged<int> onTap;

  static const _duration = Duration(milliseconds: 320);
  static const _curve = Curves.easeOutCubic;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: OrbitColors.background,
    child: SafeArea(
      top: false,
      child: SizedBox(
        height: 64,
        child: Stack(
          children: [
            // the pill: one tab wide, sliding to the selected one
            AnimatedAlign(
              duration: _duration,
              curve: _curve,
              alignment: Alignment(tabs.length == 1 ? 0 : -1 + 2 * index / (tabs.length - 1), 0),
              child: FractionallySizedBox(
                widthFactor: 1 / tabs.length,
                child: Center(
                  child: Container(
                    width: 72,
                    height: 50,
                    decoration: BoxDecoration(
                      color: OrbitColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final (i, tab) in tabs.indexed)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(i),
                      child: TweenAnimationBuilder<double>(
                        duration: _duration,
                        curve: _curve,
                        tween: Tween(end: i == index ? 1 : 0),
                        builder: (context, t, _) {
                          final color = Color.lerp(OrbitColors.textSecondary, OrbitColors.textPrimary, t)!;
                          return Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(t > .5 ? tab.selected : tab.icon, size: 21, color: color),
                              const SizedBox(height: 4),
                              Text(
                                tab.label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.lerp(FontWeight.w500, FontWeight.w700, t),
                                  color: color,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
