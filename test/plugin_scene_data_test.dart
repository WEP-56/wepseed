import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/data/repositories/drift_article_repository.dart';
import 'package:wepseed/data/repositories/scene_repository.dart';
import 'package:wepseed/data/rss/feed_identity.dart';

AppDatabase legacy(
  File file, {
  bool orphan = false,
  bool existingBodyOrigin = false,
  bool existingAutoRefresh = false,
}) => AppDatabase(
  NativeDatabase(
    file,
    setup: (db) {
      // Exact v9 columns for the affected tables and a populated legacy row.
      db.execute('''
        CREATE TABLE feeds(
          id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL,
          url TEXT NOT NULL UNIQUE, site_url TEXT, icon_url TEXT,
          last_fetched_at INTEGER, etag TEXT, last_modified TEXT,
          is_paused INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL,
          last_success_at INTEGER, last_error_at INTEGER, last_error_message TEXT,
          consecutive_failures INTEGER NOT NULL DEFAULT 0, avg_latency_ms INTEGER
        );
        CREATE TABLE articles(
          id TEXT NOT NULL PRIMARY KEY, feed_id TEXT NOT NULL REFERENCES feeds(id),
          guid TEXT NOT NULL, link TEXT, title TEXT NOT NULL, author TEXT,
          summary TEXT NOT NULL DEFAULT '', content_html TEXT,
          content_text TEXT NOT NULL DEFAULT '', image_url TEXT,
          media_type TEXT NOT NULL DEFAULT 'blog', enclosure_url TEXT,
          enclosure_mime TEXT, enclosure_length INTEGER, duration_seconds INTEGER,
          image_aspect REAL NOT NULL DEFAULT 1.0, featured INTEGER NOT NULL DEFAULT 0,
          tags_json TEXT NOT NULL DEFAULT '[]', published_at INTEGER NOT NULL,
          fetched_at INTEGER NOT NULL, is_read INTEGER NOT NULL DEFAULT 0,
          is_bookmarked INTEGER NOT NULL DEFAULT 0, read_at INTEGER,
          bookmarked_at INTEGER, UNIQUE(feed_id,guid)
        );
        CREATE TABLE app_settings(id TEXT NOT NULL PRIMARY KEY);
        INSERT INTO app_settings(id) VALUES('default');
        INSERT INTO feeds(id,title,url,is_paused,created_at,etag,last_error_message,
          consecutive_failures,avg_latency_ms) VALUES('f_keep','Legacy',
          'https://example.org/feed',1,1700000000,'old','error',2,875);
        INSERT INTO articles(id,feed_id,guid,title,content_text,published_at,fetched_at,
          is_read,is_bookmarked,read_at,bookmarked_at,media_type,enclosure_url)
          VALUES('a_keep','f_keep','guid/1','Title','offline text',1700000000,
          1700000001,1,1,1700000002,1700000003,'audio','https://example.org/a.mp3');
        PRAGMA user_version = 9;
        PRAGMA foreign_keys = ON;
      ''');
      if (existingBodyOrigin) {
        // Some older builds shipped this additive column before updating the
        // SQLite user_version, so the v9 -> v10 migration must tolerate it.
        db.execute(
          "ALTER TABLE articles ADD COLUMN body_origin TEXT NOT NULL DEFAULT 'unknown'",
        );
      }
      if (existingAutoRefresh) {
        // Uninstalling the desktop app can leave its data directory behind.
        // Older builds may have written the column without advancing the
        // SQLite user_version.
        db.execute(
          'ALTER TABLE app_settings ADD COLUMN auto_refresh INTEGER NOT NULL DEFAULT 1 CHECK ("auto_refresh" IN (0, 1))',
        );
      }
      if (orphan) {
        db.execute(
          "PRAGMA foreign_keys=OFF; UPDATE articles SET feed_id='missing'; PRAGMA foreign_keys=ON;",
        );
      }
    },
  ),
);

