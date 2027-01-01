import '../models/chat_message.dart';

/// [content] as the model reads it: the message text, then the text of each
/// attached file under its name.
///
/// Called after macros are expanded, so a `{{user}}` inside a file reaches the
/// model as written. The eye toggle ([ChatMessage.imageHidden]) keeps files
/// out of the request exactly as it does pictures.
String withAttachedFiles(String content, ChatMessage message) {
  if (message.imageHidden || message.files.isEmpty) return content;
  return [
    if (content.trim().isNotEmpty) content,
    for (final file in message.files)
      '<attached_file name="${_attribute(file.name)}">\n'
          '${file.text}\n'
          '</attached_file>',
  ].join('\n\n');
}

String _attribute(String name) =>
    name.replaceAll(RegExp(r'[\r\n<>]'), ' ').replaceAll('"', "'");
