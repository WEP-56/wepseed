import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/models.dart';
import '../data/repositories/drift_feed_repository.dart';
import '../data/repositories/scene_repository.dart';
import 'core_providers.dart';

final sceneRepositoryProvider = Provider<SceneRepository>(
  (ref) => SceneRepository(ref.watch(databaseProvider)),
);

final sceneScopeProvider = StreamProvider<SceneScope>((ref) {
  final repo = ref.watch(feedRepositoryProvider);
  // Existing fixture / mock feed repositories may not have database rows.
  if (repo is! DriftFeedRepository) {
    return Stream.value(
      const SceneScope(
        id: allSceneId,
        feedIds: null,
        scenes: [],
        unclassifiedCount: 0,
      ),
    );
  }
  return ref.watch(sceneRepositoryProvider).watchScope();
});

final sceneFeedsProvider = StreamProvider.autoDispose<List<FeedSource>>((ref) {
  final id = ref.watch(
    sceneScopeProvider.select((s) => s.isLoading ? null : s.value?.id),
  );
  if (id == null) return const Stream.empty();
  if (ref.watch(feedRepositoryProvider) is! DriftFeedRepository) {
    return ref.watch(feedRepositoryProvider).watchFeeds();
  }
  return ref.watch(sceneRepositoryProvider).watchFeeds(id);
});

final scopedFeedsProvider = sceneFeedsProvider;
