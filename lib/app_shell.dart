import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/ui/app_toast.dart';
import 'desktop/desk_shell.dart';
import 'desktop/desk_tokens.dart';
import 'desktop/windows_window.dart';
import 'features/explore/explore_page.dart';
import 'features/me/me_page.dart';
import 'features/media/media_player_widgets.dart';
import 'features/new/new_page.dart';
import 'features/set/set_page.dart';
import 'providers/radar_providers.dart';
import 'providers/shell_providers.dart';
import 'widgets/glass_bottom_nav.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  DateTime? _lastBackAt;
  final Set<AppTab> _visitedTabs = {AppTab.news};
  final Map<AppTab, bool> _scrolledTabs = {};

  Widget _pageFor(AppTab tab) => switch (tab) {
    AppTab.news => const NewPage(),
    AppTab.explore => const ExplorePage(),
    AppTab.me => const MePage(),
    AppTab.set => const SetPage(),
  };

  void _onPopInvoked(bool didPop, dynamic result) {
    if (didPop) return;
    final tab = ref.read(tabIndexProvider);
    if (tab != 0) {
      ref.read(tabIndexProvider.notifier).setTab(0);
      return;
    }
    final now = DateTime.now();
    final last = _lastBackAt;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackAt = now;
    showAppToast('再按一次退出', context: context);
  }

  @override
  Widget build(BuildContext context) {
    if (WindowsWindow.isDesktopWindows) {
      return const DeskShell();
    }
    final tabIndex = ref.watch(tabIndexProvider);
    final showExplore = ref.watch(showExploreTabProvider);
    final tabs = visibleAppTabs(showExplore);
    final safeIndex = tabIndex.clamp(0, tabs.length - 1);
    final current = tabs[safeIndex];
    _visitedTabs.add(current);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final canvas = Theme.of(context).scaffoldBackgroundColor;
    final currentScrolled = _scrolledTabs[current] ?? false;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _onPopInvoked,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          extendBody: true,
          body: Stack(
            children: [
              Positioned.fill(
                child: Stack(
                  children: [
                    for (final tab in _visitedTabs)
                      _AndroidTabSlot(
                        key: ValueKey<AppTab>(tab),
                        active: tab == current,
                        onScrolledChanged: (scrolled) {
                          if (_scrolledTabs[tab] != scrolled) {
                            setState(() => _scrolledTabs[tab] = scrolled);
                          }
                        },
                        child: _pageFor(tab),
                      ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: top + 34,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: currentScrolled ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOut,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0.0, 0.45, 1.0],
                          colors: [
                            canvas,
                            canvas.withValues(alpha: 0.86),
                            canvas.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: GlassBottomNav(
                  index: safeIndex,
                  showExplore: showExplore,
                  onChanged: (i) =>
                      ref.read(tabIndexProvider.notifier).setTab(i),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 66 + bottom,
                child: const MiniMediaPlayer(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AndroidTabSlot extends StatelessWidget {
  const _AndroidTabSlot({
    super.key,
    required this.active,
    required this.onScrolledChanged,
    required this.child,
  });

  final bool active;
  final ValueChanged<bool> onScrolledChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !active,
      child: AnimatedSlide(
        offset: active ? Offset.zero : const Offset(0, 0.016),
        duration: Duration(milliseconds: active ? 420 : 180),
        curve: DeskTokens.paperEase,
        child: AnimatedOpacity(
          opacity: active ? 1.0 : 0.0,
          duration: Duration(milliseconds: active ? 320 : 160),
          curve: Curves.easeOut,
          child: TickerMode(
            enabled: active,
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
                  onScrolledChanged(n.metrics.pixels > 12);
                }
                return false;
              },
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
