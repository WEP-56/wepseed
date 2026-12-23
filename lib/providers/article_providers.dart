import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/feed_filter.dart';
import '../data/models/models.dart';
import '../data/repositories/article_repository.dart';
import '../data/repositories/scene_repository.dart';
import 'core_providers.dart';
import 'feed_providers.dart';
import 'scene_providers.dart';
import 'settings_provider.dart';

/// Explicit global library access, not used by the homepage.
final articlesProvider = StreamProvider.autoDispose<List<Article>>((ref) {
  return ref.watch(articleRepositoryProvider).watchTimeline();
});

final feedFilterProvider = Provider<FeedFilter>((ref) {
  final scope = ref.watch(sceneScopeProvider).value;
  final saved = scope?.preferences['filter'];
  if (saved is Map) {
    return FeedFilter.fromJson(Map<String, dynamic>.from(saved));
  }
  if (scope?.id == allSceneId) {
    return ref.watch(settingsProvider).value?.feedFilter ?? const FeedFilter();
  }
  return const FeedFilter();
});

final timelineLimitProvider = NotifierProvider.autoDispose<TimelineLimit, int>(
  TimelineLimit.new,
);

class TimelineLimit extends Notifier<int> {
  static const pageSize = 100;
  @override
  int build() {
    final sceneId = ref.watch(
      sceneScopeProvider.select((scope) => scope.value?.id),
    );
    final scope = ref.read(sceneScopeProvider).value;
    if (sceneId == null || scope == null) return pageSize;
    final saved = scope.preferences['timelineLimit'];
    return saved is int ? saved.clamp(pageSize, 10000) : pageSize;
  }

  void loadMore() {
    if (state >= 10000) return;
    state += pageSize;
    _save();
  }

  void reset() {
    state = pageSize;
    _save();
  }

  Future<void> _save() async {
    final scope = ref.read(sceneScopeProvider).value;
    if (scope == null) return;
    try {
      await ref.read(sceneRepositoryProvider).savePreferences(scope.id, {
        'timelineLimit': state,
      });
    } catch (_) {
      // The scene may have been deleted before a delayed preference write.
    }
  }
}

final scopedTimelineProvider = StreamProvider.autoDispose<List<Article>>((ref) {
  final id = ref.watch(
    sceneScopeProvider.select(
      (scope) => scope.isLoading ? null : scope.value?.id,
    ),
  );
  if (id == null) return const Stream.empty();
  final limit = ref.watch(timelineLimitProvider);
  final filter = ref.watch(feedFilterProvider);
  final repo = ref.watch(articleRepositoryProvider);
  if (repo is ScopedArticleRepository) {
    return repo.watchScopedTimeline(sceneId: id, filter: filter, limit: limit);
  }
  // Fixture compatibility. Production path filters, orders and limits in SQL.
  final ids = ref.watch(sceneScopeProvider).value?.feedIds;
  final read = ref.watch(readIdsProvider).value ?? const <String>{};
  final bookmarks = ref.watch(bookmarkedIdsProvider).value ?? const <String>{};
  return repo.watchTimeline().map(
    (rows) => applyFeedFilter(
      rows.where((a) => ids == null || ids.contains(a.source.id)).toList(),
      filter: filter,
      readIds: read,
      bookmarkedIds: bookmarks,
    ).take(limit).toList(),
  );
});

final filteredArticlesProvider = Provider<AsyncValue<List<Article>>>((ref) {
  final scope = ref.watch(sceneScopeProvider);
  if (scope.isLoading) return const AsyncLoading();
  if (scope.hasError) return AsyncError(scope.error!, scope.stackTrace!);
  final current = ref.watch(scopedTimelineProvider);
  // Riverpod may retain a previous value during dependency reload. Never
  // expose rows from the old scene while a new membership query loads.
  if (current.isLoading) return const AsyncLoading();
  return current;
});

final articlesByFeedProvider = StreamProvider.autoDispose
    .family<List<Article>, String>((ref, feedId) {
      return ref.watch(articleRepositoryProvider).watchTimeline(feedId: feedId);
    });

final articleByIdProvider = StreamProvider.autoDispose.family<Article?, String>(
  (ref, id) {
    final repo = ref.watch(articleRepositoryProvider);
    return repo is ScopedArticleRepository
        ? repo.watchArticle(id)
        : Stream.fromFuture(repo.get(id));
  },
);

