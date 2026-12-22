import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/models.dart';
import '../providers/settings_provider.dart';
import '../providers/shell_providers.dart';
import '../widgets/glass_bottom_nav.dart';
import '../widgets/liquid_glass.dart';
import 'desk_tokens.dart';
import 'windows_window.dart';

/// Top-right quiet window controls: half-moon theme switch + minimize / maximize / close.
/// Nearly invisible at rest; develops smoothly as the pointer approaches the top edge.
class DeskWindowControls extends ConsumerWidget {
  const DeskWindowControls({
    super.key,
    required this.proximity,
    required this.narrow,
    required this.hush,
  });

  /// 0.0 (pointer far from top) .. 1.0 (pointer near top edge).
  final double proximity;
  final bool narrow;
  final bool hush;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DeskTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final opacity = hush
        ? 0.0
        : (tokens.faint + (1.0 - tokens.faint) * proximity).clamp(0.0, 1.0);

    Future<void> toggleTheme() async {
      final current = ref.read(settingsProvider).value ?? const AppSettings();
      final nextMode = isDark ? ThemeMode.light : ThemeMode.dark;
      await ref
          .read(settingsControllerProvider)
          .updateSettings(current.copyWith(themeMode: nextMode));
    }

    Widget row = ValueListenableBuilder<bool>(
      valueListenable: WindowsWindow.instance.isMaximized,
      builder: (context, maximized, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ControlButton(
              tooltip: isDark ? '切换到浅色' : '切换到深色',
              onTap: toggleTheme,
              iconBuilder: (color) => TweenAnimationBuilder<double>(
                tween: Tween<double>(end: isDark ? math.pi : 0.0),
                duration: const Duration(milliseconds: 520),
                curve: DeskTokens.paperEase,
                builder: (context, angle, child) =>
                    Transform.rotate(angle: angle, child: child),
                child: CustomPaint(
                  size: const Size(10, 10),
                  painter: _HalfMoonPainter(color: color),
                ),
              ),
            ),
            const SizedBox(width: 6),
            _ControlButton(
              tooltip: '最小化',
              onTap: WindowsWindow.instance.minimize,
              iconBuilder: (color) => CustomPaint(
                size: const Size(10, 10),
                painter: _CaptionIconPainter(
                  _CaptionGlyph.minimize,
                  color: color,
                ),
              ),
            ),
            _ControlButton(
              tooltip: maximized ? '还原' : '最大化',
              onTap: WindowsWindow.instance.toggleMaximize,
              iconBuilder: (color) => CustomPaint(
                size: const Size(10, 10),
                painter: _CaptionIconPainter(
                  maximized ? _CaptionGlyph.restore : _CaptionGlyph.maximize,
                  color: color,
                ),
              ),
            ),
            _ControlButton(
              tooltip: '关闭',
              onTap: WindowsWindow.instance.close,
              iconBuilder: (color) => CustomPaint(
                size: const Size(10, 10),
                painter: _CaptionIconPainter(_CaptionGlyph.close, color: color),
              ),
            ),
          ],
        );
      },
    );

    if (narrow) {
      row = Padding(
        padding: const EdgeInsets.only(top: 2, right: 3),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: ColoredBox(
              color: tokens.paper.withValues(alpha: 0.8),
              child: row,
            ),
          ),
        ),
      );
    }

    return AnimatedOpacity(
      opacity: opacity,
      duration: Duration(milliseconds: hush ? 1800 : 320),
      curve: Curves.easeOut,
      child: row,
    );
  }
}

class _ControlButton extends StatefulWidget {
  const _ControlButton({
    required this.tooltip,
    required this.onTap,
    required this.iconBuilder,
  });

  final String tooltip;
  final VoidCallback onTap;
  final Widget Function(Color color) iconBuilder;

  @override
  State<_ControlButton> createState() => _ControlButtonState();
}

