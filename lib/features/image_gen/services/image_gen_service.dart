import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../core/llm/transport/call_attempt_outcome.dart';
import '../../../core/llm/transport/llm_call_event.dart';
import '../../../core/llm/transport/llm_capture_context.dart';
import '../../../core/models/character.dart';
import '../../../core/models/persona.dart';
import '../../../core/services/background_work/background_task.dart';
import '../../../core/services/background_work/background_work.dart';
import '../../../core/services/image_storage_service.dart';
import '../../../core/utils/error_format.dart';
import '../../../core/utils/id_generator.dart';
import '../image_gen_capabilities.dart';
import '../image_gen_models.dart';
import '../image_gen_looks.dart';
import '../image_gen_people.dart';
import '../novelai_prompt.dart';
import 'image_gen_dispatcher.dart';
import 'image_prompt_builder.dart';
import 'image_reference_collector.dart';
import 'novelai_characters.dart';
import 'image_tag_markup.dart';

/// Turns `[IMG:GEN]` tags in a message into generated images.
///
/// Prompt assembly (style block, reference descriptions, critical reference
/// instruction) lives in [image_prompt_builder], reference collection in
/// [ImageReferenceCollector] and the provider calls in [ImageGenDispatcher].
class ImageGenService {
  ImageGenService(this._imageStorage);

  final ImageStorageService _imageStorage;
  final ImageReferenceCollector _references = const ImageReferenceCollector();
  final ImageGenDispatcher _dispatcher = const ImageGenDispatcher();

  Future<String> processMessageImages({
    required String text,
    required ImageGenSettings settings,
    required String llmEndpoint,
    required String llmApiKey,
    required String llmModel,
    Character? character,
    Persona? persona,
    List<String>? recentImageContexts,
    CancelToken? cancelToken,
    void Function(String updatedText)? onUpdate,
    void Function(String error)? onError,
    // The prompts are a block's, so what `ImageTagMarkup.markLooks` left on
    // them can be trusted.
    bool fromBlock = false,
    // Which chat and message the pictures belong to. Each picture gets its
    // own call identity on top of it, so the inspector lists it under the
    // chat with its outcome — without it a failed request left no trace.
    LlmCaptureContext? captureContext,
  }) async {
    if (!settings.enabled) {
      final disabledText = ImageTagMarkup.replaceAllImageGenTagsWithDisabled(
        text,
      );
      if (disabledText != text) onUpdate?.call(disabledText);
      return disabledText;
    }

    final instructions = ImageTagMarkup.extractImageGenInstructions(text);
    if (instructions.isEmpty) return text;

    String currentText = text;
    // A tag is "resolved" once it carries a result or an error token, which
    // takes it out of the pending set the next replacement indexes into.
    final resolved = List<bool>.filled(instructions.length, false);

    // Writes an outcome into the tag its instruction came from. Only that one
    // tag is rewritten: a failure leaves the block in place as a retryable
    // error card instead of dropping it, and the tags of the still-running
    // images stay pending.
    void applyOutcome(int index, _ImageOutcome outcome) {
      var pendingIndex = 0;
      for (var i = 0; i < index; i++) {
        if (!resolved[i]) pendingIndex++;
      }
      final updated = outcome.error == null
          ? ImageTagMarkup.replaceTagWithResult(
              currentText,
              pendingIndex,
              outcome.imagePath!,
            )
          : ImageTagMarkup.replaceTagWithError(
              currentText,
              pendingIndex,
              outcome.error!,
            );
      resolved[index] = true;
      if (updated == currentText) return;
      currentText = updated;
      onUpdate?.call(currentText);
    }

    Future<_ImageOutcome> run(Map<String, dynamic> instruction) => _runOne(
      instruction: instruction,
      settings: settings,
      llmEndpoint: llmEndpoint,
      llmApiKey: llmApiKey,
      llmModel: llmModel,
      character: character,
      persona: persona,
      recentImageContexts: recentImageContexts,
      cancelToken: cancelToken,
      describedPeople: fromBlock
          ? ImageTagMarkup.looksIn(instruction)
          : const {},
      captureContext: _imageCallContext(captureContext),
    );

    if (settings.concurrentGeneration) {
      // Every request is already in flight; awaiting them in order only fixes
      // the order the finished images are written back in.
      final inFlight = instructions.map(run).toList();
      for (var i = 0; i < inFlight.length; i++) {
        final outcome = await inFlight[i];
        if (outcome.cancelled) continue;
        applyOutcome(i, outcome);
        if (outcome.error != null) onError?.call(outcome.error!);
      }
      return currentText;
    }

    for (var i = 0; i < instructions.length; i++) {
      if (cancelToken?.isCancelled == true) break;
      final outcome = await run(instructions[i]);
      if (outcome.cancelled) break;
      applyOutcome(i, outcome);
      if (outcome.error != null) onError?.call(outcome.error!);
    }

    return currentText;
  }

