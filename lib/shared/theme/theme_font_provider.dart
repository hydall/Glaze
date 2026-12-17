import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/wallpaper.dart';
import 'google_font_cache_service.dart';
import '../theme/theme_provider.dart';
import '../theme/theme_preset.dart';

/// Fonts bundled with the app, by font mode: `glaze` is Inter, `geist` is
/// Geist (SIL OFL, assets/fonts/geist/OFL.txt) — the open stand-in for the
/// Glaze-R fork's Neue Montreal, with Cyrillic.
const _kBundledFonts = <String, ({String family, String asset})>{
  'glaze': (family: 'Inter', asset: 'assets/fonts/InterVariable.ttf'),
  'geist': (family: 'Geist', asset: 'assets/fonts/geist/GeistVariable.ttf'),
};

final _bundledDataUrls = <String, Future<String?>>{};

Future<String?> _loadBundledDataUrl(String asset) =>
    _bundledDataUrls[asset] ??= () async {
      try {
        final data = await rootBundle.load(asset);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        return 'data:font/ttf;base64,${base64Encode(bytes)}';
      } catch (_) {
        return null;
      }
    }();

/// A bundled font for [mode], or null when the mode is not a bundled one.
Future<_ResolvedFont>? _bundledFont(String mode) {
  final font = _kBundledFonts[mode];
  if (font == null) return null;
  return _loadBundledDataUrl(
    font.asset,
  ).then((data) => _ResolvedFont(family: font.family, data: data));
}

/// Resolves the effective chat font mode, following the 'ui' delegation.
String _effectiveChatFontMode(ThemePreset preset) {
  if (preset.chatFontMode == 'ui') return preset.uiFontMode;
  return preset.chatFontMode;
}

/// Resolves the effective Google Font family name for chat messages.
/// When chat delegates to the UI font (`chatFontMode == 'ui'`), always use the
/// UI preset's Google Font name instead of any stale `chatGoogleFontName`.
String? _effectiveChatGoogleFontName(ThemePreset preset) {
  if (preset.chatFontMode == 'ui') return preset.googleFontName;
  return preset.chatGoogleFontName ?? preset.googleFontName;
}

final chatFontSizeProvider = Provider<double>((ref) {
  final preset = ref.watch(themeProvider).activePreset;
  return preset.chatFontSizeValue;
});

final chatLetterSpacingProvider = Provider<double>((ref) {
  final preset = ref.watch(themeProvider).activePreset;
  return preset.chatLetterSpacing;
});

class ChatFontStyle {
  final double fontSize;
  final double letterSpacing;
  final String? fontFamily;
  const ChatFontStyle({
    required this.fontSize,
    required this.letterSpacing,
    this.fontFamily,
  });
}

final chatFontStyleProvider = Provider<ChatFontStyle>((ref) {
  final preset = ref.watch(themeProvider).activePreset;
  return ChatFontStyle(
    fontSize: preset.chatFontSizeValue,
    letterSpacing: preset.chatLetterSpacing,
    fontFamily: ref.watch(chatFontFamilyProvider).value,
  );
});

final uiFontSizeProvider = Provider<double?>((ref) {
  final preset = ref.watch(themeProvider).activePreset;
  final v = preset.uiFontSize;
  if (v == 'system' || v == null) return null;
  return preset.uiFontSizeValue;
});

final uiLetterSpacingProvider = Provider<double>((ref) {
  final preset = ref.watch(themeProvider).activePreset;
  return preset.uiLetterSpacing;
});

final _loadedFonts = <String>{};

Uint8List? _extractFontBytes(String dataUri) {
  String base64Str;
  final commaIdx = dataUri.indexOf(',');
  if (commaIdx != -1) {
    base64Str = dataUri.substring(commaIdx + 1);
  } else {
    base64Str = dataUri;
  }

  try {
    final bytes = base64Decode(base64Str);

    // Validate: real font files start with known magic bytes
    // TrueType: 0x00 0x01 0x00 0x00
    // OpenType/CFF: 'OTTO'
    // WOFF: 'wOFF'
    // WOFF2: 'wOF2'
    // TrueType Collection: 'ttcf'
    if (bytes.length < 4) return null;
    final b0 = bytes[0], b1 = bytes[1], b2 = bytes[2], b3 = bytes[3];
    final isTtf = b0 == 0x00 && b1 == 0x01 && b2 == 0x00 && b3 == 0x00;
    final isOtf = b0 == 0x4F && b1 == 0x54 && b2 == 0x54 && b3 == 0x4F; // OTTO
    final isWoff = b0 == 0x77 && b1 == 0x4F && b2 == 0x46 && b3 == 0x46; // wOFF
    final isWoff2 =
        b0 == 0x77 && b1 == 0x4F && b2 == 0x46 && b3 == 0x32; // wOF2
    final isTtc = b0 == 0x74 && b1 == 0x74 && b2 == 0x63 && b3 == 0x66; // ttcf

    if (!isTtf && !isOtf && !isWoff && !isWoff2 && !isTtc) return null;

    return bytes;
  } catch (_) {
    return null;
  }
}

Future<String?> _loadFontFromBase64(String dataUri, String name) async {
  if (_loadedFonts.contains(name)) return name;

  try {
    final bytes = _extractFontBytes(dataUri);
    if (bytes == null) return null;

    await ui.loadFontFromList(bytes, fontFamily: name);
    _loadedFonts.add(name);
    return name;
  } catch (_) {
    return null;
  }
}

