import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/services/background_work/background_task.dart';
import '../../core/services/background_work/background_work.dart';
import '../../core/utils/platform_paths.dart';

/// A single font face (weight + style) downloaded from Google Fonts.
class CachedGoogleFontFace {
  final int weight;
  final String style;
  final Uint8List bytes;

  String? _cachedDataUrl;

  CachedGoogleFontFace({
    required this.weight,
    required this.style,
    required this.bytes,
  });

  String get dataUrl =>
      _cachedDataUrl ??= 'data:font/ttf;base64,${base64Encode(bytes)}';
}

/// A downloaded and cached Google Font family with all available faces.
class CachedGoogleFont {
  final String family;
  final List<CachedGoogleFontFace> faces;

  String? _cachedWebViewPayload;

  CachedGoogleFont({required this.family, required this.faces});

  /// JSON-encoded array of `{data, weight, style}` objects consumed by both
  /// the chat WebView (`page_theme.js`) and chat chrome (`chrome/index.js`).
  /// Memoized so identity checks avoid resending megabytes on every rebuild.
  String get webViewPayload => _cachedWebViewPayload ??= jsonEncode([
    for (final f in faces)
      {'data': f.dataUrl, 'weight': f.weight.toString(), 'style': f.style},
  ]);
}

/// Parsed `@font-face` descriptor from Google Fonts CSS2 output.
class GoogleFontFaceSpec {
  final int weight;
  final String style;
  final String url;

  const GoogleFontFaceSpec({
    required this.weight,
    required this.style,
    required this.url,
  });
}

/// Downloads Google Fonts on demand as `.ttf` files, caches them under
/// `<appDataDir>/google_fonts/<slug>/`, and registers all faces into Flutter's
/// [FontLoader] so both Flutter UI and WebView surfaces share one local copy.
class GoogleFontCacheService {
  static final GoogleFontCacheService instance = GoogleFontCacheService();

  static const _kCss2Endpoint = 'https://fonts.googleapis.com/css2';
  // Non-WOFF2 User-Agent instructs Google Fonts CSS2 to return full `.ttf`
  // files (supported by both Flutter's FontLoader and WebView `@font-face`)
  // without `unicode-range` subsetting.
  static const _kTtfUserAgent = 'Dart/3.0';

  static const _kAxisFallbacks = <String?>[
    'ital,wght@0,400;0,600;0,700;1,400;1,700',
    'ital,wght@0,400;0,700;1,400;1,700',
    'wght@400;600;700',
    'wght@400;700',
    null,
  ];

  final Dio _dio;
  final Future<String> Function() _cacheRootProvider;
  final Future<void> Function(String family, List<Uint8List> faces)
  _fontRegisterer;

  final Map<String, CachedGoogleFont> _memoryCache = {};
  final Map<String, Future<CachedGoogleFont?>> _inFlight = {};
  final Set<String> _registeredFamilies = {};

