import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/persona.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';
import 'package:glaze_flutter/features/image_gen/services/image_prompt_builder.dart';
import 'package:image/image.dart' as img;

/// With an avatar or a library reference attached, the notes about it used to
/// follow the scene — right behind the line to be written in the picture — and
/// were written there too.
void main() {
  const scene = 'library, a speech bubble says «Hi, bunny?»';

  /// Every string of the request except the pictures.
  Future<(String, Map<String, dynamic>)> sent(
    ImageGenSettings Function(String url) build, {
    String prompt = scene,
  }) async {
    final dir = await Directory.systemTemp.createTemp('glaze_lettering');
    addTearDown(() => dir.delete(recursive: true));
    String avatar(String name, int shade) {
      final file = File('${dir.path}/$name.png');
      final picture = img.Image(width: 16, height: 16);
      img.fill(picture, color: img.ColorRgb8(shade, 0, 0));
      file.writeAsBytesSync(img.encodePng(picture));
      return file.path;
    }

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    Map<String, dynamic>? body;
    server.listen((request) async {
      final raw = await utf8.decoder.bind(request).join();
      if (raw.isNotEmpty) body = jsonDecode(raw) as Map<String, dynamic>;
      request.response.statusCode = 400;
      await request.response.close();
    });
    final zoe = img.Image(width: 16, height: 16);
    img.fill(zoe, color: img.ColorRgb8(0, 90, 0));
    try {
      await ImageGenService(
        ImageStorageService(Directory.systemTemp.path),
      ).generateImage(
        settings: build('http://127.0.0.1:${server.port}').copyWith(
          enabled: true,
          sendCharAvatar: true,
          sendUserAvatar: true,
          references: [
            ReferenceImage(
              name: 'Zoe',
              imageData:
                  'data:image/png;base64,${base64Encode(img.encodePng(zoe))}',
              description: 'red-haired mage',
              matchMode: 'always',
            ),
          ],
        ),
        prompt: prompt,
        llmEndpoint: '',
        llmApiKey: '',
        llmModel: '',
        character: Character(
          id: 'c',
          name: 'Alice',
          appearance: '1girl, blonde hair',
          avatarPath: avatar('alice', 200),
        ),
        persona: Persona(id: 'p', name: 'Bob', avatarPath: avatar('bob', 90)),
      );
    } catch (_) {}
    final strings = <String>[];
    void walk(Object? node) {
      if (node is Map) node.values.forEach(walk);
      if (node is List) node.forEach(walk);
      if (node is String && node.length < 4000 && !_isPicture(node)) {
        strings.add(node);
      }
    }

    walk(body);
    return (strings.join('\n---\n'), body!);
  }

  ImageGenSettings gemini(String url) => ImageGenSettings(
    apiType: ImageGenApiType.gemini,
    useSameEndpoint: false,
    customEndpoint: url,
    customApiKey: 'key',
    customModel: 'gemini-3-pro-image',
  );

  String lastPart(Map<String, dynamic> body) =>
      (((body['contents'] as List).single as Map)['parts'] as List).last['text']
          as String;

  for (final model in ['nai-diffusion-4-5-full', 'nai-diffusion-5-full']) {
    test('$model gets the pictures and not a word about them', () async {
      final (text, body) = await sent(
        (url) => ImageGenSettings(
          apiType: ImageGenApiType.novelai,
          novelai: NovelAIImageSettings(
            sendReferences: true,
            endpoint: url,
            apiKey: 'key',
            model: model,
          ),
        ),
        prompt: 'library, speech bubble, Text: Hi, bunny?',
      );
      final parameters = body['parameters'] as Map<String, dynamic>;
      expect(parameters['director_reference_images'], hasLength(3));
      expect(body['input'], endsWith('Text: Hi, bunny?'));
      for (final word in [
        'Alice',
        'Bob',
        'Zoe',
        'mage',
        'eference',
        'blonde',
      ]) {
        expect(text, isNot(contains(word)), reason: word);
      }
    });
  }

  test('a scene with a spoken line closes the prompt', () async {
    final (_, body) = await sent(gemini);
    final prompt = lastPart(body);
    expect(prompt, endsWith(scene));
    expect(prompt, startsWith(referenceInstruction));
    expect(prompt, contains(referenceNotesNotLettering));
  });

  test('everyone is named once, next to their picture', () async {
    final (text, body) = await sent(gemini, prompt: 'a walk in the rain');
    final prompt = lastPart(body);
    expect(prompt, isNot(contains(referenceNotesNotLettering)));
    expect(prompt, endsWith('a walk in the rain'));
    for (final caption in [
      'IMAGE_1: Alice',
      'IMAGE_2: Bob',
      'IMAGE_3: Zoe: red-haired mage',
    ]) {
      expect(text.split('\n'), contains(caption));
    }
    for (final name in ['Alice', 'Bob', 'Zoe']) {
      expect(name.allMatches(text), hasLength(1), reason: name);
    }
  });

  test('lettering is recognized by its marks', () {
    for (final prompt in [
      '1girl, Text: Hi',
      'she has a speech bubble',
      'a sign says "Open"',
      'comic, 3 panels',
    ]) {
      expect(promptAsksForLettering(prompt), isTrue, reason: prompt);
    }
    expect(promptAsksForLettering('a girl reads a book'), isFalse);
  });
}

bool _isPicture(String value) =>
    value.startsWith('data:') || value.startsWith('iVBOR');
