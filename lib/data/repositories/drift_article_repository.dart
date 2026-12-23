import 'dart:convert';

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../models/models.dart';
import 'article_repository.dart';
import 'scene_repository.dart';
import 'warm_event_repository.dart';

class DriftArticleRepository implements ScopedArticleRepository {
  DriftArticleRepository(this._db, {WarmEventRepository? warmEvents})
    : _warmEvents = warmEvents;

  final AppDatabase _db;
  final WarmEventRepository? _warmEvents;
  // Compatibility for callers observing an explicit item; bounded, never
  // initialized by a full-library subscription.
  final _statusCache = <String, ArticleStatus>{};

  void dispose() => _statusCache.clear();

  ArticleStatus _cache(String id, bool read, bool bookmark) {
    if (_statusCache.length >= 256 && !_statusCache.containsKey(id)) {
      _statusCache.remove(_statusCache.keys.first);
    }
    final status = ArticleStatus(isRead: read, isBookmarked: bookmark);
    _statusCache[id] = status;
    return status;
  }

  @override
  Stream<List<Article>> watchScopedTimeline({
    required String sceneId,
    required FeedFilter filter,
    required int limit,
    DateTime? now,
  }) {
    final a = _db.articles;
    final f = _db.feeds;
    final query = _db.select(a).join([innerJoin(f, f.id.equalsExp(a.feedId))]);
    Expression<bool> where = sceneFeedPredicate(_db, sceneId, a.feedId);
    if (filter.restrictFeedIds) {
      if (filter.feedIds.isEmpty) return Stream.value(const []);
      where = where & a.feedId.isIn(filter.feedIds);
    }
    if (filter.onlyBookmarked) where = where & a.isBookmarked.equals(true);
    if (filter.readRange != FeedReadRange.all) {
      where = where & a.isRead.equals(filter.readRange == FeedReadRange.read);
    }
    if (filter.sourceKinds.isNotEmpty) {
      where = where & f.kind.isIn(filter.sourceKinds);
    }
    if (filter.mediaTypes.isNotEmpty) {
      where = where & a.mediaType.isIn(filter.mediaTypes.map((m) => m.name));
    }
    if (filter.timeRange != FeedTimeRange.all) {
      final day = (now ?? DateTime.now()).toLocal();
      final days = switch (filter.timeRange) {
        FeedTimeRange.today => 1,
        FeedTimeRange.last7Days => 7,
        FeedTimeRange.last30Days => 30,
        FeedTimeRange.all => 1,
      };
      // Calendar arithmetic, not 24-hour subtraction, across DST.
      final start = DateTime(day.year, day.month, day.day - days + 1);
      final end = DateTime(day.year, day.month, day.day + 1);
      where =
          where &
          a.publishedAt.isBiggerOrEqualValue(start) &
          a.publishedAt.isSmallerThanValue(end);
    }
    query.where(where);
    query.orderBy([OrderingTerm.desc(a.publishedAt), OrderingTerm.asc(a.id)]);
    query.limit(limit.clamp(1, 10000));
    return query.watch().map(
      (rows) => rows
          .map((row) => _mapArticle(row.readTable(a), row.readTable(f)))
          .toList(growable: false),
    );
  }

  @override
  Stream<Article?> watchArticle(String id) {
    final a = _db.articles;
    final f = _db.feeds;
    final query = _db.select(a).join([innerJoin(f, f.id.equalsExp(a.feedId))])
      ..where(a.id.equals(id));
    return query.watchSingleOrNull().map(
      (row) =>
          row == null ? null : _mapArticle(row.readTable(a), row.readTable(f)),
    );
  }

  @override
  Stream<ArticleStatus> watchStatus(String id) {
    final a = _db.articles;
    return (_db.selectOnly(a)
          ..addColumns([a.isRead, a.isBookmarked])
          ..where(a.id.equals(id)))
        .watchSingleOrNull()
        .map(
          (row) => row == null
              ? const ArticleStatus()
              : _cache(id, row.read(a.isRead)!, row.read(a.isBookmarked)!),
        );
  }

  @override
  Stream<LibraryStats> watchLibraryStats() => _db
      .customSelect(
        "SELECT COUNT(*) AS total, (SELECT COUNT(*) FROM feeds) AS feeds, COALESCE(SUM(is_read),0) AS reads, "
        "COALESCE(SUM(is_bookmarked),0) AS bookmarks, "
        "COALESCE(MAX(CASE WHEN media_type IN ('audio','video') THEN 1 ELSE 0 END),0) AS media "
        "FROM articles",
        readsFrom: {_db.articles, _db.feeds},
      )
      .watchSingle()
      .map(
        (row) => LibraryStats(
          articleCount: row.read<int>('total'),
          feedCount: row.read<int>('feeds'),
          readCount: row.read<int>('reads'),
          bookmarkCount: row.read<int>('bookmarks'),
          hasMedia: row.read<int>('media') != 0,
        ),
      );

  @override
  Stream<Map<String, int>> watchScopedUnreadCounts(String sceneId) =>
      _watchUnread(sceneId);

  Stream<Map<String, int>> _watchUnread(String? sceneId) {
    final a = _db.articles;
    final count = a.id.count();
    final q = _db.selectOnly(a)
      ..addColumns([a.feedId, count])
      ..where(a.isRead.equals(false))
      ..groupBy([a.feedId]);
    if (sceneId != null) q.where(sceneFeedPredicate(_db, sceneId, a.feedId));
    return q.watch().map(
      (rows) => {for (final row in rows) row.read(a.feedId)!: row.read(count)!},
    );
  }

