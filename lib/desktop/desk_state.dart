import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/models/models.dart';
import '../features/me/me_list_page.dart';
import '../features/new/comment_sheet.dart';
import '../providers/comment_providers.dart';
import 'desk_layout.dart';

/// Descriptor for a sheet stacked on the Windows desk.
@immutable
sealed class DeskSheetSpec {
  const DeskSheetSpec();

  DeskSheetKind get kind;
  String get identity;
}

class ArticleSheetSpec extends DeskSheetSpec {
  const ArticleSheetSpec(this.articleId, {this.openComments = false});

  final String articleId;
  final bool openComments;

  @override
  DeskSheetKind get kind => DeskSheetKind.article;

  @override
  String get identity => 'article:$articleId';
}

class SourceSheetSpec extends DeskSheetSpec {
  const SourceSheetSpec(this.sourceId);

  final String sourceId;

  @override
  DeskSheetKind get kind => DeskSheetKind.source;

  @override
  String get identity => 'source:$sourceId';
}

class CommentsSheetSpec extends DeskSheetSpec {
  const CommentsSheetSpec(this.articleId);

  final String articleId;

  @override
  DeskSheetKind get kind => DeskSheetKind.comments;

  @override
  String get identity => 'comments:$articleId';
}

class MediaChatSheetSpec extends DeskSheetSpec {
  const MediaChatSheetSpec(this.article);
  final Article article;

  @override
  DeskSheetKind get kind => DeskSheetKind.comments;

  @override
  String get identity => 'media-chat:${article.id}';
}

class MeListSheetSpec extends DeskSheetSpec {
  const MeListSheetSpec(this.listKind);

  final MeListKind listKind;

  @override
  DeskSheetKind get kind => DeskSheetKind.list;

  @override
  String get identity => 'list:${listKind.name}';
}

@immutable
class DeskPane {
  const DeskPane({required this.key, required this.spec});

  final int key;
  final DeskSheetSpec spec;
}

@immutable
class DeskState {
  const DeskState({
    this.panes = const [],
    this.leaving = const [],
    this.focus = 0,
  });

  final List<DeskPane> panes;
  final List<DeskPane> leaving;

  /// 0 = base tab sheet; 1..panes.length = stacked sheet depth.
  final int focus;

  DeskState copyWith({
    List<DeskPane>? panes,
    List<DeskPane>? leaving,
    int? focus,
  }) {
    return DeskState(
      panes: panes ?? this.panes,
      leaving: leaving ?? this.leaving,
      focus: focus ?? this.focus,
    );
  }
}

final deskProvider = NotifierProvider<DeskNotifier, DeskState>(
  DeskNotifier.new,
);

class DeskNotifier extends Notifier<DeskState> {
  int _nextKey = 1;

  @override
  DeskState build() => const DeskState();

  /// Opens [spec] directly after [fromDepth] (0 = opened from base page).
  /// If an identical sheet is already open, simply focuses it.
  void openSheet(int fromDepth, DeskSheetSpec spec) {
    final existingIndex = state.panes.indexWhere(
      (p) => p.spec.identity == spec.identity,
    );
    if (existingIndex >= 0) {
      state = state.copyWith(focus: existingIndex + 1);
      return;
    }

    final safeDepth = fromDepth.clamp(0, state.panes.length);
    final kept = state.panes.sublist(0, safeDepth);
    final removed = state.panes.sublist(safeDepth);
    final pane = DeskPane(key: _nextKey++, spec: spec);

    state = DeskState(
      panes: [...kept, pane],
      leaving: [...state.leaving, ...removed],
      focus: kept.length + 1,
    );
  }

  void focusLayer(int depth) {
    final next = depth.clamp(0, state.panes.length);
    if (next == state.focus) return;
    state = state.copyWith(focus: next);
  }