  /// Generates and persists the image for a single instruction.
  ///
  /// Never throws: every failure comes back as [_ImageOutcome.failure] so the
  /// caller can turn it into an error card and keep going.
  Future<_ImageOutcome> _runOne({
    required Map<String, dynamic> instruction,
    required ImageGenSettings settings,
    required String llmEndpoint,
    required String llmApiKey,
    required String llmModel,
    Character? character,
    Persona? persona,
    List<String>? recentImageContexts,
    Set<String> describedPeople = const {},
    CancelToken? cancelToken,
    LlmCaptureContext? captureContext,
  }) async {
    final rawPrompt = instruction['prompt'] as String? ?? '';
    if (rawPrompt.isEmpty) {
      return _ImageOutcome.failure('Image prompt is empty');
    }

    final prompt = rawPrompt.replaceFirst(RegExp(r'^SCENE_PROMPT:\s*'), '');

    final started = DateTime.now();
    try {
      final imageBytes = await generateImage(
        settings: settings,
        prompt: prompt,
        tagStyle: instruction['style'] as String?,
        llmEndpoint: llmEndpoint,
        llmApiKey: llmApiKey,
        llmModel: llmModel,
        character: character,
        persona: persona,
        recentImageContexts: recentImageContexts,
        instructionAspectRatio: instruction['aspect_ratio'] as String?,
        instructionImageSize: instruction['image_size'] as String?,
        describedPeople: describedPeople,
        cancelToken: cancelToken,
        captureContext: captureContext,
      );
      if (imageBytes.isEmpty) {
        _recordOutcome(
          captureContext,
          started,
          error: 'Provider returned no image data',
        );
        if (cancelToken?.isCancelled == true) return _ImageOutcome.cancelled();
        return _ImageOutcome.failure('Provider returned no image data');
      }
      _recordOutcome(
        captureContext,
        started,
        responseText: 'image, ${(imageBytes.length / 1024).ceil()} KB',
      );
      if (cancelToken?.isCancelled == true) return _ImageOutcome.cancelled();

      final savedPath = await _saveGeneratedImage(imageBytes);
      if (cancelToken?.isCancelled == true) return _ImageOutcome.cancelled();
      return _ImageOutcome.success(savedPath);
    } on DioException catch (e) {
      _recordOutcome(captureContext, started, error: e);
      if (CancelToken.isCancel(e)) return _ImageOutcome.cancelled();
      return _ImageOutcome.failure(_formatError(e));
    } catch (e) {
      _recordOutcome(captureContext, started, error: e);
      return _ImageOutcome.failure(_formatErrorString(e.toString()));
    }
  }

  /// A call identity of its own for one picture, under the chat and message
  /// [base] names. The request capture and its outcome are joined by
  /// `callId + attempt`, and an outcome without a call id is dropped.
  static LlmCaptureContext? _imageCallContext(LlmCaptureContext? base) {
    if (base == null) return null;
    final id = 'call:image:${generateId()}';
    return LlmCaptureContext(
      stage: base.stage,
      sessionId: base.sessionId,
      messageId: base.messageId,
      pipelineRunId: base.pipelineRunId ?? id,
      callId: id,
      attempt: 1,
    );
  }

