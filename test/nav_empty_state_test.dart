import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/data/models/models.dart';
import 'package:wepseed/features/new/new_page.dart';
import 'package:wepseed/providers/article_providers.dart';
import 'package:wepseed/providers/feed_providers.dart';

/// Regression: New 的空态曾用 `setTab(2)` 跳 Tab，而 `visibleAppTabs` 在 Explore
/// 可见时下标 2 是 ME，于是「去添加订阅」把人送到个人页。空态改为就地打开添加
/// 表单后，这条路径不再依赖 Tab 下标。
void main() {
  Widget harness() {
    return ProviderScope(
      overrides: [
        feedsProvider.overrideWith((ref) => Stream.value(const <FeedSource>[])),
        filteredArticlesProvider.overrideWith(
          (ref) => const AsyncValue.data(<Article>[]),
        ),
        feedFilterProvider.overrideWith((ref) => const FeedFilter()),
      ],
      child: const MaterialApp(home: Scaffold(body: NewPage())),
    );
  }

  Future<void> pumpEmptyNew(WidgetTester tester) async {
    await tester.pumpWidget(harness());
    await tester.pump();
    expect(find.text('添加订阅源，开始你的信息流'), findsOneWidget);
    expect(find.text('去添加订阅'), findsOneWidget);
  }

  testWidgets('空态的「去添加订阅」就地打开添加订阅表单', (tester) async {
    await pumpEmptyNew(tester);

    await tester.tap(find.text('去添加订阅'));
    await tester.pumpAndSettle();

    expect(find.text('添加订阅'), findsOneWidget);
    expect(find.text('Feed URL'), findsOneWidget);
  });

  testWidgets('空态的顶部提示条打开同一个表单', (tester) async {
    await pumpEmptyNew(tester);

    await tester.tap(find.text('添加订阅源，开始你的信息流'));
    await tester.pumpAndSettle();

    expect(find.text('Feed URL'), findsOneWidget);
  });
}
