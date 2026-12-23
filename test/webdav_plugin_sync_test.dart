import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wepseed/core/background/background_refresh_service.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/plugins/manifest.dart';
import 'package:wepseed/data/repositories/scene_repository.dart';
import 'package:wepseed/data/repositories/drift_feed_repository.dart';
import 'package:wepseed/data/rss/rss_client.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/data/rss/feed_identity.dart';
import 'package:wepseed/data/webdav_sync.dart';

String manifest({
  String id = 'org.example.author',
  String version = '1.0.0',
  bool extraOrigin = false,
}) => jsonEncode({
  'schemaVersion': 1,
  'id': id,
  'version': version,
  'name': 'Authors',
  'origins': [
    'https://example.org',
    if (extraOrigin) 'https://extra.example.org',
  ],
  'parameters': [
    {'key': 'uid', 'label': 'Author', 'type': 'text'},
  ],
  'list': {
    'request': {'url': 'https://example.org/{{params.uid}}'},
    'format': 'json',
    'items': r'$.items',
    'fields': {
      'title': {'path': r'$.title'},
      'guid': {'path': r'$.id'},
    },
  },
});

class _Dav {
  String? body;
  int puts = 0;
  http.Client get client => MockClient((req) async {
    expect(req.url.path, '/dav/wepseed-v1.json');
    expect(req.followRedirects, false);
    if (req.method == 'GET') {
      return body == null
          ? http.Response('', 404)
          : http.Response.bytes(
              utf8.encode(body!),
              200,
              headers: {'etag': '"revision"'},
            );
    }
    expect(
      req.headers[body == null ? 'If-None-Match' : 'If-Match'],
      body == null ? '*' : '"revision"',
    );
    puts++;
    body = utf8.decode(req.bodyBytes);
    return http.Response('', 201);
  });
}

