import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/chat/bridge/chat_webview_theme_builder.dart';
import 'package:glaze_flutter/shared/theme/banner_crop.dart';
import 'package:glaze_flutter/shared/theme/app_colors.dart';
import 'package:glaze_flutter/shared/theme/app_theme.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';

void main() {
  const input = ChatWebViewThemeInput(
    elementOpacity: 0.8,
    elementBlur: 12,
    chatFontSize: 15,
    chatLayout: 'bubble',
    bgDim: 0,
    uiFontWeight: 400,
    userMessageFontWeight: 400,
    charMessageFontWeight: 400,
    userBubbleRadius: 18,
    charBubbleRadius: 18,
    showUserAvatar: true,
    showCharAvatar: true,
    showUserName: true,
    showCharName: true,
  );

  testWidgets('the selection outline colour follows the theme primary', (
    tester,
  ) async {
    late Map<String, String> theme;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3F5C96)),
        ),
        home: Builder(
          builder: (context) {
            theme = ChatWebViewThemeBuilder.build(context, input);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    // Bubble layout paints the selected message body with a hex colour
    // (`box-shadow: 0 0 0 2px var(--vk-blue)`) while the translucent
    // background uses the matching `--vk-blue-rgb` triplet. Both have to come
    // from the same themed primary. The builder used to emit only the triplet,
    // so the outline stayed on the hardcoded red `--vk-blue` default and
    // ignored Material You.
    expect(theme['vk-blue'], isNotNull);
    expect(theme['vk-blue'], theme['primary-color']);
    expect(theme['vk-blue'], isNot('#c42a4a'));
  });

  Future<Map<String, String>> buildTheme(
    WidgetTester tester, {
    double avatarScale = 1.0,
    String avatarStyle = 'compact',
    BannerCrop avatarBannerCrop = BannerCrop.initial,
    bool colorCharDialogue = true,
  }) async {
    late Map<String, String> theme;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            theme = ChatWebViewThemeBuilder.build(
              context,
              ChatWebViewThemeInput(
                elementOpacity: 0.8,
                elementBlur: 12,
                chatFontSize: 15,
                chatLayout: 'default',
                bgDim: 0,
                uiFontWeight: 400,
                userMessageFontWeight: 400,
                charMessageFontWeight: 400,
                userBubbleRadius: 18,
                charBubbleRadius: 18,
                showUserAvatar: true,
                showCharAvatar: true,
                showUserName: true,
                showCharName: true,
                avatarScale: avatarScale,
                avatarStyle: avatarStyle,
                avatarBannerCrop: avatarBannerCrop,
                colorCharDialogue: colorCharDialogue,
              ),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return theme;
  }

  testWidgets('char-dialogue-color follows the dialogue colouring setting', (
    tester,
  ) async {
    expect((await buildTheme(tester))['char-dialogue-color'], 'initial');
    expect(
      (await buildTheme(
        tester,
        colorCharDialogue: false,
      ))['char-dialogue-color'],
      'currentColor',
    );
  });

  testWidgets('avatar-scale emits clamped scale factor', (tester) async {
    expect(
      (await buildTheme(tester, avatarScale: 1.0))['avatar-scale'],
      '1.00',
    );
    expect(
      (await buildTheme(tester, avatarScale: 1.75))['avatar-scale'],
      '1.75',
    );
    expect(
      (await buildTheme(tester, avatarScale: 0.1))['avatar-scale'],
      '0.50',
    );
    expect(
      (await buildTheme(tester, avatarScale: 4.0))['avatar-scale'],
      '2.50',
    );
  });

  testWidgets('avatar-style emits compact or banner', (tester) async {
    expect(
      (await buildTheme(tester, avatarStyle: 'compact'))['avatar-style'],
      'compact',
    );
    expect(
      (await buildTheme(tester, avatarStyle: 'banner'))['avatar-style'],
      'banner',
    );
    expect(
      (await buildTheme(tester, avatarStyle: 'unknown'))['avatar-style'],
      'compact',
    );
  });

  testWidgets('avatar-banner-pos and zoom round-trip through extensions', (
    tester,
  ) async {
    const crop = BannerCrop(x: 0.25, y: 0.75, zoom: 1.8);
    final ext = BannerCrop.writeToExtensions({'talkativeness': 0.9}, crop);
    final parsed = BannerCrop.fromExtensions(ext);
    expect(parsed, crop);
    expect(
      BannerCrop.writeToExtensions(
        ext,
        BannerCrop.initial,
      ).containsKey(BannerCrop.extensionKey),
      isFalse,
    );

    final theme = await buildTheme(
      tester,
      avatarStyle: 'banner',
      avatarBannerCrop: crop,
    );
    expect(theme['avatar-banner-pos'], '25.0% 75.0%');
    expect(theme['avatar-banner-zoom'], '1.80');
  });
  testWidgets(
    'explicit glazeColors and colorScheme bypass stale Theme.of(context) colors',
    (tester) async {
      final preset = const ThemePreset(
        id: 'custom',
        name: 'Custom',
        userTextColor: '#112233',
        charTextColor: '#445566',
        userQuoteColor: '#AA1122',
        charQuoteColor: '#22AA33',
        userItalicColor: '#998877',
        charItalicColor: '#778899',
      );
      final directGlaze = GlazeColors.fromPreset(preset, isDark: true);
      final directCs = AppTheme.colorSchemeFor(preset, isDark: true);

      late Map<String, String> theme;
      await tester.pumpWidget(
        MaterialApp(
          // Simulate stale AnimatedTheme still holding old colors on frame 0.
          theme: ThemeData(
            colorScheme: const ColorScheme.dark(primary: Color(0xFF0000FF)),
            extensions: const [
              GlazeColors(
                accent: Color(0xFF0000FF),
                userBubble: Color(0xFF0000FF),
                charBubble: Color(0xFF111111),
                userText: Color(0xFFFFFFFF),
                charText: Color(0xFFFFFFFF),
                userQuote: Color(0xFFFFFFFF),
                charQuote: Color(0xFFFFFFFF),
                userItalic: Color(0xFFFFFFFF),
                charItalic: Color(0xFFFFFFFF),
              ),
            ],
          ),
          home: Builder(
            builder: (context) {
              theme = ChatWebViewThemeBuilder.build(
                context,
                ChatWebViewThemeInput(
                  elementOpacity: preset.elementOpacity,
                  elementBlur: preset.elementBlur,
                  chatFontSize: 15,
                  chatLayout: preset.chatLayout,
                  bgDim: 0,
                  uiFontWeight: preset.uiFontWeight,
                  userMessageFontWeight: preset.userMessageFontWeight,
                  charMessageFontWeight: preset.charMessageFontWeight,
                  userBubbleRadius: preset.userBubbleRadius,
                  charBubbleRadius: preset.charBubbleRadius,
                  showUserAvatar: preset.showUserAvatar,
                  showCharAvatar: preset.showCharAvatar,
                  showUserName: preset.showUserName,
                  showCharName: preset.showCharName,
                  glazeColors: directGlaze,
                  colorScheme: directCs,
                ),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(theme['user-text-color'], '#112233');
      expect(theme['char-text-color'], '#445566');
      expect(theme['user-quote-color'], '#aa1122');
      expect(theme['char-quote-color'], '#22aa33');
      expect(theme['user-italic-color'], '#998877');
      expect(theme['char-italic-color'], '#778899');
    },
  );

  test(
    'GlazeColors.fromPreset honors explicit low-contrast text colors and auto-contrasts null',
    () {
      const lowContrast = ThemePreset(
        id: 'dark-custom',
        name: 'Dark Custom',
        charBubbleColor: '#1E1E1E',
        charTextColor: '#2A2A2A',
        userTextColor: null,
      );
      final colors = GlazeColors.fromPreset(lowContrast, isDark: true);
      expect(colors.charText, const Color(0xFF2A2A2A));
      expect(colors.userText, isNotNull);
    },
  );
}
