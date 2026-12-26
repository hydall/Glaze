import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/llm/transport/endpoint_normalizer.dart';
import '../novelai_prompt.dart';
import 'image_gen_http.dart';

/// NovelAI models of DDT (ddtnew.com).
///
/// Its catalog lists them for chat only, and `/v1/images/generations` does not
/// draw with them. The user message is the prompt as is, a `Negative prompt:`
/// line adds to DDT's own negative, `size` sets the frame, and the answer is a
/// link to the picture. Character sections (`|`) are not understood there, so
/// the prompt is flattened. DDT adds the quality tags itself and ignores seed,
/// steps, guidance and sampler.
class DdtNovelAIImageProvider {
  final ImageGenHttp _http = ImageGenHttp();

  static bool handles(String endpoint, String model) {
    if (!isNovelAIModelId(model)) return false;
    final host = Uri.tryParse(EndpointNormalizer.baseUrl(endpoint))?.host ?? '';
    return host == 'ddtnew.com' || host.endsWith('.ddtnew.com');
  }

  Future<Uint8List> generate({
    required String endpoint,
    required String apiKey,
    required String model,
    required String prompt,
    required (int, int) size,
    String negativePrompt = '',
    CancelToken? cancelToken,
  }) async {
    final negative = negativePrompt.trim();
    final json = await _http.post(
      url: EndpointNormalizer.chatCompletionsUrl(endpoint),
      apiKey: apiKey,
      body: {
        'model': model,
        'stream': false,
        'size': '${size.$1}x${size.$2}',
        'messages': [
          {
            'role': 'user',
            'content': [
              prompt.replaceAll(RegExp(r'\s+\\?\|\s+'), ', '),
              if (negative.isNotEmpty) 'Negative prompt: $negative',
            ].join('\n'),
          },
        ],
      },
      cancelToken: cancelToken,
    );

    final picture = _pictureIn(json);
    if (picture == null) throw Exception('No image in the DDT response');
    if (picture.startsWith('data:')) {
      return ImageGenHttp.base64ToBytes(
        ImageGenHttp.stripBase64Prefix(picture),
      );
    }
    return ImageGenHttp.downloadImage(picture, cancelToken: cancelToken);
  }

  static final _links = [
    RegExp(r'data:image/[a-z0-9.+-]+;base64,[A-Za-z0-9+/=]+'),
    RegExp(r'!\[[^\]]*\]\((https?:[^)\s]+)\)'),
    RegExp(
      r'''https?://[^\s"')]+\.(?:png|jpe?g|webp)(?:\?[^\s"')]*)?''',
      caseSensitive: false,
    ),
  ];

  static String? _pictureIn(Map<String, dynamic> json) {
    final choices = json['choices'];
    final first = choices is List ? choices.firstOrNull : null;
    final message = first is Map ? first['message'] : null;
    final content = message is Map ? message['content'] : null;
    if (content is! String) return null;
    for (final link in _links) {
      final match = link.firstMatch(content);
      if (match != null) {
        return match.groupCount > 0 ? match.group(1) : match.group(0);
      }
    }
    return null;
  }
}
