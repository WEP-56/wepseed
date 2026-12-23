import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/plugins/manifest.dart';
import 'package:wepseed/data/plugins/parser.dart';
import 'package:wepseed/data/plugins/template.dart';
import 'package:wepseed/data/plugins/transport.dart';

const dir = 'docs/plugins/examples';
PluginManifest readExample(String name) =>
    PluginManifest.parse(File('$dir/$name').readAsStringSync());

void main() {
  test(
    'published example index lists installable, distinct sample manifests',
    () {
      final index = PluginRepositoryIndex.parse(
        File('$dir/index.json').readAsStringSync(),
        Uri.parse(
          'https://raw.githubusercontent.com/WEP-56/wepseed/main/$dir/index.json',
        ),
      );
      expect(index.plugins, isNotEmpty);
      expect(index.plugins.any((e) => e.id == 'radio.lofi.rotation'), isTrue);
      for (final item in index.plugins) {
        final manifest = readExample(item.url.pathSegments.last);
        expect(manifest.id, item.id);
        expect(manifest.list.request.engine, anyOf('http', 'webview'));
      }
      expect(index.plugins.any((e) => e.id.contains('bilibili')), isFalse);
      expect(
        readExample('bilibili-up-experimental.json').id,
        'com.bilibili.space-dynamics',
      );
    },
  );

  test('radio listening diary, stable GUID and UTC play time', () async {
    final m = readExample('somafm-recent.json');
    final uri = expandPluginUrl(m, m.list, {});
    expect(uri.toString(), 'https://somafm.com/songs/groovesalad.json');
    final p = await parsePluginList(
      m,
      '{"songs":[{"title":"Night Song","artist":"Example","album":"Rain","date":"1797999550"}]}',
      uri,
    );
    expect(p.feed.items.single.guid, '1797999550');
    expect(p.feed.items.single.title, 'Night Song');
    expect(p.feed.items.single.publishedAt.isUtc, isTrue);
    expect(
      expandPluginUrl(m, m.list, {'channel': 'dronezone'}).path,
      '/songs/dronezone.json',
    );
  });

  test('radio directory retains official playlist link', () async {
    final m = readExample('somafm-stations.json');
    final uri = expandPluginUrl(m, m.list, {});
    final p = await parsePluginList(
      m,
      '{"channels":[{"id":"lush","title":"Lush","description":"Quiet music",'
      '"dj":"Example","image":"https://api.somafm.com/logos/lush.png",'
      '"updated":"1797999550","playlists":[{"url":"https://api.somafm.com/lush.pls"}]}]}',
      uri,
    );
    expect(p.feed.items.single.link, 'https://api.somafm.com/lush.pls');
  });

  test('forum node keeps article text and strips unsafe cached markup', () async {
    final m = readExample('v2ex-node.json');
    final uri = expandPluginUrl(m, m.list, {'node': 'programmer'});
    final p = await parsePluginList(
      m,
      '[{"id":42,"title":"Hello","url":"https://www.v2ex.com/t/42",'
      '"member":{"username":"example"},"created":1797999550,'
      '"content":"Hello","content_rendered":"<p>Hello</p><script>evil()</script>"}]',
      uri,
    );
    expect(p.feed.items.single.title, 'Hello');
    expect(p.feed.items.single.contentHtml, contains('Hello'));
    expect(p.feed.items.single.contentHtml, isNot(contains('evil')));
    final sanitized = sanitizePluginHtmlForDisplay(
      '<p>safe</p><img src="https://127.0.0.1/private"><iframe src="https://example.org"></iframe>'
      '<span style="background-image:url(https://example.org)">safe</span>',
    );
    expect(sanitized, isNot(contains('<img')));
    expect(sanitized, isNot(contains('iframe')));
    expect(sanitized, isNot(contains('background-image')));
  });

  test(
    'HTML news uses stable link identity and on-demand article body',
    () async {
      final m = readExample('anthropic-news.json');
      final uri = expandPluginUrl(m, m.list, {});
      final p = await parsePluginList(
        m,
        '<article><a class="mock_tileLink" href="/news/example"><h2>Example</h2>'
        '<p>Excerpt</p></a></article>',
        uri,
      );
      final item = p.feed.items.single;
      expect(item.guid, 'https://www.anthropic.com/news/example');
      expect(item.contentHtml, isNull);
      final detailUri = expandPluginUrl(
        m,
        m.detail!,
        {},
        guid: item.guid,
        link: item.link,
      );
      final detail = await parsePluginDetail(
        m,
        '<main><article><h1>Example</h1><p>Full story</p></article></main>',
        detailUri,
      );
      expect(detail.contentText, contains('Full story'));
    },
  );

  // An opt-in, anonymous live transport smoke. Never part of normal CI or
  // a model-generated install. One request per public example; no credentials.
  test(
    'live public examples via actual bounded transport',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final transport = PluginTransport(db);
      final index = PluginRepositoryIndex.parse(
        File('$dir/index.json').readAsStringSync(),
        Uri.parse(
          'https://raw.githubusercontent.com/WEP-56/wepseed/main/$dir/index.json',
        ),
      );
      for (final entry in index.plugins) {
        final m = readExample(entry.url.pathSegments.last);
        if (m.list.request.engine == 'webview') {
          continue; // tool/plugin_browser_smoke.dart
        }
        final uri = expandPluginUrl(m, m.list, {});
        final fetched = await transport.get(
          uri,
          allowedOrigins: m.origins.toSet(),
          format: m.list.format,
        );
        final list = await parsePluginList(m, fetched.body!, fetched.finalUrl);
        expect(list.feed.items, isNotEmpty, reason: m.id);
        // No response bodies, user ids or article contents are written to disk.
        debugPrint(
          '${m.id}: ${list.feed.items.length} articles, ${list.skipped} skipped',
        );
        if (m.id == 'com.somafm.stations') {
          final image = list.feed.items
              .firstWhere((i) => i.imageUrl != null)
              .imageUrl!;
          final cover = await transport.get(
            Uri.parse(image),
            allowedOrigins: m.origins.toSet(),
            format: 'image',
            maxBytes: PluginTransport.imageMaxBytes,
          );
          expect(cover.bytes, isNotNull);
          expect(cover.bytes, isNotEmpty);
          debugPrint('SomaFM cover: bounded secure image verified');
        }
        if (m.detail != null) {
          final first = list.feed.items.first;
          final detailUri = expandPluginUrl(
            m,
            m.detail!,
            {},
            guid: first.guid,
            link: first.link,
          );
          final res = await transport.get(
            detailUri,
            allowedOrigins: m.origins.toSet(),
            format: m.detail!.format,
          );
          final detail = await parsePluginDetail(m, res.body!, res.finalUrl);
          expect(detail.contentText, isNotEmpty);
          debugPrint('${m.id}: on-demand detail parsed');
        }
      }
    },
    skip: Platform.environment['WEPSEED_LIVE_EXAMPLES'] != '1',
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
