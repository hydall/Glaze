part of '../app_db.dart';

// This table is derived from chat_sessions and is rebuilt on upgrade.
// Backups and sync keep using chat_sessions as the source of truth.
extension _AppDatabaseChatSessionPreviews on AppDatabase {
  static const _columns = '''
session_id, character_id, session_index, updated_at, session_vars_json,
message_count, first_timestamp, last_message_json''';

  // Preserve the preview renderer's inputs without storing swipe history,
  // tool metadata or other fields from the last message a second time.
  static String _messageProjection(String json) {
    final valid = "(CASE WHEN json_valid($json) THEN $json ELSE '[]' END)";
    return '''
json_array_length($valid),
json_extract($valid, '\$[0].timestamp'),
json_object(
  'content', json_extract($valid, '\$[#-1].content'),
  'timestamp', json_extract($valid, '\$[#-1].timestamp'),
  'continuationOffset', json_extract($valid, '\$[#-1].continuationOffset')
)''';
  }

  Future<void> _upgradeChatSessionPreviews(Migrator migrator, int from) async {
    if (from >= 147) return;
    await transaction(() async {
      await migrator.createTable(chatSessionPreviews);
      await customStatement('''
INSERT OR REPLACE INTO chat_session_previews ($_columns)
SELECT session_id, character_id, session_index, updated_at, session_vars_json,
       ${_messageProjection('messages_json')}
FROM chat_sessions
''');
    });
  }

  Future<void> _installChatPreviewTriggers() async {
    final upsert =
        '''
INSERT INTO chat_session_previews ($_columns)
VALUES (NEW.session_id, NEW.character_id, NEW.session_index, NEW.updated_at,
        NEW.session_vars_json, ${_messageProjection('NEW.messages_json')})
ON CONFLICT (session_id) DO UPDATE SET
  character_id = excluded.character_id,
  session_index = excluded.session_index,
  updated_at = excluded.updated_at,
  session_vars_json = excluded.session_vars_json,
  message_count = excluded.message_count,
  first_timestamp = excluded.first_timestamp,
  last_message_json = excluded.last_message_json;
''';
    await customStatement('''
CREATE TRIGGER IF NOT EXISTS chat_session_preview_insert
AFTER INSERT ON chat_sessions BEGIN $upsert END
''');
    await customStatement('''
CREATE TRIGGER IF NOT EXISTS chat_session_preview_messages
AFTER UPDATE OF messages_json, session_id ON chat_sessions
WHEN NEW.messages_json IS NOT OLD.messages_json OR NEW.session_id IS NOT OLD.session_id
BEGIN
  DELETE FROM chat_session_previews
  WHERE session_id = OLD.session_id AND OLD.session_id IS NOT NEW.session_id;
  $upsert
END
''');
    await customStatement('''
CREATE TRIGGER IF NOT EXISTS chat_session_preview_header
AFTER UPDATE OF character_id, session_index, updated_at, session_vars_json
ON chat_sessions BEGIN
  UPDATE chat_session_previews
  SET character_id = NEW.character_id, session_index = NEW.session_index,
      updated_at = NEW.updated_at, session_vars_json = NEW.session_vars_json
  WHERE session_id = NEW.session_id;
END
''');
    await customStatement('''
CREATE TRIGGER IF NOT EXISTS chat_session_preview_delete
AFTER DELETE ON chat_sessions BEGIN
  DELETE FROM chat_session_previews WHERE session_id = OLD.session_id;
END
''');
  }
}
