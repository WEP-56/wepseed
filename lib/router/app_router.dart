import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app_shell.dart';
import '../desktop/desk_tokens.dart';
import '../features/me/me_list_page.dart';
import '../features/new/article_detail_page.dart';
import '../features/new/source_feed_page.dart';

final goRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        pageBuilder: (context, state) =>
            _PaperBasePage(key: state.pageKey, child: const AppShell()),
      ),
      GoRoute(
        path: '/me/bookmarks',
        pageBuilder: (context, state) => _paperPage(
          state: state,
          child: const MeListPage(kind: MeListKind.bookmarks),
        ),
      ),
      GoRoute(
        path: '/me/chats',
        pageBuilder: (context, state) => _paperPage(
          state: state,
          child: const MeListPage(kind: MeListKind.chats),
        ),
      ),
      GoRoute(
        path: '/me/traces',
        pageBuilder: (context, state) => _paperPage(
          state: state,
          child: const MeListPage(kind: MeListKind.traces),
        ),
      ),
      GoRoute(
        path: '/article/:id',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id']!;
          return _paperPage(
            state: state,
            child: ArticleDetailPage(
              articleId: id,
              openComments: state.uri.queryParameters['comments'] == '1',
            ),
          );
        },
      ),
      GoRoute(
        path: '/source/:id',
        pageBuilder: (context, state) {
          final id = state.pathParameters['id']!;
          return _paperPage(
            state: state,
            child: SourceFeedPage(sourceId: id),
          );
        },
      ),
    ],
  );
});

Page<void> _paperPage({
  required GoRouterState state,
  required Widget child,
}) {
  return _PaperSheetPage(key: state.pageKey, child: child);
}

/// Base page for `/` — instant cold start, yet recedes (-24%) and dims gently
/// whenever a magazine sheet slides in over it.
class _PaperBasePage extends Page<void> {
  const _PaperBasePage({super.key, required this.child});

  final Widget child;

  @override
  Route<void> createRoute(BuildContext context) {
    return _PaperBaseRoute(page: this);
  }
}

class _PaperBaseRoute extends PageRoute<void> {
  _PaperBaseRoute({required _PaperBasePage page}) : super(settings: page);

  _PaperBasePage get _page => settings as _PaperBasePage;

  @override
  bool get opaque => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _page.child;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _UnderSheetParallax(
      secondaryAnimation: secondaryAnimation,
      linear: navigator?.userGestureInProgress ?? false,
      child: child,
    );
  }
}

/// Magazine paper sheet page: slides in from the right with physical damping
/// and a soft directional left-edge cast shadow while pushing the sheet beneath
/// slightly back (-24%) into shade. Supports interactive left-edge peel-back.
class _PaperSheetPage extends Page<void> {
  const _PaperSheetPage({super.key, required this.child});

  final Widget child;

  @override
  Route<void> createRoute(BuildContext context) {
    return _PaperSheetRoute(page: this);
  }
}

class _PaperSheetRoute extends PageRoute<void> {
  _PaperSheetRoute({required _PaperSheetPage page}) : super(settings: page);

  _PaperSheetPage get _page => settings as _PaperSheetPage;

