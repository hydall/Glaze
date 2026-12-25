import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/llm/agents/agent_engine_settings.dart';
import '../../core/models/agent_definition.dart';
import '../../core/state/agent_providers.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/list_controls.dart';
import '../../shared/widgets/menu_group.dart';
import '../settings/widgets/api_slot_group.dart';
import '../settings/app_settings_provider.dart';
import 'agent_prompt_card.dart';
import 'agent_labels.dart';

/// Edits one agent in place. Every change is saved shortly after it is made;
/// [flush] saves at once (leaving the editor).
class AgentEditorBody extends ConsumerStatefulWidget {
  final AgentDefinition agent;

  const AgentEditorBody({super.key, required this.agent});

  @override
  ConsumerState<AgentEditorBody> createState() => AgentEditorBodyState();
}

class AgentEditorBodyState extends ConsumerState<AgentEditorBody> {
  late AgentDefinition _agent = widget.agent;
  Timer? _saveTimer;
  bool _dirty = false;

  late final _name = TextEditingController(text: _agent.name);
  late final _description = TextEditingController(text: _agent.description);
  late final _contextSize = TextEditingController(
    text: '${_agent.contextSize}',
  );
  late final _temperature = TextEditingController(
    text: _agent.params.temperature?.toString() ?? '',
  );
  late final _maxTokens = TextEditingController(
    text: _agent.params.maxTokens?.toString() ?? '',
  );
  late final _timeout = TextEditingController(
    text: _agent.params.timeoutMs == null
        ? ''
        : '${_agent.params.timeoutMs! ~/ 1000}',
  );
  late final _everyN = TextEditingController(text: '${_agent.cadence.everyN}');
  late final _keywords = TextEditingController(
    text: _agent.cadence.keywords.join(', '),
  );
  late final _scanDepth = TextEditingController(
    text: '${_agent.cadence.scanDepth}',
  );
  late final _depth = TextEditingController(text: '${_agent.injection.depth}');

  // Settings of the post agents' engines.
  late final _rewrite = RewriteAgentSettings.of(_agent);
  late final _bannedWords = TextEditingController(text: _rewrite.bannedWords);
  late final _avoid = TextEditingController(text: _rewrite.avoid);
  late final _prefer = TextEditingController(text: _rewrite.prefer);
  late final _historyMessages = TextEditingController(
    text: _rewrite.historyMessages?.toString() ?? '',
  );
  late final _promotionThreshold = TextEditingController(
    text: CardAgentSettings.of(_agent).promotionThreshold?.toString() ?? '',
  );

