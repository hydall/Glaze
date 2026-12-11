import 'dart:async';
import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/folder.dart';
import '../../core/state/folder_provider.dart';
import '../../shared/shell/nav_height_provider.dart';
import '../../shared/shell/shell_header_provider.dart';
import '../../shared/state/preset_sort.dart';
import '../../shared/theme/app_colors.dart';
import '../../shared/theme/built_in_themes.dart';
import '../../shared/theme/theme_preset.dart';
import '../../shared/theme/theme_provider.dart';
import '../../shared/widgets/folder_section.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_fab.dart';
import '../../shared/widgets/glaze_list_screen.dart';
import '../../shared/widgets/glaze_scaffold.dart';
import '../../shared/widgets/glaze_sheet.dart';
import '../../shared/widgets/glaze_tab_bar.dart';
import '../../shared/widgets/glaze_toast.dart';
import '../../shared/widgets/selection_bar.dart';
import '../../shared/widgets/swipe_tab_switcher.dart';
import '../../shared/widgets/tab_slide_switcher.dart';
import 'theme_list_controls.dart';
import 'theme_preset_actions.dart';
import 'theme_preset_sort.dart';
import 'widgets/theme_preset_tile.dart';

/// Height of the pill [GlazeTabBar] floating over the lists.
const double _kTabBarHeight = 42;

/// The theme list: the user's own themes, laid out like the Regex and
/// Lorebooks lists — folders, a filter, the shared sort with drag order,
/// multi-select and a search — beside the built-in catalog.
class ThemePresetScreen extends ConsumerStatefulWidget {
  const ThemePresetScreen({super.key});

  @override
  ConsumerState<ThemePresetScreen> createState() => _ThemePresetScreenState();
}

