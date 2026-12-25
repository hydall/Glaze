import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/shared/theme/theme_font_provider.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';
import 'package:glaze_flutter/shared/theme/theme_preset_storage.dart';
import 'package:glaze_flutter/shared/theme/theme_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final bytes = File('assets/fonts/InterVariable.ttf').readAsBytesSync();
  final uiFile = 'data:font/ttf;base64,${base64Encode(bytes)}';
  final chatFile = 'data:font/otf;base64,${base64Encode(bytes)}';

  Future<({String? family, String? data})> chatFontOf(
    ThemePreset preset,
  ) async {
    final container = ProviderContainer(
      overrides: [
        themeProvider.overrideWith(
          (ref) => ThemeNotifier(storage: _PresetStore(preset)),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(chatFontFamilyProvider, (_, _) {});
    container.listen(chatFontDataProvider, (_, _) {});
    await container.read(themeProvider.notifier).flushPersistence();
    expect(container.read(themeProvider).activePreset.id, preset.id);
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (!container.read(chatFontDataProvider).isLoading) break;
    }
    return (
      family: container.read(chatFontFamilyProvider).requireValue,
      data: container.read(chatFontDataProvider).requireValue,
    );
  }

  test('a chat set to "same as UI" uses the UI font file', () async {
    final font = await chatFontOf(
      ThemePreset(
        id: 'p',
        name: 'P',
        uiFontMode: 'custom',
        customFont: uiFile,
        customFontName: 'UiFont',
      ),
    );
    expect(font.family, 'UiFont');
    expect(font.data, uiFile);
  });

  test('"same as UI" ignores a chat font file left from before', () async {
    final font = await chatFontOf(
      ThemePreset(
        id: 'p',
        name: 'P',
        uiFontMode: 'custom',
        customFont: uiFile,
        customFontName: 'UiFont',
        chatFont: chatFile,
        chatFontName: 'ChatFont',
      ),
    );
    expect(font.family, 'UiFont');
    expect(font.data, uiFile);
  });

  test('a chat font file of its own still wins over the UI font', () async {
    final font = await chatFontOf(
      ThemePreset(
        id: 'p',
        name: 'P',
        uiFontMode: 'custom',
        customFont: uiFile,
        customFontName: 'UiFont',
        chatFontMode: 'custom',
        chatFont: chatFile,
        chatFontName: 'ChatFont',
      ),
    );
    expect(font.family, 'ChatFont');
    expect(font.data, chatFile);
  });
}

class _PresetStore extends Fake implements ThemePresetStore {
  _PresetStore(this.preset);

  final ThemePreset preset;

  @override
  Future<List<ThemePreset>> loadAll() async => [preset];

  @override
  Future<String> loadActiveId() async => preset.id;

  @override
  Future<ThemeSlots?> loadSlots() async => null;
}
