/// Names that mark an embedding model across providers. A catalog rarely says
/// what a model is for, so this only ever orders a list, never hides from it.
final RegExp _embeddingModelName = RegExp(
  r'embed|(^|[^a-z0-9])(bge|gte|e5|minilm|mpnet)([^a-z0-9]|$)',
  caseSensitive: false,
);

/// Whether [id] looks like an embedding model. Rerankers share the family
/// names (`bge-reranker`) but return no vectors.
bool looksLikeEmbeddingModel(String id) =>
    _embeddingModelName.hasMatch(id) && !id.toLowerCase().contains('rerank');

/// [ids] with the embedding models on top; the order is otherwise kept.
List<String> embeddingModelsFirst(List<String> ids) => [
  ...ids.where(looksLikeEmbeddingModel),
  ...ids.where((id) => !looksLikeEmbeddingModel(id)),
];
