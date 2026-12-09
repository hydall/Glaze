import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/chat/bridge/chat_webview_theme_builder.dart';
import 'package:glaze_flutter/shared/theme/banner_crop.dart';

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
              ),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return theme;
  }

  testWidgets('avatar-scale emits clamped scale factor', (tester) async {
    expect((await buildTheme(tester, avatarScale: 1.0))['avatar-scale'], '1.00');
    expect((await buildTheme(tester, avatarScale: 1.75))['avatar-scale'], '1.75');
    expect((await buildTheme(tester, avatarScale: 0.1))['avatar-scale'], '0.50');
    expect((await buildTheme(tester, avatarScale: 4.0))['avatar-scale'], '2.50');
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
      BannerCrop.writeToExtensions(ext, BannerCrop.initial)
          .containsKey(BannerCrop.extensionKey),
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
}
