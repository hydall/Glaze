import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/persona.dart';
import 'package:glaze_flutter/core/state/character_provider.dart';
import 'package:glaze_flutter/core/state/persona_resolution.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/chat_state.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_people.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_provider.dart';
import 'package:glaze_flutter/features/image_gen/widgets/image_gen_sheet.dart';
import 'package:glaze_flutter/shared/widgets/glaze_list_item.dart';
import 'package:glaze_flutter/shared/widgets/preset_switcher.dart';
import 'package:glaze_flutter/features/image_gen/widgets/image_person_card.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';

class _Settings extends ImageGenSettingsNotifier {
  _Settings(this.initial);

  final ImageGenSettings initial;

  @override
  Future<ImageGenSettings> build() async => initial;

  @override
  Future<void> save(ImageGenSettings settings) async =>
      state = AsyncData(settings);
}

class _Characters extends CharactersNotifier {
  @override
  Future<List<Character>> build() async => const [
    Character(id: 'c', name: 'Alice', appearance: 'red hair'),
  ];

  @override
  Future<Character?> mutate(
    String id,
    Character Function(Character latest) mutate,
  ) async {
    final next = mutate(state.value!.single);
    state = AsyncData([next]);
    return next;
  }
}

class _Chat extends ChatNotifier {
  _Chat() : super('c');

  @override
  Future<ChatState> build() async => const ChatState();
}

