import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_settings_codec.dart';
import 'package:glaze_flutter/features/image_gen/services/gemini_image_provider.dart';

void main() {
  test('Google\'s own host always takes the key as x-goog-api-key', () {
    expect(
      GeminiImageProvider.usesGoogleKeyHeader(
        endpoint: 'https://generativelanguage.googleapis.com/v1beta',
        preferGoogleHeader: false,
      ),
      isTrue,
    );
  });

  test('a proxy keeps the Bearer key unless the switch is on', () {
    const proxy = 'https://proxy.example.com';
    expect(
      GeminiImageProvider.usesGoogleKeyHeader(
        endpoint: proxy,
        preferGoogleHeader: false,
      ),
      isFalse,
    );
    expect(
      GeminiImageProvider.usesGoogleKeyHeader(
        endpoint: proxy,
        preferGoogleHeader: true,
      ),
      isTrue,
    );
  });

  test('auth headers carry the key one way, or none without a key', () {
    expect(GeminiImageProvider.authHeaders('k', google: true), {
      'x-goog-api-key': 'k',
    });
    expect(GeminiImageProvider.authHeaders('k', google: false), {
      'Authorization': 'Bearer k',
    });
    expect(GeminiImageProvider.authHeaders('  ', google: true), isEmpty);
  });

  test('the switch survives the settings codec', () {
    const settings = ImageGenSettings(geminiGoogleKeyHeader: true);
    final decoded = ImageGenSettingsCodec.fromJson(
      ImageGenSettingsCodec.toJson(settings),
    );
    expect(decoded.geminiGoogleKeyHeader, isTrue);
  });
}
