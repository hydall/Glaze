import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import 'app_layout.dart';

part 'theme_preset.freezed.dart';
part 'theme_preset.g.dart';

/// Id of the built-in "Material You" standard theme. Its palette is driven by
/// the system dynamic color (Android) or a seed fallback elsewhere and cannot
/// be edited — only fonts and background/element effects are customisable.
const String kMaterialYouPresetId = 'material_you';

/// [ThemePreset.themeMode] values: the theme is dark, light, or follows the
/// device.
const String kThemeModeDark = 'dark';
const String kThemeModeLight = 'light';
const String kThemeModeSystem = 'system';

/// Allowed range for [ThemePreset.avatarScale].
const double kMinAvatarScale = 0.5;
const double kMaxAvatarScale = 2.5;

@Freezed(fromJson: true, toJson: true)
abstract class ThemePreset with _$ThemePreset {
  const factory ThemePreset({
    required String id,
    required String name,
    @Default('') String author,
    @Default(kThemeModeDark) String themeMode,
    @Default('#C42A4A') String accentColor,
    @Default(0) double bgBlur,
    @Default(0.8) double elementOpacity,
    @Default(12) double elementBlur,
    String? uiColor,
    String? bgColor,
    @Default('default') String chatLayout,
    String? userBubbleColor,
    String? charBubbleColor,
    // Optional bubble gradients. When non-empty, the bubble is painted with a
    // 2-stop linear gradient instead of the solid `*BubbleColor`. Encoded as
    // "angle|#hex1|#hex2" (angle in CSS degrees, 0 = upward, clockwise).
    String? userBubbleGradient,
    String? charBubbleGradient,
    String? userQuoteColor,
    String? charQuoteColor,
    String? userTextColor,
    String? charTextColor,
    String? userItalicColor,
    String? charItalicColor,
    @Default('system') dynamic uiFontSize,
    @Default(400) int uiFontWeight,
    @Default(0) double uiLetterSpacing,
    @Default('system') dynamic chatFontSize,
    @Default(400) int userMessageFontWeight,
    @Default(400) int charMessageFontWeight,
    @Default(0) double chatLetterSpacing,
    String? customFont,
    String? customFontName,
    String? chatFont,
    String? chatFontName,
    String? googleFontName,
    String? chatGoogleFontName,
    @Default('glaze') String uiFontMode,
    @Default('ui') String chatFontMode,
    String? uiTextColor,
    String? uiTextGrayColor,
    @Default(1) double borderWidth,
    String? borderColor,
    @Default(0.1) double borderOpacity,
    @Default(18) double userBubbleRadius,
    @Default(18) double charBubbleRadius,
    // Multiplier for the corner radii of buttons, cards, sheets and dialogs:
    // 1.0 is the shipped look, 0.0 squares them off.
    @Default(1.0) double cornerScale,
    // How round avatars are: 1.0 is a full circle, 0.0 a square.
    @Default(1.0) double avatarRoundness,
    // Scale multiplier for chat message avatars: 1.0 is default (24px / 22px
    // bubble), clamped to 0.5–2.5.
    @Default(1.0) double avatarScale,
    // Character message avatar presentation:
    //   'compact' → small inline avatar beside the name (default)
    //   'banner'  → wide portrait header banner above character messages
    @Default('compact') String avatarStyle,
    @Default(true) bool showUserAvatar,
    @Default(true) bool showCharAvatar,
    @Default(true) bool showUserName,
    @Default(true) bool showCharName,
    bool? hideMessageId,
    bool? hideGenerationTime,
    bool? hideTokenCount,
    bool? hideTps,
    @Default(0.03) double noiseOpacity,
    @Default(0.8) double noiseIntensity,
    @Default(0.03) double bgNoiseOpacity,
    @Default(0.4) double bgNoiseIntensity,
    // Background darkening: a black overlay painted *over* the background
    // image (0 = untouched image, 1 = solid black). Replaces the old
    // `bgOpacity`, which faded the image itself and let whatever was painted
    // behind it (the Flutter surface under the transparent WebView) show
    // through instead of darkening it.
    @Default(0.15) double bgDim,
    String? bgImage,
    // Chat-area background. Independent of the global UI background.
    //   'inherit' → reuse the global background (default)
    //   'color'   → solid [chatBgColor]
    //   'avatar'  → the active character's avatar image
    //   'custom'  → a separate [chatBgImage] data URI
    @Default('inherit') String chatBgMode,
    String? chatBgColor,
    String? chatBgImage,
    // Desktop-only: semi-transparent backdrop behind each message body in
    // layout-default so text stays readable over vivid background images.
    // 0.0 = fully transparent (default, preserves current look on mobile).
    @Default(0.0) double textBgOpacity,
    // The theme's own layout: HTML templates and a stylesheet that rearrange
    // the chat and its chrome (see docs/THEME_LAYOUTS.md and
    // assets/chat_webview/chrome/template.js). Empty means the built-in look.
    // Imported from a theme file's `layout` object, inline or from files in
    // the theme archive; exported back with the rest of the preset.
    @Default('') String layoutMessage,
    @Default('') String layoutCss,
    @Default('') String layoutContentCss,
    @Default('') String layoutHeader,
    @Default('') String layoutComposer,
    @Default('') String layoutDrawerCard,
    @Default('') String layoutDrawerTab,
    @Default('') String layoutChromeCss,
    // The theme's own elements for the templates above: name → markup, drawn
    // with `<g-use element="name">`.
    @Default(<String, dynamic>{}) Map<String, dynamic> layoutElements,
    // The theme's own settings for the editor's Chat screen, as the JSON the
    // theme file declares under `layout.settings` (theme_settings_schema.dart).
    // Empty means the built-in Chat screen.
    @Default('') String layoutSettings,
    // What the user set those settings to, by key. Settings bound to a preset
    // field (`field`) keep their value in that field instead.
    @Default(<String, dynamic>{}) Map<String, dynamic> themeValues,
    // The app's own layout around the chat — the Flutter screens, nav bar,
    // sheets and headers — as named switches (app_layout.dart). Empty means
    // the classic Glaze layout. Imported from a theme file's `layout.app`.
    @Default(<String, dynamic>{}) Map<String, dynamic> appLayout,
  }) = _ThemePreset;

