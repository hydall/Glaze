import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A one-shot request for the chat already on screen to scroll to a message.
///
/// Compared by identity on purpose: asking for the same message twice has to
/// scroll twice.
@immutable
class ChatMessageJump {
  const ChatMessageJump({required this.sessionId, required this.messageId});

  final String sessionId;
  final String messageId;
}

class ChatMessageJumpNotifier extends Notifier<ChatMessageJump?> {
  ChatMessageJumpNotifier(this.charId);

  final String charId;

  @override
  ChatMessageJump? build() => null;

  void request({required String sessionId, required String messageId}) {
    state = ChatMessageJump(sessionId: sessionId, messageId: messageId);
  }
}

/// Keyed by character id. Written when a notification is tapped for the chat
/// that is already open; the chat screen listens and scrolls in place.
final chatMessageJumpProvider =
    NotifierProvider.family<ChatMessageJumpNotifier, ChatMessageJump?, String>(
      ChatMessageJumpNotifier.new,
    );