class _ResolvedFont {
  final String? family;
  final String? data;
  const _ResolvedFont({this.family, this.data});
}

/// Resolves both family name and WebView payload atomically in one future so
/// the WebView never receives a new family name paired with the previous font's
/// bytes (or vice versa).
final _resolvedChatFontProvider = FutureProvider<_ResolvedFont>((ref) async {
  final settings = ref.watch(themeProvider);
  if (settings.ignoreCustomFont) return const _ResolvedFont();
  final preset = settings.activePreset;
  final mode = _effectiveChatFontMode(preset);
  final bundled = _bundledFont(mode);
  if (bundled != null) return bundled;
  if (mode == 'custom') {
    if (!preset.hasChatFont || preset.chatFontName == null) {
      return const _ResolvedFont();
    }
    final family = await _loadFontFromBase64(
      preset.chatFont!,
      preset.chatFontName!,
    );
    return _ResolvedFont(family: family, data: preset.chatFont);
  }
  if (mode == 'google') {
    final fontName = _effectiveChatGoogleFontName(preset);
    if (fontName == null || fontName.isEmpty) return const _ResolvedFont();
    final loaded = await GoogleFontCacheService.instance.loadFont(fontName);
    if (loaded == null) return const _ResolvedFont();
    return _ResolvedFont(family: loaded.family, data: loaded.webViewPayload);
  }
  return const _ResolvedFont();
});

final chatFontFamilyProvider = Provider<AsyncValue<String?>>((ref) {
  return ref.watch(_resolvedChatFontProvider).whenData((r) => r.family);
});

final chatFontDataProvider = Provider<AsyncValue<String?>>((ref) {
  return ref.watch(_resolvedChatFontProvider).whenData((r) => r.data);
});

/// Resolves both UI family name and chat-chrome font payload atomically.
final _resolvedUiFontProvider = FutureProvider<_ResolvedFont>((ref) async {
  final settings = ref.watch(themeProvider);
  if (settings.ignoreCustomFont) return const _ResolvedFont();
  final preset = settings.activePreset;
  final mode = preset.uiFontMode;
  final bundled = _bundledFont(mode);
  if (bundled != null) return bundled;
  if (mode == 'custom') {
    if (!preset.hasCustomFont || preset.customFontName == null) {
      return const _ResolvedFont();
    }
    final family = await _loadFontFromBase64(
      preset.customFont!,
      preset.customFontName!,
    );
    return _ResolvedFont(family: family, data: preset.customFont);
  }
  if (mode == 'google') {
    final fontName = preset.googleFontName;
    if (fontName == null || fontName.isEmpty) return const _ResolvedFont();
    final loaded = await GoogleFontCacheService.instance.loadFont(fontName);
    if (loaded == null) return const _ResolvedFont();
    return _ResolvedFont(family: loaded.family, data: loaded.webViewPayload);
  }
  return const _ResolvedFont();
});

final uiFontFamilyProvider = Provider<AsyncValue<String?>>((ref) {
  return ref.watch(_resolvedUiFontProvider).whenData((r) => r.family);
});

/// The UI font's file(s) as a data URL or JSON face array, for surfaces drawn
/// outside Flutter (the chat chrome in the chat WebView). Null only for the
/// system font.
final uiFontDataProvider = Provider<AsyncValue<String?>>((ref) {
  return ref.watch(_resolvedUiFontProvider).whenData((r) => r.data);
});

/// Decoded background image bytes for native Flutter rendering. Returns null
/// when the active preset has no image. Recomputed only when the data URI
/// itself changes; `MemoryImage` caches the decoded pixels keyed by identity.
final bgImageBytesProvider = Provider<Uint8List?>((ref) {
  final preset = ref.watch(themeProvider).activePreset;
  if (!preset.hasBgImage) return null;
  return _decodeDataUri(preset.bgImage);
});

/// Decoded bytes for the chat-area custom background image
/// (`chatBgMode == 'custom'`). Null when unset or undecodable.
final chatBgImageBytesProvider = Provider<Uint8List?>((ref) {
  final preset = ref.watch(themeProvider).activePreset;
  if (!preset.hasChatBgImage) return null;
  return _decodeDataUri(preset.chatBgImage);
});

Uint8List? _decodeDataUri(String? data) {
  if (data == null) return null;
  try {
    final commaIdx = data.indexOf(',');
    if (commaIdx == -1) return null;
    return base64Decode(data.substring(commaIdx + 1));
  } catch (_) {
    return null;
  }
}

/// Device wallpaper bytes, used as the background for the Material You theme.
/// Android-only (the only platform where Material You sources dynamic color);
/// null elsewhere or when the wallpaper can't be read. Fetched lazily — the
/// permission prompt only fires once this provider is first watched (i.e. when
/// a Material You preset is active).
final wallpaperBytesProvider = FutureProvider<Uint8List?>((ref) async {
  if (defaultTargetPlatform != TargetPlatform.android) return null;
  return Wallpaper.getWallpaper();
});

/// The background image bytes actually rendered by [GlazeBackground] and the
/// chat's `inherit` background. An explicit preset background image always
/// wins; otherwise the Material You theme falls back to the device wallpaper.
final effectiveBgImageBytesProvider = Provider<Uint8List?>((ref) {
  final explicit = ref.watch(bgImageBytesProvider);
  if (explicit != null) return explicit;
  final preset = ref.watch(themeProvider).activePreset;
  if (preset.isMaterialYou) {
    return ref.watch(wallpaperBytesProvider).value;
  }
  return null;
});
