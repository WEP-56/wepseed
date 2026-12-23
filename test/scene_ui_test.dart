import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/core/theme/app_colors.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/data/repositories/feed_repository.dart';
import 'package:wepseed/data/repositories/scene_repository.dart';
import 'package:wepseed/data/rss/rss_refresh_config.dart';
import 'package:wepseed/desktop/desk_state.dart';
import 'package:wepseed/features/new/new_page.dart';
import 'package:wepseed/features/new/feed_filter_panel.dart';
import 'package:wepseed/providers/article_providers.dart';
import 'package:wepseed/providers/core_providers.dart';
import 'package:wepseed/providers/radar_providers.dart';
import 'package:wepseed/providers/scene_providers.dart';
import 'package:wepseed/providers/settings_provider.dart';

const _a = FeedSource(id: 'a', name: '城市读本', domain: 'a.test');
const _b = FeedSource(id: 'b', name: '技术周刊', domain: 'b.test', kind: 'plugin');
const _c = FeedSource(id: 'c', name: '随笔来信', domain: 'c.test');

class _FakeScenes implements SceneRepository {
  final _changes = StreamController<SceneScope>.broadcast();
  final _pref = <String, Map<String, dynamic>>{};
  final _scenes = <SceneRow>[
    const SceneRow(id: 'work', name: '学习', sortOrder: 0),
    const SceneRow(id: 'play', name: '娱乐', sortOrder: 1),
    const SceneRow(id: 'empty', name: '空场景', sortOrder: 2),
  ];
  String id = 'work';
  SceneScope get scope => SceneScope(
    id: id,
    feedIds: switch (id) {
      'work' => {'a', 'b'},
      'play' => {'c', 'b'},
      'empty' => {},
      _ => null,
    },
    scenes: _scenes,
    unclassifiedCount: 0,
    preferences: _pref[id] ?? {},
  );
  @override
  Stream<SceneScope> watchScope() async* {
    yield scope;
    yield* _changes.stream;
  }

  @override
  Future<void> select(String sceneId) async {
    id = sceneId;
    _changes.add(scope);
  }

  @override
  Future<void> savePreferences(String id, Map<String, dynamic> patch) async {
    _pref[id] = {...?_pref[id], ...patch};
    _changes.add(scope);
  }

