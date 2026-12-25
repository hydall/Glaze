import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/llm/embedding_service.dart';
import 'package:glaze_flutter/core/llm/lorebook_embedding_service.dart';
import 'package:glaze_flutter/core/llm/transport/llm_capture_context.dart';
import 'package:glaze_flutter/core/models/lorebook.dart';
import 'package:glaze_flutter/core/services/api_connection_tester.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/core/state/lorebook_embedding_provider.dart';
import 'package:glaze_flutter/core/state/lorebook_provider.dart';
import 'package:glaze_flutter/features/lorebooks/lorebook_list_screen.dart';
import 'package:glaze_flutter/features/lorebooks/widgets/vector_setup_gate.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Embeddings extends EmbeddingService {
  final sent = <String>[];

  @override
  Future<List<EmbeddingChunk>> getEmbeddingsWithChunks(
    List<String> texts,
    EmbeddingConfig config, {
    CancelToken? cancelToken,
    LlmCaptureContext? captureContext,
    bool foreground = false,
  }) async {
    sent.addAll(texts);
    return [
      for (final text in texts)
        EmbeddingChunk(text: text, vector: const [0.1, 0.2]),
    ];
  }
}

void main() {
  const book = Lorebook(
    id: 'b',
    name: 'Eldoria',
    entries: [
      LorebookEntry(id: '1', keys: ['castle'], content: 'A castle'),
      LorebookEntry(id: '2', keys: ['river'], content: 'A river'),
    ],
  );

  late _Embeddings embeddings;
  late ProviderContainer container;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    String searchType = 'both',
    bool configured = true,
    ApiTestResult probe = const ApiTestSuccess('ok'),
  }) async {
    SharedPreferences.setMockInitialValues({kEmbeddingPresetsSeededKey: true});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    embeddings = _Embeddings();
    container = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
        lorebookSettingsProvider.overrideWith(
          (_) => LorebookGlobalSettings(searchType: searchType),
        ),
        embeddingConfiguredProvider.overrideWithValue(configured),
        embeddingConfigProvider.overrideWithValue(
          const EmbeddingConfig(endpoint: 'https://v.example/v1', model: 'm'),
        ),
        embeddingProbeProvider.overrideWithValue(
          EmbeddingProbe((_) async => probe),
        ),
        lorebookEmbeddingServiceProvider.overrideWith(
          (ref) => LorebookEmbeddingService(
            ref.watch(embeddingRepoProvider),
            embeddings,
          ),
        ),
      ],
    );
    await tester.runAsync(() => container.read(lorebookRepoProvider).put(book));
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: LorebookListScreen(startExpanded: true)),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Eldoria'), findsOneWidget);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }

  Future<LorebookSettings?> saved(WidgetTester tester) async =>
      (await tester.runAsync(
        () => container.read(lorebookRepoProvider).getById('b'),
      ))!.settings;

  testWidgets('stays away while lorebooks search by keywords', (tester) async {
    await open(tester, searchType: 'keyword');
    expect(find.textContaining('lorebook_vectors_'), findsNothing);
    await close(tester);
  });

  testWidgets('stays away without an embedding connection', (tester) async {
    await open(tester, configured: false);
    expect(find.textContaining('lorebook_vectors_'), findsNothing);
    await close(tester);
  });

  testWidgets('a tap asks first, then vectorizes the whole book', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('lorebook_vectors_missing'));
    await settle(tester);
    expect(find.text('lorebook_vectors_missing_desc'), findsOneWidget);
    expect(embeddings.sent, isEmpty);

    await tester.tap(find.text('lorebook_vectors_create'));
    await settle(tester);
    await settle(tester);

    expect(embeddings.sent, ['A castle', 'A river']);
    expect((await saved(tester))!.vectorizeAllEntries, isTrue);
    expect(find.text('lorebook_vectors_ready'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a broken connection leaves the book as it was', (tester) async {
    await open(tester, probe: const ApiTestFailure('401'));
    await tester.tap(find.text('lorebook_vectors_missing'));
    await settle(tester);
    await tester.tap(find.text('lorebook_vectors_create'));
    await settle(tester);

    expect(embeddings.sent, isEmpty);
    expect(await saved(tester), isNull);
    await close(tester);
  });

  testWidgets('leaving a book on keywords ends the reminder', (tester) async {
    await open(tester);
    await tester.tap(find.text('lorebook_vectors_missing'));
    await settle(tester);
    await tester.tap(find.text('lorebook_vectors_keep_keys'));
    await settle(tester);

    expect((await saved(tester))!.vectorSearchEnabled, isFalse);
    expect(find.textContaining('lorebook_vectors_'), findsNothing);
    expect(embeddings.sent, isEmpty);
    await close(tester);
  });

  testWidgets('vector-only search offers the combined type instead', (
    tester,
  ) async {
    await open(tester, searchType: 'vector');
    await tester.tap(find.text('lorebook_vectors_missing'));
    await settle(tester);
    expect(find.text('lorebook_vectors_missing_vector_desc'), findsOneWidget);
    expect(find.text('lorebook_vectors_keep_keys'), findsNothing);

    await tester.tap(find.text('lorebook_vectors_use_both'));
    await settle(tester);
    expect(container.read(lorebookSettingsProvider).searchType, 'both');
    await close(tester);
  });
}
