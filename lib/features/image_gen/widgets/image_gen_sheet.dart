import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/api_config.dart';
import '../../../core/models/character.dart';
import '../../../core/models/persona.dart';
import '../../../core/state/character_provider.dart';
import '../../../core/state/persona_resolution.dart';
import '../../../core/utils/error_format.dart';
import '../../../core/utils/platform_paths.dart';
import '../../chat/chat_provider.dart';
import '../../character_gallery/gallery_image_picker.dart';
import '../../settings/api_list_provider.dart';
import '../../settings/widgets/connection_status.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../../../shared/widgets/glaze_error_block.dart';
import '../../../shared/widgets/glaze_spinner.dart';
import '../../../shared/widgets/glaze_switch.dart';
import '../../../shared/widgets/help_tip.dart';
import '../../../shared/widgets/menu_group.dart';
import '../../../shared/widgets/preset_switcher.dart';
import '../../../shared/widgets/sheet_view.dart';
import '../image_gen_capabilities.dart';
import '../image_gen_models.dart';
import '../image_gen_presets.dart';
import '../image_gen_provider.dart';
import '../image_gen_services.dart';
import '../services/image_gen_connection_service.dart';
import '../services/naistera_image_provider.dart';
import '../services/tensor_art_image_provider.dart';
import 'a1111_fields.dart';
import 'comfyui_fields.dart';
import 'comfyui_workflow_sheet.dart';
import 'connection_fields.dart';
import 'image_people_cards.dart';
import 'image_preset_switcher.dart';
import 'model_fields.dart';
import 'novelai_anlas_hero.dart';
import 'novelai_fields.dart';
import 'openrouter_fields.dart';
import 'reference_library_section.dart';
import 'rows.dart' as rows;
import 'style_library_sheet.dart';
import 'tensorart_fields.dart';
import 'xai_fields.dart';
import '../../../shared/widgets/glaze_sheet.dart';

class ImageGenSheet extends ConsumerStatefulWidget {
  const ImageGenSheet({super.key, this.charId});

  final String? charId;

  @override
  ConsumerState<ImageGenSheet> createState() => _ImageGenSheetState();
}

class _ImageGenSheetState extends ConsumerState<ImageGenSheet> {
  late ImageGenSettings _settings;

  /// Whether [_settings] holds the stored settings. Opened from Tools on a cold
  /// start, the sheet mounts before the provider has read them; editing the
  /// defaults it would otherwise show saved them over the real ones and wiped
  /// styles, references and keys.
  bool _loaded = false;
  bool _isFetchingModels = false;
  final ImageGenConnectionService _connectionService =
      ImageGenConnectionService();
  final ScrollController _scrollController = ScrollController();
  int _connectionEpoch = 0;
  ApiConnectionStatus _connectionStatus = ApiConnectionStatus.idle;
  String _connectionError = '';
  String _modelFetchError = '';

