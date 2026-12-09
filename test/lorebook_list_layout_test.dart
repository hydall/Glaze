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
/// level of their own, the folders, then the lorebooks under a heading that
/// carries the sort and filter — no settings unfolding above the list.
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
    await pumpGlazeApp(tester, container: container);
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
    // The sort and filter head the lorebooks, under the folders.
    final heading = find.text('Lorebooks · 1');
    expect(heading, findsOneWidget);
    expect(
      tester.getTopLeft(heading).dy,
      greaterThan(tester.getTopLeft(find.text('Worlds')).dy),
    );
    expect(
      tester.getTopLeft(heading).dy,
      lessThan(tester.getTopLeft(find.text('Eldoria world')).dy),
    );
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
