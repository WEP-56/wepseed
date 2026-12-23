import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/monogram.dart';
import '../features/explore/explore_page.dart';
import '../features/me/me_list_page.dart';
import '../features/me/me_page.dart';
import '../features/media/media_player_widgets.dart';
import '../features/media/media_llm_chat.dart';
import '../features/new/article_detail_page.dart';
import '../features/new/comment_sheet.dart';
import '../features/new/new_page.dart';
import '../features/new/source_feed_page.dart';
import '../features/set/set_page.dart';
import '../providers/article_providers.dart';
import '../providers/feed_providers.dart';
import '../providers/radar_providers.dart';
import '../providers/scene_providers.dart';
import '../providers/shell_providers.dart';
import 'desk_chrome.dart';
import 'desk_layout.dart';
import 'desk_state.dart';
import 'desk_tokens.dart';
import 'windows_window.dart';

/// Windows desktop shell implementing the "quiet desk + stacked magazine paper
/// sheets" spatial metaphor from wepseed-windows-design-preview.
class DeskShell extends ConsumerStatefulWidget {
  const DeskShell({super.key});

  @override
  ConsumerState<DeskShell> createState() => _DeskShellState();
}

class _DeskShellState extends ConsumerState<DeskShell> {
  static const double _kFarY = 84;
  static const double _kNearY = 22;
  static const Duration _kHushDelay = Duration(seconds: 9);

  double _topProximity = 0;
  bool _hush = false;
  bool _resizing = false;
  double _lastWidth = 0;
  double _lastHeight = 0;
  Timer? _resizeTimer;
  Timer? _hushTimer;
  bool? _lastSyncedDark;
  String? _lastSceneId;

  final Set<AppTab> _visitedTabs = {AppTab.news};
  final Map<int, DeskPlacement> _cachedPlaces = {};
  double _wheelAccum = 0;
  Timer? _wheelReset;

  @override
  void dispose() {
    _resizeTimer?.cancel();
    _hushTimer?.cancel();
    _wheelReset?.cancel();
    super.dispose();
  }

  void _syncDarkMode(bool isDark) {
    if (_lastSyncedDark == isDark) return;
    _lastSyncedDark = isDark;
    unawaited(WindowsWindow.instance.setDarkMode(isDark));
  }

  void _updateTopProximity(double y) {
    final t = ((_kFarY - y) / (_kFarY - _kNearY)).clamp(0.0, 1.0);
    final smooth = t * t * (3 - 2 * t);
    if ((smooth - _topProximity).abs() > 0.015) {
      setState(() => _topProximity = smooth);
    }
  }

  void _wakeHush(bool readingArticle) {
    _hushTimer?.cancel();
    if (_hush) {
      setState(() => _hush = false);
    }
    if (!readingArticle) return;
    _hushTimer = Timer(_kHushDelay, () {
      if (mounted) setState(() => _hush = true);
    });
  }

