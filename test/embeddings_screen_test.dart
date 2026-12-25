import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/lorebook.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/core/state/lorebook_provider.dart';
import 'package:glaze_flutter/features/embeddings/embedding_connection_editor.dart';
import 'package:glaze_flutter/features/embeddings/widgets/vector_rebuild_group.dart';
import 'package:glaze_flutter/features/embeddings/widgets/vector_rebuild_options.dart';
import 'package:glaze_flutter/features/embeddings/widgets/vector_rebuild_options_group.dart';
import 'package:glaze_flutter/features/embeddings/widgets/vector_search_group.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';

/// Without EasyLocalization `.tr()` returns the key, so the rows are found by
/// their translation keys.
void main() {
  const preset = ApiConfig(
    id: 'embedding',
    mode: kEmbeddingPresetMode,
    embeddingEnabled: true,
    embeddingUseSame: false,
    embeddingEndpoint: 'https://vectors.example/v1',
    embeddingModel: 'text-embedding-3-small',
    embeddingMaxChunkTokens: 2048,
  );

  late AppDatabase db;
  late ProviderContainer container;

  Future<void> pumpEditor(
    WidgetTester tester, {
    LorebookGlobalSettings settings = const LorebookGlobalSettings(),
  }) async {
    SharedPreferences.setMockInitialValues({kEmbeddingPresetsSeededKey: true});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
        lorebookSettingsProvider.overrideWith((_) => settings),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      await container.read(apiConfigRepoProvider).put(preset);
      await container.read(embeddingPresetListProvider.future);
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EmbeddingConnectionEditor(
                groups: [VectorSearchGroup(), VectorRebuildGroup()],
                advancedGroups: [
                  VectorSearchLimitsGroup(),
                  VectorRebuildOptionsGroup(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Finder field(String label) => find.descendant(
    of: find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == 'MenuFieldItem',
      ),
    ),
    matching: find.byType(TextField),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    // A frame to start whatever the tap opened, then the time it slides in.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('everyday settings are on screen, limits are folded away', (
    tester,
  ) async {
    await pumpEditor(tester);

    expect(find.text('label_keyword_scan_depth'), findsOneWidget);
    expect(find.text('label_vector_scan_depth'), findsOneWidget);
    expect(find.text('vector_rebuild_start'), findsOneWidget);
    expect(find.text('embeddings_advanced_desc'), findsOneWidget);
    const advanced = [
      'settings_max_tokens_chunk',
      'settings_embedding_requests_per_minute',
      'label_similarity_threshold',
      'label_top_k',
      'vector_rebuild_raw_chat',
      'vector_reindex_start',
    ];
    for (final label in advanced) {
      expect(find.text(label), findsNothing, reason: label);
    }

    await tap(tester, find.text('section_advanced'));
    for (final label in advanced) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('the two depths are separate settings', (tester) async {
    await pumpEditor(tester);

    await tester.enterText(field('label_vector_scan_depth'), '12');
    await tester.pump();
    var s = container.read(lorebookSettingsProvider);
    expect((s.scanDepth, s.vectorScanDepth), (10, 12));

    await tester.enterText(field('label_keyword_scan_depth'), '20');
    await tester.pump();
    // Out of range, so the last valid value stays.
    await tester.enterText(field('label_vector_scan_depth'), '0');
    await tester.pump();
    s = container.read(lorebookSettingsProvider);
    expect((s.scanDepth, s.vectorScanDepth), (20, 12));
  });

  testWidgets('says so while lorebooks do not search by meaning', (
    tester,
  ) async {
    await pumpEditor(tester);
    expect(find.text('embeddings_keys_only_hint'), findsOneWidget);

    container.read(lorebookSettingsProvider.notifier).state =
        const LorebookGlobalSettings(searchType: 'both');
    await tester.pump();
    expect(find.text('embeddings_keys_only_hint'), findsNothing);
  });

  testWidgets('rebuild options survive folding the section', (tester) async {
    await pumpEditor(tester);
    await tap(tester, find.text('section_advanced'));
    await tester.enterText(field('vector_rebuild_batch_size'), '3');
    await tester.pump();

    await tap(tester, find.text('section_advanced'));
    await tap(tester, find.text('section_advanced'));

    expect(container.read(vectorRebuildOptionsProvider).batchSize, 3);
    expect(
      tester
          .widget<TextField>(field('vector_rebuild_batch_size'))
          .controller!
          .text,
      '3',
    );
  });

  testWidgets('reset touches the advanced settings only', (tester) async {
    await pumpEditor(
      tester,
      settings: const LorebookGlobalSettings(
        searchType: 'both',
        scanDepth: 25,
        vectorScanDepth: 7,
        vectorTopK: 40,
        vectorThreshold: 0.9,
      ),
    );
    await tap(tester, find.text('section_advanced'));
    expect(
      tester
          .widget<TextField>(field('settings_max_tokens_chunk'))
          .controller!
          .text,
      '2048',
    );

    await tap(tester, find.text('action_reset'));
    await tap(tester, find.text('btn_reset'));
    await tester.pump(const Duration(milliseconds: 400));

    final s = container.read(lorebookSettingsProvider);
    expect((s.vectorTopK, s.vectorThreshold), (10, 0.45));
    expect((s.searchType, s.scanDepth, s.vectorScanDepth), ('both', 25, 7));
    expect(
      tester.widget<TextField>(field('label_top_k')).controller!.text,
      '10',
    );
    expect(
      tester
          .widget<TextField>(field('settings_max_tokens_chunk'))
          .controller!
          .text,
      '512',
    );
    // Let the debounced preset save run out.
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  });
}
