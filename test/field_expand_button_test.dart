import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/shared/widgets/fullscreen_editor.dart';
import 'package:glaze_flutter/shared/widgets/glaze_text_field.dart';
import 'package:glaze_flutter/shared/widgets/menu_group.dart';

void main() {
  final expand = find.byIcon(Icons.open_in_full);
  final editorField = find.descendant(
    of: find.byType(FullscreenEditorScreen),
    matching: find.byType(TextField),
  );

  Future<void> pump(WidgetTester tester, List<Widget> children) =>
      tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(body: ListView(children: children)),
          ),
        ),
      );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(expand);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(editorField, findsOneWidget);
  }

  testWidgets('a one-line menu field edits full screen without line breaks', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'one');
    addTearDown(controller.dispose);
    final reported = <String>[];
    await pump(tester, [
      MenuFieldItem(
        label: 'Find',
        controller: controller,
        expandable: true,
        onChanged: reported.add,
      ),
    ]);

    await open(tester);
    await tester.enterText(editorField, 'one,\ntwo');

    expect(controller.text, 'one,two');
    expect(reported, ['one,two']);
  });

  testWidgets('a multi-line field keeps line breaks', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await pump(tester, [
      GlazeTextField(controller: controller, maxLines: 4, expandTitle: 'Text'),
    ]);

    await open(tester);
    await tester.enterText(editorField, 'a\nb');

    expect(controller.text, 'a\nb');
  });

  testWidgets('edits survive the field scrolling out of its list', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              controller: scroll,
              children: [
                MenuFieldItem(
                  label: 'Text',
                  controller: controller,
                  maxLines: 3,
                ),
                const SizedBox(height: 5000),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(expand);
    await tester.pump();
    scroll.jumpTo(4000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(editorField, 'kept');

    expect(controller.text, 'kept');
  });

  testWidgets('one-line fields have no button by default', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await pump(tester, [
      MenuFieldItem(label: 'Tags', controller: controller),
      GlazeTextField(controller: controller, hint: 'Search'),
    ]);

    expect(expand, findsNothing);
  });
}