Future<String> addPluginFeed(
  AppDatabase db,
  String uid, {
  String id = 'org.example.author',
}) async {
  final params = {'uid': uid};
  final feed = pluginFeedId(id, params);
  await db
      .into(db.feeds)
      .insert(
        FeedsCompanion.insert(
          id: feed,
          title: 'Author $uid',
          url: 'https://example.org/$uid',
          kind: const Value('plugin'),
          identityKey: Value(feed),
          pluginId: Value(id),
          paramsJson: Value(jsonEncode(params)),
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      );
  return feed;
}

Future<void> install(
  AppDatabase db,
  String raw, {
  String? url,
  bool share = false,
}) async {
  final p = PluginManifest.parse(raw);
  await db
      .into(db.plugins)
      .insert(
        PluginsCompanion.insert(
          id: p.id,
          version: p.version,
          manifestJson: p.rawJson,
          sourceType: 'paste',
          enabled: const Value(true),
          autoUpdate: Value(url != null),
          updateUrl: Value(url),
          shareUpdateUrl: Value(share),
        ),
      );
}

void main() {
  test(
    'damaged bookmark history recovers deletions or asks before union',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final dir = await Directory.systemTemp.createTemp('wepseed-history');
      final dav = _Dav();
      addTearDown(() async {
        await db.close();
        await dir.delete(recursive: true);
      });
      await install(db, manifest());
      final feed = await addPluginFeed(db, '1');
      final now = DateTime.utc(2026);
      final id = articleIdForGuid(feed, 'first');
      await db
          .into(db.articles)
          .insert(
            ArticlesCompanion.insert(
              id: id,
              feedId: feed,
              guid: 'first',
              title: 'First',
              publishedAt: now,
              fetchedAt: now,
              isBookmarked: const Value(true),
            ),
          );
      Future<String> sync({bool? recover}) => WebDavSync(db, dav.client).run(
        'https://dav.example.org/dav/',
        'u',
        'pw',
        directory: dir,
        confirmBookmarkRecovery: recover == null ? null : () async => recover,
      );
      await sync();
      final file = dir.listSync().whereType<File>().singleWhere(
        (f) => f.path.endsWith('.json'),
      );
      final backup = File('${file.path}.bak');
      final savedSnapshot = dav.body;
      await file.writeAsString('["');
      await db
          .update(db.articles)
          .write(const ArticlesCompanion(isBookmarked: Value(false)));
      await sync();
      expect(LibrarySnapshot.decode(dav.body!).saved, isEmpty);
      expect(await file.readAsString(), '[]');
      dav.body = savedSnapshot;
      await file.writeAsString('[123]');
      await backup.writeAsBytes([0xff]);
      await expectLater(sync(), throwsA(isA<SyncError>()));
      await expectLater(sync(recover: false), throwsA(isA<SyncError>()));
      expect(dav.puts, 2);
      expect((await db.select(db.articles).getSingle()).isBookmarked, isFalse);
      await sync(recover: true);
      expect((await db.select(db.articles).getSingle()).isBookmarked, isTrue);
      expect(jsonDecode(await file.readAsString()), [id]);
      expect(await backup.readAsString(), await file.readAsString());
    },
  );

  test(
    'revoking public-link sync removes the previously exported exact link',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final dir = await Directory.systemTemp.createTemp('wepseed-link-share');
      final dav = _Dav();
      addTearDown(() async {
        await db.close();
        await dir.delete(recursive: true);
      });
      const url = 'https://example.org/public.json';
      await install(db, manifest(), url: url, share: true);
      final sync = WebDavSync(db, dav.client);
      Future<String> run() => sync.run(
        'https://dav.example.org/dav/',
        'u',
        'pw',
        directory: dir,
        confirmPlugins: (_) async => throw StateError('must not reprompt'),
      );
      await run();
      expect(
        LibrarySnapshot.decode(
          dav.body!,
        ).plugins['org.example.author']!.updateUrl,
        url,
      );
      await db
          .update(db.plugins)
          .write(const PluginsCompanion(shareUpdateUrl: Value(false)));
      await run();
      expect(
        LibrarySnapshot.decode(
          dav.body!,
        ).plugins['org.example.author']!.updateUrl,
        isNull,
      );
      final row = await db.select(db.plugins).getSingle();
      expect(row.updateUrl, url);
      expect(row.shareUpdateUrl, false);
      expect(row.enabled, true);
    },
  );

  test(
    'Wi-Fi preference and auto-refresh stop unattended content, manual stays explicit',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      var requests = 0;
      final repo = DriftFeedRepository(
        db,
        client: RssClient(
          client: MockClient((_) async {
            requests++;
            return http.Response(
              '<rss version="2.0"><channel><title>RSS</title><item><guid>one</guid><title>A</title></item></channel></rss>',
              200,
            );
          }),
        ),
      );
      addTearDown(() async {
        repo.dispose();
        await db.close();
      });
      const url = 'https://example.org/rss';
      final id = feedIdForUrl(url);
      await db
          .into(db.feeds)
          .insert(
            FeedsCompanion.insert(
              id: id,
              title: 'RSS',
              url: url,
              createdAt: DateTime.utc(2026, 1, 1),
            ),
          );
      expect(
        await refreshScheduledSources(
          db,
          repo,
          const AppSettings(wifiOnly: true),
        ),
        isEmpty,
      );
      expect(
        await refreshScheduledSources(
          db,
          repo,
          const AppSettings(autoRefresh: false),
        ),
        isEmpty,
      );
      expect(requests, 0);
      // Manual action confirms intent through UI; the existing setting refers
      // to automatic/background fetching and does not alter explicit refresh.
      await repo.refreshFeed(id);
      expect(requests, 1);
    },
  );
  test(
    'offline portable manifests, shared scenes and denied activation survive round trips',
    () async {
      final a = AppDatabase(NativeDatabase.memory());
      final b = AppDatabase(NativeDatabase.memory());
      final dir = await Directory.systemTemp.createTemp('wepseed-sync-v2');
      final dirB = await Directory('${dir.path}/b').create();
      final dav = _Dav();
      addTearDown(() async {
        await a.close();
        await b.close();
        await dir.delete(recursive: true);
      });
      await install(
        a,
        manifest(),
        url: 'https://example.org/plugin.json?token=private-token',
        share: true,
      );
      await install(
        a,
        manifest(id: 'org.example.unused'),
        url: 'https://example.org/opaque-path-secret/plugin.json',
      );
      final f1 = await addPluginFeed(a, '42');
      final f2 = await addPluginFeed(a, '87');
      final scenes = SceneRepository(a);
      final study = await scenes.create('Study', [f1]);
      final news = await scenes.create('News', [f1, f2]);

      final readId = articleIdForGuid(f2, 'later');
      final savedId = articleIdForGuid(f1, 'saved');
      final now = DateTime.utc(2026, 1, 2);
      await a
          .into(a.articles)
          .insert(
            ArticlesCompanion.insert(
              id: readId,
              feedId: f2,
              guid: 'later',
              title: 'Later',
              publishedAt: now,
              fetchedAt: now,
              isRead: const Value(true),
              readAt: Value(now),
            ),
          );
      await a
          .into(a.articles)
          .insert(
            ArticlesCompanion.insert(
              id: savedId,
              feedId: f1,
              guid: 'saved',
              title: 'Saved',
              publishedAt: now,
              fetchedAt: now,
              isBookmarked: const Value(true),
              contentHtml: const Value(
                '<p>Saved text</p><img src="https://example.org/a.png"/>',
              ),
              imageUrl: const Value('https://example.org/a.png'),
            ),
          );

      Future<String> sync(AppDatabase db, {bool? approve}) =>
          WebDavSync(db, dav.client).run(
            'https://dav.example.org/dav/',
            'u',
            'pw',
            directory: db == a ? dir : dirB,
            confirmPlugins: approve == null
                ? null
                : (items) async {
                    expect(items.map((r) => r.plugin.manifest.id).toSet(), {
                      'org.example.author',
                      'org.example.unused',
                    });
                    return approve;
                  },
          );

      await sync(a);
      expect(jsonDecode(dav.body!)['version'], 2);
      expect(dav.body, isNot(contains('private-token')));
      expect(dav.body, isNot(contains('opaque-path-secret')));
      expect(dav.body, isNot(contains('autoUpdate')));
      expect(dav.body, isNot(contains('enabled')));
      await sync(b, approve: false);
      final imported = await b.select(b.plugins).get();
      expect(imported.length, 2);
      expect(imported.every((p) => !p.enabled && !p.autoUpdate), true);
      expect(
        (await b.select(b.feeds).get()).every(
          (f) => f.runStatus == 'needsApproval',
        ),
        true,
      );
      expect(await SceneRepository(b).members(study), {f1});
      expect(await SceneRepository(b).members(news), {f1, f2});
      // The not-yet-seen ordinary article's read timestamp is persisted without
      // syncing its body or requiring its source to execute.
      expect((await b.select(b.articles).get()).single.id, savedId);
      expect((await b.select(b.articles).getSingle()).imageUrl, isNull);
      expect((await b.select(b.syncedArticleReads).getSingle()).id, readId);
      await sync(b, approve: false);
      final encoded = jsonDecode(dav.body!) as Map;
      expect((encoded['plugins'] as Map).length, 2);
      await sync(b, approve: true);
      expect(
        (await b.select(b.plugins).get()).every(
          (p) => p.enabled && !p.autoUpdate,
        ),
        true,
      );
      expect(
        (await b.select(b.feeds).get()).every((f) => f.runStatus == 'ready'),
        true,
      );
    },
  );

  test('v1 restores into zero scenes and future formats never PUT', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final dir = await Directory.systemTemp.createTemp('wepseed-sync-v1');
    final dav = _Dav()
      ..body = jsonEncode({
        'version': 1,
        'feeds': {'https://example.org/rss': 'Legacy'},
        'read': {},
        'saved': [],
      });
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final service = WebDavSync(db, dav.client);
    Future<String> run() =>
        service.run('https://dav.example.org/dav/', 'u', 'pw', directory: dir);
    await run();
    expect(
      (await db.select(db.feeds).getSingle()).id,
      feedIdForUrl('https://example.org/rss'),
    );
    expect((await SceneRepository(db).getScope()).isAll, true);
    expect(jsonDecode(dav.body!)['version'], 2);
    dav.body = '{"version":3,"feeds":{},"read":{},"saved":[]}';
    final writes = dav.puts;
    await expectLater(run(), throwsA(isA<SyncError>()));
    expect(dav.puts, writes);
    expect((await db.select(db.feeds).get()).length, 1);
  });

  test(
    'same-id expanded version requires approval; deny retains exact local and remote manifests',
    () async {
      final a = AppDatabase(NativeDatabase.memory());
      final b = AppDatabase(NativeDatabase.memory());
      final dir = await Directory.systemTemp.createTemp(
        'wepseed-sync-conflict',
      );
      final dirB = await Directory('${dir.path}/b').create();
      final dav = _Dav();
      addTearDown(() async {
        await a.close();
        await b.close();
        await dir.delete(recursive: true);
      });
      await install(
        a,
        manifest(version: '2.0.0', extraOrigin: true),
        url: 'https://example.org/new.json',
        share: true,
      );
      await install(
        b,
        manifest(version: '1.0.0'),
        url: 'https://example.org/old.json',
        share: true,
      );
      await addPluginFeed(a, '42');
      await addPluginFeed(b, '87');
      await WebDavSync(
        a,
        dav.client,
      ).run('https://dav.example.org/dav/', 'u', 'pw', directory: dir);
      await WebDavSync(b, dav.client).run(
        'https://dav.example.org/dav/',
        'u',
        'pw',
        directory: dirB,
        confirmPlugins: (reviews) async {
          expect(reviews.single.plugin.manifest.version, '2.0.0');
          expect(reviews.single.previous!.manifest.version, '1.0.0');
          return false;
        },
      );
      final row = await b.select(b.plugins).getSingle();
      expect(row.version, '1.0.0');
      expect(row.enabled, false);
      expect(row.candidateUpdateUrl, 'https://example.org/new.json');
      expect(
        LibrarySnapshot.decode(
          dav.body!,
        ).plugins['org.example.author']!.updateUrl,
        'https://example.org/new.json',
      );
      expect(PluginManifest.parse(row.candidateManifestJson!).version, '2.0.0');
      expect((await b.select(b.feeds).get()).length, 2);
      final remote = LibrarySnapshot.decode(dav.body!);
      expect(remote.plugins['org.example.author']!.manifest.version, '2.0.0');
    },
  );

  test(
    'notifications are only current-run IDs and recheck current scene per delivery',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final f1 = await addPluginFeed(db, '42');
      final f2 = await addPluginFeed(db, '87');
      final scene = SceneRepository(db);
      final s1 = await scene.create('One', [f1]);
      final s2 = await scene.create('Two', [f2]);
      await scene.select(s1);
      final first = articleIdForGuid(f1, 'new');
      final off = articleIdForGuid(f2, 'new');
      final notInRun = articleIdForGuid(f1, 'older');
      final now = DateTime.utc(2026, 1, 1);
      for (final pair in [
        (first, f1, 'new'),
        (off, f2, 'new'),
        (notInRun, f1, 'older'),
      ]) {
        await db
            .into(db.articles)
            .insert(
              ArticlesCompanion.insert(
                id: pair.$1,
                feedId: pair.$2,
                guid: pair.$3,
                title: 'Article',
                publishedAt: now,
                fetchedAt: now,
              ),
            );
      }
      final posted = <String>[];
      await notifyFreshArticles(
        db,
        {first, off},
        show: (id, name, title) async {
          posted.add(id);
        },
      );
      expect(posted, [first]);
      await scene.select(s2);
      posted.clear();
      await notifyFreshArticles(
        db,
        {first},
        show: (id, name, title) async {
          posted.add(id);
        },
      );
      expect(posted, isEmpty);
    },
  );
}
