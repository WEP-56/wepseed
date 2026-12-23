import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wepseed/widgets/selectable_markdown.dart';

void main() {
  testWidgets('renders markdown using selectable rich text', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SelectableMarkdown(
            data: '**bold**\n\n- first item\n- second item\n\n> quoted text',
          ),
        ),
      ),
    );

    final selectable = tester.widgetList<SelectableText>(
      find.byType(SelectableText),
    );
    expect(selectable, isNotEmpty);
    expect(
      selectable.any((widget) => widget.textSpan?.toPlainText() == 'bold'),
      isTrue,
    );
    expect(find.text('first item'), findsOneWidget);
    expect(find.text('quoted text'), findsOneWidget);
  });
}
