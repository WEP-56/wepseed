import 'dart:io';
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/data/plugins/manifest.dart';
import 'package:wepseed/data/plugins/media_access.dart';
import 'package:wepseed/data/plugins/transport.dart';

const fixtureManifest = r'''
{"schemaVersion":1,"id":"org.example.media","version":"1.0.0","name":"媒体",
"origins":["https://media.example.org"],
"list":{"request":{"url":"https://media.example.org/feed"},"format":"json","items":"$.items",
"fields":{"title":{"path":"$.title"},"guid":{"path":"$.id"},"mediaType":{"path":"$.kind"},"enclosureUrl":{"path":"$.url"}}}}
''';

Future<Article> seed(
  AppDatabase db,
  PluginManifest manifest,
  String url, {
  String mime = 'audio/mpeg',
  int? length,
}) async {
  final now = DateTime.now();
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
  await db
      .into(db.feeds)
      .insert(
        FeedsCompanion.insert(
          id: 'plugin:fixture',
          title: 'Fixture',
          url: manifest.origins.first,
          identityKey: const Value('plugin:fixture'),
          kind: const Value('plugin'),
          pluginId: Value(manifest.id),
          createdAt: now,
        ),
      );
  await db
      .into(db.articles)
      .insert(
        ArticlesCompanion.insert(
          id: 'article-fixture',
          feedId: 'plugin:fixture',
          guid: 'g1',
          title: 'Song',
          publishedAt: now,
          fetchedAt: now,
          mediaType: const Value('audio'),
          enclosureUrl: Value(url),
          enclosureMime: Value(mime),
          enclosureLength: Value(length),
        ),
      );
  return Article(
    id: 'article-fixture',
    source: FeedSource(
      id: 'plugin:fixture',
      name: 'Fixture',
      domain: 'media.example.org',
      kind: 'plugin',
      pluginId: manifest.id,
    ),
    title: 'Song',
    summary: '',
    body: '',
    publishedAt: now,
    mediaType: ArticleMediaType.audio,
    enclosureUrl: url,
    enclosureMime: mime,
    enclosureLength: length,
  );
}

void main() {
  test('public MP3 through native-player session endpoint', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final m = PluginManifest.parse(
      File('docs/plugins/examples/lofi-radio.json').readAsStringSync(),
    );
    final article = await seed(
      db,
      m,
      'https://lofi.radio/songs/3%20A.M.%20Radio.mp3',
    );
    final relay = await PluginMediaStream.open(
      await PluginMediaAccess.authorize(db, article),
    );
    addTearDown(relay.dispose);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    final req = await client.getUrl(relay.uri);
    req.headers.set('Range', 'bytes=0-4095');
    final res = await req.close();
    expect(res.statusCode, anyOf(200, 206));
    expect((await res.first).isNotEmpty, true);
  }, skip: Platform.environment['WEPSEED_LIVE_LOFI_MEDIA'] != '1');
  test('media access follows the current article and plugin', () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      final article = await seed(
        db,
        PluginManifest.parse(fixtureManifest),
        'https://media.example.org/song.mp3',
        length: 834,
      );
      expect(article.hasPlayableMedia, isTrue);
      final access = await PluginMediaAccess.authorize(db, article);
      final revoked = Completer<void>();
      final watchers = access.watchRevocation(() {
        if (!revoked.isCompleted) revoked.complete();
      });
      await (db.update(db.articles)..where((t) => t.id.equals(article.id)))
          .write(const ArticlesCompanion(enclosureLength: Value(835)));
      await revoked.future.timeout(const Duration(seconds: 4));
      expect(await access.stillAuthorized(), isFalse);
      for (final w in watchers) {
        await w.cancel();
      }
      await (db.update(
        db.plugins,
      )).write(const PluginsCompanion(enabled: Value(false)));
      await expectLater(
        PluginMediaAccess.authorize(db, article),
        throwsA(isA<PluginFailure>()),
      );
    } finally {
      await db.close();
    }
  });
}