  GoogleFontCacheService({
    Dio? dio,
    Future<String> Function()? cacheRootProvider,
    Future<void> Function(String family, List<Uint8List> faces)? fontRegisterer,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 20),
               headers: const {'User-Agent': _kTtfUserAgent},
             ),
           ),
       _cacheRootProvider = cacheRootProvider ?? _defaultCacheRoot,
       _fontRegisterer = fontRegisterer ?? _registerWithFlutter;

  static Future<String> _defaultCacheRoot() async {
    final appData = await getAppDataDir();
    return p.join(appData, 'google_fonts');
  }

  static Future<void> _registerWithFlutter(
    String family,
    List<Uint8List> faces,
  ) async {
    final loader = FontLoader(family);
    for (final bytes in faces) {
      loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  /// Loads [fontName] from memory, disk cache, or Google Fonts CSS2 API,
  /// registering all faces into Flutter before returning.
  Future<CachedGoogleFont?> loadFont(String fontName) async {
    final name = fontName.trim();
    if (name.isEmpty) return null;

    final cached = _memoryCache[name];
    if (cached != null) {
      await _ensureRegistered(cached);
      return cached;
    }

    final existing = _inFlight[name];
    if (existing != null) return existing;

    final future = _loadUncached(name);
    _inFlight[name] = future;
    try {
      return await future;
    } finally {
      unawaited(_inFlight.remove(name));
    }
  }

  Future<CachedGoogleFont?> _loadUncached(String family) async {
    final fromDisk = await _readFromDisk(family);
    if (fromDisk != null) {
      await _ensureRegistered(fromDisk);
      _memoryCache[family] = fromDisk;
      return fromDisk;
    }
    return BackgroundWork.instance.run(
      BackgroundTask.download,
      () => _downloadFamily(family),
      detail: family,
    );
  }

  Future<CachedGoogleFont?> _downloadFamily(String family) async {
    final specs = await _fetchFaceSpecs(family);
    if (specs.isEmpty) return null;

    final downloaded = await Future.wait(specs.map(_downloadFace));
    final faces = downloaded.whereType<CachedGoogleFontFace>().toList();
    if (faces.isEmpty) return null;

    final font = CachedGoogleFont(family: family, faces: faces);
    await _ensureRegistered(font);
    _memoryCache[family] = font;
    if (faces.length == specs.length) {
      await _writeToDisk(font);
    }
    return font;
  }

  Future<void> _ensureRegistered(CachedGoogleFont font) async {
    if (_registeredFamilies.contains(font.family)) return;
    try {
      await _fontRegisterer(
        font.family,
        font.faces.map((f) => f.bytes).toList(growable: false),
      );
      _registeredFamilies.add(font.family);
    } catch (_) {
      // Allow callers to retry if registration failed transiently.
    }
  }

  Future<List<GoogleFontFaceSpec>> _fetchFaceSpecs(String family) async {
    final encodedFamily = Uri.encodeQueryComponent(family);
    for (final axis in _kAxisFallbacks) {
      final familyParam = axis == null ? encodedFamily : '$encodedFamily:$axis';
      final url = '$_kCss2Endpoint?family=$familyParam';
      try {
        final response = await _dio.get<String>(
          url,
          options: Options(
            responseType: ResponseType.plain,
            headers: const {'User-Agent': _kTtfUserAgent},
            validateStatus: (status) => status != null && status < 500,
          ),
        );
        if (response.statusCode == 200 && response.data != null) {
          final specs = parseCssFontFaces(response.data!);
          if (specs.isNotEmpty) return specs;
        }
      } catch (_) {
        // Network error — abort remaining axis attempts instead of repeating.
        return const [];
      }
    }
    return const [];
  }

  Future<CachedGoogleFontFace?> _downloadFace(GoogleFontFaceSpec spec) async {
    try {
      final response = await _dio.get<List<int>>(
        spec.url,
        options: Options(
          responseType: ResponseType.bytes,
          headers: const {'User-Agent': _kTtfUserAgent},
        ),
      );
      final raw = response.data;
      if (response.statusCode != 200 || raw == null) return null;
      final bytes = Uint8List.fromList(raw);
      if (!isValidFontBytes(bytes)) return null;
      return CachedGoogleFontFace(
        weight: spec.weight,
        style: spec.style,
        bytes: bytes,
      );
    } catch (_) {
      return null;
    }
  }

  Future<CachedGoogleFont?> _readFromDisk(String family) async {
    try {
      final dir = Directory(p.join(await _cacheRootProvider(), slugForFamily(family)));
      final manifestFile = File(p.join(dir.path, 'manifest.json'));
      if (!await manifestFile.exists()) return null;

      final decoded = jsonDecode(await manifestFile.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      final rawFaces = decoded['faces'];
      if (rawFaces is! List || rawFaces.isEmpty) return null;

      final faces = <CachedGoogleFontFace>[];
      for (final entry in rawFaces) {
        if (entry is! Map<String, dynamic>) return null;
        final fileName = entry['file'];
        final weight = entry['weight'];
        final style = entry['style'];
        if (fileName is! String || weight is! int || style is! String) {
          return null;
        }
        final file = File(p.join(dir.path, p.basename(fileName)));
        if (!await file.exists()) return null;
        final bytes = await file.readAsBytes();
        if (!isValidFontBytes(bytes)) return null;
        faces.add(
          CachedGoogleFontFace(weight: weight, style: style, bytes: bytes),
        );
      }
      if (faces.isEmpty) return null;
      return CachedGoogleFont(family: family, faces: faces);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeToDisk(CachedGoogleFont font) async {
    try {
      final dir = Directory(
        p.join(await _cacheRootProvider(), slugForFamily(font.family)),
      );
      await dir.create(recursive: true);

      final manifestFaces = <Map<String, Object>>[];
      for (final face in font.faces) {
        final fileName = '${face.weight}-${face.style}.ttf';
        final target = File(p.join(dir.path, fileName));
        final tmp = File('${target.path}.tmp');
        await tmp.writeAsBytes(face.bytes, flush: true);
        await tmp.rename(target.path);
        manifestFaces.add({
          'file': fileName,
          'weight': face.weight,
          'style': face.style,
        });
      }

      final manifestFile = File(p.join(dir.path, 'manifest.json'));
      final manifestTmp = File('${manifestFile.path}.tmp');
      await manifestTmp.writeAsString(
        jsonEncode({'family': font.family, 'faces': manifestFaces}),
        flush: true,
      );
      await manifestTmp.rename(manifestFile.path);
    } catch (_) {
      // Cache write failure is non-fatal; font stays available in memory.
    }
  }

  /// Filesystem-safe folder name for a Google Font family.
  static String slugForFamily(String family) {
    final normalized = family
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return normalized.isEmpty ? 'font' : normalized;
  }

  static final _blockRe = RegExp(r'@font-face\s*\{([^}]*)\}', multiLine: true);
  static final _styleRe = RegExp(r'font-style\s*:\s*([a-zA-Z]+)');
  static final _weightRe = RegExp(r'font-weight\s*:\s*(\d+)');
  static final _urlRe = RegExp(
    r'''src\s*:[^;]*url\((['"]?)(https://[^)'"]+)\1\)''',
  );

  /// Parses `@font-face` blocks from Google Fonts CSS2 output.
  static List<GoogleFontFaceSpec> parseCssFontFaces(String css) {
    final seen = <String>{};
    final specs = <GoogleFontFaceSpec>[];
    for (final match in _blockRe.allMatches(css)) {
      final body = match.group(1) ?? '';
      final url = _urlRe.firstMatch(body)?.group(2);
      if (url == null) continue;
      final style = (_styleRe.firstMatch(body)?.group(1) ?? 'normal')
          .toLowerCase();
      final weight =
          int.tryParse(_weightRe.firstMatch(body)?.group(1) ?? '') ?? 400;
      final key = '$weight-$style';
      if (!seen.add(key)) continue;
      specs.add(GoogleFontFaceSpec(weight: weight, style: style, url: url));
    }
    return specs;
  }

  /// Checks TrueType / OpenType / TrueType Collection magic bytes.
  static bool isValidFontBytes(Uint8List bytes) {
    if (bytes.length < 4) return false;
    final b0 = bytes[0], b1 = bytes[1], b2 = bytes[2], b3 = bytes[3];
    final isTtf = b0 == 0x00 && b1 == 0x01 && b2 == 0x00 && b3 == 0x00;
    final isOtf = b0 == 0x4F && b1 == 0x54 && b2 == 0x54 && b3 == 0x4F; // OTTO
    final isTtc = b0 == 0x74 && b1 == 0x74 && b2 == 0x63 && b3 == 0x66; // ttcf
    return isTtf || isOtf || isTtc;
  }
}
