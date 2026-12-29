import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/llm/transport/chat_transport.dart';
import 'package:glaze_flutter/core/llm/transport/chat_transport_request.dart';
import 'package:glaze_flutter/core/llm/transport/llm_request_capture.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/models/persona.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/core/state/active_regex_provider.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/extensions/models/block_config.dart';
import 'package:glaze_flutter/features/extensions/models/block_context_item.dart';
import 'package:glaze_flutter/features/extensions/services/blocks/block_llm_runner.dart';
import 'package:glaze_flutter/features/extensions/services/info_block_service.dart';
import 'package:glaze_flutter/features/image_gen/image_appearance_note.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_provider.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';
import 'package:glaze_flutter/features/image_gen/services/novelai_characters.dart';
import 'package:glaze_flutter/features/plugins/providers/plugin_library_provider.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';

const _nick = Character(id: 'c', name: 'Nick Vale', appearance: 'a pale man');
const _vera = Persona(id: 'p', name: 'Vera');

ImageGenSettings _settings({
  ImagePersonMode char = ImagePersonMode.text,
  bool enabled = true,
}) => ImageGenSettings(
  enabled: enabled,
  apiType: ImageGenApiType.novelai,
  people: [
    ImagePerson(id: 'char:c', mode: char, tags: '{{white hair}}, blue eyes'),
    const ImagePerson(
      id: 'persona:p',
      mode: ImagePersonMode.text,
      tags: 'red hair, bob cut',
    ),
  ],
);

class _Settings extends ImageGenSettingsNotifier {
  @override
  Future<ImageGenSettings> build() async => _settings();
}

class _Requests implements LlmRequestCaptureSink {
  final events = <LlmRequestCaptureEvent>[];

  @override
  void record(LlmRequestCaptureEvent event) => events.add(event);
}

/// The prompt Naistera is sent for [prompt]. The request itself is cancelled.
Future<String> _sentToNaistera(String prompt) async {
  final sink = _Requests();
  LlmRequestCapture.sink = sink;
  addTearDown(() => LlmRequestCapture.sink = null);
  await expectLater(
    ImageGenService(ImageStorageService('/tmp/fake_test')).generateImage(
      settings: const ImageGenSettings(
        enabled: true,
        apiType: ImageGenApiType.naistera,
        naisteraModel: 'novelai-v4.5',
        sendCharAvatar: true,
      ),
      prompt: prompt,
      llmEndpoint: '',
      llmApiKey: '',
      llmModel: '',
      character: const Character(
        id: 'c',
        name: 'Alice',
        appearance: 'red hair',
      ),
      persona: const Persona(id: 'p', name: 'Bob'),
      cancelToken: CancelToken()..cancel(),
    ),
    throwsA(anything),
  );
  return '${sink.events.single.request['messages']}';
}

class _Transport implements ChatTransport {
  final requests = <ChatTransportRequest>[];

