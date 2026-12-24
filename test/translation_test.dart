import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wepseed/features/set/translation_settings.dart';
import 'package:wepseed/providers/core_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wepseed/data/llm/http_llm_client.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/llm/llm_client.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/data/repositories/llm_provider_repository_impl.dart';
import 'package:wepseed/data/repositories/settings_repository.dart';
import 'package:wepseed/data/translation/document.dart';
import 'package:wepseed/data/translation/translator.dart';
import 'package:wepseed/features/new/article_body.dart';
import 'package:wepseed/features/new/reading_translation.dart';
import 'package:wepseed/providers/translation_provider.dart';

class _Keys extends Fake implements SecureSettings {
  @override
  Future<String?> getProviderApiKey(String providerId) async => 'test';
}

class _Client extends Fake implements LlmClient {
  int calls = 0;
  bool invalid = false;
  Future<String> Function(List<LlmMessage>)? respond;
  @override
  Future<String> complete(
    List<LlmMessage> messages,
    LlmRequestConfig config,
  ) async {
    calls++;
    expect(config.maxTokens, 256);
    expect(config.structuredOutput, isTrue);
    if (respond != null) return respond!(messages);
    final inputs = jsonDecode(messages.last.content) as Map<String, dynamic>;
    return invalid
        ? '{}'
        : jsonEncode(inputs.map((k, v) => MapEntry(k, '译$v')));
  }
}

