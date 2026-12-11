import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/llm/glaze_matcher.dart';
import '../../core/llm/lorebook_embedding_service.dart';
import '../../core/llm/lorebook_embedding_text.dart';
import '../../core/models/lorebook.dart';
import '../../core/state/db_provider.dart';
import '../../core/state/lorebook_auto_index_provider.dart';
import '../../core/state/lorebook_embedding_provider.dart';
import '../../core/state/lorebook_provider.dart';
import '../../core/utils/cast_helpers.dart';
import '../../core/utils/id_generator.dart';
import '../../core/utils/time_helpers.dart';
import '../../shared/shell/desktop/desktop_floating_provider.dart';
import '../../shared/shell/desktop/desktop_layout_provider.dart';
import '../../shared/shell/desktop/sidebar_sheet_provider.dart';
import '../../shared/shell/nav_height_provider.dart';
import '../../shared/theme/app_colors.dart';
import '../../shared/widgets/glass_surface.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_fab.dart';
import '../../shared/widgets/glaze_list_screen.dart';
import '../../shared/widgets/glaze_scaffold.dart';
import '../../shared/widgets/glaze_sheet.dart';
import '../../shared/widgets/glaze_spinner.dart';
import '../../shared/widgets/glaze_text_field.dart';
import '../../shared/widgets/glaze_toast.dart';
import '../../shared/widgets/menu_group.dart';
import '../../shared/widgets/selection_bar.dart';
import '../../shared/widgets/sheet_view.dart';
import 'lorebook_connections_sheet.dart';
import 'lorebook_update_from_file.dart';
import 'lorebook_vector_actions.dart';
import 'widgets/lorebook_book_settings_card.dart';
import 'widgets/lorebook_book_settings_section.dart';
import 'widgets/lorebook_entry_menus.dart';
import 'widgets/lorebook_entry_tile.dart';
import 'widgets/lorebook_option_sheet.dart';
import 'widgets/vector_setup_gate.dart';

enum _View { entries, settings, editEntry }

/// Opens lorebook [lorebookId]'s editor from outside the Lorebooks list: on
/// desktop in a floating window of its own (opening one already open brings it
/// to the front), elsewhere as a sheet.
Future<void> openLorebookEditor(BuildContext context, String lorebookId) async {
  final view = Uri(
    path: 'lorebook-editor',
    queryParameters: {'id': lorebookId},
  ).toString();
  if (floatOnDesktop(context, view)) return;
  await showGlazeSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    builder: (_) => LorebookEditorScreen(lorebookId: lorebookId),
  );
}

/// The header, actions and floating button the editor wants while it is
/// hosted inside another sheet (the Lorebooks list), which draws them.
class LorebookEditorChrome {
  final String? title;
  final Widget? titleWidget;
  final List<SheetViewAction> actions;
  final Widget? headerBottom;
  final Widget? fab;

  /// Laid over the body: the entries' selection bar on a phone.
  final Widget? floating;

  /// A step back inside the editor (an entry back to the entries), while it
  /// has one to take.
  final VoidCallback? innerBack;

  const LorebookEditorChrome({
    this.title,
    this.titleWidget,
    this.actions = const [],
    this.headerBottom,
    this.fab,
    this.floating,
    this.innerBack,
  });
}

class LorebookEditorScreen extends ConsumerStatefulWidget {
  final String lorebookId;

  /// Set when the editor is hosted inside another sheet, the way the Presets
  /// list hosts its editor: the editor then builds only its body and hands
  /// its chrome here, for the host's [SheetView] to draw.
  final ValueChanged<LorebookEditorChrome>? onChrome;

  /// Leaves the hosted editor (its back from the entries list).
  final VoidCallback? onClose;

  const LorebookEditorScreen({
    super.key,
    required this.lorebookId,
    this.onChrome,
    this.onClose,
  });

  @override
  ConsumerState<LorebookEditorScreen> createState() =>
      LorebookEditorScreenState();
}

class LorebookEditorScreenState extends ConsumerState<LorebookEditorScreen> {
  /// The chrome last handed to [LorebookEditorScreen.onChrome], as a
  /// signature of what it depends on, so it is sent once per change.
  String? _publishedChrome;

  bool get _hosted => widget.onChrome != null;

  /// One step back inside the editor. Returns false when there is none left
  /// and the host should close the editor.
  bool handleBack() {
    if (_view == _View.editEntry) {
      _closeEdit();
      return true;
    }
    if (_view == _View.settings) {
      _closeSettings();
      return true;
    }
    if (_selectedIds.isNotEmpty) {
      setState(_selectedIds.clear);
      return true;
    }
    if (_searchOpen) {
      _closeSearch();
      return true;
    }
    _flushSave();
    return false;
  }

  // Persisted lorebook state (local source of truth once loaded).
  String _name = '';
  List<LorebookEntry> _entries = [];
  LorebookSettings? _settings;
  bool _loaded = false;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  /// The magnifier in the header swaps the title for the search field.
  bool _searchOpen = false;

  /// Entry ids picked while multi-selecting. Empty = not selecting.
  final Set<String> _selectedIds = {};

  // Per-entry vector status, shown on the rows. Indexes themselves are
  // built and cleared in the Vectors screen, not here.
  Map<String, String> _embeddingStatuses = {};

  // View navigation.
  _View _view = _View.entries;
  int _editIndex = -1;
  Timer? _saveDebounce;

  // ── Working edit-entry controllers + state ─────────────────────────────────
  TextEditingController? _eKeys,
      _eSecondary,
      _eContent,
      _eComment,
      _eOrder,
      _eScanDepth,
      _eProbability,
      _eSticky,
      _eCooldown,
      _eDelay,
      _eGroup,
      _eGroupWeight,
      _eCharFilter;
  bool _eEnabled = true;
  bool _eConstant = false;
  bool _ePreventRecursion = false;
  bool _eDelayUntilRecursion = false;
  bool _eVectorSearch = false;
  bool _eUseKeywordSearch = true;
  bool _eIgnoreBudget = false;
  bool _eUseGroupScoring = false;
  bool _eCharFilterExclude = false;
  bool? _eCaseSensitive;
  bool? _eMatchWholeWords;
  int _eSelectiveLogic = 4;
  String _ePosition = 'matchGlobal';

  @override
  void deactivate() {
    // A sheet dismissed by a swipe never routes through a back handler, so a
    // debounced edit would be lost to dispose(); flush while ref is valid.
    _flushSave();
    super.deactivate();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _saveDebounce?.cancel();
    _disposeEditControllers();
    super.dispose();
  }

