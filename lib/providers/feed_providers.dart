import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/models.dart';
import '../data/repositories/feed_repository.dart';
import '../data/repositories/drift_feed_repository.dart';
import '../data/repositories/scene_repository.dart';
import '../data/rss/rss_refresh_config.dart';
import 'core_providers.dart';

final feedsProvider = StreamProvider.autoDispose<List<FeedSource>>((ref) {
  return ref.watch(feedRepositoryProvider).watchFeeds();
});

final _feedRowProvider = StreamProvider.autoDispose.family<FeedSource?, String>(
  (ref, id) {
    final repo = ref.watch(feedRepositoryProvider);
    if (repo is! DriftFeedRepository) {
      return Stream.fromFuture(repo.getFeed(id));
    }
    final db = ref.watch(databaseProvider);
    return (db.select(db.feeds)..where((t) => t.id.equals(id)))
        .watchSingleOrNull()
        .map((r) => r == null ? null : feedSourceFromRow(r));
  },
);

final feedByIdProvider = Provider.autoDispose.family<FeedSource?, String>((
  ref,
  id,
) {
  return ref.watch(_feedRowProvider(id)).value;
});

final feedActionsProvider = Provider<FeedActions>((ref) {
  return FeedActions(ref);
});

class FeedActions {
  FeedActions(this._ref);

  final Ref _ref;

  FeedRepository get _repo => _ref.read(feedRepositoryProvider);

  Future<void> addFeed(String url) => _repo.addFeed(url);

  Future<void> removeFeed(String id) => _repo.removeFeed(id);

  Future<void> setPaused(String id, bool paused) => _repo.setPaused(id, paused);

  Future<void> refreshFeed(String id) => _repo.refreshFeed(id);

  Future<void> refreshAll({
    bool wifiOnly = false,
    Iterable<String>? feedIds,
    RssRefreshMode mode = RssRefreshMode.foreground,
  }) => _repo.refreshAll(wifiOnly: wifiOnly, feedIds: feedIds, mode: mode);

  Future<int> countPending(Set<String>? scope) async {
    final repository = _repo;
    return repository is DriftFeedRepository
        ? await repository.countPending(scope)
        : 0;
  }

  Future<void> importOpml(String xml) => _repo.importOpml(xml);

  Future<String> exportOpml() => _repo.exportOpml();
}
