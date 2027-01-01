import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
// The package exports no way to stand in for the system dialog.
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/features/chat/chat_drawer_controller.dart';
import 'package:glaze_flutter/features/chat/chrome/chat_chrome_channel.dart';
import 'package:glaze_flutter/features/chat/chrome/chat_composer_host.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePicker extends FilePickerPlatform {
  List<PlatformFile> files = [];
  final List<FileType> asked = [];

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async {
    asked.add(type);
    return FilePickerResult(files);
  }
}

PlatformFile _file(String name, List<int> bytes, {int? size}) => PlatformFile(
  name: name,
  size: size ?? bytes.length,
  bytes: Uint8List.fromList(bytes),
);

void main() {
  late _FakePicker picker;
  late ChatChromeChannel channel;
  late List<(String, List<String>, List<MessageFile>)> sent;

  Future<void> pumpComposer(WidgetTester tester, {int context = 8000}) async {
    SharedPreferences.setMockInitialValues({});
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker = _FakePicker();
    addTearDown(() => FilePickerPlatform.instance = previous);
    channel = ChatChromeChannel();
    sent = [];
    final focus = ComposerFocus();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeApiConfigProvider.overrideWithValue(
            ApiConfig(id: 'a', name: 'a', contextSize: context, maxTokens: 100),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ChatComposerHost(
              channel: channel,
              composerFocus: focus,
              charId: 'c1',
              isGenerating: false,
              onSend: (_) async => true,
              onSendWithAttachments: (text, _, images, files) async {
                sent.add((text, images, files));
                return true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  List<Map<String, Object?>> queued() =>
      (channel.debugSections['attachments'] as List? ?? const [])
          .cast<Map<String, Object?>>();

  Future<void> attach(WidgetTester tester) async {
    channel.debugIntent('pinTap', {'key': 'action:attach'});
    await tester.pumpAndSettle();
  }

  const png = [0x89, 0x50, 0x4E, 0x47, 1];

  testWidgets('one dialog attaches pictures and files together', (
    tester,
  ) async {
    await pumpComposer(tester);
    picker.files = [
      _file('pic.png', png),
      _file('notes.md', utf8.encode('# Notes')),
    ];
    await attach(tester);

    expect(picker.asked, [FileType.any]);
    expect(queued(), hasLength(2));
    expect(queued().first['src'], startsWith('data:image/png'));
    expect(queued().last['name'], 'notes.md');

    channel.debugIntent('sendTap', {'v': ''});
    await tester.pumpAndSettle();
    final (text, images, files) = sent.single;
    expect(text, '');
    expect(images, hasLength(1));
    expect(files, [const MessageFile(name: 'notes.md', size: 7, text: '# Notes')]);
    expect(queued(), isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a file it cannot send is refused', (tester) async {
    await pumpComposer(tester, context: 400);
    picker.files = [
      _file('book.pdf', utf8.encode('%PDF-1.7')),
      _file('huge.txt', utf8.encode('a'), size: 1 << 30),
      _file('long.txt', utf8.encode('many words ' * 2000)),
    ];
    await attach(tester);
    expect(queued(), isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('no more than the limit attaches', (tester) async {
    await pumpComposer(tester);
    picker.files = [
      for (var i = 0; i <= maxMessageFiles; i++)
        _file('$i.txt', utf8.encode('text $i')),
    ];
    await attach(tester);
    expect(queued(), hasLength(maxMessageFiles));
    await tester.pumpAndSettle(const Duration(seconds: 5));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a phone asks for photos or files first', (tester) async {
    await pumpComposer(tester);
    picker.files = [_file('notes.txt', utf8.encode('hi'))];
    await attach(tester);
    expect(picker.asked, isEmpty);
    await tester.tap(find.text('chat_attach_files'));
    await tester.pumpAndSettle();
    expect(picker.asked, [FileType.any]);
    expect(queued().single['name'], 'notes.txt');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
