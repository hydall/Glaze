import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/history_assembler.dart';
import 'package:glaze_flutter/core/llm/macro_engine.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/features/chat/services/attached_file_reader.dart';

Uint8List _bytes(List<int> bytes) => Uint8List.fromList(bytes);

Uint8List _docx(String body) {
  final xml = utf8.encode('<w:document><w:body>$body</w:body></w:document>');
  final archive = Archive()
    ..addFile(ArchiveFile('word/document.xml', xml.length, xml));
  return _bytes(ZipEncoder().encode(archive));
}

void main() {
  group('readAttachedText', () {
    test('reads text whatever the extension', () {
      expect(
        readAttachedText('run.log', _bytes(utf8.encode('один\r\ntwo\n'))),
        'один\ntwo',
      );
    });

    test('reads UTF-16 and a UTF-8 byte-order mark', () {
      expect(
        readAttachedText('a.txt', _bytes([0xFF, 0xFE, 0x1F, 0x04, 0x21, 0])),
        'П!',
      );
      expect(readAttachedText('a.txt', _bytes([0xEF, 0xBB, 0xBF, 0x41])), 'A');
    });

    test('reads old Cyrillic and Western European files', () {
      // "Ёж и кот" in Windows-1251, "café" in Latin-1.
      expect(
        readAttachedText(
          'a.txt',
          _bytes([0xA8, 0xE6, 0x20, 0xE8, 0x20, 0xEA, 0xEE, 0xF2]),
        ),
        'Ёж и кот',
      );
      expect(
        readAttachedText('a.txt', _bytes([0x63, 0x61, 0x66, 0xE9])),
        'café',
      );
    });

    test('reads the paragraphs of a docx', () {
      expect(
        readAttachedText(
          'Story.DOCX',
          _docx(
            '<w:p><w:pPr><w:tabs/></w:pPr><w:r>'
            '<w:t xml:space="preserve">Tom &amp; </w:t></w:r>'
            '<w:r><w:t>Ann</w:t><w:br/><w:t>&lt;3</w:t></w:r></w:p>'
            '<w:p><w:r><w:t>End</w:t></w:r></w:p>',
          ),
        ),
        'Tom & Ann\n<3\nEnd',
      );
    });

    test('refuses what holds no text', () {
      expect(readAttachedText('a.pdf', _bytes(utf8.encode('%PDF-1.7'))), null);
      expect(readAttachedText('a.zip', _bytes([0x50, 0x4B, 3, 4, 0])), null);
      expect(readAttachedText('a.docx', _bytes([1, 2, 3])), null);
      expect(readAttachedText('a.txt', _bytes(utf8.encode(' \n'))), null);
    });
  });

  group('files in the prompt', () {
    final assembler = HistoryAssembler(
      const MacroContext(
        charName: 'Alice',
        userName: 'Bob',
        charId: 'c1',
        sessionId: 's1',
      ),
    );
    const message = ChatMessage(
      id: 'm1',
      role: 'user',
      content: 'Hi {{char}}',
      files: [MessageFile(name: 'a".txt', size: 8, text: '{{char}} here')],
    );

    test('follow the text, with their macros left alone', () {
      expect(
        assembler.assemble([message]).single.content,
        'Hi Alice\n\n'
        '<attached_file name="a\'.txt">\n{{char}} here\n</attached_file>',
      );
    });

    test('make a message with no text of its own a real one', () {
      final sent = buildApiMessages(
        assembler.assemble([message.copyWith(content: '')]),
      );
      expect(sent.single['content'], startsWith('<attached_file'));
    });

    test('stay out when the eye hides them', () {
      final hidden = message.copyWith(imageHidden: true);
      expect(assembler.assemble([hidden]).single.content, 'Hi Alice');
    });

    test('survive storage, and old messages load without them', () {
      final stored = jsonDecode(jsonEncode(message)) as Map<String, dynamic>;
      expect(ChatMessage.fromJson(stored), message);
      stored.remove('files');
      expect(ChatMessage.fromJson(stored).files, isEmpty);
    });
  });
}
