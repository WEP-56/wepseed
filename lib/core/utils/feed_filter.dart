import '../../data/models/models.dart';

/// Display-only filtering of an already scene-scoped timeline.
List<Article> applyFeedFilter(
  List<Article> articles, {
  required FeedFilter filter,
  required Set<String> readIds,
  Set<String> bookmarkedIds = const {},
  DateTime? now,
}) {
  if (filter.isDefault) return articles;
  final clock = (now ?? DateTime.now()).toLocal();
  final days = switch (filter.timeRange) {
    FeedTimeRange.all => null,
    FeedTimeRange.today => 1,
    FeedTimeRange.last7Days => 7,
    FeedTimeRange.last30Days => 30,
  };
  // Civil day constructors remain correct over DST boundaries.
  final from = days == null
      ? null
      : DateTime(clock.year, clock.month, clock.day - days + 1);
  final until = DateTime(clock.year, clock.month, clock.day + 1);
  return articles
      .where((a) {
        if (filter.restrictFeedIds && !filter.feedIds.contains(a.source.id)) {
          return false;
        }
        if (filter.readRange == FeedReadRange.unread &&
            readIds.contains(a.id)) {
          return false;
        }
        if (filter.readRange == FeedReadRange.read && !readIds.contains(a.id)) {
          return false;
        }
        if (filter.onlyBookmarked && !bookmarkedIds.contains(a.id)) {
          return false;
        }
        if (filter.mediaTypes.isNotEmpty &&
            !filter.mediaTypes.contains(a.mediaType)) {
          return false;
        }
        if (filter.sourceKinds.isNotEmpty &&
            !filter.sourceKinds.contains(a.source.kind)) {
          return false;
        }
        if (from != null &&
            (a.publishedAt.isBefore(from) || !a.publishedAt.isBefore(until))) {
          return false;
        }
        return true;
      })
      .toList(growable: false);
}
