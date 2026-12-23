import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/data/plugins/manifest.dart';
import 'package:wepseed/data/plugins/parser.dart';
import 'package:wepseed/data/plugins/template.dart';

const books = r'''
{
  "schemaVersion":1,"id":"org.example.books","version":"1.0.0","name":"书单",
  "origins":["https://example.org"],
  "list":{"request":{"url":"https://example.org/books"},"format":"html","items":"article",
    "fields":{"title":{"selector":"a"},"link":{"selector":"a","attr":"href"}}}
}''';

const author = r'''
{
  "schemaVersion":1,"id":"org.example.author","version":"1.2.0","name":"作者文章",
  "origins":["https://api.example.org","https://example.org"],
  "parameters":[{"key":"uid","label":"作者 ID","type":"text"},
    {"key":"sort","label":"排序","type":"select","options":["latest","popular"],"default":"latest"}],
  "refresh":{"minIntervalMinutes":30},
  "list":{"request":{"url":"https://api.example.org/users/{{params.uid}}/posts?sort={{params.sort}}&page={{page}}"},
    "format":"json","items":"$.data.posts",
    "fields":{"guid":{"path":"$.id"},"title":[{"path":"$.title"},{"path":"$.headline"}],
    "link":{"path":"$.permalink"},"publishedAt":{"path":"$.created","unit":"s"}}},
  "detail":{"request":{"url":"{{link}}"},"format":"html",
    "fields":{"contentHtml":{"selector":"article","attr":"html","remove":[".ad",".related"]}}}
}''';

const events = r'''
{
  "schemaVersion":1,"id":"org.example.events","version":"1.0.0","name":"活动公告",
  "origins":["https://example.org"],
  "list":{"request":{"engine":"webview","url":"https://example.org/events",
    "waitFor":{"selector":".event a[href]","minCount":1,"timeoutMs":15000}},
    "format":"html","items":".event","fields":{"title":{"selector":"a"},
    "link":{"selector":"a","attr":"href"}}}
}''';

Map<String, dynamic> mutable(String raw) =>
    jsonDecode(raw) as Map<String, dynamic>;
PluginManifest change(String raw, void Function(Map<String, dynamic>) mutate) {
  final m = mutable(raw);
  mutate(m);
  return PluginManifest.parse(jsonEncode(m));
}

