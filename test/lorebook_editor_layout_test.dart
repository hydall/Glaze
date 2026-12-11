import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/lorebook.dart';
import 'package:glaze_flutter/core/navigation/router.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/core/state/lorebook_embedding_provider.dart';

import 'helpers/pump_glaze_app.dart';

/// A lorebook's editor: a settings card over the entries that opens the
/// book's settings (with the book's own actions) as a level of their own, a
/// search button where the header's menu was, and entries that multi-select
/// on a long press.
void main() {
  setUpAll(initLocalizationOnce);

  Future<ProviderContainer> open(
    WidgetTester tester, {
    bool vectors = false,
  }) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
        if (vectors) embeddingConfiguredProvider.overrideWithValue(true),
        routerProvider.overrideWithValue(
          buildRouter(GlobalKey<NavigatorState>(), isForceMobile: () => true),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    await container
        .read(lorebookRepoProvider)
        .put(
          Lorebook(
            id: 'lb1',
            name: 'Eldoria world',
            settings: LorebookSettings(vectorSearchEnabled: vectors),
            entries: const [
              LorebookEntry(id: 'e1', comment: 'Capital city', keys: ['city']),
              LorebookEntry(id: 'e2', comment: 'Old forest', keys: ['forest']),
            ],
          ),
        );
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpGlazeApp(
      tester,
      container: container,
      // No guided tour over the screens.
      prefsSeed: {
        for (final key in const [
          'guide_tabs_shown',
          'guide_tools_shown',
          'guide_lorebook_capture_shown',
        ])
          key: true,
      },
    );
    container.read(routerProvider).go('/tools/lorebooks');
    await pumpNavigation(tester);
    await pumpNavigation(tester);
    await tester.tap(find.text('Eldoria world'));
    await pumpNavigation(tester);
    await pumpNavigation(tester);
    return container;
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }

  testWidgets('the entries open under a settings card, with search in the '
      'header and no old vector buttons', (tester) async {
    await open(tester);

    expect(find.text('Lorebook Settings'), findsOneWidget);
    expect(find.text('Capital city'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsNWidgets(2)); // the two rows
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.text('Enable Vector All'), findsNothing);
    expect(find.text('Match Global'), findsNothing);
    // The settings are not folded open above the entries.
    expect(find.text('Matching'), findsNothing);

    await tester.tap(find.byIcon(Icons.search));
    await pumpNavigation(tester);
    await tester.enterText(find.byType(TextField).first, 'forest');
    await pumpNavigation(tester);
    expect(find.text('Old forest'), findsOneWidget);
    expect(find.text('Capital city'), findsNothing);
    await finish(tester);
  });

  testWidgets('the settings card opens the book settings with its actions', (
    tester,
  ) async {
    await open(tester);

    await tester.tap(find.text('Lorebook Settings'));
    await pumpNavigation(tester);
    expect(find.text('Rename lorebook'), findsOneWidget);
    expect(find.text('Matching'), findsOneWidget);
    expect(find.text('Capital city'), findsNothing);

    await tester.binding.handlePopRoute();
    await pumpNavigation(tester);
    expect(find.text('Matching'), findsNothing);
    expect(find.text('Capital city'), findsOneWidget);
    await finish(tester);
  });

  Future<void> openSelectionMenu(WidgetTester tester) async {
    await tester.longPress(find.text('Capital city'));
    await pumpNavigation(tester);
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.text('Old forest'));
    await pumpNavigation(tester);
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_horiz_rounded).last);
    await pumpNavigation(tester);
  }

  testWidgets('with vectors on, the entry menus offer the vector actions', (
    tester,
  ) async {
    await open(tester, vectors: true);

    await openSelectionMenu(tester);
    expect(find.text('Disable entries'), findsOneWidget);
    expect(find.text('Turn vector search on'), findsOneWidget);
    expect(find.text('Index vectors'), findsOneWidget);
    expect(find.text('Delete Vector Indexes'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('with vectors off, the entry menus leave them out', (
    tester,
  ) async {
    await open(tester);

    await openSelectionMenu(tester);
    expect(find.text('Disable entries'), findsOneWidget);
    expect(find.text('Turn vector search on'), findsNothing);
    expect(find.text('Index vectors'), findsNothing);
    expect(find.text('Delete Vector Indexes'), findsNothing);
    await tester.tapAt(const Offset(200, 60));
    await pumpNavigation(tester);
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await pumpNavigation(tester);

    await tester.tap(find.byIcon(Icons.more_vert).first);
    await pumpNavigation(tester);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Turn vector search on'), findsNothing);
    expect(find.text('Index Entry'), findsNothing);
    await finish(tester);
  });
}