  @override
  Future<bool> toggleBookmarked(String id) async {
    return _db.transaction(() async {
      final row = await (_db.select(
        _db.articles,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (row == null) return false;
      final value = !row.isBookmarked;
      await setBookmarked(id, value);
      return value;
    });
  }

  @override
  Stream<List<Article>> watchTimeline({String? feedId}) {
    final query = _db.select(_db.articles).join([
      innerJoin(_db.feeds, _db.feeds.id.equalsExp(_db.articles.feedId)),
    ]);
    if (feedId != null) {
      query.where(_db.articles.feedId.equals(feedId));
    }
    query.orderBy([OrderingTerm.desc(_db.articles.publishedAt)]);

    return query.watch().map((rows) {
      return rows.map((row) {
        final a = row.readTable(_db.articles);
        final f = row.readTable(_db.feeds);
        return _mapArticle(a, f);
      }).toList();
    });
  }

  @override
  Future<Article?> get(String id) async {
    final query = _db.select(_db.articles).join([
      innerJoin(_db.feeds, _db.feeds.id.equalsExp(_db.articles.feedId)),
    ])..where(_db.articles.id.equals(id));
    final row = await query.getSingleOrNull();
    if (row == null) return null;
    return _mapArticle(row.readTable(_db.articles), row.readTable(_db.feeds));
  }

  @override
  bool isRead(String id) => _statusCache[id]?.isRead ?? false;

  @override
  bool isBookmarked(String id) => _statusCache[id]?.isBookmarked ?? false;

  @override
  Stream<Set<String>> watchReadIds() {
    final a = _db.articles;
    return (_db.selectOnly(a)
          ..addColumns([a.id])
          ..where(a.isRead.equals(true)))
        .watch()
        .map((rows) => rows.map((r) => r.read(a.id)!).toSet());
  }

  @override
  Stream<Set<String>> watchBookmarkedIds() {
    final a = _db.articles;
    return (_db.selectOnly(a)
          ..addColumns([a.id])
          ..where(a.isBookmarked.equals(true)))
        .watch()
        .map((rows) => rows.map((r) => r.read(a.id)!).toSet());
  }

  @override
  Stream<List<Article>> watchBookmarkedArticles() {
    final query =
        _db.select(_db.articles).join([
            innerJoin(_db.feeds, _db.feeds.id.equalsExp(_db.articles.feedId)),
          ])
          ..where(_db.articles.isBookmarked.equals(true))
          ..orderBy([
            OrderingTerm.desc(_db.articles.bookmarkedAt),
            OrderingTerm.desc(_db.articles.publishedAt),
          ]);
    return query.watch().map((rows) {
      return rows.map((row) {
        return _mapArticle(
          row.readTable(_db.articles),
          row.readTable(_db.feeds),
        );
      }).toList();
    });
  }

  @override
  Stream<Map<String, int>> watchUnreadCounts() => _watchUnread(null);

  @override
  Future<void> markRead(String id) async {
    final article = await get(id);
    final row = await (_db.select(
      _db.articles,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null || row.isRead) return;
    final now = DateTime.now();
    await (_db.update(_db.articles)..where((t) => t.id.equals(id))).write(
      ArticlesCompanion(isRead: const Value(true), readAt: Value(now)),
    );
    _cache(id, true, row.isBookmarked);
    if (article != null) {
      await _warmEvents?.recordRead(article, now);
    }
  }

  @override
  Future<void> markSourceSeen(String feedId) async {
    final now = DateTime.now();
    await (_db.update(
      _db.articles,
    )..where((t) => t.feedId.equals(feedId) & t.isRead.equals(false))).write(
      ArticlesCompanion(isRead: const Value(true), readAt: Value(now)),
    );
  }

  @override
  Future<void> setBookmarked(String id, bool value) async {
    final article = await get(id);
    if (article == null) return;

    final now = DateTime.now();
    await (_db.update(_db.articles)..where((t) => t.id.equals(id))).write(
      ArticlesCompanion(
        isBookmarked: Value(value),
        bookmarkedAt: Value(value ? now : null),
      ),
    );

    if (value) {
      _cache(id, article.isRead, true);
      await _warmEvents?.add(
        MeEvent(
          id: 'e-${now.millisecondsSinceEpoch}',
          type: MeEventType.bookmark,
          createdAt: now,
          title: '收藏了 ${article.source.name}',
          subtitle: article.title,
          articleId: article.id,
        ),
      );
    } else {
      _cache(id, article.isRead, false);
    }
  }

  Article _mapArticle(ArticleRow a, FeedRow f) {
    _cache(a.id, a.isRead, a.isBookmarked);
    List<String> tags = const [];
    try {
      final decoded = jsonDecode(a.tagsJson);
      if (decoded is List) {
        tags = decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}

    final body =
        (a.contentText.isNotEmpty
                ? a.contentText
                : (a.summary.isNotEmpty ? a.summary : ''))
            .trim();
    final html = a.contentHtml?.trim();

    return Article(
      id: a.id,
      guid: a.guid,
      source: feedSourceFromRow(f),
      title: a.title,
      summary: a.summary,
      body: body,
      publishedAt: a.publishedAt,
      link: a.link,
      contentHtml: (html == null || html.isEmpty) ? null : html,
      imageUrl: a.imageUrl,
      imageAspect: a.imageAspect,
      featured: a.featured,
      tags: tags,
      isRead: a.isRead,
      isBookmarked: a.isBookmarked,
      bodyOrigin: a.bodyOrigin,
      mediaType: articleMediaTypeFromDb(a.mediaType),
      enclosureUrl: a.enclosureUrl,
      enclosureMime: a.enclosureMime,
      enclosureLength: a.enclosureLength,
      durationSeconds: a.durationSeconds,
    );
  }
}