  /// Closes sheet at 1-based [depth] and everything stacked above it.
  void closeAt(int depth) {
    if (depth <= 0 || depth > state.panes.length) return;
    final kept = state.panes.sublist(0, depth - 1);
    final removed = state.panes.sublist(depth - 1);
    state = DeskState(
      panes: kept,
      leaving: [...state.leaving, ...removed],
      focus: state.focus.clamp(0, kept.length),
    );
  }

  void closeTop() {
    if (state.panes.isEmpty) return;
    closeAt(state.panes.length);
  }

  void closeAll() {
    if (state.panes.isEmpty) return;
    state = DeskState(
      panes: const [],
      leaving: [...state.leaving, ...state.panes],
      focus: 0,
    );
  }

  void dropLeaving(int key) {
    if (!state.leaving.any((p) => p.key == key)) return;
    state = state.copyWith(
      leaving: state.leaving.where((p) => p.key != key).toList(),
    );
  }
}

/// Provides the current paper sheet's depth (0 = base layer, 1..N = stacked).
/// Null on Android or outside [DeskShell].
class DeskScope extends InheritedWidget {
  const DeskScope({
    super.key,
    required this.depth,
    required this.narrow,
    required super.child,
  });

  final int depth;
  final bool narrow;

  static DeskScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeskScope>();

  @override
  bool updateShouldNotify(DeskScope oldWidget) =>
      depth != oldWidget.depth || narrow != oldWidget.narrow;
}

/// Opens an article as a stacked paper sheet on Windows desk, or pushes via
/// GoRouter on Android.
void openArticleRoute(
  BuildContext context,
  WidgetRef ref,
  String articleId, {
  bool openComments = false,
}) {
  final scope = DeskScope.maybeOf(context);
  if (scope != null) {
    ref
        .read(deskProvider.notifier)
        .openSheet(
          scope.depth,
          ArticleSheetSpec(articleId, openComments: openComments),
        );
    return;
  }
  final query = openComments ? '?comments=1' : '';
  context.push('/article/${Uri.encodeComponent(articleId)}$query');
}

/// Opens a source feed as a stacked paper sheet on Windows desk, or pushes via
/// GoRouter on Android.
void openSourceRoute(BuildContext context, WidgetRef ref, String sourceId) {
  final scope = DeskScope.maybeOf(context);
  if (scope != null) {
    ref
        .read(deskProvider.notifier)
        .openSheet(scope.depth, SourceSheetSpec(sourceId));
    return;
  }
  context.push('/source/${Uri.encodeComponent(sourceId)}');
}

/// Opens a ME list (bookmarks/chats/traces) as a stacked paper sheet on Windows
/// desk, or pushes via GoRouter on Android.
void openMeListRoute(BuildContext context, WidgetRef ref, MeListKind kind) {
  final scope = DeskScope.maybeOf(context);
  if (scope != null) {
    ref
        .read(deskProvider.notifier)
        .openSheet(scope.depth, MeListSheetSpec(kind));
    return;
  }
  context.push('/me/${kind.name}');
}

/// Opens netizen comments as a stacked paper sheet beside the article on
/// Windows desk, or as a modal bottom sheet on Android.
Future<void> openCommentsRoute(
  BuildContext context,
  WidgetRef ref,
  String articleId,
) async {
  final scope = DeskScope.maybeOf(context);
  if (scope != null) {
    ref
        .read(deskProvider.notifier)
        .openSheet(scope.depth, CommentsSheetSpec(articleId));
    return;
  }
  await showCommentSheet(
    context,
    articleId: articleId,
    activity: ref.read(commentActivityProvider.notifier),
  );
}

/// Closes the current desk sheet if inside [DeskShell], otherwise pops GoRouter.
void closeDeskSheetOrPop(BuildContext context, WidgetRef ref) {
  final scope = DeskScope.maybeOf(context);
  if (scope != null && scope.depth > 0) {
    ref.read(deskProvider.notifier).closeAt(scope.depth);
    return;
  }
  if (context.canPop()) {
    context.pop();
  } else {
    context.go('/');
  }
}