  factory ThemePreset.fromJson(Map<String, dynamic> json) =>
      _$ThemePresetFromJson(json);
}

/// The names of the layout parts, as a theme file's `layout` object spells
/// them and as the preset stores them.
const kThemeLayoutParts = <String, String>{
  'message': 'layoutMessage',
  'css': 'layoutCss',
  'contentCss': 'layoutContentCss',
  'header': 'layoutHeader',
  'composer': 'layoutComposer',
  'drawerCard': 'layoutDrawerCard',
  'drawerTab': 'layoutDrawerTab',
  'chromeCss': 'layoutChromeCss',
  'settings': 'layoutSettings',
};

/// The preset's own layout, part by part, as the page takes it.
extension ThemePresetLayout on ThemePreset {
  /// The message template and stylesheet, or null when the theme has neither.
  Map<String, String>? get messageLayout {
    final out = <String, String>{};
    if (layoutMessage.isNotEmpty) out['message'] = layoutMessage;
    if (layoutCss.isNotEmpty) out['css'] = layoutCss;
    if (layoutContentCss.isNotEmpty) out['contentCss'] = layoutContentCss;
    return out.isEmpty ? null : out;
  }

  /// The chrome templates and its stylesheet, or null when it has none.
  Map<String, String>? get chromeLayout {
    final out = <String, String>{};
    if (layoutHeader.isNotEmpty) out['header'] = layoutHeader;
    if (layoutComposer.isNotEmpty) out['composer'] = layoutComposer;
    if (layoutDrawerCard.isNotEmpty) out['drawerCard'] = layoutDrawerCard;
    if (layoutDrawerTab.isNotEmpty) out['drawerTab'] = layoutDrawerTab;
    if (layoutChromeCss.isNotEmpty) out['css'] = layoutChromeCss;
    return out.isEmpty ? null : out;
  }

