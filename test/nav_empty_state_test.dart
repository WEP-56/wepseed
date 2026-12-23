import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/db/app_database.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/data/repositories/scene_repository.dart';
import 'package:wepseed/features/new/new_page.dart';
import 'package:wepseed/providers/article_providers.dart';
import 'package:wepseed/providers/core_providers.dart';
import 'package:wepseed/providers/scene_providers.dart';

/// Regression: New 的空态曾用 `setTab(2)` 跳 Tab，而 `visibleAppTabs` 在 Explore
/// 可见时下标 2 是 ME，于是「去添加订阅」把人送到个人页。现在空态入口就地打开
/// `showAddSource` 面板，不依赖任何 Tab 下标，这里把这条路径钉住。
void main() {
  testWidgets('空态的「添加订阅」就地打开添加来源面板', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sceneScopeProvider.overrideWith(
            (ref) => Stream.value(
              const SceneScope(
                id: 'all',
                feedIds: null,
                scenes: [],
                unclassifiedCount: 0,
              ),
            ),
          ),
          sceneFeedsProvider.overrideWith(
            (ref) => Stream.value(const <FeedSource>[]),
          ),
          filteredArticlesProvider.overrideWith(
            (ref) => const AsyncValue.data(<Article>[]),
          ),
          feedFilterProvider.overrideWith((ref) => const FeedFilter()),
        ],
        child: const MaterialApp(home: Scaffold(body: NewPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('添加订阅'), findsOneWidget);
    await tester.tap(find.text('添加订阅'));
    await tester.pumpAndSettle();

    // 面板就地弹出：仍在 New 页面上，且能看到添加面板自身的入口。
    expect(find.text('粘贴 JSON'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
  });
}