  /// Records how one picture's request ended, so the inspector shows its
  /// status and — on a rejection — the provider's own response body, which
  /// names the field it refused (a 422's validation list never reaches the
  /// error card).
  static void _recordOutcome(
    LlmCaptureContext? context,
    DateTime started, {
    String? responseText,
    Object? error,
  }) {
    if (context == null) return;
    unawaited(
      LlmCallEventCapture.record(
        LlmCallEvent.transport(
          context: context,
          attempt: describeCallAttempt(
            attempt: 1,
            startedAtMs: started.millisecondsSinceEpoch,
            elapsedMs: DateTime.now().difference(started).inMilliseconds,
            error: error,
          ),
          responseText: responseText ?? _errorBody(error),
        ),
      ),
    );
  }

  /// The provider's response body of a failed request, as text.
  static String? _errorBody(Object? error) {
    if (error is! DioException) return null;
    final data = error.response?.data;
    if (data == null) return null;
    if (data is String) return data.isEmpty ? null : data;
    if (data is List<int>) {
      return utf8.decode(data, allowMalformed: true);
    }
    try {
      return jsonEncode(data);
    } catch (_) {
      return data.toString();
    }
  }

  /// Generates a single image for [prompt].
  ///
  /// [tagStyle] is the `style` field of the image tag; the active style from
  /// the style library overrides it, and with "no style" selected it is used
  /// as written.
  Future<Uint8List> generateImage({
    required ImageGenSettings settings,
    required String prompt,
    required String llmEndpoint,
    required String llmApiKey,
    required String llmModel,
    String? tagStyle,
    Character? character,
    Persona? persona,
    List<String>? recentImageContexts,
    List<Map<String, String>> pluginReferences = const [],
    String? instructionAspectRatio,
    String? instructionImageSize,
    // Ids of the people whose saved appearance the prompt was written with.
    Set<String> describedPeople = const {},
    CancelToken? cancelToken,
    LlmCaptureContext? captureContext,
  }) => BackgroundWork.instance.run(
    BackgroundTask.image,
    () => _generateImage(
      settings: settings,
      prompt: prompt,
      llmEndpoint: llmEndpoint,
      llmApiKey: llmApiKey,
      llmModel: llmModel,
      tagStyle: tagStyle,
      character: character,
      persona: persona,
      recentImageContexts: recentImageContexts,
      pluginReferences: pluginReferences,
      instructionAspectRatio: instructionAspectRatio,
      instructionImageSize: instructionImageSize,
      describedPeople: describedPeople,
      cancelToken: cancelToken,
      captureContext: captureContext,
    ),
  );

