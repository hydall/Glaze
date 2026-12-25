import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/folder.dart';
import 'package:glaze_flutter/core/models/lorebook.dart';
import 'package:glaze_flutter/core/navigation/router.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/core/state/folder_provider.dart';

import 'helpers/pump_glaze_app.dart';

/// The lorebook list's top level: a card that opens the global settings as a
/// level of their own, a heading that carries the sort and filter, then the
/// folders and the lorebooks — no settings unfolding above the list.
void main() {
  setUpAll(initLocalizationOnce);

  Future<ProviderContainer> open(WidgetTester tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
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
        .put(const Lorebook(id: 'lb1', name: 'Eldoria world'));
    await container
        .read(folderRepoProvider)
        .create(domain: FolderDomain.lorebook, name: 'Worlds');
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpGlazeApp(
      tester,
      container: container,
      // On a slow run the first-open guides cover the list and take the taps.
      prefsSeed: const {'guide_tabs_shown': true, 'guide_tools_shown': true},
    );
    container.read(routerProvider).go('/tools/lorebooks');
    await pumpNavigation(tester);
    await pumpNavigation(tester);
    return container;
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }

  testWidgets('top level lists the settings card, folders and lorebooks', (
    tester,
  ) async {
    await open(tester);

    expect(find.text('Global Settings'), findsOneWidget);
    expect(find.text('Apply to every lorebook'), findsOneWidget);
    expect(find.text('Keys'), findsOneWidget);
    expect(find.text('Worlds'), findsOneWidget);
    // The sort and filter sit under the settings card, over the folders and
    // the lorebooks.
    final heading = find.text('Lorebooks');
    expect(heading, findsOneWidget);
    double top(Finder f) => tester.getTopLeft(f).dy;
    expect(top(heading), greaterThan(top(find.text('Global Settings'))));
    expect(top(heading), lessThan(top(find.text('Worlds'))));
    expect(top(find.text('Worlds')), lessThan(top(find.text('Eldoria world'))));
    expect(find.text('Eldoria world'), findsOneWidget);
    // The settings themselves are not laid out above the list.
    expect(find.text('Matching'), findsNothing);
    await finish(tester);
  });

  testWidgets('the settings card opens the settings in the list\'s place', (
    tester,
  ) async {
    await open(tester);

    await tester.tap(find.text('Global Settings'));
    await pumpNavigation(tester);
    expect(find.text('Matching'), findsOneWidget);
    expect(find.text('Eldoria world'), findsNothing);
    expect(find.text('Add'), findsNothing);

    await tester.binding.handlePopRoute();
    await pumpNavigation(tester);
    expect(find.text('Matching'), findsNothing);
    expect(find.text('Eldoria world'), findsOneWidget);
    await finish(tester);
  });
}