class _ThemePresetScreenState extends ConsumerState<ThemePresetScreen>
    with ThemePresetActions {
  // Decoded bg-image bytes keyed by `preset.id`, paired with the bgImage's
  // hash so edits invalidate the cache. Reusing the same `Uint8List` instance
  // across rebuilds keeps `MemoryImage` cached in the global ImageCache and
  // prevents the flicker that happens when the preset list rebuilds (e.g.
  // after applying a preset).
  final Map<String, ({int hash, Uint8List? bytes})> _bgBytesCache = {};

  /// 0 = user's own themes, 1 = built-in author catalog.
  int _activeTab = 0;

  /// Folder currently being browsed, or null at the top level.
  String? _currentFolderId;

  ThemeListFilters _filters = const ThemeListFilters();

  /// Dragging is armed from the toggle next to the sort chip, not by the
  /// manual mode alone: while it is off a long press still selects.
  bool _reorderArmed = false;

  /// Selected theme ids while multi-selecting. Empty = not selecting.
  final Set<String> _selected = {};

  /// Search by name or author: the magnifier swaps the title for a field. A
  /// query looks through every theme, whatever folder it is in.
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  bool _searchExpanded = false;
  String _searchQuery = '';

  @override
  String? get currentThemeFolderId => _currentFolderId;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // ── Navigation ─────────────────────────────────────────────────────────────

  void _setTab(int i) => setState(() {
    _activeTab = i;
    _selected.clear();
    _reorderArmed = false;
  });

  void _openFolder(String id) => setState(() {
    _selected.clear();
    _currentFolderId = id;
  });

  void _leaveFolder() => setState(() {
    _selected.clear();
    _currentFolderId = null;
  });

  void _openSearch() {
    setState(() => _searchExpanded = true);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _searchFocus.requestFocus(),
    );
  }

  void _closeSearch() {
    _searchCtrl.clear();
    setState(() {
      _searchExpanded = false;
      _searchQuery = '';
    });
  }

  bool get _hasInnerLevel =>
      _selected.isNotEmpty || _searchExpanded || _currentFolderId != null;

  /// Unwinds one level per press — the selection, the search, the folder —
  /// and only then leaves the screen.
  void _handleBack() {
    if (_selected.isNotEmpty) {
      setState(_selected.clear);
      return;
    }
    if (_searchExpanded) {
      _closeSearch();
      return;
    }
    if (_currentFolderId != null) {
      _leaveFolder();
      return;
    }
    Navigator.pop(context);
  }

  String? _folderName(String id) {
    final folders = ref.watch(foldersProvider(FolderDomain.theme)).value;
    return folders?.where((f) => f.id == id).firstOrNull?.name;
  }

  // ── Selection / reorder ────────────────────────────────────────────────────

  /// Enters multi-select, disarming a drag so a long press cannot mean both.
  void _startSelection(String id) => setState(() {
    _reorderArmed = false;
    _selected.add(id);
  });

  void _toggleSelected(String id) => setState(() {
    if (!_selected.remove(id)) _selected.add(id);
  });

  void _toggleReorderArmed() {
    final armed = !_reorderArmed;
    setState(() {
      _reorderArmed = armed;
      if (armed) _selected.clear();
    });
    if (armed) showGlazeDragHint(context);
  }

  void _onManualReorder(
    List<ThemePreset> visible,
    List<ThemePreset> all,
    int oldIndex,
    int newIndex,
  ) {
    if (oldIndex == newIndex) return;
    final sort =
        ref.read(themePresetSortProvider).value ?? const PresetSortState();
    final order = manualOrderAfterDrag(
      all: all,
      visible: visible,
      oldIndex: oldIndex,
      newIndex: newIndex,
      state: sort,
      idOf: (p) => p.id,
      nameOf: themePresetSortName,
      createdAtOf: themePresetCreatedAt,
    );
    unawaited(ref.read(themePresetSortProvider.notifier).setManualOrder(order));
  }

  // ── Visible themes ─────────────────────────────────────────────────────────

  bool _matchesSearch(ThemePreset p) {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return true;
    return p.name.toLowerCase().contains(query) ||
        p.author.toLowerCase().contains(query);
  }

  /// The user's themes the list shows at its current level, filtered and in
  /// the chosen order.
  List<ThemePreset> _visibleThemes(
    List<ThemePreset> all,
    FolderMemberships memberships,
    PresetSortState sort,
  ) {
    final folderId = _currentFolderId;
    final searching = _searchQuery.trim().isNotEmpty;
    Iterable<ThemePreset> shown;
    if (searching) {
      shown = all.where(_matchesSearch);
    } else if (folderId != null) {
      final ids = memberships.membersIn(folderId);
      shown = all.where((p) => ids.contains(p.id));
    } else {
      // A theme filed into a folder lives there, not twice.
      shown = all.where((p) => memberships.foldersOf(p.id).isEmpty);
    }
    return sortThemePresets(shown.where(_filters.matches).toList(), sort);
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  Widget _buildSearchField() {
    return TextField(
      controller: _searchCtrl,
      focusNode: _searchFocus,
      autofocus: true,
      onChanged: (v) => setState(() => _searchQuery = v),
      textInputAction: TextInputAction.search,
      cursorColor: context.cs.primary,
      style: TextStyle(color: context.cs.onSurface, fontSize: 16),
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        hintText: 'theme_search_hint'.tr(),
        hintStyle: TextStyle(color: context.cs.onSurfaceVariant, fontSize: 16),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final navHeight = ref.watch(navHeightProvider);
    final bottomPad = navHeight + 20;
    // The lists run under the shell header and the tab strip, the way the
    // preset SheetView's list runs under its header: both are glass, so the
    // cards stay visible (blurred) behind them as they scroll past. Inside a
    // desktop window the window's title bar is the header and nothing is
    // reserved for one here (see GlazeScaffold).
    final headerBottom = DetachedShellHost.drawsChrome(context)
        ? 0.0
        : MediaQuery.paddingOf(context).top + 66;
    final tabBarTop = headerBottom + 12;
    final listTop = tabBarTop + _kTabBarHeight + 12;

    final folderId = _currentFolderId;
    final selecting = _selected.isNotEmpty;
    final title = folderId != null
        ? _folderName(folderId) ?? 'theme_presets'.tr()
        : 'theme_presets'.tr();

    return PopScope(
      canPop: !_hasInnerLevel,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: GlazeScaffold(
        title: _searchExpanded ? null : title,
        titleWidget: _searchExpanded ? _buildSearchField() : null,
        useShellHeader: true,
        headerBranchIndex: 3,
        extendBodyBehindHeader: true,
        onBack: _handleBack,
        actions: [
          SizedBox(
            width: 44,
            height: 44,
            child: IconButton(
              icon: Icon(
                _searchExpanded ? Icons.close_rounded : Icons.search_rounded,
                size: 22,
              ),
              tooltip: (_searchExpanded ? 'btn_close' : 'theme_search_tooltip')
                  .tr(),
              color: context.cs.primary,
              onPressed: _searchExpanded ? _closeSearch : _openSearch,
            ),
          ),
        ],
        body: Stack(
          children: [
            Positioned.fill(
              child: SwipeTabSwitcher(
                index: _activeTab,
                length: 2,
                onChanged: _setTab,
                child: TabSlideSwitcher(
                  index: _activeTab,
                  child: IndexedStack(
                    index: _activeTab,
                    children: [
                      // GlazeListBody insets itself by the media padding, as
                      // it does under a SheetView's header.
                      MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          padding: EdgeInsets.only(
                            top: listTop - 8,
                            bottom: navHeight,
                          ),
                        ),
                        child: _buildMyThemesList(context, theme),
                      ),
                      _buildBuiltInList(
                        context,
                        theme.activePreset,
                        listTop,
                        bottomPad,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: tabBarTop,
              left: 16,
              right: 16,
              child: GlazeTabBar(
                tabs: [
                  GlazeTabItem(
                    label: 'theme_tab_my'.tr(),
                    icon: Icons.palette_outlined,
                  ),
                  GlazeTabItem(
                    label: 'theme_tab_built_in'.tr(),
                    icon: Icons.auto_awesome_outlined,
                  ),
                ],
                activeIndex: _activeTab,
                onChanged: _setTab,
              ),
            ),
            // The add/import FAB only applies to the user's own theme list;
            // while picking, the selection bar takes its place.
            if (_activeTab == 0 && !selecting)
              Positioned(
                right: 16,
                bottom: bottomPad,
                child: GlazeFab(
                  label: 'action_add'.tr(),
                  tooltip: 'action_add'.tr(),
                  onTap: () => showAddThemeSheet(context),
                ),
              ),
            if (_activeTab == 0 && selecting)
              Positioned(
                left: 16,
                right: 16,
                bottom: navHeight + 16,
                child: _buildSelectionBar(context, theme),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionBar(BuildContext context, ThemeSettings theme) {
    final memberships =
        ref.watch(folderMembershipsProvider(FolderDomain.theme)).value ??
        FolderMemberships.empty;
    final sort =
        ref.watch(themePresetSortProvider).value ?? const PresetSortState();
    final visible = _visibleThemes(theme.presets, memberships, sort);
    final allSelected =
        visible.isNotEmpty && visible.every((p) => _selected.contains(p.id));
    return GlazeSelectionBar(
      count: _selected.length,
      onCancel: () => setState(_selected.clear),
      onMore: () => _showSelectionActions(context),
      allSelected: allSelected,
      onSelectAll: () => setState(() {
        if (allSelected) {
          _selected.clear();
        } else {
          _selected.addAll(visible.map((p) => p.id));
        }
      }),
      onDelete: _deleteSelected,
    );
  }

  /// The themes' heading — its label on the left, filter and sort on the
  /// right, over the folders and rows they act on.
  Widget _buildControls(PresetSortState sort) => GlazeListControls(
    leading: Text(
      'theme_all_themes'.tr(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
        color: context.cs.onSurfaceVariant,
      ),
    ),
    filterCount: _filters.activeCount,
    onFilter: () => _showFilterSheet(context),
    sort: GlazeListSort(
      mode: sort.mode,
      armed: _reorderArmed,
      onToggleReorder: _toggleReorderArmed,
      onSelect: (mode) =>
          unawaited(ref.read(themePresetSortProvider.notifier).setMode(mode)),
      onDisarm: () {
        if (_reorderArmed) setState(() => _reorderArmed = false);
      },
    ),
  );

  Widget _buildMyThemesList(BuildContext context, ThemeSettings theme) {
    final activeId = theme.activePreset.id;
    final sort =
        ref.watch(themePresetSortProvider).value ?? const PresetSortState();
    final memberships =
        ref.watch(folderMembershipsProvider(FolderDomain.theme)).value ??
        FolderMemberships.empty;
    final folders =
        ref.watch(foldersProvider(FolderDomain.theme)).value ?? const [];
    final folderId = _currentFolderId;
    final searching = _searchQuery.trim().isNotEmpty;
    final root = folderId == null && !searching;
    final presets = _visibleThemes(theme.presets, memberships, sort);

    final reordering = sort.mode == PresetSortMode.manual && _reorderArmed;
    final selecting = _selected.isNotEmpty;

    final header = <Widget>[
      if (root) _buildFontToggle(context),
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: _buildControls(sort),
      ),
      if (root) ...[
        for (final folder in folders)
          GlazeFolderRow(
            key: ValueKey('folder:${folder.id}'),
            name: folder.name,
            subtitle: '${memberships.countFor(folder.id)}',
            onTap: selecting ? null : () => _openFolder(folder.id),
            onMenu: () => showFolderActions(context, ref, folder),
          ),
      ],
      if (presets.isEmpty)
        if (searching || _filters.isActive)
          GlazeListEmptyNote(label: 'search_no_results'.tr())
        else if (folderId != null)
          const FolderEmptyState(),
    ];

    return GlazeListBody(
      levelKey: 'themes_${folderId ?? '#root'}_$searching',
      header: header,
      itemCount: presets.length,
      itemKey: (i) => presets[i].id,
      onReorder: reordering
          ? (oldIndex, newIndex) =>
                _onManualReorder(presets, theme.presets, oldIndex, newIndex)
          : null,
      dragByLongPress: true,
      itemBuilder: (context, i) {
        final p = presets[i];
        final isActive = p.id == activeId;
        return ThemePresetTile(
          preset: p,
          activePreset: theme.activePreset,
          isActive: isActive,
          bgBytes: _decodeBgImage(p),
          inLightSlot:
              theme.followSystem &&
              p.id == theme.slotPreset(Brightness.light).id,
          inDarkSlot:
              theme.followSystem &&
              p.id == theme.slotPreset(Brightness.dark).id,
          selecting: selecting,
          selected: _selected.contains(p.id),
          onTap: selecting
              ? () => _toggleSelected(p.id)
              : (isActive ? null : () => unawaited(selectThemePreset(p))),
          // While dragging is armed a long press lifts the row instead.
          onLongPress: reordering || selecting
              ? null
              : () => _startSelection(p.id),
          onMenu: p.id == 'default'
              ? null
              : () => showThemeActions(context, p, isActive),
        );
      },
    );
  }

  Widget _buildBuiltInList(
    BuildContext context,
    ThemePreset activePreset,
    double topPad,
    double bottomPad,
  ) {
    final catalog = ref.watch(builtInThemesProvider);
    if (catalog.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: topPad),
        child: _buildBuiltInEmptyState(context),
      );
    }
    final shown = catalog.where(_matchesSearch).toList();
    return ListView(
      padding: EdgeInsets.fromLTRB(16, topPad, 16, bottomPad + 60),
      children: [
        if (shown.isEmpty) GlazeListEmptyNote(label: 'search_no_results'.tr()),
        for (final p in shown)
          ThemePresetTile(
            preset: p,
            activePreset: activePreset,
            isActive: false,
            bgBytes: _decodeBgImage(p),
            catalog: true,
            onTap: () => unawaited(_installBuiltIn(p)),
            onInstall: () => unawaited(_installBuiltIn(p)),
          ),
      ],
    );
  }

  Widget _buildBuiltInEmptyState(BuildContext context) {
    final cs = context.cs;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_awesome_outlined,
              size: 48,
              color: cs.onSurfaceVariant.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              'theme_built_in_empty_title'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'theme_built_in_empty_desc'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  /// Installs a built-in catalog theme into the user's own list. Catalog
  /// entries are templates, so we clone with a fresh `custom_…` id, apply it,
  /// and flip back to the "My Themes" tab so the user sees the result.
  Future<void> _installBuiltIn(ThemePreset preset) async {
    final clone = preset.copyWith(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
    );
    await ref.read(themeProvider.notifier).importPreset(clone);
    await ref.read(themeProvider.notifier).applyPreset(clone);
    if (!mounted) return;
    _setTab(0);
    GlazeToast.show(
      context,
      'theme_imported_message'.tr(namedArgs: {'name': clone.name}),
    );
  }

  Widget _buildFontToggle(BuildContext context) {
    final ignoreCustomFont = ref.watch(themeProvider).ignoreCustomFont;
    final hasFont =
        ref.watch(themeProvider).activePreset.hasChatFont ||
        ref.watch(themeProvider).activePreset.hasCustomFont;
    if (!hasFont) return const SizedBox.shrink();
    return SwitchListTile(
      value: !ignoreCustomFont,
      onChanged: (v) =>
          ref.read(themeProvider.notifier).setIgnoreCustomFont(!v),
      title: Text(
        'theme_custom_font'.tr(),
        style: TextStyle(color: context.cs.onSurface),
      ),
      subtitle: Text(
        'theme_custom_font_subtitle'.tr(),
        style: TextStyle(fontSize: 12, color: context.cs.onSurfaceVariant),
      ),
      contentPadding: EdgeInsets.zero,
    );
  }

  Uint8List? _decodeBgImage(ThemePreset preset) {
    if (!preset.hasBgImage) return null;
    final data = preset.bgImage!;
    final hash = data.hashCode;
    final cached = _bgBytesCache[preset.id];
    if (cached != null && cached.hash == hash) return cached.bytes;
    Uint8List? bytes;
    try {
      final commaIdx = data.indexOf(',');
      if (commaIdx != -1) {
        bytes = base64Decode(data.substring(commaIdx + 1));
      }
    } catch (_) {
      bytes = null;
    }
    _bgBytesCache[preset.id] = (hash: hash, bytes: bytes);
    return bytes;
  }

  // ── Filters ────────────────────────────────────────────────────────────────

  void _showFilterSheet(BuildContext context) {
    showGlazeSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ThemeFilterSheet(
        filters: _filters,
        onApply: (f) {
          if (mounted) setState(() => _filters = f);
        },
      ),
    );
  }

  // ── Selection actions ──────────────────────────────────────────────────────

  Future<void> _deleteSelected() async {
    final deleted = await confirmDeleteThemes(_selected.toList());
    if (deleted && mounted) setState(_selected.clear);
  }

  void _showSelectionActions(BuildContext context) {
    final folderId = _currentFolderId;
    final ids = _selected.toList();
    GlazeBottomSheet.show<void>(
      context,
      title: '${ids.length} ${'selected_count'.tr()}',
      items: [
        BottomSheetItem(
          icon: Icons.create_new_folder_outlined,
          label: 'action_add_to_folder'.tr(),
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            showAddToFolderSheet(
              context,
              domain: FolderDomain.theme,
              targets: ids,
              onDone: () {
                if (mounted) setState(_selected.clear);
              },
            );
          },
        ),
        if (folderId != null)
          BottomSheetItem(
            icon: Icons.folder_off_outlined,
            label: 'action_remove_from_folder'.tr(),
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              final repo = ref.read(folderRepoProvider);
              for (final id in ids) {
                unawaited(repo.removeMember(folderId, id));
              }
              setState(_selected.clear);
            },
          ),
        BottomSheetItem(
          icon: Icons.delete_rounded,
          label: 'action_delete'.tr(),
          isDestructive: true,
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            unawaited(_deleteSelected());
          },
        ),
      ],
    );
  }
}