  @override
  Future<void> stream({
    required ChatTransportRequest request,
    CancelToken? cancelToken,
    ChatTransportOnUpdate? onUpdate,
    ChatTransportOnComplete? onComplete,
    ChatTransportOnError? onError,
  }) async {
    requests.add(request);
    onComplete?.call('ok', null);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchModels({
    required String endpoint,
    required String apiKey,
  }) async => const [];
}

class _Apis extends ApiListNotifier {
  @override
  Future<List<ApiConfig>> build() async => const [
    ApiConfig(
      id: 'api',
      name: 'test',
      endpoint: 'https://example.test',
      apiKey: 'k',
      model: 'm',
    ),
  ];
}

Future<String> _sentByBlock(String prompt) async {
  SharedPreferences.setMockInitialValues({});
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final transport = _Transport();
  final container = ProviderContainer(
    overrides: [
      appDbProvider.overrideWithValue(db),
      apiListProvider.overrideWith(_Apis.new),
      activeRegexesProvider.overrideWith((ref) async => const []),
      enabledPluginsProvider.overrideWithValue(const []),
      imageGenSettingsProvider.overrideWith(_Settings.new),
      infoBlockServiceProvider.overrideWith(
        (ref) => InfoBlockService(
          ref,
          llmRunner: BlockLlmRunner(transportPicker: (_) => transport),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  final block = BlockConfig(
    id: 'b',
    name: 'b',
    prompt: prompt,
    template: '',
    context: const [
      BlockContextItem(
        id: 'i',
        type: ContextItemType.lastMessages,
        messagesCount: 2,
      ),
    ],
  );
  final result = await container
      .read(infoBlockServiceProvider)
      .generateSingleBlockContent(
        sessionId: 's',
        messageId: 'm',
        messages: const [
          ChatMessage(id: 'm', role: 'assistant', content: 'Hi'),
        ],
        blockConfig: block,
        character: _nick,
        persona: _vera.name,
        personaModel: _vera,
        previousOutput: null,
        contextPolicy: block.contextPolicy,
        cancelToken: CancelToken(),
      );
  expect(result.error, isNull);
  return transport.requests.single.messages
      .map((m) => '${m['content']}')
      .join('\n');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a person the prompt already describes', () {
    test('is found by name in their own part', () {
      const prompt =
          '1boy 1girl, dining room'
          ' | boy, Nick Vale, platinum-white hair, cold pale-blue eyes, coat'
          ' | girl, Vera, black dress, seated, eyes on the fork';
      expect(describesPerson(prompt, 'Nick Vale'), isTrue);
      expect(describesPerson(prompt, 'Vera'), isFalse);
    });

    test('one feature is about the scene, not a description', () {
      expect(describesPerson('rain | Nick, wet hair', 'Nick'), isFalse);
    });

    test('words about the scene are not a description', () {
      for (final scene in [
        '1girl, tall buildings, wind in hair',
        '1girl, lean against wall, wet hair',
        '1girl, tall grass, hair ribbon',
        '1girl, green eyes, black hair ribbon',
        '1girl, blue eyes, light in her hair',
      ]) {
        expect(describesPerson(scene, 'Ann'), isFalse, reason: scene);
      }
      for (final looks in [
        '1girl, tall, long hair',
        '1girl, 1.2::platinum-white hair::, {{slim build}}',
        '1girl, dark brown hair, hazel eyes',
        '1boy, a pale-skinned redhead with pale skin',
      ]) {
        expect(describesPerson(looks, 'Ann'), isTrue, reason: looks);
      }
    });

    test('without names every part has to be a description', () {
      const boy = 'boy, white hair, pale skin';
      expect(describesPerson('inn | $boy', 'Vera'), isTrue);
      expect(describesPerson('inn | $boy | girl', 'Vera'), isFalse);
    });

    test('someone the scene counts but no part describes is left', () {
      const alice = 'girl, Alice, copper hair, green eyes';
      expect(describesPerson('1girl, 1boy, park | $alice', 'Bob'), isFalse);
      expect(describesPerson('1girl, 1boy, park | $alice', 'Alice'), isTrue);
      expect(describesPerson('1girl, solo, park | $alice', 'Bob'), isTrue);
    });

    test('a prompt in one piece is clear only about one person', () {
      const looks = 'white hair, blue eyes, pale skin';
      expect(describesPerson('1boy, solo, $looks', 'Nick'), isTrue);
      expect(describesPerson('1boy, solo, park', 'Nick'), isFalse);
      expect(describesPerson('1boy, 1girl, $looks', 'Nick'), isFalse);
    });
  });

  test('Naistera does not describe them again either', () async {
    const scene = '1girl, 1boy, park';
    const written = '$scene | girl, Alice, copper hair, green eyes | boy, Bob';
    expect(await _sentToNaistera(written), isNot(contains('red hair')));
    expect(await _sentToNaistera(scene), contains('red hair'));
  });

  group('the note for the model that writes the prompt', () {
    String note(ImageGenSettings settings) =>
        imageAppearanceNote(settings, character: _nick, persona: _vera);

    test('names both people with what the image model reads', () {
      final text = note(_settings());
      expect(text, contains('- Nick Vale: {{white hair}}, blue eyes'));
      expect(text, contains('- Vera: red hair, bob cut'));
      expect(text, isNot(contains('a pale man')));
    });

    test('wins over the card a block sends along', () {
      final text = note(_settings());
      expect(text, contains('the only source'));
      expect(text, contains('override any other rule about copying'));
      expect(text, contains('never shorten the age'));
    });

    test('leaves out who is switched off, and is empty with images off', () {
      final text = note(_settings(char: ImagePersonMode.off));
      expect(text, isNot(contains('white hair')));
      expect(text, contains('red hair'));
      expect(note(_settings(enabled: false)), isEmpty);
    });

    test('goes to a block that writes an image tag, and to no other', () async {
      final image = await _sentByBlock(
        "Draw. <img data-iig-instruction='{}' src=\"[IMG:GEN]\"/>",
      );
      expect('bob cut'.allMatches(image), hasLength(1));
      expect(image, contains('{{white hair}}'));
      expect(await _sentByBlock('Stats'), isNot(contains('bob cut')));
    });
  });
}