  Future<void> dispose() => _changes.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFeeds implements FeedRepository {
  Iterable<String>? refreshed;
  int refreshCalls = 0;
  @override
  Future<void> refreshAll({
    bool wifiOnly = false,
    Iterable<String>? feedIds,
    RssRefreshMode mode = RssRefreshMode.foreground,
  }) async {
    refreshCalls++;
    refreshed = feedIds?.toList();
  }

  @override
  Stream<List<FeedSource>> watchFeeds() => Stream.value(const [_a, _b, _c]);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Explore extends ShowExploreTabNotifier {
  @override
  bool build() => true;
}

Iterable<Article> _articles(FeedSource s) sync* {
  final titles = switch (s.id) {
    'a' => ['城市的冬日清晨，留一点时间给阅读', '从一座旧书店开始的散步', '冬天的小事'],
    'b' => ['写下代码之前，先把问题想清楚', '一个更安静的数字生活', '轻量软件与长期主义'],
    _ => ['来自远方的一封信', '窗外的雨', '阅读是一种相遇'],
  };
  for (var i = 0; i < titles.length; i++) {
    yield Article(
      id: '${s.id}-$i',
      title: titles[i],
      summary: '每日阅读样本',
      body: '',
      source: s,
      publishedAt: DateTime(2026, 12, 23, 9 - i),
    );
  }
}

void main() {
  final capture = Platform.environment['WEPSEED_SCENE_QA'] == '1';
  if (capture) {
    setUpAll(() async {
      final font = File(r'C:\Windows\Fonts\msyh.ttc');
      if (font.existsSync()) {
        final loader = FontLoader('WepseedQA')
          ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
        await loader.load();
      }
      final icons = File(
        r'E:\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf',
      );
      if (icons.existsSync()) {
        await (FontLoader('MaterialIcons')..addFont(
              Future.value(ByteData.sublistView(icons.readAsBytesSync())),
            ))
            .load();
      }
    });
  }
  for (final desktop in [false, true]) {
    testWidgets(
      'scene chooser, filter scope and refresh independent on ${desktop ? 'desktop' : 'mobile'}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(desktop ? 1200 : 390, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.binding.setSurfaceSize(Size(desktop ? 1200 : 390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final repo = _FakeScenes();
        final feeds = _FakeFeeds();
        final app = Scaffold(
          body: desktop
              ? const DeskScope(depth: 0, narrow: false, child: NewPage())
              : const NewPage(),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sceneRepositoryProvider.overrideWithValue(repo),
              sceneScopeProvider.overrideWith((ref) => repo.watchScope()),
              feedRepositoryProvider.overrideWithValue(feeds),
              showExploreTabProvider.overrideWith(_Explore.new),
              settingsProvider.overrideWith(
                (ref) => Stream.value(const AppSettings()),
              ),
              sceneFeedsProvider.overrideWith((ref) {
                final scope = ref.watch(sceneScopeProvider).value;
                return Stream.value([
                  for (final f in [_a, _b, _c])
                    if (scope?.feedIds?.contains(f.id) == true) f,
                ]);
              }),
              scopedUnreadCountsProvider.overrideWith(
                (ref) => Stream.value(const {}),
              ),
              filteredArticlesProvider.overrideWith((ref) {
                final scope = ref.watch(sceneScopeProvider).value;
                final filter = ref.watch(feedFilterProvider);
                return AsyncData([
                  for (final f in [_a, _b, _c])
                    if (scope?.feedIds?.contains(f.id) == true &&
                        (!filter.restrictFeedIds ||
                            filter.feedIds.contains(f.id)))
                      ..._articles(f),
                ]);
              }),
            ],
            child: RepaintBoundary(
              key: const ValueKey('qa-capture'),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ThemeData(
                  useMaterial3: true,
                  brightness: desktop ? Brightness.dark : Brightness.light,
                  fontFamily: capture ? 'WepseedQA' : null,
                  scaffoldBackgroundColor: desktop
                      ? AppColors.ink
                      : AppColors.canvas,
                  colorScheme: desktop
                      ? const ColorScheme.dark(
                          surface: AppColors.ink,
                          onSurface: AppColors.textPrimaryDark,
                          primary: AppColors.white,
                          onPrimary: AppColors.black,
                        )
                      : const ColorScheme.light(
                          surface: AppColors.canvas,
                          onSurface: AppColors.textPrimaryLight,
                          primary: AppColors.black,
                          onPrimary: AppColors.white,
                        ),
                ),
                home: app,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('学习'), findsOneWidget);
        expect(find.text('城市读本'), findsWidgets);
        expect(find.text('随笔来信'), findsNothing);

        // The selector uses an anchored desktop popup and a mobile bottom sheet.
        await tester.tap(find.text('学习'));
        await tester.pumpAndSettle();
        if (capture && desktop) {
          await expectLater(
            find.byKey(const ValueKey('qa-capture')),
            matchesGoldenFile('../build/qa/scene-picker-desktop.png'),
          );
        }
        await tester.tap(find.text('娱乐'));
        await tester.pumpAndSettle();
        expect(repo.id, 'play');
        expect(find.text('随笔来信'), findsWidgets);
        expect(find.text('城市读本'), findsNothing);

        await tester.tap(find.byType(FeedFilterButton));
        await tester.pumpAndSettle();
        expect(find.text('时间'), findsOneWidget);
        await tester.tap(find.text('今天'));
        await tester.pumpAndSettle();
        if (capture && !desktop) {
          await expectLater(
            find.byKey(const ValueKey('qa-capture')),
            matchesGoldenFile('../build/qa/feed-filters-mobile.png'),
          );
        }
        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();
        expect((repo.scope.preferences['filter'] as Map)['timeRange'], 'today');

        // Apply an explicit empty source filter. It is not the same as all.
        await repo.savePreferences('play', {
          'filter': const FeedFilter(restrictFeedIds: true).toJson(),
        });
        await tester.pumpAndSettle();
        expect(find.text('当前筛选下没有内容'), findsOneWidget);
        final refresh = tester.state<RefreshIndicatorState>(
          find.byType(RefreshIndicator),
        );
        unawaited(refresh.show());
        await tester.pumpAndSettle();
        expect(feeds.refreshCalls, 1);
        expect(feeds.refreshed!.toSet(), {'b', 'c'});
        await tester.tap(find.text('清除筛选'));
        await tester.pumpAndSettle();
        expect(find.text('当前筛选下没有内容'), findsNothing);

        await tester.tap(find.text('娱乐'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('空场景'));
        await tester.pumpAndSettle();
        expect(find.text('添加订阅'), findsOneWidget);
        expect(find.text('从已有源选择'), findsOneWidget);
        final emptyRefresh = tester.state<RefreshIndicatorState>(
          find.byType(RefreshIndicator),
        );
        unawaited(emptyRefresh.show());
        await tester.pumpAndSettle();
        expect(
          feeds.refreshCalls,
          1,
          reason: 'Empty scene must not fall back to all feeds',
        );
        expect(find.text('技术周刊'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await repo.dispose();
      },
    );
  }
}
