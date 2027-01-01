import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// The largest file the composer reads, before its text is taken out.
const int maxAttachedFileBytes = 20 * 1024 * 1024;

/// The longest text one attached file may hold. The text is stored in the
/// chat and written again with every change to it.
const int maxAttachedFileChars = 500000;

/// The text of a picked file, or null when it holds none the app can read:
/// a binary format, a broken document, an empty file.
///
/// Word documents (`.docx`) give their paragraphs; everything else is read as
/// plain text, whatever its extension, as long as the bytes look like text.
String? readAttachedText(String name, Uint8List bytes) {
  final text = name.toLowerCase().endsWith('.docx')
      ? _docxText(bytes)
      : _plainText(bytes);
  if (text == null) return null;
  final clean = text.replaceAll('\r\n', '\n').trim();
  return clean.isEmpty ? null : clean;
}

String? _plainText(Uint8List bytes) {
  bool startsWith(List<int> magic) {
    if (bytes.length < magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[i] != magic[i]) return false;
    }
    return true;
  }

  // Formats that can pass for text but are not readable as it.
  if (startsWith(ascii.encode('%PDF')) || startsWith(ascii.encode(r'{\rtf'))) {
    return null;
  }
  if (startsWith(const [0xFF, 0xFE])) return _utf16(bytes, Endian.little);
  if (startsWith(const [0xFE, 0xFF])) return _utf16(bytes, Endian.big);
  if (_looksBinary(bytes)) return null;
  try {
    // Drops a leading byte-order mark itself.
    return utf8.decode(bytes);
  } on FormatException {
    return _singleByte(bytes);
  }
}

bool _looksBinary(Uint8List bytes) {
  for (final byte in bytes) {
    // Control characters a text file has no use for. Tab, the line breaks,
    // form feed and escape (terminal logs) are the ones it may have.
    if (byte < 0x20 &&
        byte != 0x09 &&
        byte != 0x0A &&
        byte != 0x0C &&
        byte != 0x0D &&
        byte != 0x1B) {
      return true;
    }
  }
  return false;
}

String _utf16(Uint8List bytes, Endian endian) {
  final data = ByteData.sublistView(bytes);
  return String.fromCharCodes([
    for (var i = 2; i + 1 < bytes.length; i += 2) data.getUint16(i, endian),
  ]);
}

/// Text in an old one-byte encoding. Cyrillic (Windows-1251) writes whole
/// words in high bytes, Western European text has them one at a time.
String _singleByte(Uint8List bytes) {
  var high = 0;
  var paired = 0;
  for (var i = 0; i < bytes.length; i++) {
    if (bytes[i] < 0xC0) continue;
    high++;
    if (i > 0 && bytes[i - 1] >= 0xC0 ||
        i + 1 < bytes.length && bytes[i + 1] >= 0xC0) {
      paired++;
    }
  }
  if (paired * 2 <= high) return latin1.decode(bytes);
  return String.fromCharCodes([
    for (final byte in bytes)
      byte >= 0xC0 ? 0x410 + byte - 0xC0 : _cp1251Marks[byte] ?? byte,
  ]);
}

const Map<int, int> _cp1251Marks = {
  0x84: 0x201E,
  0x85: 0x2026,
  0x91: 0x2018,
  0x92: 0x2019,
  0x93: 0x201C,
  0x94: 0x201D,
  0x95: 0x2022,
  0x96: 0x2013,
  0x97: 0x2014,
  0xA5: 0x0490,
  0xA8: 0x0401,
  0xAA: 0x0404,
  0xAF: 0x0407,
  0xB2: 0x0406,
  0xB3: 0x0456,
  0xB4: 0x0491,
  0xB8: 0x0451,
  0xB9: 0x2116,
  0xBA: 0x0454,
  0xBF: 0x0457,
};

final _docxToken = RegExp(
  r'<w:t(?:\s[^>]*)?>([^<]*)</w:t>|<w:(tab|br|cr)(?:\s[^>]*)?/>|</w:p>',
);

String? _docxText(Uint8List bytes) {
  try {
    final document = ZipDecoder()
        .decodeBytes(bytes)
        .findFile('word/document.xml');
    // The size is the one the archive declares, read before unpacking.
    if (document == null || document.size > maxAttachedFileBytes) return null;
    final xml = utf8.decode(document.content);
    final out = StringBuffer();
    for (final token in _docxToken.allMatches(xml)) {
      final text = token.group(1);
      if (text != null) {
        out.write(_unescapeXml(text));
      } else {
        out.write(token.group(2) == 'tab' ? '\t' : '\n');
      }
    }
    return out.toString();
  } catch (_) {
    return null;
  }
}

String _unescapeXml(String text) => text
    .replaceAllMapped(RegExp('&#(x?)([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16);
      return code == null || code > 0x10FFFF
          ? m[0]!
          : String.fromCharCode(code);
    })
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
