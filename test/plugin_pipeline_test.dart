import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/plugins/manifest.dart';
import 'package:wepseed/data/plugins/scheduler.dart';
import 'package:wepseed/data/plugins/transport.dart';
import 'package:wepseed/data/repositories/drift_feed_repository.dart';
import 'package:wepseed/data/rss/rss_refresh_config.dart';

const pluginJson = r'''
{"schemaVersion":1,"id":"org.example.fixture","version":"1.0.0",
"name":"Fixture","origins":["https://example.org"],
"parameters":[{"key":"uid","label":"作者","type":"text","default":"42"}],
"list":{"request":{"url":"https://example.org/list?id={{params.uid}}&page={{page}}"},
"format":"json","items":"$.items",
"fields":{"guid":{"path":"$.id"},"title":{"path":"$.title"},"link":{"path":"$.link"},
"publishedAt":{"path":"$.date"},"summary":{"path":"$.summary"},
"contentText":{"path":"$.body"}}},
"detail":{"request":{"url":"{{link}}"},"format":"json",
"fields":{"contentText":{"path":"$.body"}}}}
''';

class FixtureTransport extends PluginTransport {
  FixtureTransport(super.db);
  final calls = <Uri>[];
  final validators = <String?>[];
  late FutureOr<String> Function(Uri) response;
  @override
  Future<PluginHttpResult> get(
    Uri uri, {
    Set<String>? allowedOrigins,
    int maxBytes = 5 * 1024 * 1024,
    Duration timeout = const Duration(seconds: 20),
    RssRefreshMode mode = RssRefreshMode.foreground,
    Map<String, String> headers = const {},
    String? etag,
    String? lastModified,
    dynamic responsePolicy,
    String format = 'json',
    String? taskKey,
    Future<bool> Function()? authorize,
  }) async {
    if (authorize != null && !await authorize()) {
      throw const PluginFailure(PluginFailureKind.stale, 'stale');
    }
    calls.add(uri);
    validators.add(etag);
    return PluginHttpResult(
      body: await response(uri),
      finalUrl: uri,
      etag: '"fixture"',
    );
  }
}

