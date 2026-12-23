import '../models/models.dart';

abstract class ArticleRepository {
  Stream<List<Article>> watchTimeline({String? feedId});
  Future<Article?> get(String id);
  Future<void> markRead(String id);
  Future<void> setBookmarked(String id, bool value);
  Stream<Map<String, int>> watchUnreadCounts();
  Future<void> markSourceSeen(String feedId);
  Stream<Set<String>> watchReadIds();
  Stream<Set<String>> watchBookmarkedIds();

  /// Bookmarked articles, newest bookmark first.
  Stream<List<Article>> watchBookmarkedArticles();

  bool isRead(String id);
  bool isBookmarked(String id);
}

class ArticleStatus {
  const ArticleStatus({this.isRead = false, this.isBookmarked = false});
  final bool isRead;
  final bool isBookmarked;
}

class LibraryStats {
  const LibraryStats({
    this.articleCount = 0,
    this.feedCount = 0,
    this.readCount = 0,
    this.bookmarkCount = 0,
    this.hasMedia = false,
  });
  final int articleCount;
  final int feedCount;
  final int readCount;
  final int bookmarkCount;
  final bool hasMedia;
}

/// Production storage implements indexed queries; older test doubles can
/// continue implementing ArticleRepository without needing a Drift database.
abstract class ScopedArticleRepository implements ArticleRepository {
  Stream<List<Article>> watchScopedTimeline({
    required String sceneId,
    required FeedFilter filter,
    required int limit,
    DateTime? now,
  });
  Stream<Article?> watchArticle(String id);
  Stream<ArticleStatus> watchStatus(String id);
  Stream<Map<String, int>> watchScopedUnreadCounts(String sceneId);
  Stream<LibraryStats> watchLibraryStats();
  Future<bool> toggleBookmarked(String id);
}