  bool get hasCustomLayout => messageLayout != null || chromeLayout != null;

  /// The app layout this preset draws the Flutter screens with.
  /// Parsed once per map: a theme's widget source can be large.
  GlazeAppLayout get appLayoutValue {
    if (appLayout.isEmpty) return GlazeAppLayout.glaze;
    return _appLayoutCache[appLayout] ??= GlazeAppLayout.fromJson(appLayout);
  }
}

final _appLayoutCache = Expando<GlazeAppLayout>('appLayout');

/// Decode a preset stored/exported by an older build, migrating dropped
/// fields to their current equivalents before handing the map to
/// [ThemePreset.fromJson].
///
/// * `bgOpacity` (image visibility) → [ThemePreset.bgDim] (`1 - opacity`),
///   since the background is now darkened by an overlay instead of being
///   faded out. Presets written before the switch always carry `bgDim: 0`,
///   so the migrated value wins.
ThemePreset themePresetFromStoredJson(Map<String, dynamic> json) {
  final legacyOpacity = json['bgOpacity'];
  if (legacyOpacity is! num) return ThemePreset.fromJson(json);
  final migrated = Map<String, dynamic>.from(json)..remove('bgOpacity');
  final dim = (1.0 - legacyOpacity.toDouble()).clamp(0.0, 1.0);
  final storedDim = migrated['bgDim'];
  migrated['bgDim'] = storedDim is num && storedDim > dim
      ? storedDim.toDouble()
      : dim;
  return ThemePreset.fromJson(migrated);
}

/// A parsed 2-stop bubble gradient. [angle] is in CSS degrees
/// (0 = upward, increasing clockwise).
class BubbleGradient {
  final double angle;
  final Color color1;
  final Color color2;

  const BubbleGradient(this.angle, this.color1, this.color2);

  /// Encode back to the "angle|#hex1|#hex2" storage string.
  String encode() => '${angle.round()}|${_hexOf(color1)}|${_hexOf(color2)}';

  static String _hexOf(Color c) {
    final r = (c.r * 255)
        .round()
        .clamp(0, 255)
        .toRadixString(16)
        .padLeft(2, '0');
    final g = (c.g * 255)
        .round()
        .clamp(0, 255)
        .toRadixString(16)
        .padLeft(2, '0');
    final b = (c.b * 255)
        .round()
        .clamp(0, 255)
        .toRadixString(16)
        .padLeft(2, '0');
    return '#$r$g$b'.toUpperCase();
  }
}

extension ThemePresetX on ThemePreset {
  Color get accent => _parseHex(accentColor);
  Color? get uiColorParsed => _parseNullableHex(uiColor);
  Color? get bgColorParsed => _parseNullableHex(bgColor);
  Color? get userBubbleParsed => _parseNullableHex(userBubbleColor);
  Color? get charBubbleParsed => _parseNullableHex(charBubbleColor);
  BubbleGradient? get userBubbleGradientParsed =>
      _parseBubbleGradient(userBubbleGradient);
  BubbleGradient? get charBubbleGradientParsed =>
      _parseBubbleGradient(charBubbleGradient);
  LinearGradient? get userBubbleGradientValue =>
      _toLinearGradient(userBubbleGradientParsed);
  LinearGradient? get charBubbleGradientValue =>
      _toLinearGradient(charBubbleGradientParsed);
  Color? get userQuoteParsed => _parseNullableHex(userQuoteColor);
  Color? get charQuoteParsed => _parseNullableHex(charQuoteColor);
  Color? get userTextParsed => _parseNullableHex(userTextColor);
  Color? get charTextParsed => _parseNullableHex(charTextColor);
  Color? get userItalicParsed => _parseNullableHex(userItalicColor);
  Color? get charItalicParsed => _parseNullableHex(charItalicColor);
  Color? get uiTextParsed => _parseNullableHex(uiTextColor);
  Color? get uiTextGrayParsed => _parseNullableHex(uiTextGrayColor);
  Color? get borderParsed => _parseNullableHex(borderColor);
  FontWeight get uiFontWeightValue => _fontWeightFromInt(uiFontWeight);
  FontWeight get userMessageFontWeightValue =>
      _fontWeightFromInt(userMessageFontWeight);
  FontWeight get charMessageFontWeightValue =>
      _fontWeightFromInt(charMessageFontWeight);