void main() {
  test(
    'failed v9 integrity check rolls back schema and rows before retry',
    () async {
      final dir = await Directory.systemTemp.createTemp('wepseed-v9-');
      final file = File('${dir.path}/legacy.db');
      addTearDown(() => dir.delete(recursive: true));
      final failed = legacy(file, orphan: true);
      try {
        await expectLater(
          failed.select(failed.feeds).get(),
          throwsA(
            predicate((e) => e.toString().contains('integrity check failed')),
          ),
        );
      } finally {
        await failed.close();
      }
      final retry = AppDatabase(
        NativeDatabase(
          file,
          setup: (raw) {
            expect(raw.select('PRAGMA user_version').single.values.single, 9);
            expect(
              raw.select("SELECT name FROM sqlite_master WHERE name='plugins'"),
              isEmpty,
            );
            expect(
              raw.select('PRAGMA table_info(feeds)').map((r) => r['name']),
              isNot(contains('identity_key')),
            );
            expect(
              raw.select('SELECT guid FROM articles').single['guid'],
              'guid/1',
            );
            raw.execute("UPDATE articles SET feed_id='f_keep'");
          },
        ),
      );
      addTearDown(retry.close);
      expect(
        (await retry.select(retry.articles).getSingle()).isBookmarked,
        isTrue,
      );
      expect((await retry.select(retry.feeds).getSingle()).isPaused, isTrue);
      expect(
        await retry.customSelect('PRAGMA foreign_key_check').get(),
        isEmpty,
      );
      expect(
        (await retry.customSelect("PRAGMA index_list('articles')").get()).map(
          (r) => r.read<String>('name'),
        ),
        contains('articles_feed_published'),
      );
    },
  );

  test(
    'v9 feeds/articles migrate without changing IDs, state, body or URL',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'wepseed-schema-v10-',
      );
      final file = File('${directory.path}/fixture.sqlite');
      final db = legacy(file);
      addTearDown(() async {
        await db.close();
        await directory.delete(recursive: true);
      });
      final old = await db.select(db.feeds).getSingle();
      expect(old.id, 'f_keep');
      expect(old.identityKey, 'standard:https://example.org/feed');
      expect(old.kind, 'standard');
      expect(old.isPaused, true);
      expect(old.etag, 'old');
      expect(old.consecutiveFailures, 2);
      expect(old.avgLatencyMs, 875);
      final article = await db.select(db.articles).getSingle();
      expect(article.id, 'a_keep');
      expect(article.guid, 'guid/1');
      expect(article.isRead && article.isBookmarked, true);
      expect(article.contentText, 'offline text');
      expect(article.bodyOrigin, 'unknown');
      expect(article.enclosureUrl, 'https://example.org/a.mp3');
      expect(
        await db.customSelect('PRAGMA foreign_key_check(articles)').get(),
        isEmpty,
      );
      final scope = await SceneRepository(db).getScope();
      expect(scope.id, allSceneId);
      expect(scope.feedIds, isNull);
      expect(scope.scenes, isEmpty);

      final pluginId = pluginFeedId('org.example.test', {'p': '1'});
      await db
          .into(db.feeds)
          .insert(
            FeedsCompanion.insert(
              id: pluginId,
              title: 'Plugin',
              url: old.url,
              createdAt: DateTime.now(),
              identityKey: Value(pluginId),
              pluginId: const Value('org.example.test'),
              kind: const Value('plugin'),
              paramsJson: const Value('{"p":"1"}'),
            ),
          );
      expect(await db.select(db.feeds).get(), hasLength(2));
      await expectLater(
        db
            .into(db.feeds)
            .insert(
              FeedsCompanion.insert(
                id: 'duplicate-url',
                title: 'Duplicate',
                url: old.url,
                createdAt: DateTime.now(),
              ),
            ),
        throwsA(anything),
      );

      // Reopening the upgraded fixture must not repeat or wipe the migration.
      await db.close();
      final reopened = AppDatabase(NativeDatabase(file));
      try {
        expect(await reopened.select(reopened.feeds).get(), hasLength(2));
        expect(
          (await reopened.select(reopened.articles).getSingle()).id,
          'a_keep',
        );
      } finally {
        await reopened.close();
      }
    },
  );

  test(
    'v9 migration preserves columns written before user_version advanced',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'wepseed-schema-v10-existing-column-',
      );
      final file = File('${directory.path}/fixture.sqlite');
      final db = legacy(
        file,
        existingBodyOrigin: true,
        existingAutoRefresh: true,
      );
      addTearDown(() async {
        await db.close();
        await directory.delete(recursive: true);
      });

      final article = await db.select(db.articles).getSingle();
      expect(article.id, 'a_keep');
      expect(article.bodyOrigin, 'unknown');
      expect((await SceneRepository(db).getScope()).id, allSceneId);
    },
  );

  test('identity canonicalizes sorted parameters, retains type boundaries', () {
    final a = pluginIdentityKey('org.example.one', {'z': ' ok ', 'a': 'value'});
    expect(a, pluginIdentityKey('org.example.one', {'a': 'value', 'z': 'ok'}));
    expect(
      a,
      isNot(pluginIdentityKey('org.example.one', {'a': 'value', 'z': 'new'})),
    );
    expect(
      a,
      isNot(pluginIdentityKey('org.example.two', {'a': 'value', 'z': 'ok'})),
    );
    expect(a, startsWith('plugin:'));
    expect(
      feedIdentityForUrl('https://a.example/feed'),
      startsWith('standard:'),
    );
  });

  test(
    'scene membership is relational, first creation and unclassified fallback',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = SceneRepository(db);
      final now = DateTime(2026, 12, 23, 12);
      for (var i = 0; i < 36; i++) {
        await db
            .into(db.feeds)
            .insert(
              FeedsCompanion.insert(
                id: 'f$i',
                title: 'Source $i',
                url: 'https://s$i.example.org/feed',
                createdAt: now,
              ),
            );
        await db
            .into(db.articles)
            .insert(
              ArticlesCompanion.insert(
                id: 'a$i',
                feedId: 'f$i',
                guid: 'g$i',
                title: 'Article $i',
                publishedAt: now,
                fetchedAt: now,
                isRead: Value(i == 0),
                isBookmarked: Value(i == 1),
              ),
            );
      }
      final ids = List.generate(8, (i) => 'f$i');
      final first = await repo.create('Learning', ids);
      var scope = await repo.getScope();
      expect(scope.id, first);
      expect(scope.feedIds, ids.toSet());
      expect(scope.unclassifiedCount, 28);
      final second = await repo.create('News', ['f0']);
      expect((await repo.getScope()).id, second);
      await repo.select(unclassifiedSceneId);
      expect((await repo.getScope()).feedIds, hasLength(28));
      await repo.addMembers(second, List.generate(28, (i) => 'f${i + 8}'));
      scope = await repo.getScope();
      expect(scope.id, second);
      expect(scope.unclassifiedCount, 0);
      final articles = DriftArticleRepository(db);
      expect(
        (await articles
            .watchScopedTimeline(
              sceneId: first,
              filter: const FeedFilter(),
              limit: 100,
            )
            .first),
        hasLength(8),
      );
      expect(
        (await articles
            .watchScopedTimeline(
              sceneId: second,
              filter: const FeedFilter(),
              limit: 100,
            )
            .first),
        hasLength(29),
      );
      final shared =
          (await articles
                  .watchScopedTimeline(
                    sceneId: second,
                    filter: const FeedFilter(readRange: FeedReadRange.read),
                    limit: 100,
                  )
                  .first)
              .single;
      expect(shared.id, 'a0');
      expect(shared.isRead, true);
      expect((await db.select(db.articles).get()).length, 36);
      await repo.setMembers(second, []);
      expect((await repo.getScope()).feedIds, isEmpty);
      expect(
        await articles
            .watchScopedTimeline(
              sceneId: second,
              filter: const FeedFilter(),
              limit: 100,
            )
            .first,
        isEmpty,
      );
      expect(
        await articles
            .watchScopedTimeline(
              sceneId: first,
              filter: const FeedFilter(restrictFeedIds: true),
              limit: 100,
            )
            .first,
        isEmpty,
      );
      expect(await articles.watchScopedUnreadCounts(second).first, isEmpty);
      expect(
        await articles
            .watchScopedTimeline(
              sceneId: allSceneId,
              filter: const FeedFilter(),
              limit: 100,
            )
            .first,
        isEmpty,
      );
      final plan = await db
          .customSelect(
            'EXPLAIN QUERY PLAN SELECT * FROM articles WHERE feed_id IN (SELECT feed_id FROM scene_feeds WHERE scene_id=?) ORDER BY published_at DESC LIMIT 8',
            variables: [Variable(first)],
          )
          .get();
      expect(
        plan.map((r) => r.read<String>('detail')).join(' '),
        contains('articles_feed_published'),
      );
      await repo.savePreferences(first, {'scrollOffset': 60.0});
      await repo.savePreferences(first, {
        'filter': {'onlyBookmarked': true},
      });
      await repo.select(first);
      scope = await repo.getScope();
      expect(scope.preferences['scrollOffset'], 60.0);
      expect(scope.preferences['filter'], {'onlyBookmarked': true});
      await repo.delete(first);
      expect((await repo.getScope()).id, second);
      await repo.delete(second);
      expect((await repo.getScope()).id, allSceneId);
      expect((await repo.getScope()).feedIds, isNull);
      expect(await db.select(db.articles).get(), hasLength(36));
    },
  );

  test(
    'scope stream notifies after selection changes and hides stale all scope',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = SceneRepository(db);
      final initial = await repo.watchScope().first;
      expect(initial.id, allSceneId);
      final events = <String>[];
      final sub = repo.watchScope().listen((s) => events.add(s.id));
      try {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final created = await repo.create('Empty', []);
        for (var i = 0; i < 40 && !events.contains(created); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(events, contains(created));
      } finally {
        await sub.cancel();
      }
    },
  );

  test(
    'pagination and cross-filter intersections are evaluated before limit',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final clock = DateTime(2026, 12, 23, 12);
      await db
          .into(db.feeds)
          .insert(
            FeedsCompanion.insert(
              id: 'fA',
              title: 'A',
              url: 'https://a.example.org/feed',
              createdAt: clock,
            ),
          );
      for (var i = 0; i < 10; i++) {
        await db
            .into(db.articles)
            .insert(
              ArticlesCompanion.insert(
                id: 'a$i',
                feedId: 'fA',
                guid: 'g$i',
                title: 'Title $i',
                publishedAt: clock.subtract(Duration(hours: i)),
                fetchedAt: clock,
                isBookmarked: Value(i >= 8),
                isRead: Value(i == 9),
              ),
            );
      }
      final repo = DriftArticleRepository(db);
      final rows = await repo
          .watchScopedTimeline(
            sceneId: allSceneId,
            filter: const FeedFilter(
              onlyBookmarked: true,
              readRange: FeedReadRange.read,
            ),
            limit: 1,
            now: clock,
          )
          .first;
      expect(rows.single.id, 'a9');
      expect(rows.single.isBookmarked, true);
      expect((await repo.watchScopedUnreadCounts(allSceneId).first)['fA'], 9);
    },
  );
  test(
    'visible streams react to membership edits within one selected scene',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime(2026, 12, 23);
      for (final id in ['x', 'y']) {
        await db
            .into(db.feeds)
            .insert(
              FeedsCompanion.insert(
                id: id,
                title: id,
                url: 'https://$id.example.org/feed',
                createdAt: now,
              ),
            );
        await db
            .into(db.articles)
            .insert(
              ArticlesCompanion.insert(
                id: 'a$id',
                feedId: id,
                guid: 'g$id',
                title: id,
                publishedAt: now,
                fetchedAt: now,
              ),
            );
      }
      final scenes = SceneRepository(db);
      final id = await scenes.create('Scope', ['x']);
      final articles = DriftArticleRepository(db);
      final feeds = StreamIterator(scenes.watchFeeds(id));
      final list = StreamIterator(
        articles.watchScopedTimeline(
          sceneId: id,
          filter: const FeedFilter(),
          limit: 100,
        ),
      );
      final unread = StreamIterator(articles.watchScopedUnreadCounts(id));
      Future<void> next(StreamIterator iterator) async {
        expect(
          await iterator.moveNext().timeout(const Duration(seconds: 5)),
          true,
        );
      }

      try {
        await next(feeds);
        await next(list);
        await next(unread);
        expect(feeds.current.map((f) => f.id), ['x']);
        expect(list.current.map((a) => a.source.id), ['x']);
        expect(unread.current.keys, ['x']);
        final waits = [next(feeds), next(list), next(unread)];
        await scenes.setMembers(id, ['y']);
        await Future.wait(waits);
        expect(feeds.current.map((f) => f.id), ['y']);
        expect(list.current.map((a) => a.source.id), ['y']);
        expect(unread.current.keys, ['y']);
      } finally {
        await Future.wait([feeds.cancel(), list.cancel(), unread.cancel()]);
      }
    },
  );
}