void main() {
  test('public IP check excludes special/private and IPv4-mapped IPv6', () {
    for (final text in [
      '127.0.0.1',
      '10.0.0.1',
      '192.168.1.1',
      '172.16.0.1',
      '169.254.169.254',
      '100.64.0.1',
      '0.0.0.0',
      '198.18.0.1',
      '192.0.2.1',
      '203.0.113.2',
      '198.51.100.2',
      '224.0.0.1',
      '::1',
      '::ffff:10.0.0.1',
      'fc00::1',
      'fe80::1',
      '2001:db8::1',
      '2002:0a00:0001::1',
    ]) {
      expect(
        PluginTransport.isPublicAddress(InternetAddress(text)),
        isFalse,
        reason: text,
      );
    }
    expect(PluginTransport.isPublicAddress(InternetAddress('8.8.8.8')), isTrue);
    expect(
      PluginTransport.isPublicAddress(InternetAddress('2606:4700::1111')),
      isTrue,
    );
    expect(
      () => PluginTransport.validateUri(Uri.parse('https://127.0.0.1/test')),
      throwsA(isA<PluginFailure>()),
    );
    expect(
      () => PluginTransport.validateUri(
        Uri.parse('https://evil.example/'),
        allowedOrigins: {'https://example.org'},
      ),
      throwsA(isA<PluginFailure>()),
    );
    expect(
      () => PluginTransport.validateUri(
        Uri.parse('https://user:password@example.org/'),
      ),
      throwsA(isA<PluginFailure>()),
    );
  });

  group('persisted host scheduler', () {
    late AppDatabase db;
    late DateTime now;
    late PluginScheduler scheduler;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      now = DateTime.utc(2026, 12, 23);
      scheduler = PluginScheduler(
        db,
        clock: () => now,
        sleep: (d) async {
          now = now.add(d);
        },
      );
    });
    tearDown(() async => db.close());
    test(
      'same host starts at least 3 seconds apart; distinct host no wait',
      () async {
        final starts = <DateTime>[];
        await scheduler.run('example.org', RssRefreshMode.foreground, () async {
          starts.add(now);
        });
        await scheduler.run(
          'other.example',
          RssRefreshMode.background,
          () async {
            starts.add(now);
          },
        );
        await scheduler.run('example.org', RssRefreshMode.foreground, () async {
          starts.add(now);
        });
        expect(starts[1], starts[0]);
        expect(
          starts[2].difference(starts[0]),
          greaterThanOrEqualTo(const Duration(seconds: 3)),
        );
        expect(
          await db.customSelect('SELECT * FROM plugin_leases').get(),
          isEmpty,
        );
      },
    );
    test(
      '429 honors long Retry-After and remains persisted in new scheduler',
      () async {
        final until = await scheduler.recordFailure(
          'example.org',
          rateLimited: true,
          retryAfter: '172800',
        );
        expect(until, now.add(const Duration(days: 2)));
        final other = PluginScheduler(db, clock: () => now);
        var count = 0;
        await expectLater(
          other.run('example.org', RssRefreshMode.foreground, () async {
            count++;
          }),
          throwsA(
            isA<PluginFailure>().having(
              (f) => f.kind,
              'kind',
              PluginFailureKind.cooldown,
            ),
          ),
        );
        expect(count, 0);
        await other.run('other.example', RssRefreshMode.foreground, () async {
          count++;
        });
        expect(count, 1);
        now = until.add(const Duration(seconds: 1));
        await other.run('example.org', RssRefreshMode.foreground, () async {
          count++;
        });
        expect(count, 2);
      },
    );
    test(
      'invalid Retry-After falls back and doubles, HTTP-date supported',
      () async {
        final first = await scheduler.recordFailure(
          'example.org',
          rateLimited: true,
          retryAfter: 'bogus',
        );
        expect(first.difference(now), const Duration(minutes: 15));
        now = first;
        final second = await scheduler.recordFailure(
          'example.org',
          rateLimited: true,
        );
        expect(second.difference(now), const Duration(minutes: 30));
        final later = now.add(const Duration(hours: 2));
        expect(
          PluginScheduler.parseRetryAfter(HttpDate.format(later), now),
          later,
        );
      },
    );
  });

  group('plugin pipeline', () {
    late AppDatabase db;
    late File file;
    late FixtureTransport transport;
    late DriftFeedRepository repo;
    late PluginManifest manifest;
    late DateTime now;
    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('wepseed-pipeline');

      file = File('${dir.path}/pipeline.db');
      db = AppDatabase(NativeDatabase(file));
      transport = FixtureTransport(db);
      now = DateTime.utc(2026, 12, 23, 1);
      repo = DriftFeedRepository(
        db,
        pluginTransport: transport,
        clock: () => now,
      );
      manifest = PluginManifest.parse(pluginJson);
      await db
          .into(db.plugins)
          .insert(
            PluginsCompanion.insert(
              id: manifest.id,
              manifestJson: manifest.rawJson,
              version: manifest.version,
              sourceType: 'paste',
              enabled: const Value(true),
            ),
          );
    });
    tearDown(() async {
      repo.dispose();
      await db.close();
      await file.parent.delete(recursive: true);
    });
    test('offline reopen, cache purge and history resume after refresh', () async {
      const first =
          '{"items":[{"id":"g1","title":"A","link":"https://example.org/p/1","summary":"S"}]}';
      transport.response = (_) => first;
      final id = await repo.addPluginFeed(
        await repo.previewPlugin(manifest, {}),
      );
      final article = await db.select(db.articles).getSingle();
      await db
          .update(db.articles)
          .write(
            const ArticlesCompanion(
              isRead: Value(true),
              isBookmarked: Value(true),
            ),
          );
      transport.response = (_) => '{"body":"cached"}';
      await repo.loadDetail(article.id);
      transport.response = (_) =>
          '{"items":[{"id":"g2","title":"B","link":"https://example.org/p/2"}]}';
      expect(await repo.loadMoreHistory(id), 1);
      repo.dispose();
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      transport = FixtureTransport(db)
        ..response = (_) =>
            throw const PluginFailure(PluginFailureKind.offline, 'offline');
      repo = DriftFeedRepository(
        db,
        pluginTransport: transport,
        clock: () => now,
      );
      Future<ArticleRow> read() => (db.select(
        db.articles,
      )..where((a) => a.id.equals(article.id))).getSingle();
      await repo.loadDetail(article.id);
      final cached = await read();
      expect(cached.contentText, 'cached');
      await repo.clearDetailCache();
      expect(transport.calls, isEmpty);
      await expectLater(
        repo.loadDetail(article.id),
        throwsA(isA<PluginFailure>()),
      );
      final cleared = await read();
      expect(cleared.contentText, '');
      expect(
        [
          cleared.title,
          cleared.summary,
          cleared.link,
          cleared.publishedAt,
          cleared.isRead,
          cleared.isBookmarked,
        ],
        ['A', 'S', article.link, article.publishedAt, true, true],
      );
      expect(await db.select(db.articles).get(), hasLength(2));
      transport.response = (_) => first;
      await repo.refreshFeed(id);
      expect(transport.calls.last.queryParameters['page'], '1');
      await repo.loadMoreHistory(id);
      expect(transport.calls.last.queryParameters['page'], '3');
    });
    test(
      'preview reused, identity stable, detail lazy/cache, refresh preserves state/date',
      () async {
        transport.response = (url) =>
            '{"items":[{"id":"g1","title":"A","link":"https://example.org/p/1","summary":"S"}]}';
        final preview = await repo.previewPlugin(manifest, {});
        expect(transport.calls, hasLength(1));
        final id = await repo.addPluginFeed(preview, title: '我的源');
        expect(await repo.addPluginFeed(preview), id);
        expect(transport.calls, hasLength(1));
        final article = await db.select(db.articles).getSingle();
        await (db.update(
          db.articles,
        )..where((t) => t.id.equals(article.id))).write(
          const ArticlesCompanion(
            isRead: Value(true),
            isBookmarked: Value(true),
          ),
        );
        transport.response = (url) => '{"body":"正文缓存"}';
        await Future.wait([
          repo.loadDetail(article.id),
          repo.loadDetail(article.id),
        ]);
        expect(transport.calls, hasLength(2));
        expect((await db.select(db.articles).getSingle()).contentText, '正文缓存');
        await repo.loadDetail(article.id);
        expect(transport.calls, hasLength(2));
        now = now.add(const Duration(days: 1));
        transport.response = (url) =>
            '{"items":[{"id":"g1","title":"A2","link":"https://example.org/p/1"}]}';
        await repo.refreshFeed(id);
        final after = await db.select(db.articles).getSingle();
        expect(after.contentText, '正文缓存');
        expect(after.publishedAt, article.publishedAt);
        expect(after.isRead, isTrue);
        expect(after.isBookmarked, isTrue);
        expect((await db.select(db.feeds).getSingle()).title, '我的源');
        expect(await repo.detailCacheBytes(), greaterThan(0));
        expect(await repo.clearDetailCache(), greaterThan(0));
        expect((await db.select(db.articles).getSingle()).contentText, '');
        final cleared = await db.select(db.articles).getSingle();
        expect(cleared.isRead, isTrue);
        expect(cleared.isBookmarked, isTrue);
        expect(cleared.title, 'A2');
      },
    );
    test(
      'history retries same page, deduplicates clicks, exhausts duplicates',
      () async {
        transport.response = (url) =>
            '{"items":[{"id":"g1","title":"A","link":"https://example.org/p/1"}]}';
        final id = await repo.addPluginFeed(
          await repo.previewPlugin(manifest, {}),
        );
        transport.response = (url) =>
            throw const PluginFailure(PluginFailureKind.timeout, 'timeout');
        await expectLater(
          repo.loadMoreHistory(id),
          throwsA(isA<PluginFailure>()),
        );
        expect((await db.select(db.feeds).getSingle()).historyPage, 1);
        transport.response = (url) =>
            '{"items":[{"id":"g2","title":"B","link":"https://example.org/p/2"}]}';
        expect(
          await Future.wait([
            repo.loadMoreHistory(id),
            repo.loadMoreHistory(id),
          ]),
          [1, 1],
        );
        expect(transport.calls.last.queryParameters['page'], '2');
        expect((await db.select(db.feeds).getSingle()).historyPage, 2);
        expect(await repo.loadMoreHistory(id), 0);
        expect(
          (await db.select(db.feeds).getSingle()).historyExhausted,
          isTrue,
        );
        expect(await db.select(db.articles).get(), hasLength(2));
        final count = transport.calls.length;
        await repo.loadMoreHistory(id);
        expect(transport.calls.length, count);
      },
    );
    test(
      'manifest must be enabled; old in-flight preview cannot be inserted',
      () async {
        transport.response = (_) =>
            '{"items":[{"id":"g1","title":"A","link":"https://example.org/p/1"}]}';
        final preview = await repo.previewPlugin(manifest, {});
        await (db.update(db.plugins)..where((t) => t.id.equals(manifest.id)))
            .write(const PluginsCompanion(enabled: Value(false)));
        await expectLater(
          repo.previewPlugin(manifest, {}),
          throwsA(isA<PluginFailure>()),
        );
        await expectLater(
          repo.addPluginFeed(preview),
          throwsA(isA<PluginFailure>()),
        );
        expect(await db.select(db.feeds).get(), isEmpty);
        expect(transport.calls, hasLength(1));
      },
    );
    test('empty explicit scope does not refresh all', () async {
      transport.response = (_) =>
          '{"items":[{"id":"g1","title":"A","link":"https://example.org/p/1"}]}';
      await repo.addPluginFeed(await repo.previewPlugin(manifest, {}));
      await repo.refreshAll(feedIds: const []);
      expect(transport.calls, hasLength(1));
    });
    test(
      'automatic hot/cold interval uses plugin floor and returns only hot new IDs',
      () async {
        // Large plugin floor must apply to both hot and cold paths.
        final slowJson = pluginJson.replaceFirst(
          '"name":"Fixture"',
          '"name":"Fixture","refresh":{"minIntervalMinutes":240}',
        );
        manifest = PluginManifest.parse(slowJson);
        await (db.update(db.plugins)..where((t) => t.id.equals(manifest.id)))
            .write(PluginsCompanion(manifestJson: Value(manifest.rawJson)));
        transport.response = (_) =>
            '{"items":[{"id":"g1","title":"A","link":"https://example.org/p/1"}]}';
        final hot = await repo.addPluginFeed(
          await repo.previewPlugin(manifest, {'uid': 'hot'}),
        );
        final cold = await repo.addPluginFeed(
          await repo.previewPlugin(manifest, {'uid': 'cold'}),
        );
        now = now.add(const Duration(minutes: 270));
        transport.response = (_) =>
            '{"items":[{"id":"g2","title":"B","link":"https://example.org/p/2"}]}';
        final added = await repo.refreshDue(
          wifiOnly: false,
          refreshMinutes: 15,
          activeFeedIds: {hot},
          mode: RssRefreshMode.foreground,
        );
        expect(added, hasLength(1));
        expect(transport.calls.last.queryParameters['id'], 'hot');
        expect(transport.calls, hasLength(3));
        now = now.add(
          const Duration(minutes: 270),
        ); // 540m since cold, 270 since hot
        transport.response = (_) =>
            '{"items":[{"id":"g3","title":"C","link":"https://example.org/p/3"}]}';
        final next = await repo.refreshDue(
          wifiOnly: false,
          refreshMinutes: 15,
          activeFeedIds: {hot},
          mode: RssRefreshMode.foreground,
        );
        expect(next, hasLength(1));
        expect(transport.calls, hasLength(5));
        expect(
          (await db.select(db.articles).get()).where((r) => r.feedId == cold),
          hasLength(2),
        );
      },
    );

    test('scene switches while queued prevent obsolete hot refresh', () async {
      transport.response = (_) =>
          '{"items":[{"id":"g1","title":"A","link":"https://example.org/p/1"}]}';
      final hot = await repo.addPluginFeed(
        await repo.previewPlugin(manifest, {}),
      );
      now = now.add(const Duration(minutes: 25));
      var reads = 0;
      final ids = await repo.refreshDue(
        wifiOnly: false,
        refreshMinutes: 15,
        activeFeedIds: {hot},
        mode: RssRefreshMode.foreground,
        currentActiveFeedIds: () async => ++reads <= 2 ? {hot} : <String>{},
      );
      expect(ids, isEmpty);
      expect(transport.calls, hasLength(1));
      expect((await db.select(db.articles).get()), hasLength(1));
    });

    test('old in-flight fetch cannot write after plugin disabled', () async {
      transport.response = (_) =>
          '{"items":[{"id":"g1","title":"A","link":"https://example.org/p/1"}]}';
      final id = await repo.addPluginFeed(
        await repo.previewPlugin(manifest, {}),
      );
      final started = Completer<void>();
      final body = Completer<String>();
      transport.response = (_) {
        started.complete();
        return body.future;
      };
      final refresh = repo.refreshFeed(id);
      final expected = expectLater(refresh, throwsA(isA<PluginFailure>()));
      await started.future;
      await (db.update(db.plugins)..where((t) => t.id.equals(manifest.id)))
          .write(const PluginsCompanion(enabled: Value(false)));
      body.complete(
        '{"items":[{"id":"g2","title":"B","link":"https://example.org/p/2"}]}',
      );
      await expected;
      expect(await db.select(db.articles).get(), hasLength(1));
    });
  });
}
