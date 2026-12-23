import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/plugins/manifest.dart';
import 'package:wepseed/data/plugins/registry.dart';
import 'package:wepseed/data/plugins/transport.dart';
import 'package:wepseed/data/rss/feed_identity.dart';
import 'package:wepseed/data/rss/rss_refresh_config.dart';

String manifest(String version, {String origin = 'https://example.org'}) =>
    jsonEncode({
      'schemaVersion': 1,
      'id': 'org.example.registry',
      'version': version,
      'name': 'Registry',
      'origins': [origin],
      'parameters': [
        {'key': 'user', 'label': 'User', 'type': 'text', 'default': '42'},
      ],
      'list': {
        'request': {'url': '$origin/posts?user={{params.user}}'},
        'format': 'json',
        'items': r'$.posts',
        'fields': {
          'guid': {'path': r'$.id'},
          'title': {'path': r'$.title'},
        },
      },
    });

class FixtureRegistryTransport extends PluginTransport {
  FixtureRegistryTransport(super.db);
  final calls = <Uri>[];
  final requests = <String?>[];
  String? body;
  Uri? finalUrl;
  bool notModified = false;
  Future<void> Function()? beforeAuthorize, beforeReturn;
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
    await beforeAuthorize?.call();
    if (authorize != null && !await authorize()) {
      throw StateError('unauthorized');
    }
    calls.add(uri);
    requests.add(etag);
    await beforeReturn?.call();
    return PluginHttpResult(
      body: notModified ? null : body,
      finalUrl: finalUrl ?? uri,
      notModified: notModified,
      etag: '"candidate"',
    );
  }
}

