import 'package:drift/drift.dart';

import '../app_db.dart';
import '../../models/agent_definition.dart';
import '../../models/agent_run.dart';

/// The agent run log (`agent_runs`). Display and debugging only.
class AgentRunRepo {
  final AppDatabase _db;
  const AgentRunRepo(this._db);

  /// Rows kept per chat; older ones are trimmed on insert.
  static const keepPerSession = 300;

  Future<void> insert(AgentRun run) async {
    await _db
        .into(_db.agentRunRows)
        .insert(
          AgentRunRowsCompanion.insert(
            sessionId: run.sessionId,
            messageId: Value(run.messageId),
            agentId: run.agentId,
            agentName: Value(run.agentName),
            phase: run.phase,
            resultType: run.resultType,
            ok: Value(run.ok),
            error: Value(run.error),
            output: Value(run.output),
            promptJson: Value(run.promptJson),
            promptTokens: Value(run.promptTokens),
            completionTokens: Value(run.completionTokens),
            durationMs: Value(run.durationMs),
            createdAt: Value(run.createdAt),
          ),
        );
    await _db.customStatement(
      'DELETE FROM agent_runs WHERE session_id = ? AND id NOT IN '
      '(SELECT id FROM agent_runs WHERE session_id = ? '
      'ORDER BY created_at DESC, id DESC LIMIT ?)',
      [run.sessionId, run.sessionId, keepPerSession],
    );
  }

  /// Newest first.
  Future<List<AgentRun>> forSession(String sessionId, {int limit = 100}) async {
    final rows =
        await (_db.select(_db.agentRunRows)
              ..where((row) => row.sessionId.equals(sessionId))
              ..orderBy([
                (row) => OrderingTerm.desc(row.createdAt),
                (row) => OrderingTerm.desc(row.id),
              ])
              ..limit(limit))
            .get();
    return [for (final row in rows) _toModel(row)];
  }

  Stream<List<AgentRun>> watchForSession(String sessionId, {int limit = 100}) =>
      (_db.select(_db.agentRunRows)
            ..where((row) => row.sessionId.equals(sessionId))
            ..orderBy([
              (row) => OrderingTerm.desc(row.createdAt),
              (row) => OrderingTerm.desc(row.id),
            ])
            ..limit(limit))
          .watch()
          .map((rows) => [for (final row in rows) _toModel(row)]);

  /// The latest successful `context_injection` runs of [agentIds] in the chat,
  /// newest first, without their prompts — what `carriedOutputs` picks from.
  Future<List<AgentRun>> recentAnswers(
    String sessionId,
    Iterable<String> agentIds, {
    int limit = 60,
  }) async {
    final ids = agentIds.toSet();
    if (ids.isEmpty) return const [];
    final t = _db.agentRunRows;
    final query = _db.selectOnly(t)
      ..addColumns([
        t.id,
        t.messageId,
        t.agentId,
        t.phase,
        t.resultType,
        t.output,
        t.createdAt,
      ])
      ..where(
        t.sessionId.equals(sessionId) &
            t.agentId.isIn(ids) &
            t.resultType.equals(AgentResultType.contextInjection) &
            t.ok.equals(true),
      )
      ..orderBy([OrderingTerm.desc(t.createdAt), OrderingTerm.desc(t.id)])
      ..limit(limit);
    return [
      for (final row in await query.get())
        AgentRun(
          id: row.read(t.id),
          sessionId: sessionId,
          messageId: row.read(t.messageId)!,
          agentId: row.read(t.agentId)!,
          phase: row.read(t.phase)!,
          resultType: row.read(t.resultType)!,
          ok: true,
          output: row.read(t.output)!,
          createdAt: row.read(t.createdAt)!,
        ),
    ];
  }

  Future<void> deleteForSession(String sessionId) async {
    await (_db.delete(
      _db.agentRunRows,
    )..where((row) => row.sessionId.equals(sessionId))).go();
  }

  static AgentRun _toModel(AgentRunRow row) => AgentRun(
    id: row.id,
    sessionId: row.sessionId,
    messageId: row.messageId,
    agentId: row.agentId,
    agentName: row.agentName,
    phase: row.phase,
    resultType: row.resultType,
    ok: row.ok,
    error: row.error,
    output: row.output,
    promptJson: row.promptJson,
    promptTokens: row.promptTokens,
    completionTokens: row.completionTokens,
    durationMs: row.durationMs,
    createdAt: row.createdAt,
  );
}
