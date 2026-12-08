import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/chat/chrome/chrome_json.dart';
import 'package:glaze_flutter/shared/theme/google_font_cache_service.dart';
import 'package:path/path.dart' as p;

/// Minimal valid TrueType magic header (0x00010000 + padding).
Uint8List _fakeTtfBytes(int tag) =>
    Uint8List.fromList([0x00, 0x01, 0x00, 0x00, tag, 0x10, 0x20, 0x30]);

class _FakeAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  int requestCount = 0;

  _FakeAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requestCount++;
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('GoogleFontCacheService.parseCssFontFaces', () {
    test('parses normal, bold, and italic @font-face blocks', () {
      const css = '''
@font-face {
  font-family: 'Lato';
  font-style: italic;
  font-weight: 400;
  src: url(https://fonts.gstatic.com/s/lato/v25/italic400.ttf) format('truetype');
}
@font-face {
  font-family: 'Lato';
  font-style: normal;
  font-weight: 400;
  src: url(https://fonts.gstatic.com/s/lato/v25/normal400.ttf) format('truetype');
}
@font-face {
  font-family: 'Lato';
  font-style: normal;
  font-weight: 700;
  src: url(https://fonts.gstatic.com/s/lato/v25/normal700.ttf) format('truetype');
}
''';

      final specs = GoogleFontCacheService.parseCssFontFaces(css);
      expect(specs, hasLength(3));
      expect(specs[0].weight, 400);
      expect(specs[0].style, 'italic');
      expect(specs[0].url, 'https://fonts.gstatic.com/s/lato/v25/italic400.ttf');
      expect(specs[1].weight, 400);
      expect(specs[1].style, 'normal');
      expect(specs[2].weight, 700);
      expect(specs[2].style, 'normal');
    });

    test('deduplicates repeated weight-style pairs', () {
      const css = '''
@font-face {
  font-style: normal;
  font-weight: 400;
  src: url(https://fonts.gstatic.com/a.ttf) format('truetype');
}
@font-face {
  font-style: normal;
  font-weight: 400;
  src: url(https://fonts.gstatic.com/b.ttf) format('truetype');
}
''';
      final specs = GoogleFontCacheService.parseCssFontFaces(css);
      expect(specs, hasLength(1));
      expect(specs.single.url, 'https://fonts.gstatic.com/a.ttf');
    });
  });

  group('GoogleFontCacheService.slugForFamily', () {
    test('normalizes spaces and punctuation safely', () {
      expect(GoogleFontCacheService.slugForFamily('Open Sans'), 'open_sans');
      expect(
        GoogleFontCacheService.slugForFamily('Source Sans 3'),
        'source_sans_3',
      );
      expect(
        GoogleFontCacheService.slugForFamily('  JetBrains Mono  '),
        'jetbrains_mono',
      );
    });
  });

  group('GoogleFontCacheService.loadFont', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('glaze_gfont_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('falls back to supported axis, downloads, registers, and caches on disk', () async {
      final registered = <String, int>{};
      final adapter = _FakeAdapter((options) async {
        final uri = options.uri.toString();
        // Simulate Lato not supporting weight 600 (400 Bad Request).
        if (uri.contains('0,600')) {
          return ResponseBody.fromString('Bad Request', 400);
        }
        if (uri.startsWith('https://fonts.googleapis.com/css2')) {
          return ResponseBody.fromString('''
@font-face {
  font-family: 'Lato';
  font-style: normal;
  font-weight: 400;
  src: url(https://fonts.gstatic.com/lato-400.ttf) format('truetype');
}
@font-face {
  font-family: 'Lato';
  font-style: normal;
  font-weight: 700;
  src: url(https://fonts.gstatic.com/lato-700.ttf) format('truetype');
}
''', 200);
        }
        if (uri.endsWith('lato-400.ttf')) {
          return ResponseBody.fromBytes(_fakeTtfBytes(1), 200);
        }
        if (uri.endsWith('lato-700.ttf')) {
          return ResponseBody.fromBytes(_fakeTtfBytes(2), 200);
        }
        return ResponseBody.fromString('Not Found', 404);
      });

      final dio = Dio()..httpClientAdapter = adapter;
      final service = GoogleFontCacheService(
        dio: dio,
        cacheRootProvider: () async => tempDir.path,
        fontRegisterer: (family, faces) async {
          registered[family] = faces.length;
        },
      );

      final loaded = await service.loadFont('Lato');
      expect(loaded, isNotNull);
      expect(loaded!.family, 'Lato');
      expect(loaded.faces, hasLength(2));
      expect(registered['Lato'], 2);

      // WebView payload is valid JSON array of faces with data URLs.
      final payload = jsonDecode(loaded.webViewPayload) as List<dynamic>;
      expect(payload, hasLength(2));
      expect(
        (payload.first as Map<String, dynamic>)['data'],
        startsWith('data:font/ttf;base64,'),
      );

      // Verify manifest and font files exist on disk.
      final manifestFile = File(p.join(tempDir.path, 'lato', 'manifest.json'));
      expect(await manifestFile.exists(), isTrue);

      // Fresh service instance reads from disk with ZERO network requests.
      final offlineAdapter = _FakeAdapter(
        (_) async => throw StateError('Network should not be called'),
      );
      final offlineService = GoogleFontCacheService(
        dio: Dio()..httpClientAdapter = offlineAdapter,
        cacheRootProvider: () async => tempDir.path,
        fontRegisterer: (family, faces) async {
          registered['offline:$family'] = faces.length;
        },
      );

      final cached = await offlineService.loadFont('Lato');
      expect(cached, isNotNull);
      expect(cached!.family, 'Lato');
      expect(cached.faces, hasLength(2));
      expect(offlineAdapter.requestCount, 0);
      expect(registered['offline:Lato'], 2);
    });

    test('deduplicates concurrent in-flight requests for the same family', () async {
      var cssCalls = 0;
      final adapter = _FakeAdapter((options) async {
        final uri = options.uri.toString();
        if (uri.startsWith('https://fonts.googleapis.com/css2')) {
          cssCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return ResponseBody.fromString('''
@font-face {
  font-style: normal;
  font-weight: 400;
  src: url(https://fonts.gstatic.com/lora-400.ttf) format('truetype');
}
''', 200);
        }
        return ResponseBody.fromBytes(_fakeTtfBytes(9), 200);
      });

      final service = GoogleFontCacheService(
        dio: Dio()..httpClientAdapter = adapter,
        cacheRootProvider: () async => tempDir.path,
        fontRegisterer: (_, _) async {},
      );

      final results = await Future.wait([
        service.loadFont('Lora'),
        service.loadFont('Lora'),
        service.loadFont('Lora'),
      ]);

      expect(cssCalls, 1);
      expect(results[0], isNotNull);
      expect(identical(results[0], results[1]), isTrue);
      expect(identical(results[1], results[2]), isTrue);
    });
  });

  group('chromeFont', () {
    test('returns faces payload for JSON array of Google Font faces', () {
      final jsonPayload = jsonEncode([
        {'data': 'data:font/ttf;base64,AAAA', 'weight': '400', 'style': 'normal'},
        {'data': 'data:font/ttf;base64,BBBB', 'weight': '700', 'style': 'normal'},
      ]);
      final result = chromeFont(jsonPayload);
      expect(result['faces'], isA<List<dynamic>>());
      expect((result['faces'] as List<dynamic>), hasLength(2));
    });

    test('keeps single data URL behavior for bundled/custom fonts', () {
      final result = chromeFont('data:font/ttf;base64,AAAA', variable: true);
      expect(result['data'], 'data:font/ttf;base64,AAAA');
      expect(result['weights'], '100 900');
    });
  });
}