  void _update(ImageGenSettings s) {
    if (!_loaded) return;
    final connectionChanged = _hasConnectionChanged(_settings, s);
    _settings = s;
    ref.read(imageGenSettingsProvider.notifier).save(s);
    // Nothing is probed automatically — but a verdict about the old endpoint
    // must not linger once the connection settings change under it.
    if (!s.enabled || connectionChanged) {
      _connectionEpoch++;
      _connectionStatus = ApiConnectionStatus.idle;
      _connectionError = '';
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _connectionService.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _hasConnectionChanged(ImageGenSettings before, ImageGenSettings after) =>
      before.apiType != after.apiType ||
      before.useSameEndpoint != after.useSameEndpoint ||
      before.customEndpoint != after.customEndpoint ||
      before.customApiKey != after.customApiKey ||
      before.geminiGoogleKeyHeader != after.geminiGoogleKeyHeader ||
      before.naisteraApiKey != after.naisteraApiKey ||
      before.xai.apiKey != after.xai.apiKey ||
      before.xai.endpoint != after.xai.endpoint ||
      before.routmyApiKey != after.routmyApiKey ||
      before.routmyMirror != after.routmyMirror ||
      before.openrouter.apiKey != after.openrouter.apiKey ||
      before.openrouter.endpoint != after.openrouter.endpoint ||
      before.electronhub.apiKey != after.electronhub.apiKey ||
      before.electronhub.endpoint != after.electronhub.endpoint ||
      before.a1111.endpoint != after.a1111.endpoint ||
      before.a1111.apiKey != after.a1111.apiKey ||
      before.novelai.endpoint != after.novelai.endpoint ||
      before.novelai.apiKey != after.novelai.apiKey ||
      before.comfyui.endpoint != after.comfyui.endpoint ||
      before.comfyui.apiKey != after.comfyui.apiKey ||
      before.tensorart.accessKey != after.tensorart.accessKey ||
      before.tensorart.endpoint != after.tensorart.endpoint;

  /// Probes the provider. Only ever runs from a tap on the status badge — the
  /// sheet never reaches out on its own.
  Future<void> _checkConnection() async {
    final settings = _settings;
    if (!settings.enabled) return;
    final epoch = ++_connectionEpoch;
    setState(() {
      _connectionStatus = ApiConnectionStatus.connecting;
      _connectionError = '';
    });
    final apiConfig = ref.read(activeApiConfigProvider);
    try {
      await _connectionService.checkConnection(
        settings: settings,
        llmEndpoint: apiConfig?.endpoint ?? '',
        llmApiKey: apiConfig?.apiKey ?? '',
      );
      if (!mounted || epoch != _connectionEpoch) return;
      setState(() => _connectionStatus = ApiConnectionStatus.connected);
    } catch (error) {
      if (!mounted || epoch != _connectionEpoch) return;
      setState(() {
        _connectionStatus = ApiConnectionStatus.failed;
        _connectionError = _describeError(error);
      });
    }
  }

  /// A DioException goes through the shared [formatError] — status line plus
  /// the provider's reason — instead of Dio's multi-paragraph dump.
  static String _describeError(Object error) =>
      formatError(error).replaceFirst('Bad state: ', '');

  void _showOptions<T>({
    required String title,
    required List<T> items,
    required String Function(T) labelBuilder,
    required bool Function(T) isSelected,
    required void Function(T) onSelected,
  }) {
    rows.showImageGenOptions<T>(
      context,
      title: title,
      items: items,
      labelBuilder: labelBuilder,
      isSelected: isSelected,
      onSelected: onSelected,
    );
  }

  String _providerLabel(String provider) =>
      ImageGenProvider.labels[provider] ?? 'provider_custom'.tr();

  void _openProviderSelector() {
    final current = _settings.provider;
    GlazeBottomSheet.show<void>(
      context,
      title: 'settings_provider'.tr(),
      items: [
        for (final provider in ImageGenProvider.all)
          BottomSheetItem(
            label: _providerLabel(provider),
            hint: provider == ImageGenProvider.custom
                ? 'imggen_provider_custom_hint'.tr()
                : null,
            icon: provider == current ? Icons.check : null,
            iconColor: context.cs.primary,
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              _switchService(_settings.withProvider(provider));
            },
          ),
      ],
    );
  }

  void _openProtocolSelector() {
    _showOptions<ImageGenApiType>(
      title: 'settings_protocol'.tr(),
      items: [
        ...ImageGenProvider.customProtocols,
        // Reached only from settings saved with an address of their own for
        // a protocol that is not offered any more.
        if (!ImageGenProvider.customProtocols.contains(_settings.apiType))
          _settings.apiType,
      ],
      labelBuilder: (t) => t.label,
      isSelected: (t) => _settings.apiType == t,
      onSelected: (t) => _switchService(_settings.withCustomProtocol(t)),
    );
  }

  void _openPresets() => showImagePresetSwitcher(
    context,
    ref,
    onChange: (change) {
      if (mounted) _switchService(change(_settings));
    },
  );

  void _switchService(ImageGenSettings next) {
    // An error about the connection being left says nothing about the new one.
    _modelFetchError = '';
    _update(next);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      final stored = ref.watch(imageGenSettingsProvider).value;
      if (stored == null) return _buildLoading();
      // Pinned before the first edit: typing an official address under Custom
      // must not turn it into that provider halfway through.
      _settings = stored
          .copyWith(providerId: stored.provider)
          .withPresets;
      _loaded = true;
    }
    final s = _settings;

    return SheetView(
      // The title gives way to the switch, not the other way round: in a
      // narrow sidebar panel the switch used to be pushed off the edge.
      titleWidget: Row(
        children: [
          Flexible(
            child: Text(
              'section_image_gen'.tr(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          const HelpTip(term: 'image-gen'),
        ],
      ),
      actions: [
        SheetViewAction(
          icon: GlazeSwitch(
            value: s.enabled,
            onChanged: (v) => _update(s.copyWith(enabled: v)),
          ),
          onPressed: () => _update(s.copyWith(enabled: !s.enabled)),
        ),
      ],
      fitContent: false,
      scrollController: _scrollController,
      enableHeaderBlur: false,
      body: s.enabled ? _buildBody(context, s) : _buildDisabledPlaceholder(),
    );
  }

  /// The sheet while the stored settings load: no switch and no fields, so
  /// nothing can be saved before they arrive.
  Widget _buildLoading() {
    return SheetView(
      title: 'section_image_gen'.tr(),
      fitContent: false,
      enableHeaderBlur: false,
      body: const Center(child: GlazeSpinner()),
    );
  }

  /// Shown instead of the settings when generation is off, so the sheet does
  /// not read as broken or empty.
  Widget _buildDisabledPlaceholder() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.image_outlined,
              size: 56,
              color: context.cs.onSurfaceVariant.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              'imggen_disabled_placeholder'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: context.cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, ImageGenSettings s) {
    final (character, persona) = _watchPeople();
    return Builder(
      builder: (context) => SingleChildScrollView(
        controller: _scrollController,
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + 16,
          bottom: MediaQuery.paddingOf(context).bottom + 24,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: ConnectionStatus(
                status: _connectionStatus,
                errorMessage: _connectionError,
                onRetry: _checkConnection,
                child: PresetPill(
                  label: imagePresetLabel(s, s.activePreset),
                  onTap: _openPresets,
                ),
              ),
            ),
            // Right under the provider row, not under the Model group: the
            // refresh button sits far down the list on most providers, and a
            // failure reported below it is easy to miss.
            if (_modelFetchError.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: GlazeErrorBlock(message: _modelFetchError),
              ),
            if (s.apiType == ImageGenApiType.novelai)
              NovelAiAnlasHero(
                settings: s,
                charId: character?.id,
                personaId: persona?.id,
              ),
            // Keyed by preset and service: a field still in focus keeps its text, and
            // would carry one key over to the next.
            MenuGroup(
              key: ValueKey('connection-${s.activePresetId}-${s.serviceId}'),
              header: 'imggen_connection'.tr(),
              items: [
                rows.ImageGenTextFieldItem(
                  label: 'settings_config_name'.tr(),
                  value: s.activePreset.name,
                  hint: 'My OpenAI',
                  onChanged: (v) => _update(s.withPresetName(v)),
                ),
                MenuSelectorItem(
                  label: 'settings_provider'.tr(),
                  currentValue: _providerLabel(s.provider),
                  onTap: _openProviderSelector,
                ),
                if (s.isCustomProvider)
                  MenuSelectorItem(
                    label: 'settings_protocol'.tr(),
                    currentValue: s.apiType.label,
                    onTap: _openProtocolSelector,
                  ),
                ..._buildConnectionFields(s),
              ],
            ),
            MenuGroup(
              key: ValueKey('model-${s.activePresetId}-${s.serviceId}'),
              header: 'Model',
              items: _buildModelFields(s),
            ),
            MenuGroup(
              header: 'imggen_generation'.tr(),
              items: [
                MenuSwitchItem(
                  label: 'imggen_concurrent'.tr(),
                  description: 'imggen_concurrent_desc'.tr(),
                  value: s.concurrentGeneration,
                  onChanged: (v) =>
                      _update(s.copyWith(concurrentGeneration: v)),
                ),
              ],
            ),
            MenuGroup(
              header: 'imggen_styles'.tr(),
              items: [
                MenuSelectorItem(
                  label: 'imggen_style_active'.tr(),
                  currentValue: s.activeStyle?.name ?? 'imggen_style_none'.tr(),
                  onTap: _openStyleLibrary,
                ),
              ],
            ),
            ...buildReferencesGroup(
              context: context,
              settings: s,
              maxReferences: providerMaxReferences(s),
              onUpdate: _update,
              pickImage: _pickReferenceImage,
              charId: character?.id,
              charName: character?.name ?? '',
              people: [
                if (character != null || persona != null)
                  ImagePeopleCards(
                    settings: s,
                    character: character,
                    persona: persona,
                    onUpdate: (change) => _update(change(_settings)),
                    pickImage: _pickReferenceImage,
                  ),
              ],
            ),
            MenuGroup(
              header: 'imggen_tag_hint_title'.tr(),
              description: 'imggen_tag_hint_desc'.tr(),
              items: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: SelectableText(
                    '[IMG:GEN:{"prompt":"...","style":"anime"}]',
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: context.cs.primary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildConnectionFields(ImageGenSettings s) {
    switch (s.apiType) {
      case ImageGenApiType.naistera:
        return buildNaisteraConnectionFields(s, _update);
      case ImageGenApiType.routmy:
        return buildRoutmyConnectionFields(s, context, _update);
      case ImageGenApiType.xai:
        return buildXaiConnectionFields(s, _update);
      case ImageGenApiType.openrouter:
        return buildOpenRouterConnectionFields(s, _update);
      case ImageGenApiType.electronhub:
        return buildElectronHubConnectionFields(s, _update);
      case ImageGenApiType.a1111:
        return buildA1111ConnectionFields(s, _update);
      case ImageGenApiType.novelai:
        return buildNovelAiConnectionFields(s, _update);
      case ImageGenApiType.comfyui:
        return buildComfyUiConnectionFields(s, _update);
      case ImageGenApiType.tensorart:
        return buildTensorArtConnectionFields(s, context, _update);
      case ImageGenApiType.openai:
      case ImageGenApiType.gemini:
        return buildOpenaiConnectionFields(s, _update);
    }
  }

  void _openStyleLibrary() {
    showGlazeSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StyleLibrarySheet(settings: _settings, onUpdate: _update),
    );
  }

  void _openComfyUiWorkflows() {
    showGlazeSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ComfyUiWorkflowSheet(
        settings: _settings.comfyui,
        onUpdate: (comfyui) => _update(_settings.copyWith(comfyui: comfyui)),
      ),
    );
  }

  List<Widget> _buildModelFields(ImageGenSettings s) {
    final showOptions = _showOptionsCallback();
    switch (s.apiType) {
      case ImageGenApiType.naistera:
        return buildNaisteraModelFields(
          s,
          isFetching: _isFetchingModels,
          onFetchModels: _onFetchModels,
          onUpdate: _update,
          showOptions: showOptions,
        );
      case ImageGenApiType.xai:
        return buildXaiModelFields(
          s,
          isFetching: _isFetchingModels,
          onFetchModels: _onFetchModels,
          onUpdate: _update,
          showOptions: showOptions,
        );
      case ImageGenApiType.routmy:
        return buildRoutmyModelFields(
          s,
          isFetching: _isFetchingModels,
          onFetchModels: _onFetchModels,
          onUpdate: _update,
          showOptions: showOptions,
        );
      case ImageGenApiType.openai:
        return buildOpenaiModelFields(
          s,
          chatEndpoint: ref.watch(activeApiConfigProvider)?.endpoint ?? '',
          isFetching: _isFetchingModels,
          onFetchModels: _onFetchModels,
          onUpdate: _update,
          showOptions: showOptions,
        );
      case ImageGenApiType.gemini:
        return buildGeminiModelFields(s, _update, showOptions);
      case ImageGenApiType.openrouter:
        return buildOpenRouterModelFields(
          s,
          isFetching: _isFetchingModels,
          onFetchModels: _onFetchModels,
          onUpdate: _update,
          showOptions: showOptions,
        );
      case ImageGenApiType.electronhub:
        return buildElectronHubModelFields(
          s,
          isFetching: _isFetchingModels,
          onFetchModels: _onFetchModels,
          onUpdate: _update,
          showOptions: showOptions,
        );
      case ImageGenApiType.a1111:
        return buildA1111ModelFields(
          s,
          isFetching: _isFetchingModels,
          onFetchModels: _onFetchModels,
          onUpdate: _update,
          showOptions: showOptions,
        );
      case ImageGenApiType.novelai:
        return buildNovelAiModelFields(
          s,
          isFetching: _isFetchingModels,
          onFetchModels: _onFetchModels,
          onUpdate: _update,
          showOptions: showOptions,
        );
      case ImageGenApiType.comfyui:
        return buildComfyUiModelFields(
          s,
          isFetching: _isFetchingModels,
          onFetchModels: _onFetchModels,
          onManageWorkflows: _openComfyUiWorkflows,
          onUpdate: _update,
          showOptions: showOptions,
        );
      case ImageGenApiType.tensorart:
        return buildTensorArtModelFields(
          s,
          isFetching: _isFetchingModels,
          onFetchModels: _onFetchModels,
          onUpdate: _update,
          showOptions: showOptions,
        );
    }
  }

  ShowOptionsCallback _showOptionsCallback() {
    return <T>({
      required String title,
      required List<T> items,
      required String Function(T) labelBuilder,
      required bool Function(T) isSelected,
      required void Function(T) onSelected,
    }) {
      _showOptions<T>(
        title: title,
        items: items,
        labelBuilder: labelBuilder,
        isSelected: isSelected,
        onSelected: onSelected,
      );
    };
  }

  /// Model discovery differs per provider: OpenAI-style `/v1/models` for the
  /// OpenAI and Gemini paths, filtered listings for OpenRouter and Electron
  /// Hub, and loaded checkpoints for a local AUTOMATIC1111 server.
  Future<List<String>> _fetchModelsForProvider(ApiConfig? apiConfig) {
    switch (_settings.apiType) {
      case ImageGenApiType.openrouter:
        return _connectionService.fetchOpenRouterModels(_settings);
      case ImageGenApiType.electronhub:
        return _connectionService.fetchElectronHubModels(_settings);
      case ImageGenApiType.a1111:
        return _connectionService.fetchA1111Models(_settings);
      case ImageGenApiType.novelai:
        // No model-listing endpoint — the shipped catalog is the catalog.
        return Future.value(
          NovelAIConstants.models.map((model) => model.$1).toList(),
        );
      case ImageGenApiType.comfyui:
        return _connectionService.fetchComfyUiModels(_settings);
      case ImageGenApiType.xai:
        return _connectionService.fetchXaiModels(_settings);
      case ImageGenApiType.naistera:
        return _fetchNaisteraModels();
      case ImageGenApiType.routmy:
        return _fetchRoutmyModels();
      case ImageGenApiType.tensorart:
        return _fetchTensorArtTools();
      case ImageGenApiType.openai:
      case ImageGenApiType.gemini:
        return _connectionService.fetchOpenAiModels(
          settings: _settings,
          llmEndpoint: apiConfig?.endpoint ?? '',
          llmApiKey: apiConfig?.apiKey ?? '',
        );
    }
  }

  /// Loads the Naistera catalog and stores it in the settings, so reference
  /// support and the model labels follow the API instead of the shipped list.
  Future<List<String>> _fetchNaisteraModels() async {
    final catalog = await NaisteraImageProvider().fetchModels(
      apiKey: _settings.naisteraApiKey,
    );
    if (catalog.isEmpty) return const [];
    _update(_settings.copyWith(naisteraModels: catalog));
    return catalog.map((model) => model.id).toList();
  }

  /// Loads the TensorArt tool catalog. The tool definitions decide which
  /// parameter rows are shown and whether references are accepted.
  Future<List<String>> _fetchTensorArtTools() async {
    final catalog = await TensorArtImageProvider().fetchTools(
      accessKey: _settings.tensorart.accessKey,
      endpoint: _settings.tensorart.endpoint,
    );
    if (catalog.isEmpty) return const [];
    _update(
      _settings.copyWith(
        tensorart: _settings.tensorart.copyWith(tools: catalog),
      ),
    );
    return catalog.map((tool) => tool.name).toList();
  }

  /// Loads the rout.my catalog and stores it with the `/images/edits`
  /// capability each entry advertises, so the reference gate follows the API.
  Future<List<String>> _fetchRoutmyModels() async {
    final catalog = await _connectionService.fetchRoutmyModels(_settings);
    if (catalog.isEmpty) return const [];
    _update(_settings.copyWith(routmyModels: catalog));
    return catalog.map((model) => model.id).toList();
  }

  String _modelLabel(String model) =>
      _settings.apiType == ImageGenApiType.tensorart
      ? _settings.tensorart.toolLabel(model)
      : model;

  bool _isSelectedModel(String model) => switch (_settings.apiType) {
    ImageGenApiType.openrouter => _settings.openrouter.model == model,
    ImageGenApiType.xai => _settings.xai.model == model,
    ImageGenApiType.naistera => _settings.naisteraModel == model,
    ImageGenApiType.routmy => _settings.routmyModel == model,
    ImageGenApiType.electronhub => _settings.electronhub.model == model,
    ImageGenApiType.a1111 => _settings.a1111.model == model,
    ImageGenApiType.novelai => _settings.novelai.model == model,
    ImageGenApiType.comfyui => _settings.comfyui.model == model,
    ImageGenApiType.tensorart => _settings.tensorart.toolName == model,
    _ => _settings.customModel == model,
  };

  void _applyModel(String model) {
    switch (_settings.apiType) {
      case ImageGenApiType.openrouter:
        _update(
          _settings.copyWith(
            openrouter: _settings.openrouter.copyWith(model: model),
          ),
        );
      case ImageGenApiType.electronhub:
        _update(
          _settings.copyWith(
            electronhub: _settings.electronhub.copyWith(model: model),
          ),
        );
      case ImageGenApiType.a1111:
        _update(
          _settings.copyWith(a1111: _settings.a1111.copyWith(model: model)),
        );
      case ImageGenApiType.comfyui:
        _update(
          _settings.copyWith(comfyui: _settings.comfyui.copyWith(model: model)),
        );
      case ImageGenApiType.xai:
        _update(_settings.copyWith(xai: _settings.xai.copyWith(model: model)));
      case ImageGenApiType.naistera:
        _update(_settings.copyWith(naisteraModel: model));
      case ImageGenApiType.routmy:
        _update(_settings.copyWith(routmyModel: model));
      case ImageGenApiType.novelai:
        _update(
          _settings.copyWith(novelai: _settings.novelai.copyWith(model: model)),
        );
      case ImageGenApiType.tensorart:
        _update(
          _settings.copyWith(
            tensorart: _settings.tensorart.copyWith(toolName: model),
          ),
        );
      default:
        _update(_settings.copyWith(customModel: model));
    }
  }

  Future<void> _onFetchModels() async {
    setState(() => _isFetchingModels = true);
    final apiConfig = ref.read(activeApiConfigProvider);
    try {
      final models = await _fetchModelsForProvider(apiConfig);
      if (!mounted) return;
      if (models.isEmpty) {
        setState(() => _modelFetchError = 'imggen_no_models'.tr());
        return;
      }
      setState(() => _modelFetchError = '');
      _showOptions<String>(
        title: 'Image models',
        items: models,
        labelBuilder: _modelLabel,
        isSelected: _isSelectedModel,
        onSelected: _applyModel,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _modelFetchError = _describeError(error));
    } finally {
      if (mounted) setState(() => _isFetchingModels = false);
    }
  }

  /// The character and the persona of the chat the sheet was opened in.
  (Character?, Persona?) _watchPeople() {
    final charId = widget.charId;
    if (charId == null) return (null, null);
    final sessionId = ref.watch(
      chatProvider(charId).select((s) => s.value?.session?.id),
    );
    return (
      ref.watch(characterByIdProvider(charId)),
      ref.watch(
        effectivePersonaForChatProvider((charId: charId, sessionId: sessionId)),
      ),
    );
  }

  Future<String?> _pickReferenceImage({bool offerAvatar = false}) async {
    final source = await GlazeBottomSheet.show<String>(
      context,
      title: 'imggen_ref_pick_title'.tr(),
      items: [
        if (offerAvatar)
          BottomSheetItem(
            icon: Icons.account_circle_outlined,
            label: 'imggen_person_avatar'.tr(),
            onTap: () => Navigator.of(
              context,
              rootNavigator: true,
            ).pop(imagePersonAvatarChoice),
          ),
        BottomSheetItem(
          icon: Icons.folder_open,
          label: 'imggen_ref_pick_device'.tr(),
          onTap: () => Navigator.of(context, rootNavigator: true).pop('device'),
        ),
        if (widget.charId != null)
          BottomSheetItem(
            icon: Icons.photo_library_outlined,
            label: 'imggen_ref_pick_gallery'.tr(),
            onTap: () =>
                Navigator.of(context, rootNavigator: true).pop('gallery'),
          ),
      ],
    );
    if (!mounted || source == null) return null;
    if (source == imagePersonAvatarChoice) return source;

    if (source == 'gallery') {
      final entry = await showCharacterGalleryImagePicker(
        context,
        charId: widget.charId!,
      );
      if (entry == null) return null;
      final path = resolveGlazeFilePath(entry.imagePath) ?? entry.imagePath;
      return _fileToDataUrl(File(path), path);
    }

    final result = await FilePicker.pickFiles(
      type: FileType.image,
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final picked = result.files.single;
    final bytes =
        picked.bytes ??
        (picked.path == null ? null : await File(picked.path!).readAsBytes());
    if (bytes == null) return null;
    return 'data:${_imageMime(picked.name)};base64,${base64Encode(bytes)}';
  }

  Future<String?> _fileToDataUrl(File file, String path) async {
    try {
      if (!await file.exists()) return null;
      return 'data:${_imageMime(path)};base64,${base64Encode(await file.readAsBytes())}';
    } catch (_) {
      return null;
    }
  }

  String _imageMime(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/png';
  }
}
