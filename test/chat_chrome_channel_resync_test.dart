import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/chat/bridge/chat_bridge_controller.dart';
import 'package:glaze_flutter/features/chat/chrome/chat_chrome_channel.dart';

class _FakeBridge implements ChatBridgeController {
  final List<Map<String, dynamic>> appliedPayloads = [];

  @override
  void Function(String type, Map<String, dynamic> data)? onChromeIntent;

  @override
  Future<bool> chromeHandshake() async => true;

  @override
  Future<void> applyChrome(String json) async {
    appliedPayloads.add(jsonDecode(json) as Map<String, dynamic>);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('resync re-sends an unchanged section without resending others', () async {
    final bridge = _FakeBridge();
    final channel = ChatChromeChannel();
    addTearDown(channel.dispose);

    channel.set('header', {'show': true});
    channel.set('layout', {'inset': 48.0, 'keyboard': 0.0});
    expect(await channel.attach(bridge), isTrue);
    expect(bridge.appliedPayloads, hasLength(1));

    // Re-setting the identical value is normally deduplicated.
    channel.set('layout', {'inset': 48.0, 'keyboard': 0.0});
    await Future<void>.delayed(Duration.zero);
    expect(bridge.appliedPayloads, hasLength(1));

    // resync clears the sent cache for that section and flushes it again.
    channel.resync('layout');
    await Future<void>.delayed(Duration.zero);
    expect(bridge.appliedPayloads, hasLength(2));
    expect(bridge.appliedPayloads.last.keys, ['layout']);
    expect(bridge.appliedPayloads.last['layout'], {'inset': 48.0, 'keyboard': 0.0});
  });

  test('resync ignores unknown sections and calls after dispose', () async {
    final bridge = _FakeBridge();
    final channel = ChatChromeChannel();

    channel.set('layout', {'inset': 0.0});
    expect(await channel.attach(bridge), isTrue);
    expect(bridge.appliedPayloads, hasLength(1));

    channel.resync('nonexistent');
    await Future<void>.delayed(Duration.zero);
    expect(bridge.appliedPayloads, hasLength(1));

    channel.dispose();
    final countAfterDispose = bridge.appliedPayloads.length;
    channel.resync('layout');
    await Future<void>.delayed(Duration.zero);
    expect(bridge.appliedPayloads, hasLength(countAfterDispose));
  });
}