final unreadCountsProvider = StreamProvider.autoDispose<Map<String, int>>((
  ref,
) {
  return ref.watch(articleRepositoryProvider).watchUnreadCounts();
});

final scopedUnreadCountsProvider = StreamProvider.autoDispose<Map<String, int>>(
  (ref) {
    final id = ref.watch(
      sceneScopeProvider.select(
        (scope) => scope.isLoading ? null : scope.value?.id,
      ),
    );
    if (id == null) return const Stream.empty();
    final repo = ref.watch(articleRepositoryProvider);
    if (repo is ScopedArticleRepository) {
      return repo.watchScopedUnreadCounts(id);
    }
    final ids = ref.watch(sceneScopeProvider).value?.feedIds;
    return repo.watchUnreadCounts().map(
      (counts) => {
        for (final entry in counts.entries)
          if (ids == null || ids.contains(entry.key)) entry.key: entry.value,
      },
    );
  },
);

final readIdsProvider = StreamProvider.autoDispose<Set<String>>((ref) {
  return ref.watch(articleRepositoryProvider).watchReadIds();
});

final bookmarkedIdsProvider = StreamProvider.autoDispose<Set<String>>((ref) {
  return ref.watch(articleRepositoryProvider).watchBookmarkedIds();
});

final bookmarkedArticlesProvider = StreamProvider.autoDispose<List<Article>>((
  ref,
) {
  return ref.watch(articleRepositoryProvider).watchBookmarkedArticles();
});

final libraryStatsProvider = StreamProvider.autoDispose<LibraryStats>((ref) {
  final repo = ref.watch(articleRepositoryProvider);
  if (repo is ScopedArticleRepository) return repo.watchLibraryStats();
  final feedCount = ref.watch(feedsProvider).value?.length ?? 0;
  final reads = ref.watch(readIdsProvider).value ?? const <String>{};
  final bookmarks = ref.watch(bookmarkedIdsProvider).value ?? const <String>{};
  return repo.watchTimeline().map(
    (rows) => LibraryStats(
      articleCount: rows.length,
      feedCount: feedCount,
      readCount: reads.length,
      bookmarkCount: bookmarks.length,
      hasMedia: rows.any((a) => a.isMedia),
    ),
  );
});

final _statusProvider = StreamProvider.autoDispose
    .family<ArticleStatus, String>((ref, id) {
      final repo = ref.watch(articleRepositoryProvider);
      if (repo is ScopedArticleRepository) return repo.watchStatus(id);
      final read =
          ref.watch(readIdsProvider).value?.contains(id) ?? repo.isRead(id);
      final bookmark =
          ref.watch(bookmarkedIdsProvider).value?.contains(id) ??
          repo.isBookmarked(id);
      return Stream.value(ArticleStatus(isRead: read, isBookmarked: bookmark));
    });

final isReadProvider = Provider.autoDispose.family<bool, String>((ref, id) {
  return ref.watch(_statusProvider(id)).value?.isRead ??
      ref.watch(articleRepositoryProvider).isRead(id);
});

final isBookmarkedProvider = Provider.autoDispose.family<bool, String>((
  ref,
  id,
) {
  return ref.watch(_statusProvider(id)).value?.isBookmarked ??
      ref.watch(articleRepositoryProvider).isBookmarked(id);
});

final articleActionsProvider = Provider<ArticleActions>((ref) {
  return ArticleActions(ref);
});

class ArticleActions {
  ArticleActions(this._ref);
  final Ref _ref;
  ArticleRepository get _repo => _ref.read(articleRepositoryProvider);

  Future<void> markRead(String id) => _repo.markRead(id);
  Future<void> markSourceSeen(String feedId) => _repo.markSourceSeen(feedId);
  Future<void> toggleBookmark(String id) async {
    final repo = _repo;
    if (repo is ScopedArticleRepository) {
      await repo.toggleBookmarked(id);
      return;
    }
    await repo.setBookmarked(id, !repo.isBookmarked(id));
  }

  Future<void> setBookmarked(String id, bool value) =>
      _repo.setBookmarked(id, value);
}