void main() {
  late ProviderContainer container;

  Future<void> pump(
    WidgetTester tester, {
    ImageGenSettings settings = const ImageGenSettings(),
    String? charId = 'c',
    ImageGenApiType apiType = ImageGenApiType.gemini,
  }) async {
    tester.view.physicalSize = const Size(900, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        imageGenSettingsProvider.overrideWith(
          () => _Settings(settings.copyWith(enabled: true, apiType: apiType)),
        ),
        activeApiConfigProvider.overrideWithValue(null),
        charactersProvider.overrideWith(_Characters.new),
        chatProvider('c').overrideWith(_Chat.new),
        effectivePersonaForChatProvider((
          charId: 'c',
          sessionId: null,
        )).overrideWithValue(const Persona(id: 'p', name: 'Bob')),
      ],
    );
    addTearDown(container.dispose);
    await container.read(charactersProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: ImageGenSheet(charId: charId)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  ImageGenSettings saved() => container.read(imageGenSettingsProvider).value!;
  Finder card(String name) => find.widgetWithText(ImagePersonCard, name);
  Finder field(String name) =>
      find.descendant(of: card(name), matching: find.byType(EditableText));

  testWidgets('both people of the chat have a card', (tester) async {
    await pump(tester);
    expect(card('Alice'), findsOneWidget);
    expect(card('Bob'), findsOneWidget);
    expect(find.text('imggen_send_user_avatar'), findsNothing);
  });

  testWidgets('a fourth picture cannot be added', (tester) async {
    final add = find.descendant(
      of: card('Alice'),
      matching: find.byIcon(Icons.add),
    );
    ImageGenSettings having(List<String> pictures) => ImageGenSettings(
      people: [
        ImagePerson(
          id: characterPersonId('c'),
          mode: ImagePersonMode.image,
          avatar: false,
          pictures: pictures,
        ),
      ],
    );
    await pump(tester, settings: having(['a', 'b']));
    if (add.evaluate().isEmpty) {
      await tester.tap(card('Alice'));
      await tester.pumpAndSettle();
    }
    expect(add, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, settings: having(['a', 'b', 'c']));
    if (find.text('imggen_person_max_pictures').evaluate().isEmpty) {
      await tester.tap(card('Alice'));
      await tester.pumpAndSettle();
    }
    expect(find.text('imggen_person_max_pictures'), findsWidgets);
    expect(add, findsNothing);
  });

  testWidgets('a named provider asks for a key, Custom for the rest', (
    tester,
  ) async {
    await pump(
      tester,
      settings: const ImageGenSettings(
        useSameEndpoint: false,
        customEndpoint: 'https://proxy.example/v1',
        customApiKey: 'proxy-key',
      ),
    );
    Finder key(String text) => find.byWidgetPredicate(
      (w) => w is EditableText && w.controller.text == text,
    );
    expect(find.text('settings_protocol'), findsOneWidget);
    expect(find.text('imggen_endpoint'), findsOneWidget);

    // Left in focus: the field must not carry its text to the next service.
    await tester.tap(key('proxy-key'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('settings_provider'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Google AI Studio'));
    await tester.pumpAndSettle();
    expect(find.text('settings_protocol'), findsNothing);
    expect(find.text('imggen_endpoint'), findsNothing);
    expect(key('proxy-key'), findsNothing);
    expect(saved().customApiKey, isEmpty);

    await tester.tap(find.text('settings_provider'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('provider_custom'));
    await tester.pumpAndSettle();
    expect(key('proxy-key'), findsOneWidget);
  });

  testWidgets('presets are created, switched and deleted', (tester) async {
    await pump(
      tester,
      settings: const ImageGenSettings(
        useSameEndpoint: false,
        customEndpoint: 'https://proxy.example/v1',
        customApiKey: 'proxy-key',
      ),
    );
    Finder key(String text) => find.byWidgetPredicate(
      (w) => w is EditableText && w.controller.text == text,
    );
    final pill = find.byType(PresetPill);

    await tester.tap(key('proxy-key'));
    await tester.tap(pill);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_circle_outline_rounded));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, 'Second');
    await tester.tap(find.text('btn_create'));
    await tester.pumpAndSettle();
    expect(saved().presets, hasLength(2));
    expect(saved().customApiKey, isEmpty);
    expect(key('proxy-key'), findsNothing);
    expect(tester.widget<PresetPill>(pill).label, 'Second');

    await tester.tap(pill);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('provider_custom').last);
    await tester.pumpAndSettle();
    expect(key('proxy-key'), findsOneWidget);
    expect(saved().presets.last.name, 'Second');

    await tester.tap(pill);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GlazeListMenuButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('action_delete'));
    await tester.pumpAndSettle();
    expect(saved().presets, hasLength(1));
    expect(find.text('Second'), findsNothing);
  });

  testWidgets('NovelAI asks before pictures are sent', (tester) async {
    await pump(
      tester,
      apiType: ImageGenApiType.novelai,
      settings: ImageGenSettings(
        novelai: const NovelAIImageSettings(model: 'nai-diffusion-4-5-full'),
        people: [
          ImagePerson(id: characterPersonId('c'), mode: ImagePersonMode.image),
        ],
      ),
    );
    await tester.tap(find.text('Alice'));
    await tester.pumpAndSettle();
    final note = find.descendant(
      of: card('Alice'),
      matching: find.text('imggen_nai_send_refs_off_note'),
    );
    expect(note, findsOneWidget);

    await tester.tap(find.text('imggen_nai_send_refs'));
    await tester.pumpAndSettle();
    expect(saved().novelai.sendReferences, isTrue);
    expect(note, findsNothing);
  });

  testWidgets('without a chat the shared pickers stay', (tester) async {
    await pump(tester, charId: null);
    expect(find.byType(ImagePersonCard), findsNothing);
    expect(find.text('imggen_send_user_avatar'), findsOneWidget);
  });

  testWidgets('a persona described for the first time is sent', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Bob'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Bob').first, 'grey coat');
    await tester.pump();
    expect(saved().people, [
      ImagePerson(
        id: personaPersonId('p'),
        mode: ImagePersonMode.text,
        appearance: 'grey coat',
      ),
    ]);
  });

  testWidgets('a description leaves a choice alone', (tester) async {
    await pump(
      tester,
      settings: ImageGenSettings(
        people: [
          ImagePerson(id: personaPersonId('p'), mode: ImagePersonMode.off),
        ],
      ),
    );
    await tester.tap(find.text('Bob'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Bob').first, 'grey coat');
    await tester.pump();
    expect(saved().people.single.mode, ImagePersonMode.off);
  });

  testWidgets('tags are kept apart from the words', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Alice'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Alice').last, '1girl, ginger');
    await tester.pump(const Duration(seconds: 1));
    expect(saved().people.single.tags, '1girl, ginger');
    expect(
      container.read(charactersProvider).value!.single.appearance,
      'red hair',
    );
  });

  testWidgets("the character's appearance goes to the card", (tester) async {
    await pump(tester);
    await tester.tap(find.text('Alice'));
    await tester.pumpAndSettle();
    expect(find.text('red hair'), findsOneWidget);
    await tester.enterText(field('Alice').first, 'black hair');
    await tester.pump(const Duration(seconds: 1));
    expect(
      container.read(charactersProvider).value!.single.appearance,
      'black hair',
    );
    expect(saved().people.single.appearance, isEmpty);
  });

  testWidgets('closing the sheet keeps what was just typed', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Alice'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Alice').first, 'black hair');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(
      container.read(charactersProvider).value!.single.appearance,
      'black hair',
    );
  });
}