  @override
  void dispose() {
    flush();
    for (final controller in [
      _name,
      _description,
      _contextSize,
      _temperature,
      _maxTokens,
      _timeout,
      _everyN,
      _keywords,
      _scanDepth,
      _depth,
      _bannedWords,
      _avoid,
      _prefer,
      _historyMessages,
      _promotionThreshold,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _update(AgentDefinition next) {
    setState(() => _agent = next);
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), flush);
  }

  /// Saves pending edits now.
  void flush() {
    _saveTimer?.cancel();
    if (!_dirty) return;
    _dirty = false;
    unawaited(ref.read(agentLibraryProvider.notifier).save(_agent));
  }

  void _set(String key, Object? value) =>
      _update(withAgentSetting(_agent, key, value));

  static int? _int(String text) => int.tryParse(text.trim());
  static double? _double(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  @override
  Widget build(BuildContext context) {
    final agent = _agent;
    final library = ref.watch(agentLibraryProvider).value ?? const [];
    final others = [
      for (final other in library)
        if (other.id != agent.id) other,
    ];
    return ListView(
      padding: EdgeInsets.only(
        top: MediaQuery.paddingOf(context).top + 8,
        bottom: MediaQuery.paddingOf(context).bottom + 32,
      ),
      children: [
        MenuGroup(
          header: 'agents_section_basics'.tr(),
          items: [
            MenuFieldItem(
              label: 'agents_field_name'.tr(),
              controller: _name,
              onChanged: (v) => _update(_agent.copyWith(name: v)),
            ),
            MenuFieldItem(
              label: 'agents_field_description'.tr(),
              controller: _description,
              maxLines: 3,
              minLines: 1,
              onChanged: (v) => _update(_agent.copyWith(description: v)),
            ),
            MenuSelectorItem(
              label: 'agents_field_phase'.tr(),
              currentValue: agentPhaseLabel(agent.phase),
              description: agentPhaseHint(agent.phase),
              onTap: () => _pickPhase(context),
            ),
            MenuSelectorItem(
              label: 'agents_field_result'.tr(),
              currentValue: agentResultLabel(agent.resultType),
              onTap: () => _pickResult(context),
            ),
          ],
        ),
        AgentPromptCard(
          agent: agent,
          onChanged: _update,
          addBlockAtTop:
              ref.watch(appSettingsProvider).value?.addBlockAtTop ?? false,
        ),
        if (agent.resultType == AgentResultType.contextInjection)
          _injectionGroup(context),
        if (agent.resultType == AgentResultType.textRewrite) _rewriteGroup(),
        if (agent.resultType == AgentResultType.cardUpdateProposal)
          _cardGroup(),
        _connectionGroup(context),
        MenuGroup(
          header: 'agents_section_params'.tr(),
          description: 'agents_param_default'.tr(),
          items: [
            if (agent.phase != AgentPhase.postProcessing)
              _numberField(
                'agents_context_size'.tr(),
                _contextSize,
                (v) => _update(
                  _agent.copyWith(contextSize: (_int(v) ?? 5).clamp(1, 200)),
                ),
              ),
            _numberField(
              'agents_param_temperature'.tr(),
              _temperature,
              (v) => _update(
                _agent.copyWith(
                  params: _agent.params.copyWith(temperature: _double(v)),
                ),
              ),
              decimal: true,
            ),
            _numberField(
              'agents_param_max_tokens'.tr(),
              _maxTokens,
              (v) => _update(
                _agent.copyWith(
                  params: _agent.params.copyWith(maxTokens: _int(v)),
                ),
              ),
            ),
            _numberField('agents_param_timeout'.tr(), _timeout, (v) {
              final seconds = _int(v);
              _update(
                _agent.copyWith(
                  params: _agent.params.copyWith(
                    timeoutMs: seconds == null ? null : seconds * 1000,
                  ),
                ),
              );
            }),
            // Post agents never share a request.
            if (agent.phase != AgentPhase.postProcessing) ...[
              MenuSwitchItem(
                label: 'agents_run_alone'.tr(),
                description: 'agents_run_alone_hint'.tr(),
                value: agent.runAlone,
                onChanged: (v) => _update(_agent.copyWith(runAlone: v)),
              ),
              MenuSwitchItem(
                label: 'agents_param_reasoning'.tr(),
                value: agent.params.requestReasoning ?? false,
                onChanged: (v) => _update(
                  _agent.copyWith(
                    params: _agent.params.copyWith(requestReasoning: v),
                  ),
                ),
              ),
            ],
          ],
        ),
        MenuGroup(
          header: 'agents_section_cadence'.tr(),
          items: [
            _numberField(
              'agents_every_n'.tr(),
              _everyN,
              (v) => _update(
                _agent.copyWith(
                  cadence: _agent.cadence.copyWith(
                    everyN: (_int(v) ?? 1).clamp(1, 1000),
                  ),
                ),
              ),
            ),
            MenuFieldItem(
              label: 'agents_keywords'.tr(),
              placeholder: 'agents_keywords_hint'.tr(),
              controller: _keywords,
              onChanged: (v) => _update(
                _agent.copyWith(
                  cadence: _agent.cadence.copyWith(
                    keywords: [
                      for (final word in v.split(','))
                        if (word.trim().isNotEmpty) word.trim(),
                    ],
                  ),
                ),
              ),
            ),
            if (agent.cadence.keywords.isNotEmpty)
              _numberField(
                'agents_scan_depth'.tr(),
                _scanDepth,
                (v) => _update(
                  _agent.copyWith(
                    cadence: _agent.cadence.copyWith(
                      scanDepth: (_int(v) ?? 3).clamp(1, 200),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (others.isNotEmpty)
          MenuGroup(
            header: 'agents_section_links'.tr(),
            items: [
              MenuSelectorItem(
                label: 'agents_depends_on'.tr(),
                currentValue: _names(agent.dependsOn, library),
                onTap: () => _pickAgents(
                  context,
                  title: 'agents_depends_on'.tr(),
                  candidates: others,
                  selected: agent.dependsOn,
                  onChanged: (ids) => _update(_agent.copyWith(dependsOn: ids)),
                ),
              ),
              if (agent.phase == AgentPhase.preGeneration)
                MenuSelectorItem(
                  label: 'agents_sees'.tr(),
                  currentValue: _names(agent.seesOutputsOf, library),
                  onTap: () => _pickAgents(
                    context,
                    title: 'agents_sees'.tr(),
                    candidates: [
                      for (final other in others)
                        if (other.phase != AgentPhase.postProcessing) other,
                    ],
                    selected: agent.seesOutputsOf,
                    onChanged: (ids) =>
                        _update(_agent.copyWith(seesOutputsOf: ids)),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _numberField(
    String label,
    TextEditingController controller,
    ValueChanged<String> onChanged, {
    bool decimal = false,
  }) => MenuFieldItem(
    label: label,
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: decimal),
    inputFormatters: [
      FilteringTextInputFormatter.allow(
        RegExp(decimal ? r'[0-9.,]' : r'[0-9]'),
      ),
    ],
    onChanged: onChanged,
  );

  String _names(List<String> ids, List<AgentDefinition> library) {
    if (ids.isEmpty) return 'agents_none'.tr();
    return [
      for (final id in ids)
        library.where((a) => a.id == id).firstOrNull?.displayName ?? id,
    ].join(', ');
  }

  Widget _rewriteGroup() => MenuGroup(
    header: 'agents_section_rewrite'.tr(),
    items: [
      MenuFieldItem(
        label: 'post_building_cleaner_banned_words'.tr(),
        description: 'post_building_cleaner_banned_words_desc'.tr(),
        controller: _bannedWords,
        minLines: 1,
        maxLines: 5,
        onChanged: (v) => _set(RewriteAgentSettings.bannedWordsKey, v),
      ),
      MenuFieldItem(
        label: 'post_building_cleaner_avoid_instructions'.tr(),
        description: 'post_building_cleaner_avoid_instructions_desc'.tr(),
        controller: _avoid,
        minLines: 1,
        maxLines: 5,
        onChanged: (v) => _set(RewriteAgentSettings.avoidKey, v),
      ),
      MenuFieldItem(
        label: 'post_building_cleaner_style_instructions'.tr(),
        description: 'post_building_cleaner_style_instructions_desc'.tr(),
        controller: _prefer,
        minLines: 1,
        maxLines: 5,
        onChanged: (v) => _set(RewriteAgentSettings.preferKey, v),
      ),
      _numberField(
        'agents_context_size'.tr(),
        _historyMessages,
        (v) => _set(RewriteAgentSettings.historyMessagesKey, _int(v)),
      ),
    ],
  );

  Widget _cardGroup() => MenuGroup(
    header: 'agents_section_card'.tr(),
    items: [
      MenuSwitchItem(
        label: 'agents_card_lorebook'.tr(),
        description: 'agents_card_lorebook_desc'.tr(),
        value: CardAgentSettings.of(_agent).lorebookEvolution ?? true,
        onChanged: (v) => _set(CardAgentSettings.lorebookEvolutionKey, v),
      ),
      _numberField(
        'agents_card_threshold'.tr(),
        _promotionThreshold,
        (v) => _set(CardAgentSettings.promotionThresholdKey, _int(v)),
      ),
    ],
  );

  Widget _injectionGroup(BuildContext context) {
    final injection = _agent.injection;
    return MenuGroup(
      header: 'agents_section_injection'.tr(),
      description: 'agents_macro_hint'.tr(args: ['{{agent::${_agent.id}}}']),
      items: [
        MenuSelectorItem(
          label: 'agents_section_injection'.tr(),
          currentValue: agentPlacementLabel(injection.placement),
          onTap: () => showGlazePickerSheet(
            context,
            title: 'agents_section_injection'.tr(),
            items: [
              for (final placement in AgentPlacement.all)
                GlazePickerItem(
                  label: agentPlacementLabel(placement),
                  isActive: placement == injection.placement,
                  value: placement,
                ),
            ],
            onSelect: (v) => _update(
              _agent.copyWith(
                injection: _agent.injection.copyWith(placement: v as String),
              ),
            ),
          ),
        ),
        if (injection.placement == AgentPlacement.depth)
          _numberField(
            'agents_depth'.tr(),
            _depth,
            (v) => _update(
              _agent.copyWith(
                injection: _agent.injection.copyWith(
                  depth: (_int(v) ?? 1).clamp(0, 1000),
                ),
              ),
            ),
          ),
        if (injection.placement != AgentPlacement.macroOnly)
          MenuSelectorItem(
            label: 'agents_role'.tr(),
            currentValue: injection.role,
            onTap: () => showGlazePickerSheet(
              context,
              title: 'agents_role'.tr(),
              items: [
                for (final role in const ['system', 'user', 'assistant'])
                  GlazePickerItem(
                    label: role,
                    isActive: role == injection.role,
                    value: role,
                  ),
              ],
              onSelect: (v) => _update(
                _agent.copyWith(
                  injection: _agent.injection.copyWith(role: v as String),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _connectionGroup(BuildContext context) {
    final connection = _agent.connection;
    final helper = connection.mode == AgentConnectionMode.helper;
    return ApiSlotGroup(
      key: ValueKey('agent-connection-${_agent.id}'),
      header: 'agents_section_connection'.tr(),
      description: agentConnectionLabel(connection.mode),
      apiConfigId: helper ? '' : connection.apiConfigId,
      showSlotRows: !helper,
      onApiConfigChanged: (id) => _update(
        _agent.copyWith(
          connection: connection.copyWith(
            mode: id.isEmpty
                ? AgentConnectionMode.chat
                : AgentConnectionMode.config,
            apiConfigId: id,
            model: '',
          ),
        ),
      ),
      modelRows: [
        ApiSlotModelRow(
          value: connection.model,
          description: 'agents_model_hint'.tr(),
          onChanged: (v) => _update(
            _agent.copyWith(connection: connection.copyWith(model: v)),
          ),
        ),
      ],
      leadingItems: [
        MenuSwitchItem(
          label: 'agents_connection_helper'.tr(),
          description: 'agents_helper_desc'.tr(),
          value: helper,
          onChanged: (v) => _update(
            _agent.copyWith(
              connection: connection.copyWith(
                mode: v
                    ? AgentConnectionMode.helper
                    : (connection.apiConfigId.isEmpty
                          ? AgentConnectionMode.chat
                          : AgentConnectionMode.config),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _pickPhase(BuildContext context) {
    showGlazePickerSheet(
      context,
      title: 'agents_field_phase'.tr(),
      items: [
        for (final phase in AgentPhase.all)
          GlazePickerItem(
            label: agentPhaseLabel(phase),
            hint: agentPhaseHint(phase),
            icon: agentPhaseIcon(phase),
            isActive: phase == _agent.phase,
            value: phase,
          ),
      ],
      onSelect: (v) {
        final phase = v as String;
        final allowed = AgentResultType.allowedFor(phase);
        _update(
          _agent.copyWith(
            phase: phase,
            resultType: allowed.contains(_agent.resultType)
                ? _agent.resultType
                : allowed.first,
            seesOutputsOf: phase == AgentPhase.preGeneration
                ? _agent.seesOutputsOf
                : const [],
          ),
        );
      },
    );
  }

  void _pickResult(BuildContext context) {
    final allowed = AgentResultType.allowedFor(_agent.phase);
    showGlazePickerSheet(
      context,
      title: 'agents_field_result'.tr(),
      items: [
        for (final type in allowed)
          GlazePickerItem(
            label: agentResultLabel(type),
            isActive: type == _agent.resultType,
            value: type,
          ),
      ],
      onSelect: (v) => _update(_agent.copyWith(resultType: v as String)),
    );
  }

  void _pickAgents(
    BuildContext context, {
    required String title,
    required List<AgentDefinition> candidates,
    required List<String> selected,
    required ValueChanged<List<String>> onChanged,
  }) {
    final picked = {...selected};
    GlazeBottomSheet.show<void>(
      context,
      title: title,
      child: StatefulBuilder(
        builder: (context, setSheetState) => MenuGroup(
          items: [
            for (final candidate in candidates)
              MenuSwitchItem(
                label: candidate.displayName,
                description: agentPhaseLabel(candidate.phase),
                value: picked.contains(candidate.id),
                onChanged: (v) {
                  setSheetState(() {
                    v ? picked.add(candidate.id) : picked.remove(candidate.id);
                  });
                  onChanged([
                    for (final c in candidates)
                      if (picked.contains(c.id)) c.id,
                  ]);
                },
              ),
          ],
        ),
      ),
    );
  }
}