void main() {
  test(
    'strict manifest rejects unknown, duplicate, null and wrong types with paths',
    () {
      for (final (raw, path) in [
        (
          books.replaceFirst(
            '"schemaVersion":1',
            '"schemaVersion":1,"schemaVersion":1',
          ),
          r'$.schemaVersion',
        ),
        (
          books.replaceFirst(
            '"schemaVersion":1',
            r'"schemaVersion":1,"schema\u0056ersion":1',
          ),
          r'$.schemaVersion',
        ),
        (
          books.replaceFirst('"schemaVersion":1', '"schemaVersion":2'),
          r'$.schemaVersion',
        ),
        (
          books.replaceFirst('"schemaVersion":1', '"schemaVersion":1.0'),
          r'$.schemaVersion',
        ),
        (
          books.replaceFirst('"schemaVersion":1', '"schemaVersion":null'),
          r'$.schemaVersion',
        ),
        (
          books.replaceFirst(
            '"schemaVersion":1',
            '"schemaVersion":1,"evil":true',
          ),
          r'$.evil',
        ),
        (books.replaceFirst('"id":"org.example.books"', '"id":"bad"'), r'$.id'),
        (books.replaceFirst('1.0.0', '1.00.0'), r'$.version'),
        (books.replaceFirst('"name":"书单"', '"name":null'), r'$.name'),
        (
          books.replaceFirst('https://example.org"', 'https://example.org/"'),
          r'$.origins[0]',
        ),
        (
          books.replaceFirst('https://example.org"', 'https://127.0.0.1"'),
          r'$.origins[0]',
        ),
        (
          books.replaceFirst(
            '"url":"https://example.org/books"',
            '"url":"https://other.org/books"',
          ),
          r'$.list.request.url',
        ),
        (
          books.replaceFirst(
            '"url":"https://example.org/books"',
            '"url":"https://example.org/books","method":"POST"',
          ),
          r'$.list.request.method',
        ),
        (
          books.replaceFirst(
            '"url":"https://example.org/books"',
            '"url":"https://example.org/books","headers":{"Cookie":"a"}',
          ),
          r'$.list.request.headers.Cookie',
        ),
        (
          books.replaceFirst(
            '"url":"https://example.org/books"',
            '"url":"https://example.org/books","headers":{"Accept":"a","accept":"b"}',
          ),
          r'$.list.request.headers.accept',
        ),
        (
          books.replaceFirst(
            '"url":"https://example.org/books"',
            '"url":"https://example.org/books","requiresLogin":false',
          ),
          r'$.list.request.requiresLogin',
        ),
        (
          books.replaceFirst(
            '"selector":"a"',
            '"selector":"a","pattern":"(", "group":1',
          ),
          r'$.list.fields.title.pattern',
        ),
      ]) {
        expect(
          () => PluginManifest.parse(raw),
          throwsA(
            isA<PluginFormatException>().having((e) => e.path, 'path', path),
          ),
          reason: raw,
        );
      }
    },
  );

  test('templates canonical params and RFC3986 coding once', () {
    final m = PluginManifest.parse(author);
    expect(m.minIntervalMinutes, 30);
    expect(m.hasPagination, true);
    final parameters = m.effectiveParameters({'uid': '  中文/!% &  '});
    expect(parameters.keys.toList(), ['sort', 'uid']);
    expect(parameters['sort'], 'latest');
    expect(
      expandPluginUrl(m, m.list, parameters, page: 2).toString(),
      'https://api.example.org/users/%E4%B8%AD%E6%96%87%2F%21%25%20%26/posts?sort=latest&page=2',
    );
    expect(
      () => expandPluginUrl(m, m.list, {'uid': '..'}),
      throwsFormatException,
    );
    expect(
      () => expandPluginUrl(m, m.list, {'uid': 'x', 'sort': 'unknown'}),
      throwsFormatException,
    );
    expect(
      () => expandPluginUrl(
        m,
        m.detail!,
        parameters,
        link: 'https://other.org/p/1',
      ),
      throwsFormatException,
    );
    expect(
      expandPluginUrl(
        m,
        m.detail!,
        parameters,
        link: 'https://example.org/p/1#x',
      ).toString(),
      'https://example.org/p/1',
    );
    for (final bad in [
      'https://{{params.uid}}/posts',
      'https://api.example.org/posts?{{params.uid}}=x',
      'https://api.example.org/posts?x={{guid}}',
      'https://api.example.org/posts?x={{params.nope}}',
      'https://api.example.org/posts?x={{page',
      'https://api.example.org/posts?x={{link}}',
    ]) {
      expect(
        () => change(author, (map) => map['list']['request']['url'] = bad),
        throwsFormatException,
        reason: bad,
      );
    }
  });

  test('permission / update rules use integer versions and saved values', () {
    final m = PluginManifest.parse(author);
    expect(comparePluginVersions('1.10.0', '1.9.9'), greaterThan(0));
    expect(
      comparePluginVersions(
        '9999999999999999999.0.0',
        '999999999999999999.0.0',
      ),
      greaterThan(0),
    );
    final next = change(author, (map) {
      map['version'] = '1.10.0';
      map['parameters'][1]['default'] = 'popular';
    });
    expect(
      m.isParameterCompatibleWith(next, [
        {'uid': '42', 'sort': 'latest'},
      ]),
      true,
    );
    expect(next.hasExpandedPermissionsFrom(m), false);
    final tighter = change(author, (map) {
      map['parameters'][1]['options'] = ['popular'];
      map['parameters'][1]['default'] = 'popular';
    });
    expect(
      m.isParameterCompatibleWith(tighter, [
        {'uid': '42', 'sort': 'latest'},
      ]),
      false,
    );
    expect(
      m.isParameterCompatibleWith(next, [
        {'uid': '42'},
      ]),
      false,
    );
    final expanded = change(
      author,
      (map) => map['origins'].add('https://another.org'),
    );
    expect(expanded.hasExpandedPermissionsFrom(m), true);
    expect(
      canonicalPluginJson(author),
      canonicalPluginJson(jsonEncode(mutable(author))),
    );
  });

  test('WebView rules are declarative and bounded', () {
    final m = PluginManifest.parse(events);
    expect(m.usesWebView, true);
    expect(m.list.request.waitFor!.timeoutMs, 15000);
    final expanded = change(events, (map) {
      map['list']['request']['requiresLogin'] = true;
      map['list']['request']['actions'] = [
        {'type': 'waitFor', 'selector': '.event'},
        {'type': 'expand', 'selector': 'details'},
        {'type': 'scroll', 'distance': 1000},
      ];
    });
    expect(expanded.hasExpandedPermissionsFrom(m), true);
    expect(expanded.list.request.actions.length, 3);
    expect(
      () => change(
        events,
        (map) => map['list']['request']['actions'] = [
          {'type': 'click', 'selector': 'a'},
        ],
      ),
      throwsFormatException,
    );
    expect(
      () => change(
        events,
        (map) => map['list']['request']['actions'] = List.generate(
          3,
          (_) => {'type': 'scroll', 'distance': 2000},
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => change(
        events,
        (map) => map['list']['request']['waitFor']['timeoutMs'] = 30001,
      ),
      throwsFormatException,
    );
    expect(
      () => change(events, (map) => map['list']['format'] = 'json'),
      throwsFormatException,
    );
  });

  test(
    'repository index strict, resolves relative paths without loading plugins',
    () {
      const index =
          r'''{"schemaVersion":1,"type":"wepseed-plugin-index","name":"目录","plugins":[
      {"id":"org.example.books","name":"书单","url":"./books.json?branch=main"},
      {"id":"org.example.author","name":"作者文章","url":"https://another.org/plugin.json"}
    ]}''';
      final url = Uri.parse('https://example.org/collection/index.json');
      final parsed = PluginRepositoryIndex.parse(index, url);
      expect(
        parsed.plugins[0].url.toString(),
        'https://example.org/collection/books.json?branch=main',
      );
      expect(parsed.plugins.length, 2);
      expect(
        () => PluginRepositoryIndex.parse(
          index.replaceFirst('org.example.author', 'org.example.books'),
          url,
        ),
        throwsFormatException,
      );
      expect(
        () => PluginRepositoryIndex.parse(
          index.replaceFirst(
            'https://another.org/plugin.json',
            'https://127.0.0.1/plugin.json',
          ),
          url,
        ),
        throwsFormatException,
      );
      expect(
        () => PluginRepositoryIndex.parse(
          index,
          Uri.parse('https://example.org/directory.json'),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'HTML list example, skip invalid rows, first GUID wins, remove fragment',
    () async {
      final m = PluginManifest.parse(books);
      final base = Uri.parse('https://example.org/books');
      final now = DateTime.utc(2026, 12, 23);
      final result = await parsePluginList(
        m,
        '''
      <article><a href="/p/42?a=1#comment">春季书单</a></article>
      <article><a href="/p/42?a=1#other">重复</a></article>
      <article><a href="https://other.org/">无有效身份</a></article>
      <article><a href="/p/44"> </a></article>
      ''',
        base,
        discoveredAt: now,
      );
      expect(result.feed.items.single.title, '春季书单');
      expect(result.feed.items.single.guid, 'https://example.org/p/42?a=1');
      expect(
        result.feed.items.single.link,
        'https://example.org/p/42?a=1#comment',
      );
      expect(result.feed.items.single.publishedAt, now);
      expect(
        result.missingPublishedAt,
        result.feed.items.map((i) => i.guid).toSet(),
      );
      expect(result.skipped, 2);
      expect(result.duplicateCount, 1);
      await expectLater(
        parsePluginList(m, '<p>blocked</p>', base),
        throwsFormatException,
      );
      await expectLater(
        parsePluginList(m, '<article>missing</article>', base),
        throwsFormatException,
      );
    },
  );

  test(
    'JSON example uses fallback, missing date set, empty array and strict items path',
    () async {
      final m = PluginManifest.parse(author);
      final base = Uri.parse('https://api.example.org/users/42/posts');
      final data = jsonEncode({
        'data': {
          'posts': [
            {
              'id': 42,
              'title': null,
              'headline': '标题',
              'permalink': 'https://example.org/p/42',
              'created': 1760000000,
            },
            {
              'id': 'wrong',
              'title': '无有效链接',
              'permalink': 'https://else.org/p/1',
            },
            {'id': 43, 'title': '无日期', 'permalink': 'https://example.org/p/43'},
          ],
        },
      });
      final result = await parsePluginList(m, data, base);
      expect(result.feed.items.length, 2);
      expect(result.skipped, 1);
      final first = result.feed.items.first;
      expect(first.title, '标题');
      expect(first.guid, '42');
      expect(
        first.publishedAt,
        DateTime.fromMillisecondsSinceEpoch(1760000000000, isUtc: true),
      );
      expect(result.missingPublishedAt, {'43'});
      expect(
        (await parsePluginList(m, '{"data":{"posts":[]}}', base)).feed.items,
        isEmpty,
      );
      await expectLater(
        parsePluginList(m, '{"data":{}}', base),
        throwsFormatException,
      );
      await expectLater(
        parsePluginList(m, '{"data":{"posts":{}}}', base),
        throwsFormatException,
      );
    },
  );

  test(
    'HTML body rules preserve first matching copy, no auto-fetch or script tags',
    () async {
      final m = PluginManifest.parse(author);
      final result = await parsePluginDetail(m, '''
    <article><p class="good">内容 <a href="/permalink" onclick="steal()">链接</a></p>
    <aside class="ad">广告</aside><div class="related">推荐</div>
    <script>evil()</script><form>登录</form><svg><image href="https://example.org/pixel"/></svg>
    <img src="/cover.png" alt="封面" srcset="https://else.org/a 1x">
    <img src="https://else.org/a" alt="外部图">
    <a href="javascript:evil()">无效链接</a>
    <div style="background:url(https://else.org/attack)">正常文字</div></article>
    ''', Uri.parse('https://example.org/p/42'));
      final html = result.contentHtml!;
      expect(html, contains('内容'));
      expect(html, contains('href="https://example.org/permalink"'));
      expect(html, contains('src="https://example.org/cover.png"'));
      for (final forbidden in [
        '广告',
        '推荐',
        'evil()',
        'onclick',
        '<form',
        '<svg',
        'srcset',
        'style=',
        'else.org',
      ]) {
        expect(html, isNot(contains(forbidden)), reason: forbidden);
      }
      expect(html, contains('alt="封面"'));
      final displayed = sanitizePluginHtmlForDisplay(
        '<a href="https://127.0.0.1/x">x</a><img src="https://example.org/a" alt="a">',
      );
      expect(displayed, isNot(contains('127.0.0.1')));
      expect(displayed, contains('<img'));
    },
  );

  test(
    'JSON bracket keys, groups, dates, media and fallback validation',
    () async {
      final m = change(author, (map) {
        map['list']['fields']['guid'] = {'path': r'$["post-id"]'};
        map['list']['fields']['publishedAt'] = {'path': r'$.created'};
        map['list']['fields']['title'] = [
          {'path': r'$.title', 'pattern': '^prefix: (.+)\$', 'group': 1},
          {'path': r'$.headline'},
        ];
        map['list']['fields']['mediaType'] = {'path': r'$.media'};
        map['list']['fields']['enclosureLength'] = {'path': r'$.length'};
        map['list']['fields']['durationSeconds'] = {'path': r'$.duration'};
        map['list']['fields']['enclosureUrl'] = {'path': r'$.audio'};
      });
      final base = Uri.parse('https://api.example.org/list');
      final result = await parsePluginList(
        m,
        jsonEncode({
          'data': {
            'posts': [
              {
                'post-id': 'a',
                'title': 'prefix: Article',
                'permalink': 'https://example.org/p/1',
                'created': '2026-01-02T12:34:56+09:00',
                'media': 'audio',
                'length': 42,
                'duration': 64,
                'audio': 'https://example.org/a.mp3',
              },
              {
                'post-id': 'b',
                'title': 'invalid',
                'headline': 'Fallback',
                'permalink': 'https://example.org/p/2',
                'created': '2026-02-31T00:00:00Z',
                'media': 'other',
                'length': -1,
                'duration': -3,
                'audio': 'https://else.org/a.mp3',
              },
            ],
          },
        }),
        base,
      );
      final first = result.feed.items.first;
      expect(first.guid, 'a');
      expect(first.title, 'Article');
      expect(first.publishedAt, DateTime.utc(2026, 1, 2, 3, 34, 56));
      expect(first.mediaType, ArticleMediaType.audio);
      expect(first.enclosureLength, 42);
      expect(first.durationSeconds, 64);
      expect(first.enclosureUrl, 'https://example.org/a.mp3');
      final second = result.feed.items.last;
      expect(second.title, 'Fallback');
      expect(second.mediaType, ArticleMediaType.blog);
      expect(second.enclosureLength, isNull);
      expect(second.enclosureUrl, isNull);
      expect(result.missingPublishedAt, {'b'});
      expect(
        () =>
            change(author, (map) => map['list']['items'] = r'$.data.posts[*]'),
        throwsFormatException,
      );
    },
  );

  test(
    'dynamic DOM example uses same parser; selector cleanup does not mutate other rules',
    () async {
      final m = change(events, (map) {
        map['list']['fields']['title'] = {
          'selector': ':scope',
          'remove': ['span'],
        };
        map['list']['fields']['author'] = {'selector': 'span'};
      });
      final result = await parsePluginList(
        m,
        '<section class="event"><a href="/a">活动</a><span>作者</span></section>',
        Uri.parse('https://example.org/events'),
      );
      expect(result.feed.items.single.title, '活动');
      expect(result.feed.items.single.author, '作者');
    },
  );

  test(
    'bounded regex worker is killed instead of blocking application',
    () async {
      final m = change(author, (map) {
        map['list']['fields']['title'] = {
          'path': r'$.title',
          'pattern': r'^(a+)+$',
        };
      });
      final reply = jsonEncode({
        'data': {
          'posts': [
            {
              'id': '1',
              'title': '${'a' * 20000}!',
              'permalink': 'https://example.org/p/1',
            },
          ],
        },
      });
      final sw = Stopwatch()..start();
      await expectLater(
        parsePluginList(
          m,
          reply,
          Uri.parse('https://api.example.org/list'),
          timeout: const Duration(milliseconds: 500),
        ),
        throwsA(
          isA<PluginFormatException>().having(
            (e) => e.message,
            'message',
            contains('解析超时'),
          ),
        ),
      );
      expect(sw.elapsed, lessThan(const Duration(seconds: 4)));
    },
  );

  test('published example manifests validate', () {
    final dir = Directory('docs/plugins/examples');
    if (!dir.existsSync()) return;
    for (final file in dir.listSync().whereType<File>().where(
      (file) =>
          file.path.endsWith('.json') && !file.path.endsWith('index.json'),
    )) {
      expect(
        () => PluginManifest.parse(file.readAsStringSync()),
        returnsNormally,
        reason: file.path,
      );
    }
  });
}