  Future<Uint8List> _generateImage({
    required ImageGenSettings settings,
    required String prompt,
    required String llmEndpoint,
    required String llmApiKey,
    required String llmModel,
    String? tagStyle,
    Character? character,
    Persona? persona,
    List<String>? recentImageContexts,
    required List<Map<String, String>> pluginReferences,
    String? instructionAspectRatio,
    String? instructionImageSize,
    // Ids of the people whose saved appearance the prompt was written with.
    required Set<String> describedPeople,
    CancelToken? cancelToken,
    LlmCaptureContext? captureContext,
  }) async {
    final collected = await _references.collect(
      settings: settings,
      prompt: prompt,
      character: character,
      persona: persona,
      recentImageContexts: recentImageContexts,
      leadingReferences: pluginReferences,
    );

    final isNaistera = settings.apiType == ImageGenApiType.naistera;

    // NovelAI gets no captions at all: whatever a service that resells it
    // does with them, they can only end up drawn.
    final references = drawsWithNovelAI(settings)
        ? [
            for (final ref in collected) {...ref, 'description': ''},
          ]
        : captionsReferences(settings)
        ? [
            for (final ref in collected)
              if (ref['source'] == 'context')
                ref
              else
                {...ref, 'description': referenceCaption(ref)},
          ]
        : collected;
    final lettering = promptAsksForLettering(prompt);

    var finalPrompt = buildFinalGenerationPrompt(
      prompt: drawsWithNovelAI(settings)
          ? moveTagsBeforeDrawnText(prompt)
          : prompt,
      tagStyle: tagStyle,
      settings: settings,
      // NovelAI parses the whole prompt as tags — the [STYLE: ...] wrapper
      // would reach the sampler verbatim.
      wrapStyle: !drawsWithNovelAI(settings),
    );
    // A model without reference support has no other way to carry a person, so
    // the text is sent even if pictures are asked for.
    final takesImages = providerMaxReferences(settings) > 0;
    final charPerson = character == null
        ? null
        : settings.person(characterPersonId(character.id));
    final userPerson = persona == null
        ? null
        : settings.person(personaPersonId(persona.id));
    final charMode = settings.characterMode(
      character?.id,
      takesImages: takesImages,
    );
    final userMode = settings.personaMode(
      persona?.id,
      takesImages: takesImages,
    );
    // Whoever wrote the prompt may have described them already. A second
    // description would take weight from the scene and argue with it.
    bool described(ImagePerson? person, String? name) =>
        describedPeople.contains(person?.id) ||
        describesPerson(prompt, name ?? '');
    final charDescription = described(charPerson, character?.name)
        ? ''
        : settings.characterLooks(character);
    final userDescription = described(userPerson, persona?.name)
        ? ''
        : settings.personaLooks(persona, charId: character?.id);

    // NovelAI V4 and later take every person apart from the scene. A service
    // that resells it gets the text the same way only when the prompt itself
    // gives people parts: not every one of them reads `|`.
    final separatePeople = settings.apiType == ImageGenApiType.novelai
        ? NovelAIConstants.isV4(
            NovelAIConstants.normalizeModel(settings.novelai.model),
          )
        : drawsWithNovelAI(settings) &&
              splitNovelAICharacters(prompt, max: 1).characters.isNotEmpty;
    // Text also stands in for a picture that is not there. Naistera has its
    // own way to send the descriptions next to the pictures, below.
    final pictured = {for (final ref in references) ref['source']};
    final charAsText =
        charMode == ImagePersonMode.text ||
        charMode == ImagePersonMode.both ||
        (charMode == ImagePersonMode.image &&
            !isNaistera &&
            !pictured.contains('char'));
    final userAsText =
        userMode == ImagePersonMode.text ||
        userMode == ImagePersonMode.both ||
        (userMode == ImagePersonMode.image &&
            (!isNaistera || charAsText) &&
            !pictured.contains('user'));
    final wantsAppearanceText = charAsText || userAsText;
    final sendAppearanceText = wantsAppearanceText && !separatePeople;
    final charAppearanceText = charAsText ? charDescription : '';
    final userAppearanceText = userAsText ? userDescription : '';

    // NovelAI draws whatever follows a `Text:` line, so for it the appearance
    // joins the scene tags instead of closing the prompt.
    // Tags written for any other model of tags join them just the same.
    bool isTags(ImagePerson? person, String sent) =>
        sent.isNotEmpty && sent == person?.tags.trim();
    final plainAppearance =
        providerTakesPlainAppearanceText(settings) ||
        (readsPromptAsTags(settings) &&
            ((charAsText && isTags(charPerson, charDescription)) ||
                (userAsText && isTags(userPerson, userDescription))));
    String withAppearance(String block) => plainAppearance
        ? addNovelAITags(finalPrompt, block)
        : addReferenceNotes(finalPrompt, block, lettering: lettering);
    final scene = finalPrompt;

    if (isNaistera && !sendAppearanceText) {
      final block = buildCharacterDescriptionPromptBlock(
        references: references,
        charDescription: charDescription,
        userDescription: userDescription,
        plain: plainAppearance,
      );
      finalPrompt = withAppearance(block);
    } else if (sendAppearanceText) {
      // Models without reference support — and an explicit "text description"
      // choice on a model that has them — carry the character card's
      // appearance in the prompt instead of as an image.
      finalPrompt = withAppearance(
        buildCharacterDescriptionPromptBlock(
          // Who needs text next to their pictures is settled above.
          references: const [],
          charDescription: charAppearanceText,
          userDescription: userAppearanceText,
          plain: plainAppearance,
        ),
      );
    }
    if (lettering &&
        providerReadsReferenceText(settings) &&
        (references.isNotEmpty || finalPrompt != scene)) {
      finalPrompt = '$referenceNotesNotLettering\n\n$finalPrompt';
    }
    finalPrompt = withReferenceWords(finalPrompt, settings, references);
    // The blocks above label people as {{char}} / {{user}}; an image model
    // has no macro engine, so it gets the names.
    finalPrompt = withParticipantNames(
      finalPrompt,
      charName: character?.name,
      userName: persona?.name,
    );
    if (separatePeople && wantsAppearanceText) {
      String named(String text) => withParticipantNames(
        text,
        charName: character?.name,
        userName: persona?.name,
      );
      finalPrompt = addNovelAIPeople(finalPrompt, [
        (name: character?.name ?? '', appearance: named(charAppearanceText)),
        (name: persona?.name ?? '', appearance: named(userAppearanceText)),
      ]);
    }

    return _dispatcher.generate(
      settings: settings,
      prompt: finalPrompt,
      references: references,
      llmEndpoint: llmEndpoint,
      llmApiKey: llmApiKey,
      instructionAspectRatio: instructionAspectRatio,
      instructionImageSize: instructionImageSize,
      cancelToken: cancelToken,
      captureContext: captureContext,
    );
  }

