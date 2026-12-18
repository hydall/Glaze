import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/db/repositories/character_repo.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/features/chat_history/chat_history_provider.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_character_page.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widgets_spec.dart';

ChatSessionInfo _session(int i) => ChatSessionInfo(
  sessionId: 's$i',
  characterId: 'a',
  characterName: 'Alice',
  variantGroupId: '',
  lastMessage: i == 1 ? '' : 'hello',
  lastMessageTime: 0,
  messageCount: i,
  sessionIndex: i,
  sessionName: i == 0 ? 'First' : null,
);

void main() {
  test('a character page lists prompts, greetings and the latest chats', () {
    final data = themeCharacterPageData(
      const Character(
        id: 'a',
        name: 'Alice',
        tags: ['x', 'y'],
        creatorNotes: '  notes  ',
        description: 'desc',
        scenario: '',
        firstMes: 'hi',
        alternateGreetings: ['', 'third'],
        variantGroupId: 'g',
      ),
      stats: const {'g': VariantGroupStats(count: 2, anyFav: true)},
      historyReady: true,
      sessions: [for (var i = 0; i < 7; i++) _session(i)],
      generating: const {'s1'},
      unread: const {'s1', 's2'},
    );
    expect(data['bio'], 'notes');
    expect(data['tagCount'], 2);
    expect(data['groupFav'], true);
    expect(data['variationLabel'], isNot(''));
    expect(data['prompts'], [
      {'key': 'description', 'label': 'label_description', 'text': 'desc'},
    ]);
    // Empty greetings keep their number, as the editor numbers them.
    expect(data['firstMessages'], [
      {'number': 1, 'text': 'hi'},
      {'number': 3, 'text': 'third'},
    ]);
    expect(data['hasPrompts'], true);
    expect(data['chatCount'], 7);
    expect(data['moreSessions'], true);
    final sessions = data['sessions']! as List;
    expect(sessions, hasLength(kThemePageSessions));
    final first = sessions[0] as Map;
    expect(first['title'], 'First');
    expect(first['timeAgo'], '');
    // A reply being written supersedes the unread dot.
    expect((sessions[1] as Map)['generating'], true);
    expect((sessions[1] as Map)['unread'], false);
    expect((sessions[2] as Map)['unread'], true);
  });

  test('characterPage is a slot a theme may fill', () {
    final spec = ThemeWidgetsSpec.fromJson({
      'widgets': 'x',
      'slots': {'characterPage': 'Page', 'nope': 'X'},
    });
    expect(spec.slots, {'characterPage': 'Page'});
  });
}
