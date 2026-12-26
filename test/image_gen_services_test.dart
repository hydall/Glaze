import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_services.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_settings_codec.dart';

const _customOpenAi = 'custom:openai';

ImageGenSettings _proxy({
  ImageGenApiType apiType = ImageGenApiType.openai,
  String endpoint = 'https://proxy.example/v1',
}) => ImageGenSettings(
  apiType: apiType,
  useSameEndpoint: false,
  customEndpoint: endpoint,
  customApiKey: 'proxy-key',
  customModel: 'proxy-model',
);

ImageGenSettings _reload(ImageGenSettings s) => ImageGenSettingsCodec.fromJson(
  jsonDecode(jsonEncode(ImageGenSettingsCodec.toJson(s)))
      as Map<String, dynamic>,
);

void main() {
  group('settings saved before providers existed', () {
    test('are named after their protocol and address', () {
      String of(ImageGenSettings s) => s.provider;
      expect(of(const ImageGenSettings()), ImageGenProvider.custom);
      expect(of(_proxy()), ImageGenProvider.custom);
      expect(
        of(_proxy(endpoint: 'https://api.openai.com/v1')),
        ImageGenProvider.chatGpt,
      );
      expect(
        of(
          _proxy(
            apiType: ImageGenApiType.gemini,
            endpoint: 'https://generativelanguage.googleapis.com/v1beta',
          ),
        ),
        ImageGenProvider.aiStudio,
      );
      for (final (type, provider) in [
        (ImageGenApiType.xai, ImageGenProvider.xai),
        (ImageGenApiType.openrouter, ImageGenProvider.openrouter),
        (ImageGenApiType.electronhub, ImageGenProvider.electronhub),
        (ImageGenApiType.novelai, ImageGenProvider.novelai),
        (ImageGenApiType.naistera, ImageGenProvider.naistera),
        (ImageGenApiType.routmy, ImageGenProvider.routmy),
        (ImageGenApiType.tensorart, ImageGenProvider.tensorart),
        (ImageGenApiType.a1111, ImageGenProvider.custom),
        (ImageGenApiType.comfyui, ImageGenProvider.custom),
      ]) {
        expect(of(ImageGenSettings(apiType: type)), provider);
      }
      expect(
        of(
          const ImageGenSettings(
            apiType: ImageGenApiType.openrouter,
            openrouter: OpenRouterImageSettings(endpoint: 'https://p.example'),
          ),
        ),
        ImageGenProvider.custom,
      );
    });

    test('Custom stays custom at an official address', () {
      final s = _proxy(
        endpoint: 'https://api.openai.com/v1',
      ).copyWith(providerId: ImageGenProvider.custom);
      expect(s.provider, ImageGenProvider.custom);
      // The same service: its key may be used.
      expect(s.withProvider(ImageGenProvider.chatGpt).customApiKey, 'proxy-key');
    });
  });

  group('switching', () {
    test('a proxy key never reaches the official service', () {
      final official = _proxy().withProvider(ImageGenProvider.chatGpt);
      expect(official.apiType, ImageGenApiType.openai);
      expect(official.useSameEndpoint, isFalse);
      expect(official.customEndpoint, OpenAIConstants.defaultEndpoint);
      expect(official.customApiKey, isEmpty);

      final openrouter = const ImageGenSettings(
        apiType: ImageGenApiType.openrouter,
        openrouter: OpenRouterImageSettings(
          endpoint: 'https://p.example',
          apiKey: 'proxy-key',
        ),
      ).withProvider(ImageGenProvider.openrouter);
      expect(openrouter.openrouter.endpoint, isEmpty);
      expect(openrouter.openrouter.apiKey, isEmpty);
    });

    test('each service gets its own connection back after a reload', () {
      final official = _proxy()
          .withProvider(ImageGenProvider.chatGpt)
          .copyWith(customApiKey: 'openai-key', customModel: 'gpt-image-1');
      final google = _reload(official).withProvider(ImageGenProvider.aiStudio);
      expect(google.apiType, ImageGenApiType.gemini);
      expect(google.customApiKey, isEmpty);

      final custom = _reload(google).withProvider(ImageGenProvider.custom);
      expect(custom.serviceId, _customOpenAi);
      expect(custom.customEndpoint, 'https://proxy.example/v1');
      expect(custom.customApiKey, 'proxy-key');
      expect(custom.customModel, 'proxy-model');

      final back = _reload(custom).withProvider(ImageGenProvider.chatGpt);
      expect(back.customApiKey, 'openai-key');
      expect(back.customModel, 'gpt-image-1');
    });

    test('a proxy under a protocol not in use survives the first switch', () {
      final s = _proxy()
          .copyWith(
            openrouter: const OpenRouterImageSettings(
              endpoint: 'https://or.example',
              apiKey: 'or-proxy',
              model: 'or-model',
            ),
          )
          .withProvider(ImageGenProvider.openrouter);
      expect(s.openrouter.apiKey, isEmpty);
      final custom = s.withCustomProtocol(ImageGenApiType.openrouter);
      expect(custom.openrouter.endpoint, 'https://or.example');
      expect(custom.openrouter.apiKey, 'or-proxy');
      expect(custom.openrouter.model, 'or-model');
    });

    test('keys of official services kept from before are found', () {
      const s = ImageGenSettings(
        openrouter: OpenRouterImageSettings(apiKey: 'or-key'),
        naisteraApiKey: 'nai-key',
      );
      expect(
        s.withProvider(ImageGenProvider.openrouter).openrouter.apiKey,
        'or-key',
      );
      expect(
        s.withProvider(ImageGenProvider.naistera).naisteraApiKey,
        'nai-key',
      );
    });

    test('Custom comes back on the protocol it was left on', () {
      final s = _reload(
        const ImageGenSettings()
            .withCustomProtocol(ImageGenApiType.comfyui)
            .withProvider(ImageGenProvider.novelai),
      );
      expect(
        s.withProvider(ImageGenProvider.custom).apiType,
        ImageGenApiType.comfyui,
      );
    });

    test('a new custom protocol starts on the address in use', () {
      final gemini = _proxy().withCustomProtocol(ImageGenApiType.gemini);
      expect(gemini.customEndpoint, 'https://proxy.example/v1');
      expect(gemini.customModel, 'proxy-model');
      final xai = gemini.withCustomProtocol(ImageGenApiType.xai);
      expect(xai.xai.endpoint, 'https://proxy.example/v1');
      expect(xai.xai.apiKey, 'proxy-key');
      expect(xai.xai.model, const XaiImageSettings().model);
    });

    test('a local server keeps its own address', () {
      final s = _proxy()
          .copyWith(a1111: const A1111ImageSettings(endpoint: 'http://pc:7860'))
          .withCustomProtocol(ImageGenApiType.a1111);
      expect(s.a1111.endpoint, 'http://pc:7860');
      expect(s.a1111.apiKey, isEmpty);
    });

    test('the chat connection is offered by Custom only', () {
      final official = const ImageGenSettings().withProvider(
        ImageGenProvider.chatGpt,
      );
      expect(official.useSameEndpoint, isFalse);
      expect(
        official.withProvider(ImageGenProvider.custom).useSameEndpoint,
        isTrue,
      );
    });
  });

  group('plugin presets', () {
    test('every offered service can be drawn with', () {
      for (final id in ImageGenServices.allServiceIds) {
        expect(ImageGenServices.serviceLabel(id, 'Custom'), isNotNull);
        expect(const ImageGenSettings().serviceIdFor(id), id);
        expect(const ImageGenSettings().withService(id).serviceId, id);
      }
      expect(const ImageGenSettings().serviceIdFor(''), isNull);
      expect(const ImageGenSettings().serviceIdFor('unknown'), isNull);
    });

    test('an old protocol name finds the connection it used to mean', () {
      final s = _proxy();
      expect(s.serviceIdFor('openai'), _customOpenAi);
      expect(s.serviceIdFor('comfyui'), 'custom:comfyui');
      expect(s.serviceIdFor('naistera'), ImageGenProvider.naistera);

      final gemini = s.withService(s.serviceIdFor('gemini')!);
      expect(gemini.apiType, ImageGenApiType.gemini);
      expect(gemini.customEndpoint, 'https://proxy.example/v1');

      final fromElsewhere = s.withProvider(ImageGenProvider.naistera);
      expect(
        fromElsewhere
            .withService(fromElsewhere.serviceIdFor('gemini')!)
            .customApiKey,
        'proxy-key',
      );

      final proxied = const ImageGenSettings(
        openrouter: OpenRouterImageSettings(
          endpoint: 'https://or.example',
          apiKey: 'k',
        ),
      );
      expect(proxied.serviceIdFor('openrouter'), 'custom:openrouter');
    });
  });
}