class _ControlButtonState extends State<_ControlButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DeskTokens.of(context);
    final iconColor = _hovered ? tokens.ink : tokens.ink2;
    final pillAlpha = _pressed ? 0.14 : (_hovered ? 0.08 : 0.0);

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 700),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: SizedBox(
            width: 38,
            height: 24,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedOpacity(
                  opacity: pillAlpha > 0 ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  child: AnimatedScale(
                    scale: _hovered ? 1.0 : 0.86,
                    duration: const Duration(milliseconds: 320),
                    curve: DeskTokens.paperEase,
                    child: Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.ink.withValues(
                          alpha: _pressed ? 0.14 : 0.08,
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                  ),
                ),
                widget.iconBuilder(iconColor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HalfMoonPainter extends CustomPainter {
  const _HalfMoonPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const radius = 4.25;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, radius, stroke);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi,
      true,
      fill,
    );
  }

  @override
  bool shouldRepaint(covariant _HalfMoonPainter oldDelegate) =>
      oldDelegate.color != color;
}

enum _CaptionGlyph { minimize, maximize, restore, close }

class _CaptionIconPainter extends CustomPainter {
  const _CaptionIconPainter(this.glyph, {this.color = Colors.white});
  final _CaptionGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (glyph) {
      case _CaptionGlyph.minimize:
        canvas.drawLine(const Offset(0.5, 5.5), const Offset(9.5, 5.5), stroke);
      case _CaptionGlyph.maximize:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(0.5, 0.5, 9.0, 9.0),
            const Radius.circular(1.6),
          ),
          stroke,
        );
      case _CaptionGlyph.restore:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(0.5, 2.5, 7.0, 7.0),
            const Radius.circular(1.4),
          ),
          stroke,
        );
        final back = Path()
          ..moveTo(2.5, 2.4)
          ..lineTo(2.5, 2.0)
          ..arcToPoint(
            const Offset(4.0, 0.5),
            radius: const Radius.circular(1.5),
          )
          ..lineTo(8.0, 0.5)
          ..arcToPoint(
            const Offset(9.5, 2.0),
            radius: const Radius.circular(1.5),
          )
          ..lineTo(9.5, 6.0)
          ..arcToPoint(
            const Offset(8.0, 7.5),
            radius: const Radius.circular(1.5),
          )
          ..lineTo(7.6, 7.5);
        canvas.drawPath(back, stroke);
      case _CaptionGlyph.close:
        canvas.drawLine(const Offset(0.9, 0.9), const Offset(9.1, 9.1), stroke);
        canvas.drawLine(const Offset(9.1, 0.9), const Offset(0.9, 9.1), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _CaptionIconPainter oldDelegate) =>
      oldDelegate.glyph != glyph || oldDelegate.color != color;
}

/// Floating liquid-glass bottom dock.
/// Wide window: crisp text tabs with a flowing water-drop indicator.
/// Narrow window: falls back directly to Android's [GlassBottomNav].
class DeskDock extends StatefulWidget {
  const DeskDock({
    super.key,
    required this.index,
    required this.showExplore,
    required this.narrow,
    required this.hidden,
    required this.hush,
    required this.onChanged,
  });

  final int index;
  final bool showExplore;
  final bool narrow;
  final bool hidden;
  final bool hush;
  final ValueChanged<int> onChanged;

  @override
  State<DeskDock> createState() => _DeskDockState();
}

class _DeskDockState extends State<DeskDock> {
  static String _labelFor(AppTab tab) => switch (tab) {
    AppTab.news => 'New',
    AppTab.explore => 'Explore',
    AppTab.me => 'ME',
    AppTab.set => 'Set',
  };

  final Map<AppTab, GlobalKey> _itemKeys = {
    for (final t in AppTab.values) t: GlobalKey(),
  };
  final GlobalKey _rowKey = GlobalKey();

  double? _dropLeft;
  double? _dropRight;
  bool _forward = true;
  int _lastIndex = 0;

