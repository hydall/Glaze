import 'package:flutter_test/flutter_test.dart';

import 'package:glaze_flutter/core/llm/embedding_model_order.dart';

void main() {
  test('embedding models come first and nothing is dropped', () {
    expect(
      embeddingModelsFirst(const [
        'models/aqa',
        'models/gemini-embedding-001',
        'models/gemini-flash-latest',
        'baai/bge-m3',
        'baai/bge-reranker-v2-m3',
        'intfloat/multilingual-e5-large',
        'text-embedding-3-small',
      ]),
      const [
        'models/gemini-embedding-001',
        'baai/bge-m3',
        'intfloat/multilingual-e5-large',
        'text-embedding-3-small',
        'models/aqa',
        'models/gemini-flash-latest',
        'baai/bge-reranker-v2-m3',
      ],
    );
  });
}
