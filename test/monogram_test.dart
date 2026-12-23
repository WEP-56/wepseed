import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/core/theme/app_colors.dart';
import 'package:wepseed/core/utils/monogram.dart';

/// 底栏 ME tab 未选中时用 `MonogramAvatar(filled: false)`：应只有三级灰色
/// 首字母、无底无描边，和其它 tab 未选中图标的 textTertiary 一致。
void main() {
  Widget harness({required bool dark, required bool filled}) {
    return MaterialApp(
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      home: Scaffold(
        body: Center(
          child: MonogramAvatar(label: '旅人', size: 22, filled: filled),
        ),
      ),
    );
  }

  testWidgets('未选中：只有灰色首字母，无 Container 底色/描边', (tester) async {
    await tester.pumpWidget(harness(dark: false, filled: false));

    expect(find.text('旅'), findsOneWidget);
    final text = tester.widget<Text>(find.text('旅'));
    expect(text.style?.color, AppColors.textTertiaryLight);
    expect(
      find.descendant(
        of: find.byType(MonogramAvatar),
        matching: find.byType(Container),
      ),
      findsNothing,
    );
  });

  testWidgets('未选中（暗色）：用暗色的三级灰', (tester) async {
    await tester.pumpWidget(harness(dark: true, filled: false));

    final text = tester.widget<Text>(find.text('旅'));
    expect(text.style?.color, AppColors.textTertiaryDark);
  });

  testWidgets('选中：仍是彩色 plate + 白字', (tester) async {
    await tester.pumpWidget(harness(dark: false, filled: true));

    final text = tester.widget<Text>(find.text('旅'));
    expect(text.style?.color, Colors.white);
    expect(
      find.descendant(
        of: find.byType(MonogramAvatar),
        matching: find.byType(Container),
      ),
      findsOneWidget,
    );
  });
}
