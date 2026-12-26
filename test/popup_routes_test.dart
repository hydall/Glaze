import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/navigation/popup_routes.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('a popup counts on whichever navigator it opens, a page never', (
    tester,
  ) async {
    final popups = PopupRoutes();
    addTearDown(popups.dispose);
    late BuildContext page;
    final router = GoRouter(
      observers: [popups.observer()],
      routes: [
        ShellRoute(
          observers: [popups.observer()],
          builder: (_, _, child) => child,
          routes: [
            GoRoute(
              path: '/',
              builder: (context, _) {
                page = context;
                return const Text('chat');
              },
            ),
            GoRoute(path: '/other', builder: (_, _) => const Text('other')),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    expect(popups.value, isFalse);

    unawaited(router.push('/other'));
    await tester.pumpAndSettle();
    expect(popups.value, isFalse);
    router.pop();
    await tester.pumpAndSettle();

    for (final root in [true, false]) {
      unawaited(
        showModalBottomSheet<void>(
          context: page,
          useRootNavigator: root,
          builder: (_) => const Text('sheet'),
        ),
      );
      await tester.pumpAndSettle();
      expect(popups.value, isTrue);

      unawaited(
        showDialog<void>(context: page, builder: (_) => const Text('dialog')),
      );
      await tester.pumpAndSettle();
      Navigator.of(page, rootNavigator: true).pop();
      await tester.pumpAndSettle();
      expect(popups.value, isTrue, reason: 'the sheet is still open');

      Navigator.of(page, rootNavigator: root).pop();
      await tester.pumpAndSettle();
      expect(popups.value, isFalse);
    }
  });
}