  void _checkResize(double w, double h) {
    if (_lastWidth == 0 && _lastHeight == 0) {
      _lastWidth = w;
      _lastHeight = h;
      return;
    }
    if ((w - _lastWidth).abs() > 0.5 || (h - _lastHeight).abs() > 0.5) {
      _lastWidth = w;
      _lastHeight = h;
      if (!_resizing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_resizing) setState(() => _resizing = true);
        });
      }
      _resizeTimer?.cancel();
      _resizeTimer = Timer(const Duration(milliseconds: 160), () {
        if (mounted && _resizing) setState(() => _resizing = false);
      });
    }
  }

  bool _isTypingInTextField() {
    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _stepFocus(DeskPlan plan, int focus, int dir) {
    final openIndices = <int>[];
    for (var i = 0; i < plan.sheets.length; i++) {
      if (plan.sheets[i].mode == DeskSheetMode.open) {
        openIndices.add(i + 1);
      }
    }
    final from = focus == 0
        ? 0
        : (openIndices.isEmpty
              ? focus
              : (dir > 0
                    ? openIndices.reduce(math.max)
                    : openIndices.reduce(math.min)));
    ref.read(deskProvider.notifier).focusLayer(from + dir);
  }

  KeyEventResult _handleKey(KeyEvent event, DeskPlan plan, int focus) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (_isTypingInTextField()) {
        FocusManager.instance.primaryFocus?.unfocus();
        return KeyEventResult.handled;
      }
      if (ref.read(deskProvider).panes.isNotEmpty) {
        ref.read(deskProvider.notifier).closeTop();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (_isTypingInTextField()) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _stepFocus(plan, focus, -1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _stepFocus(plan, focus, 1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _handlePointerSignal(
    PointerSignalEvent event,
    DeskPlan plan,
    int focus,
    bool narrow,
  ) {
    if (narrow || event is! PointerScrollEvent) return;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final dx = event.scrollDelta.dx != 0
        ? event.scrollDelta.dx
        : (shift ? event.scrollDelta.dy : 0.0);
    if (dx.abs() < 1) return;

    _wheelAccum += dx;
    _wheelReset?.cancel();
    _wheelReset = Timer(const Duration(milliseconds: 220), () {
      _wheelAccum = 0;
    });
    if (_wheelAccum.abs() >= 72) {
      final dir = _wheelAccum > 0 ? 1 : -1;
      _wheelAccum = 0;
      _stepFocus(plan, focus, dir);
    }
  }

  Widget _pageFor(AppTab tab) => switch (tab) {
    AppTab.news => const NewPage(),
    AppTab.explore => const ExplorePage(),
    AppTab.me => const MePage(),
    AppTab.set => const SetPage(),
  };

  String _tabTitle(AppTab tab) => switch (tab) {
    AppTab.news => 'New',
    AppTab.explore => 'Explore',
    AppTab.me => 'ME',
    AppTab.set => 'Set',
  };

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _syncDarkMode(isDark);
    final tokens = DeskTokens.of(context);

    final tabIndex = ref.watch(tabIndexProvider);
    final showExplore = ref.watch(showExploreTabProvider);
    final tabs = visibleAppTabs(showExplore);
    final safeIndex = tabIndex.clamp(0, tabs.length - 1);
    final currentTab = tabs[safeIndex];
    _visitedTabs.add(currentTab);

    ref.listen(sceneScopeProvider, (_, next) {
      if (next.isLoading) return;
      final id = next.value?.id;
      if (id == null) return;
      final previous = _lastSceneId;
      _lastSceneId = id;
      if (previous != null && previous != id) {
        ref.read(deskProvider.notifier).closeAll();
      }
    });
    _lastSceneId ??= ref.read(sceneScopeProvider).value?.id;
    final desk = ref.watch(deskProvider);
    final focusedKind = desk.focus > 0 && desk.focus <= desk.panes.length
        ? desk.panes[desk.focus - 1].spec.kind
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final W = constraints.maxWidth;
        final H = constraints.maxHeight;
        _checkResize(W, H);

        final narrow = W < kDeskNarrow;
        final top = narrow ? 0.0 : kDeskTop;
        final readingArticle = !narrow && focusedKind == DeskSheetKind.article;
        if (!readingArticle && (_hush || _hushTimer != null)) {
          _hushTimer?.cancel();
          _hushTimer = null;
          if (_hush) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _hush) setState(() => _hush = false);
            });
          }
        }

        final plan = layoutDesk(
          [for (final p in desk.panes) p.spec.kind],
          desk.focus,
          W,
        );
        // Keep floating controls out of an open discussion's composer.
        final discussionLeft = [
          for (var i = 0; i < desk.panes.length; i++)
            if (desk.panes[i].spec.kind == DeskSheetKind.comments &&
                plan.sheets[i].mode == DeskSheetMode.open)
              plan.sheets[i].x,
        ].firstOrNull;
        final hideDock = discussionLeft != null && discussionLeft < W / 2 + 140;
        for (var i = 0; i < desk.panes.length; i++) {
          _cachedPlaces[desk.panes[i].key] = plan.sheets[i];
        }
        // Prune keys no longer active or leaving.
        final liveKeys = {
          for (final p in desk.panes) p.key,
          for (final p in desk.leaving) p.key,
        };
        _cachedPlaces.removeWhere((k, _) => !liveKeys.contains(k));

        final basePlan = plan.base;
        final baseSpined = !narrow && basePlan != null;
        final baseX = narrow
            ? (desk.focus > 0 ? (-W * 0.24).roundToDouble() : 0.0)
            : (basePlan?.x ?? kDeskSliver);
        final baseY = top + (basePlan?.y ?? 0.0);
        final baseBodyWidth = narrow ? W : math.max(320.0, W - kDeskSliver * 2);
        final baseClipWidth = narrow ? W : (basePlan?.clip ?? baseBodyWidth);
        final baseSink = narrow ? 0 : (basePlan?.sink ?? 0);
        final sheetHeight = math.max(0.0, H - top + 24);
        final bodyHeight = math.max(0.0, H - top);

        final sheetDuration = _resizing
            ? Duration.zero
            : DeskTokens.paperDuration;

        return Focus(
          autofocus: true,
          onKeyEvent: (_, event) {
            _wakeHush(readingArticle);
            return _handleKey(event, plan, desk.focus);
          },
          child: MouseRegion(
            onHover: (e) {
              _updateTopProximity(e.localPosition.dy);
              _wakeHush(readingArticle);
            },
            onExit: (_) => _updateTopProximity(_kFarY),
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => _wakeHush(readingArticle),
              onPointerSignal: (e) =>
                  _handlePointerSignal(e, plan, desk.focus, narrow),
              child: Scaffold(
                backgroundColor: tokens.desk,
                body: ValueListenableBuilder<bool>(
                  valueListenable: WindowsWindow.instance.isMaximized,
                  builder: (context, maximized, _) {
                    return Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        // 1. Matte desk backdrop with top-right ambient falloff + drag area.
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onPanStart: (_) =>
                                WindowsWindow.instance.startDrag(),
                            onDoubleTap: WindowsWindow.instance.toggleMaximize,
                            child: _DeskBackdrop(tokens: tokens),
                          ),
                        ),

                        // 2. Base paper sheet (New / Explore / ME / Set).
                        _PaperSheetFrame(
                          key: const ValueKey('desk-base-sheet'),
                          x: baseX,
                          y: baseY,
                          clipWidth: baseClipWidth,
                          bodyWidth: baseBodyWidth,
                          sheetHeight: sheetHeight,
                          bodyHeight: bodyHeight,
                          sink: baseSink,
                          isBase: true,
                          narrow: narrow,
                          spined: baseSpined,
                          underDimmed: narrow && desk.focus > 0,
                          duration: sheetDuration,
                          spineTitle: _tabTitle(currentTab),
                          spineTitleBig: true,
                          onTapSpine: () =>
                              ref.read(deskProvider.notifier).focusLayer(0),
                          onTapBody: desk.focus > 0
                              ? () => ref
                                    .read(deskProvider.notifier)
                                    .focusLayer(0)
                              : null,
                          body: DeskScope(
                            depth: 0,
                            narrow: narrow,
                            child: Stack(
                              children: [
                                for (final tab in _visitedTabs)
                                  _BaseTabSlot(
                                    key: ValueKey(tab),
                                    active: tab == currentTab,
                                    child: _pageFor(tab),
                                  ),
                              ],
                            ),
                          ),
                        ),

                        // 3. Stacked paper sheets (active + exiting).
                        for (var i = 0; i < desk.panes.length; i++)
                          _StackedSheet(
                            key: ValueKey('sheet-${desk.panes[i].key}'),
                            pane: desk.panes[i],
                            depth: i + 1,
                            place: plan.sheets[i],
                            windowWidth: W,
                            top: top,
                            sheetHeight: sheetHeight,
                            bodyHeight: bodyHeight,
                            narrow: narrow,
                            exiting: false,
                            resizing: _resizing,
                          ),
                        for (final pane in desk.leaving)
                          if (_cachedPlaces[pane.key] != null)
                            _StackedSheet(
                              key: ValueKey('sheet-${pane.key}'),
                              pane: pane,
                              depth: desk.panes.length + 1,
                              place: _cachedPlaces[pane.key]!,
                              windowWidth: W,
                              top: top,
                              sheetHeight: sheetHeight,
                              bodyHeight: bodyHeight,
                              narrow: narrow,
                              exiting: true,
                              resizing: _resizing,
                            ),

                        // 4. Mini media player floating gently above the dock.
                        if (discussionLeft == null || discussionLeft >= 484)
                          Positioned(
                            left: 0,
                            right: discussionLeft == null
                                ? 0
                                : math.max(0.0, W - discussionLeft + 12),
                            bottom: narrow ? 66 : 82,
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 460,
                                ),
                                child: MiniMediaPlayer(
                                  onOpen: (id) => ref
                                      .read(deskProvider.notifier)
                                      .openSheet(
                                        desk.focus,
                                        ArticleSheetSpec(id),
                                      ),
                                ),
                              ),
                            ),
                          ),

                        // 5. Floating liquid-glass bottom dock.
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: DeskDock(
                            index: safeIndex,
                            showExplore: showExplore,
                            narrow: narrow,
                            hidden: hideDock || (narrow && desk.focus > 0),
                            hush: _hush,
                            onChanged: (i) {
                              ref.read(tabIndexProvider.notifier).setTab(i);
                              ref.read(deskProvider.notifier).focusLayer(0);
                            },
                          ),
                        ),

                        // 6. Top resize strip (native top-edge resize when floating).
                        if (!maximized)
                          Positioned(
                            left: 8,
                            right: 164,
                            top: 0,
                            height: 5,
                            child: MouseRegion(
                              cursor: SystemMouseCursors.resizeUpDown,
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onPanStart: (_) =>
                                    WindowsWindow.instance.startResizeTop(),
                              ),
                            ),
                          ),

                        // 7. Quiet window controls in top-right desk edge.
                        Positioned(
                          top: 0,
                          right: 0,
                          child: DeskWindowControls(
                            proximity: _topProximity,
                            narrow: narrow,
                            hush: _hush,
                          ),
                        ),

                        // 8. Window inner lit rim (1px top highlight + subtle perimeter).
                        if (!maximized)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: narrow
                                              ? const Color(0x33808080)
                                              : tokens.rim,
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                    if (!narrow)
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        top: 0,
                                        height: 1,
                                        child: ColoredBox(color: tokens.rimTop),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DeskBackdrop extends StatelessWidget {
  const _DeskBackdrop({required this.tokens});

  final DeskTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: tokens.desk),
        // Subtle 200deg downward ambient dimming.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: const Alignment(0.36, -1.0),
              end: const Alignment(-0.36, 1.0),
              stops: const [0.36, 1.0],
              colors: [Colors.transparent, tokens.deskDim],
            ),
          ),
        ),
        // Soft overhead desk lamp falloff from top-right.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.4, -1.36),
              radius: 1.35,
              stops: const [0.0, 0.66],
              colors: [tokens.deskLit, Colors.transparent],
            ),
          ),
        ),
      ],
    );
  }
}