  @override
  void initState() {
    super.initState();
    _lastIndex = widget.index;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureDrop());
  }

  @override
  void didUpdateWidget(covariant DeskDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index ||
        oldWidget.showExplore != widget.showExplore ||
        oldWidget.narrow != widget.narrow) {
      if (oldWidget.index != widget.index) {
        _forward = widget.index > _lastIndex;
        _lastIndex = widget.index;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureDrop());
    }
  }

  void _measureDrop() {
    if (!mounted || widget.narrow) return;
    final tabs = visibleAppTabs(widget.showExplore);
    if (tabs.isEmpty) return;
    final tab = tabs[widget.index.clamp(0, tabs.length - 1)];
    final rowBox = _rowKey.currentContext?.findRenderObject() as RenderBox?;
    final itemBox =
        _itemKeys[tab]?.currentContext?.findRenderObject() as RenderBox?;
    if (rowBox == null || itemBox == null || !rowBox.hasSize || !itemBox.hasSize) {
      return;
    }
    final offset = itemBox.localToGlobal(Offset.zero, ancestor: rowBox);
    final left = offset.dx;
    final right = rowBox.size.width - (offset.dx + itemBox.size.width);
    if ((_dropLeft ?? -1) != left || (_dropRight ?? -1) != right) {
      setState(() {
        _dropLeft = left;
        _dropRight = right;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = DeskTokens.of(context);
    final tabs = visibleAppTabs(widget.showExplore);
    final safeIndex = widget.index.clamp(0, tabs.length - 1);

    final opacity = widget.hidden ? 0.0 : (widget.hush ? 0.0 : 1.0);
    final translateY = widget.hidden ? 90.0 : 0.0;

    Widget content;
    if (widget.narrow) {
      content = GlassBottomNav(
        index: safeIndex,
        showExplore: widget.showExplore,
        onChanged: widget.onChanged,
      );
    } else {
      const quick = Cubic(0.3, 0.9, 0.3, 1.0);
      final leftMs = _forward ? 520 : 300;
      final rightMs = _forward ? 300 : 520;

      content = Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Center(
          child: LiquidGlass(
            borderRadius: 28,
            blur: 26,
            opacity: isDark ? 0.12 : 0.74,
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7),
                child: Stack(
                  key: _rowKey,
                  alignment: Alignment.center,
                  children: [
                    if (_dropLeft != null && _dropRight != null)
                      Positioned.fill(
                        child: _FlowingDropIndicator(
                          left: _dropLeft!,
                          right: _dropRight!,
                          leftDuration: Duration(milliseconds: leftMs),
                          rightDuration: Duration(milliseconds: rightMs),
                          curve: quick,
                          tokens: tokens,
                        ),
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          _DockTextItem(
                            key: _itemKeys[tabs[i]],
                            label: _labelFor(tabs[i]),
                            selected: i == safeIndex,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              widget.onChanged(i);
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return IgnorePointer(
      ignoring: widget.hidden,
      child: AnimatedSlide(
        offset: Offset(0, translateY / 100),
        duration: const Duration(milliseconds: 520),
        curve: DeskTokens.paperEase,
        child: AnimatedOpacity(
          opacity: opacity,
          duration: Duration(milliseconds: widget.hush ? 1800 : 320),
          curve: Curves.easeOut,
          child: content,
        ),
      ),
    );
  }
}

class _FlowingDropIndicator extends StatelessWidget {
  const _FlowingDropIndicator({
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
                  top: 5.5,
                  bottom: 5.5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.drop,
                      borderRadius: BorderRadius.circular(20),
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

class _DockTextItem extends StatefulWidget {
  const _DockTextItem({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_DockTextItem> createState() => _DockTextItemState();
}

class _DockTextItemState extends State<_DockTextItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DeskTokens.of(context);
    final color = (widget.selected || _hovered)
        ? tokens.ink
        : tokens.ink.withValues(alpha: 0.58);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 280),
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.14,
              color: color,
              height: 1.0,
            ),
            child: Text(widget.label),
          ),
        ),
      ),
    );
  }
}
