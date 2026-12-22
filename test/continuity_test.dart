import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/rss/feed_identity.dart';
import 'package:wepseed/data/rss/rss_client.dart';
import 'package:wepseed/data/rss/rss_parser.dart';
import 'package:wepseed/data/webdav_sync.dart';
import 'package:wepseed/data/llm/http_llm_client.dart';
import 'package:wepseed/data/llm/llm_client.dart';
import 'package:wepseed/data/models/models.dart';

void main() {
  test('Atom xml:base applies to entries and enclosures', () {
    final item = RssParser()
        .parse(
          '<feed xml:base="/posts/"><entry><title>A</title><link href="1"/><link rel="enclosure" href="a.mp3" type="audio/mpeg"/></entry></feed>',
          sourceUrl: 'https://example.org/feed',
        )
        .items
        .single;
    expect(item.link, 'https://example.org/posts/1');
    expect(item.enclosureUrl, 'https://example.org/posts/a.mp3');
  });
  test('old gateways can explicitly reject the modern token limit', () async {
    var calls = 0;
    final api = HttpLlmClient(
      client: MockClient((req) async {
        final params = jsonDecode(req.body);
        if (calls++ == 0) {
          expect(params['max_completion_tokens'], 512);
          return http.Response('unknown parameter max_completion_tokens', 400);
        }
        expect(params['max_tokens'], 512);
        return http.Response('{"choices":[{"message":{"content":"ok"}}]}', 200);
      }),
    );
    expect(
      await api.complete(
        const [LlmMessage(role: 'user', content: 'hi')],
        const LlmRequestConfig(
          protocol: LlmProtocol.openaiChatCompletions,
          baseUrl: 'https://example.org/v1',
          apiKey: 'key',
          modelId: 'model',
        ),
      ),
      'ok',
    );
    expect(calls, 2);
  });
  test('HTML discovery resolves relative JSON feed and audio', () async {
    final rss = RssClient(
      client: MockClient((req) async {
        if (req.url.path == '/') {
          return http.Response(
            '<html><link href="/feed" type="application/feed+json" rel="alternate"></html>',
            200,
          );
        }
        expect(req.url.path, '/feed');
        return http.Response(
          '{"version":"https://jsonfeed.org/version/1.1","items":[{"id":"1","content_text":"hello","attachments":[{"url":"/1.mp3","mime_type":"audio/mpeg"}]}]}',
          200,
        );
      }),
    );
    final r = await rss.fetch('https://example.org/');
    expect(
      RssParser()
          .parse(r.body!, sourceUrl: r.resolvedUrl)
          .items
          .single
          .enclosureUrl,
      'https://example.org/1.mp3',
    );
  });
  test('RDF channel siblings', () {
    expect(
      RssParser()
          .parse(
            '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><channel><title>T</title></channel><item rdf:about="one"><title>A</title></item></rdf:RDF>',
          )
          .items
          .single
          .guid,
      'one',
    );
  });
  test(
    'two libraries exchange bookmarks, removals and read flags with conditional writes',
    () async {
      final dir = await Directory.systemTemp.createTemp('wepseed-test');
      final second = await Directory('${dir.path}/b').create();
      final a = AppDatabase(NativeDatabase.memory()),
          b = AppDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await a.close();
        await b.close();
        await dir.delete(recursive: true);
      });
      const url = 'https://example.org/feed';
      final id = feedIdForUrl(url), article = articleIdForGuid(id, 'one');
      final now = DateTime.now();
      await a
          .into(a.feeds)
          .insert(
            FeedsCompanion.insert(
              id: id,
              title: '测试',
              url: url,
              createdAt: now,
            ),
          );
      await a
          .into(a.articles)
          .insert(
            ArticlesCompanion.insert(
              id: article,
              feedId: id,
              guid: 'one',
              title: '故事',
              publishedAt: now,
              fetchedAt: now,
              isBookmarked: const Value(true),
              isRead: const Value(true),
              readAt: Value(now),
            ),
          );
      String? body;
      bool conflict = false;
      final client = MockClient((req) async {
        expect(req.followRedirects, false);
        if (req.method == 'GET') {
          return body == null
              ? http.Response('', 404)
              : http.Response.bytes(
                  utf8.encode(body!),
                  200,
                  headers: {'etag': '"1"'},
                );
        }
        expect(
          req.headers[body == null ? 'If-None-Match' : 'If-Match'],
          body == null ? '*' : '"1"',
        );
        if (conflict) return http.Response('', 412);
        body = utf8.decode(req.bodyBytes);
        return http.Response('', 201);
      });
      Future<String> sync(AppDatabase db) => WebDavSync(db, client).run(
        'https://dav.example.org/dav/',
        'u',
        'p',
        directory: db == a ? dir : second,
      );
      await sync(a);
      await sync(b);
      final row = await b.select(b.articles).getSingle();
      expect(row.isBookmarked, true);
      expect(row.isRead, true);
      expect(row.title, '故事');
      await b
          .update(b.articles)
          .write(const ArticlesCompanion(isBookmarked: Value(false)));
      conflict = true;
      await expectLater(sync(b), throwsA(isA<SyncError>()));
      conflict = false;
      await sync(b);
      await sync(a);
      expect((await a.select(a.articles).getSingle()).isBookmarked, false);
    },
  );
  for (final protocol in LlmProtocol.values) {
    test('reject truncated ${protocol.name}', () async {
      final client = HttpLlmClient(
        client: MockClient((req) async {
          expect(req.url.query, 'v=1');
          return http.Response(
            '{"status":"incomplete","stop_reason":"max_tokens","choices":[{"finish_reason":"length","message":{"content":"partial"}}],"output_text":"partial","content":[{"type":"text","text":"partial"}]}',
            200,
          );
        }),
      );
      await expectLater(
        client.complete(
          const [LlmMessage(role: 'user', content: 'hi')],
          LlmRequestConfig(
            protocol: protocol,
            baseUrl: 'https://example.org/v1/?v=1',
            apiKey: 'key',
            modelId: 'model',
          ),
        ),
        throwsA(isA<LlmException>()),
      );
    });
  }
}