class _BaseTabSlot extends StatelessWidget {
  const _BaseTabSlot({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !active,
      child: AnimatedSlide(
        offset: active ? Offset.zero : const Offset(0, 0.015),
        duration: Duration(milliseconds: active ? 460 : 200),
        curve: DeskTokens.paperEase,
        child: AnimatedOpacity(
          opacity: active ? 1.0 : 0.0,
          duration: Duration(milliseconds: active ? 360 : 160),
          curve: Curves.easeOut,
          child: TickerMode(enabled: active, child: child),
        ),
      ),
    );
  }
}

class _StackedSheet extends ConsumerStatefulWidget {
  const _StackedSheet({
    super.key,
    required this.pane,
    required this.depth,
    required this.place,
    required this.windowWidth,
    required this.top,
    required this.sheetHeight,
    required this.bodyHeight,
    required this.narrow,
    required this.exiting,
    required this.resizing,
  });

  final DeskPane pane;
  final int depth;
  final DeskPlacement place;
  final double windowWidth;
  final double top;
  final double sheetHeight;
  final double bodyHeight;
  final bool narrow;
  final bool exiting;
  final bool resizing;

  @override
  ConsumerState<_StackedSheet> createState() => _StackedSheetState();
}

class _StackedSheetState extends ConsumerState<_StackedSheet> {
  bool _inside = false;
  Timer? _dropTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_inside) setState(() => _inside = true);
    });
    if (widget.exiting) _scheduleDrop();
  }

  @override
  void didUpdateWidget(covariant _StackedSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.exiting && !oldWidget.exiting) {
      _scheduleDrop();
    }
  }

  void _scheduleDrop() {
    _dropTimer?.cancel();
    _dropTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) {
        ref.read(deskProvider.notifier).dropLeaving(widget.pane.key);
      }
    });
  }

  @override
  void dispose() {
    _dropTimer?.cancel();
    super.dispose();
  }

  (String title, String? markLabel, String? markSeed) _spineMeta() {
    final spec = widget.pane.spec;
    switch (spec) {
      case ArticleSheetSpec(:final articleId):
        final article = ref.watch(articleByIdProvider(articleId)).value;
        final title = article?.title ?? '文章';
        final source = article?.source;
        return (title, source?.name, source?.id);
      case SourceSheetSpec(:final sourceId):
        final source = ref.watch(feedByIdProvider(sourceId));
        final name = source?.name ?? '订阅源';
        return (name, name, sourceId);
      case CommentsSheetSpec():
        return ('网友', null, null);
      case MediaChatSheetSpec():
        return ('一起聊', null, null);
      case MeListSheetSpec(:final listKind):
        return (listKind.title, null, null);
    }
  }

  Widget _buildContent() {
    final spec = widget.pane.spec;
    return switch (spec) {
      ArticleSheetSpec(:final articleId, :final openComments) =>
        ArticleDetailPage(
          key: ValueKey('article-$articleId'),
          articleId: articleId,
          openComments: openComments,
        ),
      SourceSheetSpec(:final sourceId) => SourceFeedPage(
        key: ValueKey('source-$sourceId'),
        sourceId: sourceId,
      ),
      CommentsSheetSpec(:final articleId) => CommentSheet(
        key: ValueKey('comments-$articleId'),
        articleId: articleId,
        asDeskSheet: true,
      ),
      MediaChatSheetSpec(:final article) => MediaLlmChat(
        key: ValueKey(spec.identity),
        article: article,
        onCloseSheet: () =>
            ref.read(deskProvider.notifier).closeAt(widget.depth),
      ),
      MeListSheetSpec(:final listKind) => MeListPage(
        key: ValueKey('melist-${listKind.name}'),
        kind: listKind,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final outside = !_inside || widget.exiting;
    final place = widget.place;
    final x = outside ? widget.windowWidth + 40 : place.x;
    final y = widget.top + (outside ? 0 : place.y);
    final open = place.mode == DeskSheetMode.open && !widget.exiting;
    final spined =
        !widget.narrow &&
        (place.mode == DeskSheetMode.spine || place.mode == DeskSheetMode.edge);
    final (title, markLabel, markSeed) = _spineMeta();

    return _PaperSheetFrame(
      x: x,
      y: y,
      clipWidth: place.clip,
      bodyWidth: place.w,
      sheetHeight: widget.sheetHeight,
      bodyHeight: widget.bodyHeight,
      sink: place.sink,
      isBase: false,
      narrow: widget.narrow,
      spined: spined,
      underDimmed: widget.narrow && place.mode == DeskSheetMode.under,
      duration: widget.resizing ? Duration.zero : DeskTokens.paperDuration,
      spineTitle: title,
      spineMarkLabel: markLabel,
      spineMarkSeed: markSeed,
      onTapSpine: widget.exiting
          ? null
          : () => ref.read(deskProvider.notifier).focusLayer(widget.depth),
      onTapBody: open
          ? () => ref.read(deskProvider.notifier).focusLayer(widget.depth)
          : null,
      body: DeskScope(
        depth: widget.depth,
        narrow: widget.narrow,
        child: _buildContent(),
      ),
    );
  }
}

/// Physical magazine paper sheet with top cut-edge highlight, soft directional
/// cast shadows, depth dimming, and a 48px hover-peeking vertical spine.
class _PaperSheetFrame extends StatefulWidget {
  const _PaperSheetFrame({
    super.key,
    required this.x,
    required this.y,
    required this.clipWidth,
    required this.bodyWidth,
    required this.sheetHeight,
    required this.bodyHeight,
    required this.sink,
    required this.isBase,
    required this.narrow,
    required this.spined,
    required this.underDimmed,
    required this.duration,
    required this.spineTitle,
    this.spineTitleBig = false,
    this.spineMarkLabel,
    this.spineMarkSeed,
    required this.body,
    this.onTapSpine,
    this.onTapBody,
  });

  final double x;
  final double y;
  final double clipWidth;
  final double bodyWidth;
  final double sheetHeight;
  final double bodyHeight;
  final int sink;
  final bool isBase;
  final bool narrow;
  final bool spined;
  final bool underDimmed;
  final Duration duration;
  final String spineTitle;
  final bool spineTitleBig;
  final String? spineMarkLabel;
  final String? spineMarkSeed;
  final Widget body;
  final VoidCallback? onTapSpine;
  final VoidCallback? onTapBody;

  @override
  State<_PaperSheetFrame> createState() => _PaperSheetFrameState();
}

class _PaperSheetFrameState extends State<_PaperSheetFrame> {
  bool _spineHovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DeskTokens.of(context);
    final surface = tokens.sheetSurface(
      isBase: widget.isBase,
      sink: widget.sink,
    );
    final peekX = (widget.spined && _spineHovered) ? -6.0 : 0.0;
    final radius = widget.narrow
        ? BorderRadius.zero
        : const BorderRadius.vertical(top: Radius.circular(8));

    final parentTheme = Theme.of(context);
    final sheetTheme = parentTheme.copyWith(
      scaffoldBackgroundColor: surface,
      colorScheme: parentTheme.colorScheme.copyWith(surface: surface),
    );

    return AnimatedPositioned(
      left: widget.x + peekX,
      top: widget.y,
      width: math.max(1, widget.clipWidth),
      height: math.max(1, widget.sheetHeight),
      duration: widget.duration,
      curve: DeskTokens.paperEase,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: surface,
          borderRadius: radius,
          boxShadow: widget.narrow
              ? null
              : tokens.sheetShadows(isBase: widget.isBase),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              // Fixed-width sheet content so text never reflows while stacking.
              Positioned(
                left: 0,
                top: 0,
                width: math.max(1, widget.bodyWidth),
                height: math.max(1, widget.bodyHeight),
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) => widget.onTapBody?.call(),
                  child: IgnorePointer(
                    ignoring: widget.spined,
                    child: AnimatedOpacity(
                      opacity: widget.spined
                          ? 0.0
                          : (widget.underDimmed ? 0.6 : 1.0),
                      duration: Duration(
                        milliseconds: widget.spined ? 240 : 320,
                      ),
                      curve: Curves.easeOut,
                      child: Theme(data: sheetTheme, child: widget.body),
                    ),
                  ),
                ),
              ),

              // 48px vertical paper spine when tucked behind or parked on edge.
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: kDeskSpine,
                child: IgnorePointer(
                  ignoring: !widget.spined,
                  child: AnimatedOpacity(
                    opacity: widget.spined ? 1.0 : 0.0,
                    duration: Duration(milliseconds: widget.spined ? 380 : 180),
                    curve: Curves.easeOut,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => setState(() => _spineHovered = true),
                      onExit: (_) => setState(() => _spineHovered = false),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onTapSpine,
                        child: _PaperSpine(
                          title: widget.spineTitle,
                          big: widget.spineTitleBig,
                          hovered: _spineHovered,
                          markLabel: widget.spineMarkLabel,
                          markSeed: widget.spineMarkSeed,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Top paper-cut lit edge: crisp 1px highlight + soft backlit falloff.
              if (!widget.narrow)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 20,
                  child: IgnorePointer(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.7],
                              colors: [tokens.cutFace, Colors.transparent],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          height: 1,
                          child: ColoredBox(color: tokens.cut),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaperSpine extends StatelessWidget {
  const _PaperSpine({
    required this.title,
    required this.big,
    required this.hovered,
    this.markLabel,
    this.markSeed,
  });

  final String title;
  final bool big;
  final bool hovered;
  final String? markLabel;
  final String? markSeed;

  @override
  Widget build(BuildContext context) {
    final tokens = DeskTokens.of(context);
    final color = hovered ? tokens.ink : tokens.ink3;

    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 88),
      child: Column(
        children: [
          if (markLabel != null && markLabel!.isNotEmpty) ...[
            MonogramAvatar(label: markLabel!, seed: markSeed, size: 24),
            const SizedBox(height: 16),
          ],
          Expanded(
            child: ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.85, 1.0],
                colors: [Colors.white, Colors.white, Colors.transparent],
              ).createShader(bounds),
              blendMode: BlendMode.dstIn,
              child: Align(
                alignment: Alignment.topCenter,
                child: RotatedBox(
                  quarterTurns: 1,
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 280),
                    style: TextStyle(
                      fontSize: big ? 15 : 12.5,
                      fontWeight: big ? FontWeight.w600 : FontWeight.w500,
                      letterSpacing: big ? 0 : 1.1,
                      color: color,
                      height: 1.3,
                    ),
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      softWrap: false,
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