  /// Delegates to the shared [formatError] — the same helper the chat and the
  /// ext blocks use — so a failed image generation reads like every other
  /// provider failure (localized status line, provider message on its own
  /// line) instead of a Dio dump. The length cap stays: this string is
  /// rendered inline in the message card.
  String _formatError(DioException e) => _formatErrorString(formatError(e));

  String _formatErrorString(String msg) {
    if (msg.length > 200) msg = '${msg.substring(0, 197)}...';
    return msg;
  }

  Future<String> _saveGeneratedImage(Uint8List bytes) async {
    final dir = Directory(p.join(_imageStorage.baseDir, 'generated'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final extension = imageExtensionForBytes(bytes);
    // Concurrent generations can land inside the same microsecond, so the
    // counter — not the clock alone — is what keeps the names unique.
    final name = 'imggen_${DateTime.now().microsecondsSinceEpoch}_$_saveSeq';
    _saveSeq++;
    final path = p.join(dir.path, '$name.$extension');
    await File(path).writeAsBytes(bytes);
    // Stored relative to the Glaze data root, never as the absolute path it
    // was just written to: the root moves under an installed app (a new iOS
    // container UUID, a database carried between desktop build channels) and
    // an absolute path silently stops pointing at a file, while a relative one
    // is re-joined onto the current root by resolveGlazeFilePath.
    return p.url.join('generated', '$name.$extension');
  }

  static int _saveSeq = 0;
}

/// Result of one image request: a saved file, a message for the error card, or
/// a cancellation that leaves the tag pending for the caller to resolve.
class _ImageOutcome {
  const _ImageOutcome._({this.imagePath, this.error, this.cancelled = false});

  factory _ImageOutcome.success(String imagePath) =>
      _ImageOutcome._(imagePath: imagePath);
  factory _ImageOutcome.failure(String error) => _ImageOutcome._(error: error);
  factory _ImageOutcome.cancelled() => const _ImageOutcome._(cancelled: true);

  final String? imagePath;
  final String? error;
  final bool cancelled;
}
