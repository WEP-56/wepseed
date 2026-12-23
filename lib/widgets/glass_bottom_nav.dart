import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../core/utils/monogram.dart';
import '../data/models/models.dart';
import '../desktop/desk_tokens.dart';
import '../providers/settings_provider.dart';
import '../providers/shell_providers.dart';
import 'liquid_glass.dart';

class GlassBottomNav extends ConsumerStatefulWidget {
  const GlassBottomNav({
    super.key,
    required this.index,
    required this.onChanged,
    this.showExplore = true,
  });

  final int index;
  final ValueChanged<int> onChanged;
  final bool showExplore;

  @override
  ConsumerState<GlassBottomNav> createState() => _GlassBottomNavState();
}

class _GlassBottomNavState extends ConsumerState<GlassBottomNav> {
  static const _dropCurve = Cubic(0.3, 0.9, 0.3, 1.0);

  late int _lastIndex;
  bool _forward = true;

  @override
  void initState() {
    super.initState();
    _lastIndex = widget.index;
  }

  @override
  void didUpdateWidget(covariant GlassBottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _forward = widget.index > _lastIndex;
      _lastIndex = widget.index;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user =
        ref.watch(userProfileProvider).value ??
        const UserProfile(displayName: '旅人');
    final bottom = MediaQuery.paddingOf(context).bottom;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = DeskTokens.of(context);
    final tabs = visibleAppTabs(widget.showExplore);
    final safeIndex = widget.index.clamp(0, tabs.length - 1);

    // Horizontal inset shrinks slightly when 4 tabs are visible.
    final hInset = tabs.length >= 4 ? 48.0 : 72.0;
    final leftMs = _forward ? 500 : 280;
    final rightMs = _forward ? 280 : 500;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        hInset,
        0,
        hInset,
        bottom > 0 ? bottom + 4 : 12,
      ),
      child: LiquidGlass(
        borderRadius: 28,
        blur: 30,
        opacity: isDark ? 0.12 : 0.68,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final count = tabs.length;
                final slotWidth = constraints.maxWidth / count;
                final dropLeft = safeIndex * slotWidth + 2;
                final dropRight = (count - 1 - safeIndex) * slotWidth + 2;

                return Stack(
                  alignment: Alignment.center,
                  children: [
                    // Flowing liquid water-drop indicator: leading edge arrives
                    // first while trailing edge follows with organic stretch.
                    Positioned.fill(
                      child: _FlowingNavDrop(
                        left: dropLeft,
                        right: dropRight,
                        leftDuration: Duration(milliseconds: leftMs),
                        rightDuration: Duration(milliseconds: rightMs),
                        curve: _dropCurve,
                        tokens: tokens,
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < count; i++)
                          Expanded(
                            child: _itemForTab(
                              tab: tabs[i],
                              selected: safeIndex == i,
                              user: user,
                              onTap: () => _tap(i),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _itemForTab({
    required AppTab tab,
    required bool selected,
    required UserProfile user,
    required VoidCallback onTap,
  }) {
    return switch (tab) {
      AppTab.news => _NavIcon(
        selected: selected,
        icon: Icons.search_rounded,
        onTap: onTap,
      ),
      AppTab.explore => _NavIcon(
        selected: selected,
        // Clean outline mountain — matches WEPSEED minimal chrome (no filled glow).
        icon: Icons.terrain_outlined,
        activeIcon: Icons.terrain_rounded,
        onTap: onTap,
      ),
      AppTab.me => _NavIcon(
        selected: selected,
        onTap: onTap,
        child: MonogramAvatar(
          label: user.displayName,
          size: 22,
          filled: selected,
        ),
      ),
      AppTab.set => _NavIcon(
        selected: selected,
        icon: Icons.settings_outlined,
        activeIcon: Icons.settings_rounded,
        onTap: onTap,
      ),
    };
  }

  void _tap(int i) {
    HapticFeedback.selectionClick();
    widget.onChanged(i);
  }
}

class _FlowingNavDrop extends StatelessWidget {
  const _FlowingNavDrop({
    required this.left,
    required this.right,
    required this.leftDuration,
    required this.rightDuration,
    required this.curve,
    required this.tokens,
  });

  final double left;
  final double right;
  final Duration leftDuration;
  final Duration rightDuration;
  final Curve curve;
  final DeskTokens tokens;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: left),
      duration: leftDuration,
      curve: curve,
      builder: (context, curLeft, _) {
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: right),
          duration: rightDuration,
          curve: curve,
          builder: (context, curRight, _) {
            return Stack(
              children: [
                Positioned(
                  left: curLeft,
                  right: curRight,
                  top: 5,
                  bottom: 5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.drop,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: tokens.glassEdge.withValues(alpha: 0.45),
                        width: 0.5,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _NavIcon extends StatefulWidget {
  const _NavIcon({
    required this.selected,
    required this.onTap,
    this.icon,
    this.activeIcon,
    this.child,
  });

  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? activeIcon;
  final Widget? child;

  @override
  State<_NavIcon> createState() => _NavIconState();
}

class _NavIconState extends State<_NavIcon> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = widget.selected
        ? (isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight)
        : (isDark ? AppColors.textTertiaryDark : AppColors.textTertiaryLight);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: SizedBox(
        height: 48,
        child: Center(
          child: AnimatedScale(
            scale: _pressed ? 0.88 : (widget.selected ? 1.03 : 1.0),
            duration: const Duration(milliseconds: 180),
            curve: DeskTokens.paperEase,
            child:
                widget.child ??
                Icon(
                  widget.selected
                      ? (widget.activeIcon ?? widget.icon)
                      : widget.icon,
                  size: 22,
                  color: color,
                ),
          ),
        ),
      ),
    );
  }
}
