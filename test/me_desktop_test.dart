import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/features/me/curiosities/curiosity_controller.dart';
import 'package:wepseed/features/me/curiosities/curiosity_painters.dart';
import 'package:wepseed/features/me/curiosities/curiosity_sheets.dart';
import 'package:wepseed/features/me/curiosities/solar_almanac.dart';
import 'package:wepseed/features/me/me_page.dart';

void main() {
  final date = AlmanacSnapshot.forDate(DateTime(2026, 12, 22));
  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    testWidgets('flip settles into untransformed text on $platform', (
      tester,
    ) async {
      final win = platform == TargetPlatform.windows;
      await tester.binding.setSurfaceSize(Size(win ? 1600 : 390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var flipped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => AlmanacFlipCard(
                almanac: date,
                palette: SeasonPalette.of(date.season, false),
                flipped: flipped,
                onTap: () => update(() => flipped = !flipped),
                onLongPress: () {},
                onOpenWheel: () {},
              ),
            ),
          ),
        ),
      );
      final card = find.byType(AlmanacFlipCard);
      final transforms = find.descendant(
        of: card,
        matching: find.byType(Transform),
      );
      await tester.tap(card);
      await tester.pump();
      await tester.pump(Duration(milliseconds: win ? 110 : 160));
      final transform = tester.widget<Transform>(transforms).transform;
      expect(transform.entry(3, win ? 0 : 1), 0);
      expect(transform.entry(3, win ? 1 : 0), isNot(0));
      await tester.pumpAndSettle();
      expect(find.text('今日读签'), findsOneWidget);
      expect(transforms, findsNothing);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('今日读签'), findsNothing);
      expect(transforms, findsNothing);
    });
  }
  testWidgets('Windows cabinet scrolls with wheel and mouse drag', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [unlockedSpecimensProvider.overrideWithValue({})],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showSpecimenCabinetSheet(context, almanac: date),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final list = find.byType(ListView);
    final controller = tester.widget<ListView>(list).controller!;
    expect(controller.position.maxScrollExtent, greaterThan(0));
    final center = tester.getCenter(list);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: center,
        scrollDelta: const Offset(0, 80),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    controller.jumpTo(0);
    await tester.pump();
    await tester.drag(
      list,
      const Offset(-120, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
  });
}
