import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/state/lorebook_embedding_provider.dart';
import '../../../core/state/lorebook_provider.dart';
import '../../../shared/widgets/menu_group.dart';
import '../../lorebooks/widgets/lorebook_search_type.dart';

/// How lorebook entries are found by meaning: the search type and how much of
/// the chat each pass reads. The keyword scan and the semantic query have a
/// window of their own each.
///
/// The same global lorebook settings the lorebook list edits, written and
/// persisted the same way, so the two screens can never disagree.
class VectorSearchGroup extends ConsumerStatefulWidget {
  const VectorSearchGroup({super.key});

  @override
  ConsumerState<VectorSearchGroup> createState() => _VectorSearchGroupState();
}

class _VectorSearchGroupState extends ConsumerState<VectorSearchGroup> {
  late final TextEditingController _scanDepthCtrl;
  late final TextEditingController _vectorDepthCtrl;

  @override
  void initState() {
    super.initState();
    final s = ref.read(lorebookSettingsProvider);
    _scanDepthCtrl = TextEditingController(text: '${s.scanDepth}');
    _vectorDepthCtrl = TextEditingController(text: '${s.vectorScanDepth}');
  }

  @override
  void dispose() {
    _scanDepthCtrl.dispose();
    _vectorDepthCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(lorebookSettingsProvider);
    // Without a configured connection a stored vector mode runs as keyword
    // search, so the picker shows that.
    final configured = ref.watch(embeddingConfiguredProvider);
    final searchType = configured ? s.searchType : 'keyword';

    return MenuGroup(
      compact: true,
      header: 'embeddings_lorebook_search'.tr(),
      items: [
        MenuSelectorItem(
          label: 'label_search_type'.tr(),
          // Embeddings can be on while lorebooks still search by keys alone,
          // which is the default — say so instead of describing the mode.
          description: configured && searchType == 'keyword'
              ? 'embeddings_keys_only_hint'.tr()
              : lorebookSearchTypeHint(searchType),
          currentValue: lorebookSearchTypeLabel(searchType),
          onTap: () =>
              showLorebookSearchTypeSheet(context, ref, current: searchType),
        ),
        _NumberField(
          label: 'label_keyword_scan_depth'.tr(),
          description: 'hint_scan_depth_keys'.tr(),
          controller: _scanDepthCtrl,
          max: 100,
          onChanged: (n) =>
              updateLorebookSettings(ref, s.copyWith(scanDepth: n)),
        ),
        _NumberField(
          label: 'label_vector_scan_depth'.tr(),
          description: 'hint_vector_scan_depth'.tr(),
          controller: _vectorDepthCtrl,
          max: 100,
          onChanged: (n) =>
              updateLorebookSettings(ref, s.copyWith(vectorScanDepth: n)),
        ),
      ],
    );
  }
}

/// What the semantic pass keeps of its matches: the similarity threshold and
/// the result cap. Advanced — the defaults suit most models.
class VectorSearchLimitsGroup extends ConsumerStatefulWidget {
  const VectorSearchLimitsGroup({super.key});

  @override
  ConsumerState<VectorSearchLimitsGroup> createState() =>
      _VectorSearchLimitsGroupState();
}

class _VectorSearchLimitsGroupState
    extends ConsumerState<VectorSearchLimitsGroup> {
  late final TextEditingController _topKCtrl = TextEditingController(
    text: '${ref.read(lorebookSettingsProvider).vectorTopK}',
  );

  @override
  void dispose() {
    _topKCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(lorebookSettingsProvider);
    return MenuGroup(
      header: 'embeddings_lorebook_search'.tr(),
      items: [
        MenuRangeItem(
          label: 'label_similarity_threshold'.tr(),
          description: 'hint_similarity_threshold'.tr(),
          value: s.vectorThreshold,
          min: 0,
          max: 1,
          divisions: 100,
          onChanged: (v) => updateLorebookSettings(
            ref,
            s.copyWith(vectorThreshold: double.parse(v.toStringAsFixed(2))),
          ),
        ),
        _NumberField(
          label: 'label_top_k'.tr(),
          description: 'hint_top_k'.tr(),
          controller: _topKCtrl,
          max: 50,
          onChanged: (n) =>
              updateLorebookSettings(ref, s.copyWith(vectorTopK: n)),
        ),
      ],
    );
  }
}

/// A whole number from 1 to [max]; anything else is left unsaved.
class _NumberField extends StatelessWidget {
  final String label;
  final String? description;
  final TextEditingController controller;
  final int max;
  final ValueChanged<int> onChanged;

  const _NumberField({
    required this.label,
    this.description,
    required this.controller,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return MenuFieldItem(
      label: label,
      description: description,
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (v) {
        final n = int.tryParse(v);
        if (n != null && n >= 1 && n <= max) onChanged(n);
      },
    );
  }
}