  @override
  bool get opaque => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 460);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 360);

  bool get _canInteractivePop =>
      !isFirst &&
      willHandlePopInternally == false &&
      popDisposition != RoutePopDisposition.doNotPop &&
      !fullscreenDialog &&
      animation?.status == AnimationStatus.completed &&
      secondaryAnimation?.status == AnimationStatus.dismissed &&
      !(navigator?.userGestureInProgress ?? true);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _page.child;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final linear = navigator?.userGestureInProgress ?? false;
    final primary = CurvedAnimation(
      parent: animation,
      curve: linear ? Curves.linear : DeskTokens.paperEase,
      reverseCurve: linear ? Curves.linear : DeskTokens.paperEase.flipped,
    );

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = isDark ? DeskTokens.dark : DeskTokens.light;

    Widget sheet = _UnderSheetParallax(
      secondaryAnimation: secondaryAnimation,
      linear: linear,
      child: child,
    );

    sheet = _PaperEdgePeelDetector(
      canStart: () => _canInteractivePop,
      onStart: () => navigator?.didStartUserGesture(),
      onUpdate: (deltaFraction) {
        final ctrl = controller;
        if (ctrl == null) return;
        ctrl.value = (ctrl.value - deltaFraction).clamp(0.0, 1.0);
      },
      onEnd: (velocityPxPerSec, width) {
        final ctrl = controller;
        final nav = navigator;
        if (ctrl == null || nav == null) return;
        final shouldPop =
            velocityPxPerSec > 380 ||
            (velocityPxPerSec >= -120 && ctrl.value < 0.66);
        if (shouldPop) {
          final remaining = ctrl.value.clamp(0.05, 1.0);
          final ms = math.max(140, (remaining * 320).round());
          nav.pop();
          if (ctrl.isAnimating) {
            ctrl.animateBack(
              0.0,
              duration: Duration(milliseconds: ms),
              curve: DeskTokens.paperEase,
            );
          }
        } else {
          final remaining = (1.0 - ctrl.value).clamp(0.05, 1.0);
          final ms = math.max(140, (remaining * 320).round());
          ctrl.animateTo(
            1.0,
            duration: Duration(milliseconds: ms),
            curve: DeskTokens.paperEase,
          );
        }
        nav.didStopUserGesture();
      },
      onCancel: () {
        final ctrl = controller;
        final nav = navigator;
        if (ctrl != null && ctrl.value < 1.0) {
          ctrl.animateTo(
            1.0,
            duration: const Duration(milliseconds: 260),
            curve: DeskTokens.paperEase,
          );
        }
        nav?.didStopUserGesture();
      },
      child: sheet,
    );

    return AnimatedBuilder(
      animation: primary,
      child: sheet,
      builder: (context, inner) {
        final t = primary.value;
        final showShadow = t > 0.001 && t < 0.999;
        return FractionalTranslation(
          translation: Offset(1.0 - t, 0.0),
          transformHitTests: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              boxShadow: showShadow
                  ? [
                      BoxShadow(
                        color: tokens.castNear.withValues(alpha: t),
                        offset: const Offset(-1, 0),
                        blurRadius: 4,
                      ),
                      BoxShadow(
                        color: tokens.castMid.withValues(alpha: t),
                        offset: const Offset(-10, 0),
                        blurRadius: 28,
                      ),
                      BoxShadow(
                        color: tokens.castFar.withValues(alpha: t * 0.85),
                        offset: const Offset(-28, 0),
                        blurRadius: 64,
                      ),
                    ]
                  : null,
            ),
            child: inner,
          ),
        );
      },
    );
  }
}

class _UnderSheetParallax extends StatelessWidget {
  const _UnderSheetParallax({
    required this.secondaryAnimation,
    required this.linear,
    required this.child,
  });

  final Animation<double> secondaryAnimation;
  final bool linear;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondary = CurvedAnimation(
      parent: secondaryAnimation,
      curve: linear ? Curves.linear : DeskTokens.paperEase,
      reverseCurve: linear ? Curves.linear : DeskTokens.paperEase.flipped,
    );

    return AnimatedBuilder(
      animation: secondary,
      child: child,
      builder: (context, inner) {
        final s = secondary.value;
        if (s <= 0.001) return inner!;
        final shadeColor = isDark
            ? Colors.black.withValues(alpha: 0.42 * s)
            : const Color(0xFF141418).withValues(alpha: 0.14 * s);
        return FractionalTranslation(
          translation: Offset(-0.24 * s, 0.0),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              inner!,
              Positioned.fill(
                child: IgnorePointer(child: ColoredBox(color: shadeColor)),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Interactive horizontal peel-back detector along the left edge (0..36dp).
/// Uses horizontal drag so vertical [EdgeScrubber] drags stay completely free.
class _PaperEdgePeelDetector extends StatefulWidget {
  const _PaperEdgePeelDetector({
    required this.canStart,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
    required this.child,
  });

  final bool Function() canStart;
  final VoidCallback onStart;
  final ValueChanged<double> onUpdate;
  final void Function(double velocityPxPerSec, double width) onEnd;
  final VoidCallback onCancel;
  final Widget child;

  @override
  State<_PaperEdgePeelDetector> createState() => _PaperEdgePeelDetectorState();
}

class _PaperEdgePeelDetectorState extends State<_PaperEdgePeelDetector> {
  static const double _edgeWidth = 36;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: _edgeWidth,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (_) {
              if (!widget.canStart()) return;
              _dragging = true;
              widget.onStart();
            },
            onHorizontalDragUpdate: (details) {
              if (!_dragging) return;
              final width = MediaQuery.sizeOf(context).width;
              if (width <= 0) return;
              widget.onUpdate((details.primaryDelta ?? 0) / width);
            },
            onHorizontalDragEnd: (details) {
              if (!_dragging) return;
              _dragging = false;
              final width = MediaQuery.sizeOf(context).width;
              widget.onEnd(details.primaryVelocity ?? 0, width);
            },
            onHorizontalDragCancel: () {
              if (!_dragging) return;
              _dragging = false;
              widget.onCancel();
            },
          ),
        ),
      ],
    );
  }
}