void main() {
  late AppDatabase db;
  late FixtureRegistryTransport transport;
  late PluginRegistry registry;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    transport = FixtureRegistryTransport(db);
    registry = PluginRegistry(db, transport: transport);
  });
  tearDown(() => db.close());
  test('failed and unchanged downloads preserve the active manifest', () async {
    final original = PluginManifest.parse(manifest('1.9.0'));
    await registry.install(
      original,
      sourceType: 'link',
      updateUrl: Uri.parse('https://publisher.org/plugin.json'),
      etag: '"old"',
    );
    transport.notModified = true;
    expect(await registry.check(original.id), PluginUpdateResult.unchanged);
    expect(transport.requests.single, '"old"');
    transport.notModified = false;
    for (final body in [
      '<html>missing file</html>',
      manifest('1.8.0'),
      manifest('2.0.0').replaceFirst(original.id, 'org.example.imposter'),
    ]) {
      transport.body = body;
      await expectLater(registry.check(original.id), throwsFormatException);
      expect(
        (await registry.plugin(original.id))!.manifestJson,
        original.rawJson,
      );
    }
    transport.beforeReturn = () async => throw StateError('connection lost');
    await expectLater(registry.check(original.id), throwsStateError);
    expect(
      (await registry.plugin(original.id))!.manifestJson,
      original.rawJson,
    );
  });

  test(
    'activation transaction failure keeps old version and permits retry',
    () async {
      final original = PluginManifest.parse(manifest('1.9.0'));
      await registry.install(
        original,
        sourceType: 'link',
        updateUrl: Uri.parse('https://publisher.org/plugin.json'),
      );
      await db.customStatement(
        "CREATE TRIGGER fail_activation BEFORE UPDATE OF version ON plugins "
        "WHEN NEW.version='1.10.0' BEGIN SELECT RAISE(ABORT,'simulated interruption'); END",
      );
      transport.body = manifest('1.10.0');
      await expectLater(registry.check(original.id), throwsA(anything));
      expect(
        (await registry.plugin(original.id))!.manifestJson,
        original.rawJson,
      );
      await db.customStatement('DROP TRIGGER fail_activation');
      expect(await registry.check(original.id), PluginUpdateResult.updated);
      await registry.rollback(original.id);
      expect(
        (await registry.plugin(original.id))!.manifestJson,
        original.rawJson,
      );
    },
  );

  test(
    'manual install; update compatibility, authorization and rollback keep identity',
    () async {
      final initial = PluginManifest.parse(manifest('1.9.0'));
      final url = Uri.parse('https://publisher.org/plugin.json');
      await registry.install(
        initial,
        sourceType: 'link',
        updateUrl: url,
        autoUpdate: true,
        etag: '"old"',
      );
      final key = pluginIdentityKey(initial.id, {'user': '42'});
      await db
          .into(db.feeds)
          .insert(
            FeedsCompanion.insert(
              id: key,
              title: 'custom title',
              url: 'https://example.org/posts',
              createdAt: DateTime.utc(2026),
              kind: const Value('plugin'),
              pluginId: Value(initial.id),
              identityKey: Value(key),
              paramsJson: const Value('{"user":"42"}'),
              etag: const Value('feed-cache'),
            ),
          );
      transport.body = manifest('1.10.0');
      expect(await registry.check(initial.id), PluginUpdateResult.updated);
      expect((await registry.plugin(initial.id))!.version, '1.10.0');
      expect(transport.requests.single, '"old"');
      final feed = (await registry.related(initial.id)).single;
      expect(feed.id, key);
      expect(feed.title, 'custom title');
      expect(feed.etag, isNull);
      transport.body = manifest('1.11.0', origin: 'https://other.example.org');
      expect(
        await registry.check(initial.id),
        PluginUpdateResult.requiresApproval,
      );
      final pending = (await registry.plugin(initial.id))!;
      expect(pending.version, '1.10.0');
      expect(pending.candidateManifestJson, isNotNull);
      await registry.approveCandidate(pending);
      expect((await registry.plugin(initial.id))!.version, '1.11.0');
      await registry.rollback(initial.id);
      expect((await registry.plugin(initial.id))!.version, '1.10.0');
      expect(await registry.check(initial.id), PluginUpdateResult.blocked);
      await registry.uninstall(initial.id);
      expect(await registry.plugin(initial.id), isNull);
      expect(
        (await registry.related(initial.id)).single.runStatus,
        'missingPlugin',
      );
      await registry.install(initial, sourceType: 'paste');
      expect((await registry.related(initial.id)).single.runStatus, 'ready');
    },
  );
  test(
    'same version change and publisher swap never replace valid installed version',
    () async {
      final original = PluginManifest.parse(manifest('1.0.0'));
      await registry.install(
        original,
        sourceType: 'link',
        updateUrl: Uri.parse('https://publisher.org/plugin.json'),
      );
      transport.body = manifest('1.0.0', origin: 'https://evil.example.org');
      await expectLater(registry.check(original.id), throwsFormatException);
      expect(
        (await registry.plugin(original.id))!.manifestJson,
        original.rawJson,
      );
      await expectLater(
        registry.install(
          PluginManifest.parse(manifest('1.1.0')),
          sourceType: 'link',
          updateUrl: Uri.parse('https://elsewhere.org/plugin.json'),
        ),
        throwsFormatException,
      );
      expect((await registry.plugin(original.id))!.version, '1.0.0');
    },
  );
  test(
    'directory subscribe only saves directory; invalid update keeps previous catalog',
    () async {
      final url = Uri.parse('https://publisher.org/releases/index.json');
      final finalUrl = Uri.parse('https://mirror.org/catalog/index.json');
      transport.finalUrl = finalUrl;
      transport.body =
          '{"schemaVersion":1,"type":"wepseed-plugin-index","name":"Directory","plugins":[{"id":"org.example.registry","name":"Registry","url":"./plugin.json"}]}';
      final document = await registry.download(url.toString());
      expect(document.kind, 'index');
      final index = await registry.saveDownloadedIndex(document);
      expect(
        index.plugins.single.url.toString(),
        'https://mirror.org/catalog/plugin.json',
      );
      expect(transport.calls, hasLength(1));
      expect(await registry.watchPlugins().first, isEmpty);
      transport.body = '{"schemaVersion":2}';
      await expectLater(
        registry.refreshIndex(url.toString()),
        throwsFormatException,
      );
      final stored = (await registry.watchIndexes().first).single;
      expect(
        PluginRegistry.parseIndex(stored).plugins.single.url.toString(),
        'https://mirror.org/catalog/plugin.json',
      );
      await registry.removeIndex(url.toString());
      expect(await registry.watchIndexes().first, isEmpty);
    },
  );
  test('disabled recovered plugin never checked automatically', () async {
    final m = PluginManifest.parse(manifest('1.0.0'));
    await db
        .into(db.plugins)
        .insert(
          PluginsCompanion.insert(
            id: m.id,
            manifestJson: m.rawJson,
            version: m.version,
            sourceType: 'sync',
            enabled: const Value(false),
            autoUpdate: const Value(true),
            updateUrl: const Value('https://publisher.org/plugin.json'),
          ),
        );
    await registry.checkDue();
    expect(transport.calls, isEmpty);
  });

  test(
    'automatic queued check is canceled if user disables auto update',
    () async {
      final m = PluginManifest.parse(manifest('1.0.0'));
      await registry.install(
        m,
        sourceType: 'link',
        updateUrl: Uri.parse('https://publisher.org/plugin.json'),
        autoUpdate: true,
      );
      transport.body = manifest('2.0.0');
      transport.beforeAuthorize = () async {
        await registry.setAutomatic(m.id, false);
      };
      expect(
        await registry.check(m.id, automatic: true),
        PluginUpdateResult.blocked,
      );
      expect(transport.calls, isEmpty);
      expect((await registry.plugin(m.id))!.version, '1.0.0');
    },
  );
  test('in-flight plugin unbind prevents stale activation', () async {
    final m = PluginManifest.parse(manifest('1.0.0'));
    await registry.install(
      m,
      sourceType: 'link',
      updateUrl: Uri.parse('https://publisher.org/plugin.json'),
      autoUpdate: true,
    );
    transport.body = manifest('2.0.0');
    transport.beforeReturn = () async {
      await registry.unbind(m.id);
    };
    expect(
      await registry.check(m.id, automatic: true),
      PluginUpdateResult.blocked,
    );
    expect(transport.calls, hasLength(1));
    expect((await registry.plugin(m.id))!.version, '1.0.0');
    expect((await registry.plugin(m.id))!.updateUrl, isNull);
  });
  test('removed index cannot be resurrected by background refresh', () async {
    final url = 'https://publisher.org/index.json';
    transport.body =
        '{"schemaVersion":1,"type":"wepseed-plugin-index","name":"Directory","plugins":[]}';
    await registry.refreshIndex(url);
    transport.beforeReturn = () async {
      await registry.removeIndex(url);
    };
    await expectLater(
      registry.refreshIndex(url, automatic: true),
      throwsFormatException,
    );
    expect(await registry.watchIndexes().first, isEmpty);
    final calls = transport.calls.length;
    await expectLater(
      registry.refreshIndex(url, automatic: true),
      throwsFormatException,
    );
    expect(transport.calls, hasLength(calls));
  });
  test('type detection rejects duplicate and mixed schemas', () {
    final url = Uri.parse('https://example.org/feed.json');
    SourceDocument doc(String text) =>
        SourceDocument(url, PluginHttpResult(body: text, finalUrl: url));
    expect(
      doc(
        '{"version":"https://jsonfeed.org/version/1.1","items":[{"content_text":null}]}',
      ).kind,
      'feed',
    );
    expect(
      () => doc(
        '{"version":"https://jsonfeed.org/version/1.1","schemaVersion":1}',
      ).kind,
      throwsFormatException,
    );
    expect(
      () => doc('{"schemaVersion":1,"schemaVersion":2}').kind,
      throwsFormatException,
    );
  });
  test('public update links require explicit consent and no query', () async {
    final m = PluginManifest.parse(manifest('1.0.0'));
    final url = Uri.parse('https://publisher.org/plugin.json');
    await registry.install(m, sourceType: 'link', updateUrl: url);
    expect((await registry.plugin(m.id))!.shareUpdateUrl, isFalse);
    await registry.install(
      m,
      sourceType: 'link',
      updateUrl: url,
      shareUpdateUrl: true,
    );
    expect((await registry.plugin(m.id))!.shareUpdateUrl, isTrue);
    await registry.unbind(m.id);
    expect((await registry.plugin(m.id))!.shareUpdateUrl, isFalse);
    await expectLater(
      registry.install(
        m,
        sourceType: 'link',
        updateUrl: Uri.parse(
          'https://publisher.org/plugin.json?secret=example',
        ),
        shareUpdateUrl: true,
      ),
      throwsFormatException,
    );
  });
}
