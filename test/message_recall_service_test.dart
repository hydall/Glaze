import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/db/repositories/embedding_repo.dart';
import 'package:glaze_flutter/core/llm/embedding_service.dart';
import 'package:glaze_flutter/core/llm/message_recall_service.dart';
import 'package:glaze_flutter/core/llm/vector_math.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/utils/cast_helpers.dart';

class _FakeEmbeddingService extends EmbeddingService {
  @override
  Future<List<EmbeddingChunk>> getEmbeddingsWithChunks(
    List<String> texts,
    EmbeddingConfig config, {
    cancelToken,
    captureContext,
    bool foreground = false,
  }) async {
    return const [
      EmbeddingChunk(text: 'query', vector: [1, 0]),
    ];
  }
}

void main() {
  test('opening the database restores indexed chat recall', () async {
    final dir = await Directory.systemTemp.createTemp('glaze_vector_restore_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/glaze.db');
    final seeded = AppDatabase.forTesting(NativeDatabase(file));
    final bytes = vectorListToBytes([
      [1, 0],
    ]);
    final metadata = jsonEncode({
      'messageIds': ['older'],
      'chunks': [
        {'index': 0, 'text': 'Older memory'},
      ],
    });
    try {
      for (final (id, stored) in [
        ('restored', jsonEncode(bytes)),
        ('intact', bytes),
        for (var i = 0; i < 16; i++) ('invalid-$i', '[1,0,0,0]'),
      ]) {
        await seeded.customStatement(
          'INSERT INTO embeddings (entry_id, source_type, source_id, '
          'vectors_blob, retrieval_hints_json) VALUES (?, ?, ?, ?, ?)',
          [id, 'chat_message', 's1', stored, metadata],
        );
      }
    } finally {
      await seeded.close();
    }

    final upgraded = AppDatabase.forTesting(
      NativeDatabase.createInBackground(file),
    );
    addTearDown(upgraded.close);
    final repo = EmbeddingRepo(upgraded);
    final storage = await upgraded
        .customSelect(
          'SELECT typeof(vectors_blob) AS storage FROM embeddings '
          "WHERE entry_id = 'restored'",
        )
        .getSingle();
    expect(storage.read<String>('storage'), 'blob');
    expect((await repo.getByEntryId('invalid-15'))!.vectorsBlob, isNull);
    expect((await repo.getByEntryId('intact'))!.vectorsBlob, bytes);
    final result = await MessageRecallService(repo, _FakeEmbeddingService())
        .recall(
          sessionId: 's1',
          currentText: 'query',
          config: const EmbeddingConfig(endpoint: 'test'),
        );
    expect(result.matches.map((match) => match.entryId).toSet(), {
      'restored',
      'intact',
    });
    expect(
      result.matches.every((match) => match.text == 'Older memory'),
      isTrue,
    );
  });

  group('MessageRecallService', () {
    late AppDatabase db;
    late EmbeddingRepo repo;
    late MessageRecallService service;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = EmbeddingRepo(db);
      service = MessageRecallService(repo, _FakeEmbeddingService());
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> putChunk({
      required String entryId,
      String sourceType = 'chat_message',
      String sourceId = 's1',
      required List<String> messageIds,
      required String text,
      required List<double> vector,
    }) {
      return repo.putEmbeddingVector(
        entryId: entryId,
        sourceType: sourceType,
        sourceId: sourceId,
        vectors: [vector],
        textHash: computeHash(text),
        retrievalMetadata: {
          'messageIds': messageIds,
          'chunks': [
            {'index': 0, 'text': text},
          ],
        },
      );
    }

    test('excludes chunks overlapping visible message ids', () async {
      await putChunk(
        entryId: 'visible',
        messageIds: ['m10'],
        text: 'visible chunk',
        vector: [1, 0],
      );
      await putChunk(
        entryId: 'older',
        messageIds: ['m1'],
        text: 'older chunk',
        vector: [0.9, 0.1],
      );

      final result = await service.recall(
        sessionId: 's1',
        currentText: 'query',
        config: const EmbeddingConfig(endpoint: 'test'),
        visibleMessageIds: {'m10'},
        threshold: 0,
      );

      expect(result.matches.map((m) => m.entryId), ['older']);
    });

    test(
      'ignores malformed vectors and keeps recalling valid chunks',
      () async {
        final bytes = Uint8List(16);
        ByteData.sublistView(bytes)
          ..setUint32(0, 1, Endian.host)
          ..setUint32(4, 256, Endian.host);
        await db.customStatement(
          'INSERT INTO embeddings (entry_id, source_type, source_id, '
          'vectors_blob) VALUES (?, ?, ?, ?)',
          ['bad', 'chat_message', 's1', bytes],
        );
        final bad = (await repo.getByEntryId('bad'))!;
        expect(repo.hasUsableVectors(bad), isFalse);
        expect(repo.decodeVectors(bad), isEmpty);
        // Test the byte prefix observed in older backup restores directly.
        expect(
          bytesToVectorList(Uint8List.fromList(utf8.encode('[1,0,0,0]'))),
          isEmpty,
        );

        await putChunk(
          entryId: 'older',
          messageIds: ['m1'],
          text: 'older chunk',
          vector: [1, 0],
        );
        final result = await service.recall(
          sessionId: 's1',
          currentText: 'query',
          config: const EmbeddingConfig(endpoint: 'test'),
        );
        expect(result.matches.single.entryId, 'older');
      },
    );

    test('keeps non-overlapping chunks', () async {
      await putChunk(
        entryId: 'older',
        messageIds: ['m1'],
        text: 'older chunk',
        vector: [1, 0],
      );

      final result = await service.recall(
        sessionId: 's1',
        currentText: 'query',
        config: const EmbeddingConfig(endpoint: 'test'),
        visibleMessageIds: {'m10'},
        threshold: 0,
      );

      expect(result.matches.single.entryId, 'older');
      expect(result.matches.single.messageIds, ['m1']);
    });

    test(
      'rejects future sources and obsolete selected content before recall',
      () async {
        for (final id in ['old', 'changed', 'future']) {
          await putChunk(
            entryId: id,
            messageIds: [id],
            text: 'assistant: $id',
            vector: [1, 0],
          );
        }
        final result = await service.recall(
          sessionId: 's1',
          currentText: 'query',
          config: const EmbeddingConfig(endpoint: 'test'),
          allowedSourceMessageIds: {'old', 'changed'},
          sourceMessages: const {
            'old': ChatMessage(id: 'old', role: 'assistant', content: 'old'),
            'changed': ChatMessage(
              id: 'changed',
              role: 'assistant',
              content: 'selected replacement',
            ),
            'future': ChatMessage(
              id: 'future',
              role: 'assistant',
              content: 'future',
            ),
          },
        );
        expect(result.matches.map((match) => match.entryId), ['old']);
      },
    );

    test('isolates recall rows by source type and session', () async {
      await putChunk(
        entryId: 'current-session',
        messageIds: ['m1'],
        text: 'current session chunk',
        vector: [1, 0],
      );
      await putChunk(
        entryId: 'other-session',
        sourceId: 's2',
        messageIds: ['m2'],
        text: 'other session chunk',
        vector: [1, 0],
      );
      await putChunk(
        entryId: 'other-source',
        sourceType: 'memory_entry',
        messageIds: ['m3'],
        text: 'other source chunk',
        vector: [1, 0],
      );

      final result = await service.recall(
        sessionId: 's1',
        currentText: 'query',
        config: const EmbeddingConfig(endpoint: 'test'),
        threshold: 0,
      );

      expect(result.matches.map((match) => match.entryId), ['current-session']);
    });
  });
}