  double get chatFontSizeValue {
    final v = chatFontSize;
    if (v is num) return v.toDouble();
    return 14.0;
  }

  double get uiFontSizeValue {
    final v = uiFontSize;
    if (v is num) return v.toDouble();
    return 15.0;
  }

  bool get hasCustomFont => customFont != null && customFont!.isNotEmpty;
  bool get hasChatFont => chatFont != null && chatFont!.isNotEmpty;
  bool get hasBgImage => bgImage != null && bgImage!.isNotEmpty;
  bool get hasChatBgImage => chatBgImage != null && chatBgImage!.isNotEmpty;
  Color? get chatBgColorParsed => _parseNullableHex(chatBgColor);

  /// Built-in "Material You" theme whose colors come from the system dynamic
  /// palette (Android) / seed fallback and are not user-editable.
  bool get isMaterialYou => id == kMaterialYouPresetId;

  /// Built-in standard themes that always exist and cannot be deleted.
  bool get isBuiltIn => id == 'default' || id == kMaterialYouPresetId;

  /// The brightness the preset is drawn in: the one set in the editor, or the
  /// device's for a "same as device" preset ([kThemeModeSystem]).
  Brightness brightnessOn(Brightness device) => switch (themeMode) {
    kThemeModeLight => Brightness.light,
    kThemeModeDark => Brightness.dark,
    _ => device,
  };
}

Color _parseHex(String hex) {
  final clean = hex.trim().replaceFirst('#', '');
  if (clean.length == 6) {
    final parsed = int.tryParse('FF$clean', radix: 16);
    if (parsed != null) return Color(parsed);
  }
  if (clean.length == 8) {
    final parsed = int.tryParse(clean, radix: 16);
    if (parsed != null) return Color(parsed);
  }
  return const Color(0xFFC42A4A);
}

Color? _parseNullableHex(String? hex) {
  if (hex == null || hex.isEmpty) return null;
  return _parseHex(hex);
}

BubbleGradient? _parseBubbleGradient(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final parts = raw.split('|');
  if (parts.length != 3) return null;
  final angle = double.tryParse(parts[0]);
  final c1 = _parseNullableHex(parts[1]);
  final c2 = _parseNullableHex(parts[2]);
  if (angle == null || c1 == null || c2 == null) return null;
  return BubbleGradient(angle, c1, c2);
}

/// Convert a [BubbleGradient] into a Flutter [LinearGradient] whose direction
/// mirrors the CSS `linear-gradient(<angle>deg, …)` convention so the in-app
/// preview matches the WebView rendering.
LinearGradient? _toLinearGradient(BubbleGradient? g) {
  if (g == null) return null;
  final rad = g.angle * math.pi / 180.0;
  // CSS angle: 0deg points up (gradient line toward the last stop), clockwise.
  // Screen y grows downward, so the direction vector is (sin, -cos).
  final dx = math.sin(rad);
  final dy = -math.cos(rad);
  return LinearGradient(
    begin: Alignment(-dx, -dy),
    end: Alignment(dx, dy),
    colors: [g.color1, g.color2],
  );
}

FontWeight _fontWeightFromInt(int value) {
  const weights = <int, FontWeight>{
    100: FontWeight.w100,
    200: FontWeight.w200,
    300: FontWeight.w300,
    400: FontWeight.w400,
    500: FontWeight.w500,
    600: FontWeight.w600,
    700: FontWeight.w700,
    800: FontWeight.w800,
    900: FontWeight.w900,
  };
  final normalized = (value ~/ 100) * 100;
  return weights[normalized.clamp(100, 900)] ?? FontWeight.w400;
}
