import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/chat/widgets/script_link_prompt.dart';

void main() {
  const url = 'https://open.example/search/a';

  Future<BuildContext> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: SizedBox())),
      ),
    );
    return tester.element(find.byType(SizedBox).first);
  }

  for (final (label, opens) in [
    ('script_link_open', true),
    ('btn_cancel', false),
  ]) {
    testWidgets('$label answers $opens', (tester) async {
      final context = await pump(tester);
      final answer = confirmScriptLink(context, url);
      await tester.pumpAndSettle();
      expect(find.text(url), findsOneWidget);
      // A second question does not stack on the first.
      expect(await confirmScriptLink(context, url), isFalse);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(await answer, opens);
    });
  }

  testWidgets('only web links are asked about', (tester) async {
    final context = await pump(tester);
    expect(await confirmScriptLink(context, 'tel:123'), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('tel:123'), findsNothing);
  });
}