void main() {
  for (final protocol in LlmProtocol.values) {
    test('${protocol.name} preserves structured translation text', () async {
      const payload = '{"0":"function_call 与 open_page"}';
      final client = HttpLlmClient(
        client: MockClient((request) async {
          final body = jsonDecode(request.body);
          final field = switch (protocol) {
            LlmProtocol.openaiChatCompletions => 'max_completion_tokens',
            LlmProtocol.openaiResponses => 'max_output_tokens',
            LlmProtocol.anthropicMessages => 'max_tokens',
          };
          expect(body[field], 256);
          final response = switch (protocol) {
            LlmProtocol.openaiChatCompletions => {
              'choices': [
                {
                  'message': {'content': payload},
                },
              ],
            },
            LlmProtocol.openaiResponses => {'output_text': payload},
            LlmProtocol.anthropicMessages => {
              'content': [
                {'type': 'text', 'text': payload},
              ],
            },
          };
          return http.Response.bytes(utf8.encode(jsonEncode(response)), 200);
        }),
      );
      expect(
        await client.complete(
          const [LlmMessage(role: 'user', content: 'test')],
          LlmRequestConfig(
            protocol: protocol,
            baseUrl: 'https://example.org/v1',
            modelId: 'model',
            apiKey: 'test',
            maxTokens: 256,
            structuredOutput: true,
          ),
        ),
        payload,
      );
    });
  }

  test('inline markup, headings, code and raw model text', () {
    final doc = TranslationDocument(
      '<h2>Chapter</h2><p>See <a href="/a">article</a>.</p><pre>skip</pre><div translate="no">skip</div><p>Last</p>',
    );
    expect(doc.segments, ['Chapter', 'See ⟦0⟧article⟦/0⟧.', 'Last']);
    const map = {
      'Chapter': '章节',
      'See ⟦0⟧article⟦/0⟧.': '参阅 ⟦0⟧文章⟦/0⟧.',
      'Last': '<img src=x>',
    };
    final notes = parseFragment(doc.render(map, ReadingMode.bilingual));
    expect(notes.querySelectorAll('.wepseed-translation'), hasLength(3));
    expect(notes.querySelector('h2')!.text, 'Chapter');
    expect(notes.querySelector('p')!.nodes[2].text, '.');
    expect(notes.querySelector('p .wepseed-translation')!.text, '参阅 文章.');
    expect(notes.querySelector('img'), isNull);
    final only = parseFragment(doc.render(map, ReadingMode.translated));
    expect(only.querySelector('a')!.text, '文章');
    expect(only.querySelector('a')!.attributes['href'], '/a');
    expect(only.querySelector('pre')!.text, 'skip');
    expect(doc.render(map, ReadingMode.original), isNot(contains('文章')));
  });
  test('links can move as a unit and opaque code stays local', () {
    final doc = TranslationDocument(
      '<p>See <a href="/a">Alpha</a> and <em>Beta</em> with <code>secret()</code>.</p><p><a href="/b">Title</a></p>',
    );
    expect(doc.segments, [
      'See ⟦0⟧Alpha⟦/0⟧ and ⟦1⟧Beta⟦/1⟧ with ⟦2/⟧.',
      'Title',
    ]);
    final key = doc.segments.first;
    const translated = '使用⟦2/⟧查看⟦1⟧乙⟦/1⟧与⟦0⟧甲⟦/0⟧。';
    final result = parseFragment(
      doc.render({key: translated, 'Title': '标题'}, ReadingMode.translated),
    );
    expect(result.querySelector('p')!.text, '使用secret()查看乙与甲。');
    expect(result.querySelector('a')!.attributes['href'], '/a');
    expect(result.querySelector('a')!.text, '甲');
    expect(result.querySelectorAll('a').last.text, '标题');
    expect(
      validInlineMarkers(key, translated.replaceFirst('⟦2/⟧', '')),
      isFalse,
    );
    expect(
      validInlineMarkers(key, translated.replaceFirst('⟦2/⟧', '⟦3/⟧')),
      isFalse,
    );
  });
  test('v11 upgrade keeps translation preferences', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute(
            'CREATE TABLE translation_preferences(id INTEGER PRIMARY KEY,enabled INTEGER,model TEXT,source TEXT,target TEXT,tone TEXT,automatic INTEGER);'
            "INSERT INTO translation_preferences VALUES(1,1,'m','en','zh','自然',1); PRAGMA user_version=11;",
          );
        },
      ),
    );
    addTearDown(db.close);
    final p = await db.select(db.translationPreferences).getSingle();
    expect(p.model, 'm');
    expect(p.requestFormat, 'auto');
    expect(p.automatic, isTrue);
  });
  test('automatic detection requires evidence', () {
    expect(
      detectLanguage('This is a story about the sea and its islands.'),
      'en',
    );
    expect(detectLanguage('今天我们来看看这篇文章都讲了些什么。'), 'zh');
    expect(detectLanguage('今日はとても良い天気ですね。'), 'ja');
    expect(
      detectLanguage('Bonjour tout le monde et merci pour cette visite.'),
      'fr',
    );
    expect(detectLanguage('Hello'), isNull);
    expect(detectLanguage('Lorem ipsum dolor sit amet'), isNull);
  });
  test('v10 user models survive upgrade', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute(
            """CREATE TABLE llm_models(id TEXT PRIMARY KEY,provider_id TEXT,model_id TEXT,display_name TEXT,is_default INTEGER,sort_order INTEGER);
     INSERT INTO llm_models VALUES ('old','p','model','name',1,0);
     PRAGMA user_version = 10;""",
          );
        },
      ),
    );
    addTearDown(db.close);
    final row = await db.select(db.llmModels).getSingle();
    expect(row.id, 'old');
    expect(row.contextTokens, isNull);
    expect(row.vision, isFalse);
    expect(await db.select(db.translationCache).get(), isEmpty);
  });
  final prefs = defaultTranslation.copyWith(
    enabled: true,
    model: const Value('model'),
  );
  final article = Article(
    id: 'id',
    source: const FeedSource(id: 'source', name: 'feed', domain: 'example.org'),
    title: 'Title',
    summary: '',
    body: 'First line\nSecond line',
    publishedAt: DateTime(2026),
  );
  testWidgets('plain text bilingual notes render as separate lines', (
    tester,
  ) async {
    final html = TranslationDocument.plain(article.body).render({
      'First line': '第一行',
      'Second line': '第二行',
    }, ReadingMode.bilingual);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArticleBody(article: article, translatedHtml: html),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final original = find.textContaining('First line', findRichText: true);
    final note = find.textContaining('第一行', findRichText: true);
    expect(
      tester.getTopLeft(note).dy,
      greaterThan(tester.getTopLeft(original).dy),
    );
  });
  testWidgets(
    'incremental HTML preserves untranslated text and restores original',
    (tester) async {
      final doc = TranslationDocument.plain(article.body);
      Future<void> render(String? translated) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ArticleBody(article: article, translatedHtml: translated),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await render(doc.render({'Second line': '第二行'}, ReadingMode.bilingual));
      expect(find.textContaining('第二行', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('First line', findRichText: true),
        findsOneWidget,
      );
      await render(
        doc.render({
          'First line': '第一行',
          'Second line': '第二行',
        }, ReadingMode.bilingual),
      );
      expect(find.textContaining('第一行', findRichText: true), findsOneWidget);
      expect(find.textContaining('第二行', findRichText: true), findsOneWidget);
      await render(null);
      expect(find.textContaining('第二行', findRichText: true), findsNothing);
    },
  );
  group('translation service', () {
    late AppDatabase db;
    late _Client client;
    late ArticleTranslator translator;
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      final repo = LlmProviderRepositoryImpl(db, _Keys());
      await repo.upsertProvider(
        const LlmProvider(
          id: 'p',
          name: 'test',
          maxConcurrent: 4,
          protocol: LlmProtocol.openaiResponses,
          baseUrl: 'https://example.org',
        ),
      );
      await repo.upsertModel(
        const LlmModel(
          id: 'model',
          providerId: 'p',
          modelId: 'custom',
          displayName: 'model',
          contextTokens: 2048,
          outputTokens: 256,
          vision: true,
        ),
      );
      expect((await repo.getAllModels()).single.vision, isTrue);
      client = _Client();
      translator = ArticleTranslator(db, repo, client);
    });
    tearDown(() async => db.close());
    Future<Map<String, String>> run(
      List<String> texts,
      TranslationPreference p,
    ) => translator.translate(
      texts,
      p,
      cancelled: () => false,
      progress: (_, _, _) {},
    );
    testWidgets('narrow settings persist language swap and switch', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: Scaffold(body: TranslationSettings())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('启用翻译'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('交换语言'));
      await tester.pumpAndSettle();
      final row = await db.select(db.translationPreferences).getSingle();
      expect(row.enabled, isTrue);
      expect(row.source, 'zh');
      expect(row.target, 'en');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
    testWidgets('automatic mode skips a mismatched article', (tester) async {
      final chinese = Article(
        id: 'zh',
        source: article.source,
        title: 'Title',
        summary: '',
        body: '这是一篇中文文章，不应该自动发送给英文翻译模型。',
        publishedAt: article.publishedAt,
      );
      final reader = ReadingTranslation(
        chinese,
        prefs.copyWith(automatic: true),
        translator,
        () {},
      );
      await tester.pump();
      expect(reader.mode, ReadingMode.original);
      expect(reader.progress, isNull);
      expect(client.calls, 0);
    });
    test(
      'Hunyuan gets one user prompt, retries merged lines in smaller batches',
      () async {
        await db.customStatement(
          "UPDATE llm_models SET model_id='tencent/Hunyuan-MT-7B'",
        );
        client.respond = (messages) async {
          expect(messages.single.role, 'user');
          final lines = messages.single.content.split('\n\n');
          expect(lines.first, '把下面的文本翻译成中文，不要额外解释。');
          if (lines.length > 2) return '合并了两段';
          return lines.last == 'one' ? '一' : '二';
        };
        expect(await run(['one', 'two'], prefs), {'one': '一', 'two': '二'});
        expect(client.calls, 3);
        await run(['one', 'two'], prefs);
        expect(client.calls, 3);
      },
    );
    test('partial JSON retries only missing keys', () async {
      client.respond = (m) async {
        if (client.calls == 1) return '{"0":"一","2":"三"}';
        expect(jsonDecode(m.last.content), {'0': 'two'});
        return '{"0":"二"}';
      };
      expect(await run(['one', 'two', 'three'], prefs), {
        'one': '一',
        'two': '二',
        'three': '三',
      });
      expect(client.calls, 2);
    });
    test(
      'cached and out of order batches render before completion; stop discards late result',
      () async {
        await run(['Title'], prefs);
        final first = Completer<String>();
        final second = Completer<String>();
        final both = Completer<void>();
        final rendered = Completer<void>();
        final blocks = List.generate(4, (i) => 'Paragraph $i ${'x' * 130}');
        final longArticle = Article(
          id: 'id',
          source: article.source,
          title: 'Title',
          summary: '',
          body: blocks.join('\n'),
          publishedAt: article.publishedAt,
        );
        client.respond = (messages) async {
          final input = jsonDecode(messages.last.content) as Map;
          if (input.values.first == blocks[0]) return first.future;
          if (input.values.first == blocks[1]) {
            both.complete();
            return second.future;
          }
          return '{"0":"后续"}';
        };
        late ReadingTranslation reader;
        reader = ReadingTranslation(longArticle, prefs, translator, () {
          if (!rendered.isCompleted && reader.html?.contains('第二段') == true) {
            rendered.complete();
            reader.stop();
          }
        });
        final request = reader.cycle();
        await both.future.timeout(const Duration(seconds: 3));
        expect(client.calls, 3);
        expect(reader.display('Title'), 'Title\n译Title');
        expect(reader.progress, contains('4 批'));
        second.complete('{"0":"第二段"}');
        await rendered.future.timeout(const Duration(seconds: 3));
        first.complete('{"0":"第一段"}');
        await request;
        expect(reader.html, contains('第二段'));
        expect(reader.html, isNot(contains('第一段')));
        expect(reader.progress, isNull);
        expect(client.calls, 3);
        await reader.start();
        expect(reader.html, contains('第一段'));
        expect(reader.html, contains('第二段'));
        expect(reader.error, isNull);
        expect(client.calls, 6);
      },
    );
    test('toggle and reopen without extra requests', () async {
      final reader = ReadingTranslation(article, prefs, translator, () {});
      await reader.cycle();
      expect(reader.html, contains('wepseed-translation'));
      await reader.cycle();
      expect(reader.html, isNot(contains('wepseed-translation')));
      expect(reader.display('Title'), '译Title');
      await reader.cycle();
      expect(reader.html, isNull);
      await run(['Title'], prefs);
      expect(client.calls, 1);
      await run(['Title'], prefs.copyWith(tone: '专业'));
      expect(client.calls, 2);
    });
    test('split long input, reject invalid mapping, retry', () async {
      client.invalid = true;
      await expectLater(run(['abc'], prefs), throwsA(isA<LlmException>()));
      expect(await db.select(db.translationCache).get(), isEmpty);
      client.invalid = false;
      final text = List.generate(90, (i) => '😀word$i ').join().trim();
      final result = await run([text], prefs);
      expect(result[text]!.replaceAll('译', ''), text);
      expect(client.calls, greaterThan(2));
    });
  });
}
