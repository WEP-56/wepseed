import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/plugins/manifest.dart';
import 'package:wepseed/data/plugins/registry.dart';
import 'package:wepseed/data/plugins/transport.dart';
import 'package:wepseed/data/repositories/scene_repository.dart';
import 'package:wepseed/features/sources/source_panels.dart';
import 'package:wepseed/providers/scene_providers.dart';
import 'package:wepseed/providers/core_providers.dart';

const _manifest =
    r'{"schemaVersion":1,"id":"org.example.fixture","version":"1.0.0","name":"Fixture","origins":["https://example.org"],"parameters":[{"key":"user","label":"作者","type":"text","default":"42"}],"list":{"request":{"url":"https://example.org/list?id={{params.user}}"},"format":"json","items":"$.items","fields":{"guid":{"path":"$.id"},"title":{"path":"$.title"}}}}';

class _Registry extends PluginRegistry {
  _Registry(super.db);
  int downloads = 0, installs = 0;
  bool? automatic, share;
  @override
  Future<SourceDocument> download(String value) async {
    downloads++;
    final url = Uri.parse(value);
    return SourceDocument(
      url,
      PluginHttpResult(body: _manifest, finalUrl: url),
    );
  }

  @override
  Future<void> install(
    PluginManifest manifest, {
    required String sourceType,
    Uri? updateUrl,
    bool autoUpdate = false,
    bool shareUpdateUrl = false,
    String? etag,
    String? lastModified,
  }) async {
    installs++;
    automatic = autoUpdate;
    share = shareUpdateUrl;
  }
}

void main() {
  for (final desktop in [false, true]) {
    testWidgets(
      'install consent precedes source preview (${desktop ? 'wide' : 'narrow'})',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = desktop
            ? const Size(1100, 800)
            : const Size(390, 844);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final db = AppDatabase(NativeDatabase.memory());
        final registry = _Registry(db);
        addTearDown(db.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              pluginRegistryProvider.overrideWithValue(registry),
              sceneScopeProvider.overrideWith(
                (_) => Stream.value(
                  const SceneScope(
                    id: 'all',
                    feedIds: null,
                    scenes: [],
                    unclassifiedCount: 0,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => Center(
                    child: TextButton(
                      onPressed: () => showAddSource(
                        context,
                        ref,
                        initialUrl: 'https://publish.example.org/fixture.json',
                      ),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        for (final submit in [false, true]) {
          await tester.tap(find.text('粘贴 JSON'));
          await tester.pumpAndSettle();
          expect(find.text('粘贴插件'), findsOneWidget);
          await tester.enterText(find.byType(TextField).last, _manifest);
          tester.view.viewInsets = const FakeViewPadding(bottom: 280);
          await tester.pumpAndSettle();
          final action = submit
              ? find.text('继续').last
              : find.byTooltip('关闭').last;
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          await tester.tap(action);
          await tester.pump();
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (submit) {
            expect(find.text('访问来源'), findsOneWidget);
            await tester.tap(find.byTooltip('关闭').last);
            await tester.pumpAndSettle();
          }
          expect(registry.downloads, 0);
          expect(registry.installs, 0);
        }
        await tester.tap(find.text('继续'));
        await tester.pumpAndSettle();
        expect(registry.downloads, 1);
        expect(registry.installs, 0);
        expect(find.text('访问来源'), findsOneWidget);
        expect(find.text('https://example.org'), findsOneWidget);
        await tester.tap(find.byTooltip('关闭').last);
        await tester.pumpAndSettle();
        expect(registry.installs, 0);
        await tester.tap(find.text('继续'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('确认安装'));
        await tester.tap(find.text('确认安装'));
        await tester.pumpAndSettle();
        expect(registry.downloads, 2);
        expect(registry.installs, 1);
        expect(registry.automatic, isTrue);
        expect(registry.share, isFalse);
        expect(find.text('新订阅'), findsOneWidget);
        expect(find.text('预览'), findsOneWidget);
        expect(find.text('42'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