  // ── Load / save ────────────────────────────────────────────────────────────

  Lorebook? _findLorebook(List<Lorebook> list) {
    for (final lb in list) {
      if (lb.id == widget.lorebookId) return lb;
    }
    return null;
  }

  void _loadFrom(Lorebook lb) {
    _loaded = true;
    _name = lb.name;
    _entries = List.from(lb.entries);
    _settings = lb.settings;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadEmbeddingStatuses());
    });
  }

  Future<void> _loadEmbeddingStatuses() async {
    final repo = ref.read(embeddingRepoProvider);
    final records = await repo.getBySource('lorebook_entry', widget.lorebookId);
    final recordsByEntryId = {
      for (final record in records) record.entryId: record,
    };
    final statuses = <String, String>{};
    for (final entry in _entries) {
      if (!isLorebookEntryIndexable(entry, vectorizeAll: _vectorizeAll)) {
        continue;
      }
      final record = recordsByEntryId['${widget.lorebookId}_${entry.id}'];
      // The search only trusts a row whose fingerprint still matches the
      // entry, so a row written before the entry — or the book's embedding
      // target — changed is stale, not indexed. Reporting it as indexed would
      // leave the entry quietly out of every vector pass with nothing in the
      // UI asking for a rebuild.
      final expectedHash = computeHash(
        LorebookEmbeddingService.buildEmbeddingFingerprint(
          entry,
          lorebookEmbeddingText(entry, _settings?.embeddingTarget),
        ),
      );
      if (record == null) {
        statuses[entry.id] = 'none';
      } else if (record.errorJson != null) {
        statuses[entry.id] = 'error';
      } else if (record.textHash == expectedHash &&
          repo.hasUsableVectors(record)) {
        statuses[entry.id] = 'indexed';
      } else {
        statuses[entry.id] = 'none';
      }
    }
    if (mounted) {
      setState(() => _embeddingStatuses = statuses);
    }
  }

  Future<void> _save() async {
    final existing = ref
        .read(lorebooksProvider)
        .value
        ?.where((l) => l.id == widget.lorebookId)
        .firstOrNull;
    final lb = Lorebook(
      id: widget.lorebookId,
      name: _name.trim().isEmpty ? 'new_lorebook'.tr() : _name.trim(),
      enabled: existing?.enabled ?? true,
      activationScope: existing?.activationScope ?? 'global',
      activationTargetId: existing?.activationTargetId,
      entries: _entries,
      settings: _settings,
      updatedAt: currentTimestampSeconds(),
    );
    await ref.read(lorebooksProvider.notifier).updateLorebook(lb);
  }

  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), _save);
  }

  void _flushSave() {
    if (_saveDebounce?.isActive ?? false) {
      _saveDebounce!.cancel();
      _save();
    }
  }

  // ── Entry list ops ───────────────────────────────────────────────────────

  List<LorebookEntry> get _filteredEntries {
    final q = _searchController.text.trim().toLowerCase();
    if (q.isEmpty) return _entries;
    return _entries.where((e) {
      return e.keys.any((k) => k.toLowerCase().contains(q)) ||
          e.content.toLowerCase().contains(q) ||
          e.comment.toLowerCase().contains(q);
    }).toList();
  }

  /// The book's opt-in to embedding every entry, not just the ones that ask
  /// for vector search (SillyTavern's `enabled_for_all`).
  bool get _vectorizeAll => _settings?.vectorizeAllEntries ?? false;

  /// Whether vectors are on for this book: embeddings are set up and the
  /// book's vector search is on (a book with no settings of its own follows
  /// the global search type). The entry menus offer vector items only then.
  bool get _vectorsOn {
    if (!ref.read(embeddingConfiguredProvider)) return false;
    return _settings?.vectorSearchEnabled ??
        ref.read(lorebookSettingsProvider).searchType != 'keyword';
  }

  void _toggleEntry(int index) {
    setState(() {
      _entries[index] = _entries[index].copyWith(
        enabled: !_entries[index].enabled,
      );
    });
    _save();
  }

  void _addEntryMenu() {
    GlazeBottomSheet.show<void>(
      context,
      title: 'btn_add'.tr(),
      items: [
        BottomSheetItem(
          label: 'lorebook_new_entry'.tr(),
          icon: Icons.add,
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            _addEntry();
          },
        ),
        BottomSheetItem(
          label: 'action_copy_from_lorebook'.tr(),
          icon: Icons.content_copy_outlined,
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            _openCopyEntryLorebookPicker();
          },
        ),
      ],
    );
  }

  void _addEntry() {
    final entry = LorebookEntry(id: generateId(), selectiveLogic: 4);
    setState(() => _entries.add(entry));
    _save();
    _openEntry(_entries.length - 1);
  }

  /// Live entries for [lb] — use the in-memory list for the lorebook currently
  /// being edited so unsaved edits are reflected.
  List<LorebookEntry> _entriesOf(Lorebook lb) =>
      lb.id == widget.lorebookId ? _entries : lb.entries;

  /// Step 1 of "Copy from Lorebook": pick which lorebook to copy an entry from.
  void _openCopyEntryLorebookPicker() {
    final lorebooks = ref.read(lorebooksProvider).value ?? const <Lorebook>[];
    if (lorebooks.isEmpty) return;
    GlazeBottomSheet.show<void>(
      context,
      title: 'lorebook_select'.tr(),
      cardItems: [
        for (final lb in lorebooks)
          BottomSheetCardItem(
            label: lb.name.isEmpty ? 'new_lorebook'.tr() : lb.name,
            icon: Icons.menu_book_outlined,
            badge: '${_entriesOf(lb).length}',
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              _openCopyEntryPicker(lb);
            },
          ),
      ],
    );
  }

  /// Step 2 of "Copy from Lorebook": pick which entry from the chosen lorebook.
  void _openCopyEntryPicker(Lorebook lb) {
    final entries = _entriesOf(lb);
    if (entries.isEmpty) {
      GlazeBottomSheet.show<void>(
        context,
        title: lb.name,
        items: [
          BottomSheetItem(
            label: 'no_entries_found'.tr(),
            centered: true,
            onTap: () => Navigator.of(context, rootNavigator: true).pop(),
          ),
        ],
      );
      return;
    }
    GlazeBottomSheet.show<void>(
      context,
      title: '${lb.name} — ${'label_entries'.tr()}',
      items: [
        for (final entry in entries)
          BottomSheetItem(
            icon: entry.vectorSearch && ref.read(vectorSearchAvailableProvider)
                ? Icons.hub_outlined
                : Icons.article_outlined,
            label: _entryLabel(entry),
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              _copyEntryFromLorebook(entry);
            },
          ),
      ],
    );
  }

  String _entryLabel(LorebookEntry e) {
    if (e.comment.isNotEmpty) return e.comment;
    if (e.keys.isNotEmpty) return e.keys.join(', ');
    return 'unnamed_entry'.tr();
  }

  void _copyEntryFromLorebook(LorebookEntry source) {
    // Deep-clone with a fresh id and a " (copy)" suffix on the comment, so the
    // copy is independent of its origin (incl. across lorebooks).
    final clone = source.copyWith(
      id: generateId(),
      comment: source.comment.isEmpty
          ? '${_entryLabel(source)} (copy)'
          : '${source.comment} (copy)',
    );
    setState(() => _entries.add(clone));
    _save();
    _openEntry(_entries.length - 1);
  }

  // ── Search, settings level, selection ──────────────────────────────────────

  void _openSearch() {
    setState(() => _searchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _closeSearch() {
    _searchController.clear();
    setState(() => _searchOpen = false);
  }

  void _openSettings() => setState(() {
    _selectedIds.clear();
    _view = _View.settings;
  });

  void _closeSettings() => setState(() => _view = _View.entries);

  void _toggleSelected(String id) => setState(() {
    if (!_selectedIds.remove(id)) _selectedIds.add(id);
  });

  /// Runs a bulk action on [ids] and leaves the selection.
  void _finishSelection() {
    if (_selectedIds.isNotEmpty) setState(_selectedIds.clear);
  }

  void _setEntriesEnabled(Set<String> ids, bool enabled) {
    setState(() {
      for (var i = 0; i < _entries.length; i++) {
        if (ids.contains(_entries[i].id)) {
          _entries[i] = _entries[i].copyWith(enabled: enabled);
        }
      }
    });
    _finishSelection();
    unawaited(_save());
  }

  /// Switching vector search on first checks the embedding connection;
  /// constant entries keep it off.
  Future<void> _setEntriesVectorSearch(Set<String> ids, bool on) async {
    if (on && !await ensureVectorsReady(context, ref)) return;
    if (!mounted) return;
    setState(() {
      for (var i = 0; i < _entries.length; i++) {
        final e = _entries[i];
        if (ids.contains(e.id) && !e.constant) {
          _entries[i] = e.copyWith(vectorSearch: on);
        }
      }
    });
    _finishSelection();
    await _save();
    if (!mounted) return;
    unawaited(_loadEmbeddingStatuses());
    GlazeToast.show(
      context,
      on ? 'action_enable_vector_all'.tr() : 'action_disable_vector_all'.tr(),
    );
  }

  /// Indexes [ids] now. One entry is re-embedded even when its index is
  /// current — that is what asking for it means; a batch skips those.
  Future<void> _indexEntries(Set<String> ids) async {
    _flushSave();
    final entries = _entries.where((e) => ids.contains(e.id)).toList();
    _finishSelection();
    final ran = await indexLorebookVectors(
      context,
      ref,
      lorebookId: widget.lorebookId,
      entries: entries,
      settings: _settings,
      force: entries.length == 1,
    );
    if (ran && mounted) unawaited(_loadEmbeddingStatuses());
  }

  Future<void> _deleteEntryIndexes(Set<String> ids) async {
    _finishSelection();
    await deleteLorebookEntryIndexes(
      ref,
      lorebookId: widget.lorebookId,
      entryIds: ids,
    );
    if (mounted) unawaited(_loadEmbeddingStatuses());
  }

  /// Hands the picked entries' matching back to the book's settings.
  void _entriesMatchGlobal(Set<String> ids) {
    setState(() {
      for (var i = 0; i < _entries.length; i++) {
        if (ids.contains(_entries[i].id)) {
          _entries[i] = _entries[i].copyWith(
            caseSensitive: null,
            matchWholeWords: null,
            position: 'matchGlobal',
          );
        }
      }
    });
    _finishSelection();
    unawaited(_save());
    GlazeToast.show(context, 'action_reset'.tr());
  }

  void _deleteEntries(Set<String> ids) {
    setState(() {
      _entries.removeWhere((e) => ids.contains(e.id));
      _selectedIds.removeAll(ids);
    });
    unawaited(_save());
    final repo = ref.read(embeddingRepoProvider);
    for (final id in ids) {
      unawaited(repo.deleteByEntryId('${widget.lorebookId}_$id'));
    }
  }

  void _confirmDeleteSelected() {
    final ids = Set<String>.of(_selectedIds);
    if (ids.isEmpty) return;
    GlazeBottomSheet.show<void>(
      context,
      title: 'action_delete'.tr(),
      bigInfo: BottomSheetBigInfo(
        icon: Icons.delete_outline,
        description: 'lorebook_entries_delete_confirm'.tr(
          args: ['${ids.length}'],
        ),
      ),
      items: [
        BottomSheetItem(
          label: 'btn_delete'.tr(),
          isDestructive: true,
          centered: true,
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            _deleteEntries(ids);
          },
        ),
        BottomSheetItem(
          label: 'btn_cancel'.tr(),
          centered: true,
          onTap: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
      ],
    );
  }

  LorebookEntryMenuActions _actionsFor(
    Set<String> ids, {
    VoidCallback? onEdit,
    VoidCallback? onDelete,
  }) {
    return LorebookEntryMenuActions(
      onEdit: onEdit,
      onSetEnabled: (v) => _setEntriesEnabled(ids, v),
      onSetVectorSearch: (v) => unawaited(_setEntriesVectorSearch(ids, v)),
      onIndex: () => unawaited(_indexEntries(ids)),
      onDeleteIndex: () => unawaited(_deleteEntryIndexes(ids)),
      onMatchGlobal: () => _entriesMatchGlobal(ids),
      onDelete: onDelete ?? () => _deleteEntries(ids),
    );
  }

  void _entryMenu(int index) {
    final entry = _entries[index];
    final status = _embeddingStatuses[entry.id];
    showLorebookEntryMenu(
      context,
      entry: entry,
      vectors: _vectorsOn,
      indexable: isLorebookEntryIndexable(entry, vectorizeAll: _vectorizeAll),
      indexed: status == 'indexed' || status == 'error',
      actions: _actionsFor({entry.id}, onEdit: () => _openEntry(index)),
    );
  }

  void _selectionMenu() {
    showLorebookEntriesSelectionMenu(
      context,
      count: _selectedIds.length,
      vectors: _vectorsOn,
      actions: _actionsFor(
        Set<String>.of(_selectedIds),
        onDelete: _confirmDeleteSelected,
      ),
    );
  }

  // ── Edit-entry working copy ────────────────────────────────────────────────

  void _disposeEditControllers() {
    for (final c in [
      _eKeys,
      _eSecondary,
      _eContent,
      _eComment,
      _eOrder,
      _eScanDepth,
      _eProbability,
      _eSticky,
      _eCooldown,
      _eDelay,
      _eGroup,
      _eGroupWeight,
      _eCharFilter,
    ]) {
      c?.dispose();
    }
    _eKeys = _eSecondary = _eContent = _eComment = _eOrder = _eScanDepth =
        _eProbability = _eSticky = _eCooldown = _eDelay = _eGroup =
            _eGroupWeight = _eCharFilter = null;
  }

  void _openEntry(int index) {
    final e = _entries[index];
    _disposeEditControllers();
    _eKeys = TextEditingController(text: e.keys.join(', '));
    _eSecondary = TextEditingController(text: e.secondaryKeys.join(', '));
    _eContent = TextEditingController(text: e.content);
    _eComment = TextEditingController(text: e.comment);
    _eOrder = TextEditingController(text: e.order.toString());
    _eScanDepth = TextEditingController(text: e.scanDepth?.toString() ?? '');
    _eProbability = TextEditingController(text: e.probability.toString());
    _eSticky = TextEditingController(text: e.sticky.toString());
    _eCooldown = TextEditingController(text: e.cooldown.toString());
    _eDelay = TextEditingController(text: e.delay.toString());
    _eGroup = TextEditingController(text: e.group);
    _eGroupWeight = TextEditingController(text: e.groupProminence.toString());
    _eCharFilter = TextEditingController(
      text: e.characterFilter?.names.join(', ') ?? '',
    );
    _eEnabled = e.enabled;
    _eConstant = e.constant;
    _ePreventRecursion = e.preventRecursion;
    _eDelayUntilRecursion = e.delayUntilRecursion;
    _eVectorSearch = e.vectorSearch;
    _eUseKeywordSearch = e.useKeywordSearch;
    _eIgnoreBudget = e.ignoreBudget;
    _eUseGroupScoring = e.useGroupScoring;
    _eCharFilterExclude = e.characterFilter?.isExclude ?? false;
    _eCaseSensitive = e.caseSensitive;
    _eMatchWholeWords = e.matchWholeWords;
    _eSelectiveLogic = e.selectiveLogic;
    _ePosition = e.position;
    setState(() {
      _editIndex = index;
      _view = _View.editEntry;
    });
  }

  void _closeEdit() {
    _flushSave();
    setState(() {
      _view = _View.entries;
      _editIndex = -1;
    });
    unawaited(_loadEmbeddingStatuses());
  }

  LorebookEntry _buildEditEntry() {
    final base = _entries[_editIndex];
    final names = _parseList(_eCharFilter!.text);
    return base.copyWith(
      keys: splitLorebookKeys(_eKeys!.text),
      secondaryKeys: splitLorebookKeys(_eSecondary!.text),
      content: _eContent!.text,
      comment: _eComment!.text.trim(),
      order: int.tryParse(_eOrder!.text) ?? 100,
      scanDepth: _eScanDepth!.text.trim().isEmpty
          ? null
          : int.tryParse(_eScanDepth!.text),
      probability: int.tryParse(_eProbability!.text) ?? 100,
      sticky: int.tryParse(_eSticky!.text) ?? 0,
      cooldown: int.tryParse(_eCooldown!.text) ?? 0,
      delay: int.tryParse(_eDelay!.text) ?? 0,
      group: _eGroup!.text.trim(),
      groupProminence: int.tryParse(_eGroupWeight!.text) ?? 100,
      enabled: _eEnabled,
      constant: _eConstant,
      preventRecursion: _ePreventRecursion,
      delayUntilRecursion: _eDelayUntilRecursion,
      vectorSearch: _eVectorSearch,
      useKeywordSearch: _eUseKeywordSearch,
      ignoreBudget: _eIgnoreBudget,
      useGroupScoring: _eUseGroupScoring,
      caseSensitive: _eCaseSensitive,
      matchWholeWords: _eMatchWholeWords,
      selectiveLogic: _eSelectiveLogic,
      position: _ePosition,
      characterFilter: names.isEmpty
          ? null
          : LorebookCharacterFilter(
              names: names,
              isExclude: _eCharFilterExclude,
            ),
    );
  }

  /// Commit the working entry into [_entries]. [immediate] saves now (used for
  /// toggles/selectors); otherwise the save is debounced (used for typing).
  void _commitEdit({bool immediate = false}) {
    setState(() => _entries[_editIndex] = _buildEditEntry());
    if (immediate) {
      _saveDebounce?.cancel();
      _save();
    } else {
      _scheduleSave();
    }
  }

  List<String> _parseList(String text) =>
      text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  void _onConstantChanged(bool v) {
    setState(() {
      _eConstant = v;
      if (v) {
        // Constant entries cannot use vector search (Vue handleConstantToggle).
        _eVectorSearch = false;
        ref
            .read(embeddingRepoProvider)
            .deleteByEntryId('${widget.lorebookId}_${_entries[_editIndex].id}');
      }
    });
    _commitEdit(immediate: true);
  }

  /// Switching the entry's vector search on first checks the embedding
  /// connection; switching it off never needs to.
  Future<void> _setEntryVectorSearch(bool value) async {
    final index = _editIndex;
    if (value && !await ensureVectorsReady(context, ref)) return;
    if (!mounted || _editIndex != index) return;
    setState(() => _eVectorSearch = value);
    _commitEdit(immediate: true);
  }

  void _renameLorebook() {
    GlazeBottomSheet.show<void>(
      context,
      title: 'lorebook_rename'.tr(),
      input: BottomSheetInput(
        placeholder: 'placeholder_name'.tr(),
        value: _name,
        confirmLabel: 'btn_save'.tr(),
        onConfirm: (name) {
          Navigator.of(context, rootNavigator: true).pop();
          setState(() => _name = name.trim());
          _save();
        },
      ),
    );
  }

  /// Applies an edit from the inline settings block. [settings] null drops
  /// the book's overrides and goes back to the global settings.
  void _onSettingsChanged(LorebookSettings? settings) {
    final before = _settings;
    setState(() => _settings = settings);
    _saveDebounce?.cancel();
    unawaited(_save());
    // The embedding target and the vectorize-all switch decide which entries
    // are indexed and what text was hashed for them, so the per-entry status
    // the screen is showing is about the old settings until this re-runs.
    if (before?.embeddingTarget != settings?.embeddingTarget ||
        before?.vectorizeAllEntries != settings?.vectorizeAllEntries) {
      unawaited(_loadEmbeddingStatuses());
    }
  }

  Future<void> _updateFromFile() async {
    _flushSave();
    final existing = ref
        .read(lorebooksProvider)
        .value
        ?.where((l) => l.id == widget.lorebookId)
        .firstOrNull;
    final trimmedName = _name.trim();
    final effectiveName = trimmedName.isEmpty
        ? 'new_lorebook'.tr()
        : trimmedName;
    final entriesSnapshot = List<LorebookEntry>.of(_entries);
    final current = existing != null
        ? existing.copyWith(
            name: effectiveName,
            entries: entriesSnapshot,
            settings: _settings,
          )
        : Lorebook(
            id: widget.lorebookId,
            name: effectiveName,
            entries: entriesSnapshot,
            settings: _settings,
            updatedAt: currentTimestampSeconds(),
          );
    final updated = await updateLorebookFromFile(context, ref, current);
    if (updated == null || !mounted) return;
    setState(() {
      _name = updated.name;
      _entries = List<LorebookEntry>.from(updated.entries);
      _settings = updated.settings;
    });
    unawaited(_loadEmbeddingStatuses());
  }

  void _showTestDialog() {
    GlazeBottomSheet.show<void>(
      context,
      title: 'btn_test_connection'.tr(),
      child: _MatchPreview(match: _matchEntries),
      items: [
        BottomSheetItem(
          label: 'btn_close'.tr(),
          centered: true,
          onTap: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
      ],
    );
  }

  List<LorebookEntry> _matchEntries(String text) {
    if (text.trim().isEmpty) return [];
    final lower = text.toLowerCase();
    return _entries.where((e) {
      if (!e.enabled) return false;
      for (final key in [...e.keys, ...e.secondaryKeys]) {
        if (key.isEmpty) continue;
        final caseSensitive =
            e.caseSensitive ?? _settings?.caseSensitive ?? false;
        if (caseSensitive) {
          if (text.contains(key)) return true;
        } else {
          if (lower.contains(key.toLowerCase())) return true;
        }
      }
      return false;
    }).toList();
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      final list = ref.watch(lorebooksProvider).value;
      if (list == null) {
        if (_hosted) return const Center(child: GlazeSpinner());
        return const Scaffold(body: Center(child: GlazeSpinner()));
      }
      final lb = _findLorebook(list);
      if (lb == null) {
        if (_hosted) {
          return Center(child: Text('no_lorebooks'.tr()));
        }
        return GlazeScaffold(
          title: 'no_results'.tr(),
          body: Center(child: Text('no_lorebooks'.tr())),
        );
      }
      _loadFrom(lb);
    }

    final isEntries = _view == _View.entries;

    // A background pass over this book just finished; the per-entry statuses
    // on screen predate it.
    ref.listen(lorebookAutoIndexerProvider, (prev, next) {
      if ((prev?.contains(widget.lorebookId) ?? false) &&
          !next.contains(widget.lorebookId)) {
        unawaited(_loadEmbeddingStatuses());
      }
    });

    final isSettings = _view == _View.settings;
    final selecting = isEntries && _selectedIds.isNotEmpty;
    final desktop = isDesktopLayout(context);

    final String? title;
    final Widget? titleWidget;
    if (_view == _View.editEntry) {
      title = _entries[_editIndex].comment.isNotEmpty
          ? _entries[_editIndex].comment
          : 'unnamed_entry'.tr();
      titleWidget = null;
    } else if (isSettings) {
      title = 'title_lorebook_settings'.tr();
      titleWidget = null;
    } else {
      title = null;
      titleWidget = _searchOpen ? _searchField() : _entriesTitle();
    }

    final List<SheetViewAction> actions;
    if (isEntries) {
      actions = [
        SheetViewAction(
          icon: Icon(
            _searchOpen ? Icons.close_rounded : Icons.search,
            size: 20,
          ),
          tooltip:
              (_searchOpen ? 'btn_close' : 'lorebook_search_entries_tooltip')
                  .tr(),
          onPressed: _searchOpen ? _closeSearch : _openSearch,
        ),
      ];
    } else if (isSettings) {
      actions = const [];
    } else {
      actions = [
        SheetViewAction(
          icon: Icon(_eEnabled ? Icons.toggle_on : Icons.toggle_off, size: 28),
          color: _eEnabled ? context.cs.primary : context.cs.onSurfaceVariant,
          tooltip: 'label_enabled'.tr(),
          onPressed: () {
            setState(() => _eEnabled = !_eEnabled);
            _commitEdit(immediate: true);
          },
        ),
      ];
    }

    final selectionBar = selecting
        ? GlazeSelectionBar(
            compact: desktop,
            count: _selectedIds.length,
            onCancel: () => setState(_selectedIds.clear),
            onMore: _selectionMenu,
            onSelectAll: _toggleSelectAll,
            allSelected: _allFilteredSelected,
            onDelete: _confirmDeleteSelected,
          )
        : null;
    // On desktop the bar takes the header's bottom row; on a phone it floats
    // where the add button was.
    final headerBottom = desktop ? selectionBar : null;
    Widget? floating;
    if (selectionBar != null && !desktop) {
      final navHeight = ref.watch(navHeightProvider);
      final inset = MediaQuery.paddingOf(context).bottom;
      floating = Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            (navHeight > inset ? navHeight : inset) + 16,
          ),
          child: selectionBar,
        ),
      );
    }
    final fab = isEntries && !selecting
        ? GlazeFab(
            label: 'lorebook_new_entry'.tr(),
            tooltip: 'lorebook_new_entry'.tr(),
            onTap: _addEntryMenu,
          )
        : null;
    final body = switch (_view) {
      _View.entries => _entriesBody(),
      _View.settings => _settingsBody(),
      _View.editEntry => _editBody(),
    };
    final innerBack = switch (_view) {
      _View.entries => null,
      _View.settings => _closeSettings,
      _View.editEntry => _closeEdit,
    };

    if (_hosted) {
      _publishChrome(
        LorebookEditorChrome(
          title: title,
          titleWidget: titleWidget,
          actions: actions,
          headerBottom: headerBottom,
          fab: fab,
          floating: floating,
          innerBack: innerBack,
        ),
        '$_view|$_editIndex|$_name|$title|$_eEnabled|$_searchOpen|'
        '${_selectedIds.length}|$_allFilteredSelected|$desktop',
      );
      return body;
    }

    return SheetView(
      showRouteBackground: false,
      shellBranchIndex: 2,
      showBack: true,
      onBack: () {
        if (!handleBack()) closeSheet(context);
      },
      // In a desktop window its title bar steps back inside the editor.
      innerBack: innerBack,
      title: title,
      titleWidget: titleWidget,
      headerBottom: headerBottom,
      actions: actions,
      floating: floating,
      floatingActionButton: fab,
      body: body,
    );
  }

  bool get _allFilteredSelected {
    final filtered = _filteredEntries;
    return filtered.isNotEmpty &&
        filtered.every((e) => _selectedIds.contains(e.id));
  }

  void _toggleSelectAll() {
    final all = _allFilteredSelected;
    setState(() {
      if (all) {
        _selectedIds.clear();
      } else {
        _selectedIds.addAll(_filteredEntries.map((e) => e.id));
      }
    });
  }

  /// Hands [chrome] to the host after this frame when what it shows changed
  /// ([signature]); the host rebuilds with it, and this build then finds the
  /// same signature and sends nothing.
  void _publishChrome(LorebookEditorChrome chrome, String signature) {
    if (_publishedChrome == signature) return;
    _publishedChrome = signature;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onChrome?.call(chrome);
    });
  }

  Widget _entriesTitle() {
    return Row(
      children: [
        Flexible(
          child: Text(
            _name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: context.cs.onSurface,
            ),
          ),
        ),
      ],
    );
  }

  /// The header's search field, in the title's place while search is open.
  Widget _searchField() {
    return TextField(
      controller: _searchController,
      focusNode: _searchFocus,
      textInputAction: TextInputAction.search,
      cursorColor: context.cs.primary,
      style: TextStyle(color: context.cs.onSurface, fontSize: 16),
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        hintText: 'placeholder_search_lore'.tr(),
        hintStyle: TextStyle(color: context.cs.onSurfaceVariant, fontSize: 16),
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  // ── Settings body ──────────────────────────────────────────────────────────

  /// The book's settings level: its own actions (once behind the header's ⋮),
  /// then the settings that were folded above the entries.
  Widget _settingsBody() {
    return Builder(
      builder: (context) => ListView(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + 16,
          bottom: MediaQuery.paddingOf(context).bottom + 40,
        ),
        children: [
          LorebookBookSettingsView(
            settings: _settings,
            onChanged: _onSettingsChanged,
            actions: [
              MenuItem(
                icon: Icons.drive_file_rename_outline,
                label: 'lorebook_rename'.tr(),
                onTap: _renameLorebook,
              ),
              MenuItem(
                icon: Icons.link,
                label: 'header_connections'.tr(),
                onTap: () =>
                    showLorebookConnections(context, widget.lorebookId),
              ),
              MenuItem(
                icon: Icons.science_outlined,
                label: 'btn_test_connection'.tr(),
                onTap: _showTestDialog,
              ),
              MenuItem(
                icon: Icons.upload_file_rounded,
                label: 'action_update_from_file'.tr(),
                onTap: () => unawaited(_updateFromFile()),
              ),
            ],
            vectorActions: [
              MenuItem(
                icon: Icons.sync_rounded,
                label: 'lorebook_action_index'.tr(),
                onTap: () =>
                    unawaited(_indexEntries({for (final e in _entries) e.id})),
              ),
              MenuItem(
                icon: Icons.layers_clear_outlined,
                label: 'action_delete_indexes'.tr(),
                onTap: () => confirmDeleteLorebookIndexes(
                  context,
                  ref,
                  lorebookIds: [widget.lorebookId],
                  onDone: () {
                    if (mounted) unawaited(_loadEmbeddingStatuses());
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Entries body ───────────────────────────────────────────────────────────

  Widget _entriesBody() {
    final filtered = _filteredEntries;
    // The vector actions stay on screen without embeddings and lead to their
    // setup; only the status badges wait for a connection.
    final configured = ref.watch(embeddingConfiguredProvider);
    final selecting = _selectedIds.isNotEmpty;
    return Builder(
      builder: (context) => ListView(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 100).add(
          EdgeInsets.only(
            top: MediaQuery.paddingOf(context).top + 16,
            bottom: MediaQuery.paddingOf(context).bottom,
          ),
        ),
        children: [
          if (!_searchOpen)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: LorebookBookSettingsCard(
                settings: _settings,
                onTap: selecting ? null : _openSettings,
              ),
            ),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 48, 16, 16),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.article_outlined,
                      size: 48,
                      color: context.cs.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'no_entries_found'.tr(),
                      style: TextStyle(color: context.cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  for (final entry in filtered)
                    _EntryRow(
                      entry: entry,
                      status: _embeddingStatuses[entry.id],
                      showVectorBadges: configured,
                      vectorizeAll: _vectorizeAll,
                      selecting: selecting,
                      selected: _selectedIds.contains(entry.id),
                      onTap: selecting
                          ? () => _toggleSelected(entry.id)
                          : () => _openEntry(_entries.indexOf(entry)),
                      onLongPress: selecting
                          ? null
                          : () => _toggleSelected(entry.id),
                      onToggle: () => _toggleEntry(_entries.indexOf(entry)),
                      onMore: () => _entryMenu(_entries.indexOf(entry)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ── Edit-entry body ────────────────────────────────────────────────────────

  Widget _editBody() {
    final configured = ref.watch(embeddingConfiguredProvider);
    return Builder(
      builder: (context) => ListView(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + 16,
          bottom: MediaQuery.paddingOf(context).bottom + 40,
        ),
        children: [
          // Activation & Logic
          MenuGroup(
            header: 'section_activation_logic'.tr(),
            helpTerm: 'lorebook-keys',
            items: [
              if (configured && _eVectorSearch)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Text(
                    'desc_vector_search_supplements_keys'.tr(),
                    style: const TextStyle(fontSize: 12, color: Colors.green),
                  ),
                ),
              if (!_eConstant) ...[
                MenuFieldItem(
                  label: 'label_primary_keys'.tr(),
                  controller: _eKeys!,
                  placeholder: 'placeholder_keys'.tr(),
                  onChanged: (_) => _commitEdit(),
                ),
                MenuSelectorItem(
                  label: 'label_logic_mode'.tr(),
                  currentValue: _logicLabel(_eSelectiveLogic),
                  onTap: () => showLorebookOptionSheet<int>(
                    context,
                    title: 'label_logic_mode'.tr(),
                    current: _eSelectiveLogic,
                    options: [
                      LorebookOption(4, 'logic_primary_only'.tr()),
                      LorebookOption(0, 'logic_and_any'.tr()),
                      LorebookOption(1, 'logic_and_all'.tr()),
                      LorebookOption(2, 'logic_not_any'.tr()),
                      LorebookOption(3, 'logic_not_all'.tr()),
                    ],
                    onSelect: (v) {
                      setState(() => _eSelectiveLogic = v);
                      _commitEdit(immediate: true);
                    },
                  ),
                ),
                MenuSelectorItem(
                  label: 'label_case_sensitive'.tr(),
                  currentValue: _triLabel(_eCaseSensitive),
                  onTap: () => showLorebookOptionSheet<String>(
                    context,
                    title: 'label_case_sensitive'.tr(),
                    current: _triKey(_eCaseSensitive),
                    options: [
                      LorebookOption('null', 'match_global'.tr()),
                      LorebookOption('true', 'on'.tr()),
                      LorebookOption('false', 'off'.tr()),
                    ],
                    onSelect: (v) {
                      setState(() => _eCaseSensitive = _triValue(v));
                      _commitEdit(immediate: true);
                    },
                  ),
                ),
                MenuSelectorItem(
                  label: 'label_match_whole_words'.tr(),
                  currentValue: _triLabel(_eMatchWholeWords),
                  onTap: () => showLorebookOptionSheet<String>(
                    context,
                    title: 'label_match_whole_words'.tr(),
                    current: _triKey(_eMatchWholeWords),
                    options: [
                      LorebookOption('null', 'match_global'.tr()),
                      LorebookOption('true', 'match_whole_words_st'.tr()),
                      LorebookOption('false', 'off'.tr()),
                    ],
                    onSelect: (v) {
                      setState(() => _eMatchWholeWords = _triValue(v));
                      _commitEdit(immediate: true);
                    },
                  ),
                ),
                MenuSwitchItem(
                  label: 'label_group_scoring'.tr(),
                  value: _eUseGroupScoring,
                  onChanged: (v) {
                    setState(() => _eUseGroupScoring = v);
                    _commitEdit(immediate: true);
                  },
                ),
                if (_eSelectiveLogic != 4)
                  MenuFieldItem(
                    label: 'label_secondary_keys'.tr(),
                    controller: _eSecondary!,
                    placeholder: 'placeholder_filters'.tr(),
                    onChanged: (_) => _commitEdit(),
                  ),
              ],
            ],
          ),

          // Content & Properties
          MenuGroup(
            header: 'section_content_properties'.tr(),
            items: [
              MenuFieldItem(
                label: 'label_content'.tr(),
                controller: _eContent!,
                placeholder: 'placeholder_lore_content'.tr(),
                maxLines: 10,
                onChanged: (_) => _commitEdit(),
              ),
              MenuFieldItem(
                label: 'label_comment'.tr(),
                controller: _eComment!,
                placeholder: 'placeholder_comment'.tr(),
                onChanged: (_) => _commitEdit(),
              ),
            ],
          ),

          // Injection Rules
          MenuGroup(
            header: 'section_injection_rules'.tr(),
            helpTerm: 'lorebook-budget',
            items: [
              MenuSelectorItem(
                label: 'label_injection_position'.tr(),
                currentValue: _positionLabel(_ePosition),
                onTap: () => showLorebookOptionSheet<String>(
                  context,
                  title: 'label_injection_position'.tr(),
                  current: _ePosition,
                  options: [
                    LorebookOption('matchGlobal', 'match_global'.tr()),
                    LorebookOption('worldInfoBefore', 'pos_before_char'.tr()),
                    LorebookOption('worldInfoAfter', 'pos_after_char'.tr()),
                    LorebookOption(
                      'lorebooksMacro',
                      'pos_lorebooks_macro'.tr(),
                    ),
                  ],
                  onSelect: (v) {
                    setState(() => _ePosition = v);
                    _commitEdit(immediate: true);
                  },
                ),
              ),
              _numberField('label_order_priority'.tr(), _eOrder!),
            ],
          ),

          // Scan & Recursion
          MenuGroup(
            header: 'section_scan_recursion'.tr(),
            helpTerm: 'lorebook-recursion',
            items: [
              _numberField('label_scan_depth_lore'.tr(), _eScanDepth!),
              MenuSwitchItem(
                label: 'label_prevent_recursion'.tr(),
                value: _ePreventRecursion,
                onChanged: (v) {
                  setState(() => _ePreventRecursion = v);
                  _commitEdit(immediate: true);
                },
              ),
              MenuSwitchItem(
                label: 'label_delay_until_recursion'.tr(),
                value: _eDelayUntilRecursion,
                onChanged: (v) {
                  setState(() => _eDelayUntilRecursion = v);
                  _commitEdit(immediate: true);
                },
              ),
              _numberField('label_probability'.tr(), _eProbability!),
            ],
          ),

          // Vector Search — shown without embeddings too, with a row leading
          // to their setup; switching vector search on checks them first.
          MenuGroup(
            header: 'section_vector_search'.tr(),
            items: [
              if (!configured) const VectorSetupItem(),
              MenuSwitchItem(
                label: 'label_constant'.tr(),
                description: 'desc_constant_disables_vector'.tr(),
                value: _eConstant,
                onChanged: _onConstantChanged,
              ),
              MenuSwitchItem(
                label: 'label_vector_search'.tr(),
                description: _eConstant
                    ? 'desc_vector_disabled_for_constant'.tr()
                    : 'desc_vector_search_entry'.tr(),
                value: _eVectorSearch,
                onChanged: _eConstant ? (_) {} : _setEntryVectorSearch,
              ),
              if (_eVectorSearch && !_eConstant)
                MenuSwitchItem(
                  label: 'label_use_keyword_search'.tr(),
                  description: 'desc_use_keyword_search'.tr(),
                  value: _eUseKeywordSearch,
                  onChanged: (v) {
                    setState(() => _eUseKeywordSearch = v);
                    _commitEdit(immediate: true);
                  },
                ),
              // The entry's index status; indexes are built in Vectors.
              if (_eVectorSearch &&
                  !_eConstant &&
                  _embeddingStatuses[_entries[_editIndex].id] != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Text(
                    switch (_embeddingStatuses[_entries[_editIndex].id]) {
                      'indexed' => 'entry_indexed'.tr(),
                      'error' => 'entry_index_error'.tr(),
                      _ => 'entry_not_indexed'.tr(),
                    },
                    style: TextStyle(
                      fontSize: 12,
                      color:
                          switch (_embeddingStatuses[_entries[_editIndex].id]) {
                            'indexed' => Colors.green,
                            'error' => Colors.orange,
                            _ => context.cs.onSurfaceVariant,
                          },
                    ),
                  ),
                ),
            ],
          ),

          // Temporal Logic
          MenuGroup(
            header: 'section_temporal_logic'.tr(),
            helpTerm: 'lorebook-temporal',
            items: [
              _numberField('label_sticky'.tr(), _eSticky!),
              _numberField('label_cooldown'.tr(), _eCooldown!),
              _numberField('label_delay_turns'.tr(), _eDelay!),
            ],
          ),

          // Grouping & Filter
          MenuGroup(
            header: 'section_grouping_filter'.tr(),
            helpTerm: 'lorebook-group',
            items: [
              MenuFieldItem(
                label: 'label_group_name'.tr(),
                controller: _eGroup!,
                placeholder: 'placeholder_faction'.tr(),
                onChanged: (_) => _commitEdit(),
              ),
              _numberField('label_group_weight'.tr(), _eGroupWeight!),
              MenuFieldItem(
                label: 'label_character_filter'.tr(),
                controller: _eCharFilter!,
                placeholder: 'placeholder_char_names'.tr(),
                onChanged: (_) => _commitEdit(),
              ),
              MenuSwitchItem(
                label: 'label_exclude_characters'.tr(),
                value: _eCharFilterExclude,
                onChanged: (v) {
                  setState(() => _eCharFilterExclude = v);
                  _commitEdit(immediate: true);
                },
              ),
              MenuSwitchItem(
                label: 'label_ignore_budget'.tr(),
                value: _eIgnoreBudget,
                onChanged: (v) {
                  setState(() => _eIgnoreBudget = v);
                  _commitEdit(immediate: true);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _numberField(String label, TextEditingController controller) {
    return MenuFieldItem(
      label: label,
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (_) => _commitEdit(),
    );
  }

  // ── Label helpers ──────────────────────────────────────────────────────────

  String _logicLabel(int v) => switch (v) {
    0 => 'logic_and_any'.tr(),
    1 => 'logic_and_all'.tr(),
    2 => 'logic_not_any'.tr(),
    3 => 'logic_not_all'.tr(),
    _ => 'logic_primary_only'.tr(),
  };

  String _triLabel(bool? v) =>
      v == null ? 'match_global'.tr() : (v ? 'on'.tr() : 'off'.tr());

  String _triKey(bool? v) => v == null ? 'null' : (v ? 'true' : 'false');

  bool? _triValue(String v) => v == 'null' ? null : v == 'true';

  String _positionLabel(String pos) => switch (pos) {
    'worldInfoBefore' => 'pos_before_char'.tr(),
    'worldInfoAfter' => 'pos_after_char'.tr(),
    'lorebooksMacro' => 'pos_lorebooks_macro'.tr(),
    _ => 'match_global'.tr(),
  };
}

/// Live keyword-match preview for the "test connection" sheet: type text and
/// see which entries would activate. Stateful so the list follows the field.
class _MatchPreview extends StatefulWidget {
  final List<LorebookEntry> Function(String) match;

  const _MatchPreview({required this.match});

  @override
  State<_MatchPreview> createState() => _MatchPreviewState();
}

class _MatchPreviewState extends State<_MatchPreview> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matches = widget.match(_controller.text);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlazeTextField(
            controller: _controller,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            hint: 'placeholder_search_lore'.tr(),
            maxLines: 3,
            minLines: 1,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Text(
            'label_entries'.tr(),
            style: TextStyle(color: context.cs.onSurfaceVariant, fontSize: 12),
          ),
          const SizedBox(height: 4),
          ...matches.map(
            (e) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  const Icon(Icons.check_circle, size: 14, color: Colors.green),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      e.comment.isNotEmpty ? e.comment : e.keys.join(', '),
                      style: TextStyle(
                        color: context.cs.onSurface,
                        fontSize: 13,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_controller.text.isNotEmpty && matches.isEmpty)
            Text(
              'no_results'.tr(),
              style: TextStyle(
                color: context.cs.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
        ],
      ),
    );
  }
}

// ── Entry row ────────────────────────────────────────────────────────────────

class _EntryRow extends StatelessWidget {
  final LorebookEntry entry;
  final String? status;

  /// False while the API has semantic search off — the `vec` / `idx` / `err`
  /// badges describe an index that cannot exist, so they are left out.
  final bool showVectorBadges;

  /// The book embeds every entry, so the `vec` badge is earned without the
  /// entry's own flag.
  final bool vectorizeAll;

  /// While multi-selecting, the row shows a check in place of its switch and
  /// menu, and a tap picks it.
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback onToggle;
  final VoidCallback onMore;

  const _EntryRow({
    required this.entry,
    required this.status,
    required this.showVectorBadges,
    required this.vectorizeAll,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onToggle,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final keysPreview = entry.keys.isEmpty
        ? 'no_keys'.tr()
        : entry.keys.join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassSurface(
        borderRadius: BorderRadius.circular(16),
        tint: selected ? context.cs.primary.withValues(alpha: 0.12) : null,
        border: Border.all(
          color: selected
              ? context.cs.primary.withValues(alpha: 0.6)
              : Colors.white.withValues(alpha: 0.05),
        ),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            entry.comment.isNotEmpty
                                ? entry.comment
                                : 'unnamed_entry'.tr(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: entry.enabled
                                  ? context.cs.onSurface
                                  : context.cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (showVectorBadges &&
                            (entry.vectorSearch || vectorizeAll)) ...[
                          const SizedBox(width: 6),
                          const LorebookEntryBadge(
                            label: 'vec',
                            color: Colors.cyan,
                          ),
                          if (status == 'indexed') ...[
                            const SizedBox(width: 4),
                            const LorebookEntryBadge(
                              label: 'idx',
                              color: Colors.green,
                            ),
                          ],
                          if (status == 'error') ...[
                            const SizedBox(width: 4),
                            const LorebookEntryBadge(
                              label: 'err',
                              color: Colors.orange,
                            ),
                          ],
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      keysPreview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: context.cs.onSurfaceVariant.withValues(
                          alpha: 0.7,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (selecting)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: GlazeSelectionCheck(selected: selected),
                )
              else ...[
                Switch(
                  value: entry.enabled,
                  onChanged: (_) => onToggle(),
                  activeThumbColor: context.cs.primary,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onMore,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 0, 8),
                      child: Icon(
                        Icons.more_vert,
                        size: 20,
                        color: context.cs.onSurfaceVariant.withValues(
                          alpha: 0.6,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
