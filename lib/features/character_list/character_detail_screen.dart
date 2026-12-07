import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/character.dart';
import '../../core/services/character_export_helper.dart';
import '../../core/services/character_importer.dart';
import '../../core/services/chat_import_export.dart';
import '../../core/state/db_provider.dart';
import '../../shared/widgets/glaze_spinner.dart';
import '../catalog/catalog_models.dart';
import '../catalog/services/janitor_provider.dart';
import '../catalog/services/janitor_public_lorebook.dart';
import '../catalog/widgets/catalog_comments_section.dart';
import '../catalog/widgets/datacat/datacat_community_section.dart';
import '../catalog/widgets/janitor_lorebooks_tab.dart';
import '../catalog/widgets/janitor_phase_label.dart';
import '../../core/services/persona_character_converter.dart';
import '../../core/utils/html_to_markdown.dart';
import '../../core/utils/platform_paths.dart';
import '../../core/state/character_provider.dart';
import '../../core/state/chat_session_ops_provider.dart';
import '../../features/chat/chat_actions_service.dart';
import '../../features/chat/widgets/session_picker_sheet.dart';
import '../../shared/theme/app_colors.dart';
import '../../shared/theme/theme_preset.dart';
import '../../shared/theme/theme_provider.dart';
import '../../shared/widgets/glass_surface.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_fab.dart';
import '../../shared/widgets/glaze_tab_bar.dart';
import '../../shared/widgets/swipe_tab_switcher.dart';
import '../../shared/widgets/tab_slide_switcher.dart';
import '../../shared/widgets/glaze_error_dialog.dart';
import '../../shared/widgets/glaze_toast.dart';
import '../../shared/widgets/image_viewer.dart';
import '../../shared/widgets/nsfw_blur.dart';
import '../../shared/widgets/sheet_view.dart';
import '../../shared/widgets/colored_markdown.dart';
import '../../shared/widgets/variation_chip.dart';
import '../../shared/utils/variant_label.dart';
import 'character_editor_screen.dart';
import 'character_import_persistence_provider.dart';
import '../../shared/shell/desktop/desktop_layout_provider.dart';
import '../character_gallery/widgets/character_gallery_view.dart';
import 'widgets/character_variations_sheet.dart';
import 'widgets/character_hiding_onboarding_sheet.dart';
import '../../shared/widgets/glaze_sheet.dart';

// ─── Colour tokens ─────────────────────────────────────────────────────────

const _kAccentDim = Color(0x1FC42A4A);
const _kAccentBorder = Color(0x33C42A4A);
const _kNsfw = Color(0xFFFF4444);
const _kNsfwBg = Color(0x33FF4444);
const _kNsfwBorder = Color(0x4DFF4444);
const _kSfw = Color(0xFF4CAF50);
const _kSfwBg = Color(0x334CAF50);
const _kSfwBorder = Color(0x524CAF50);
const _kSurface = Color(0x0DFFFFFF);
const _kBorderLine = Color(0x0DFFFFFF);
const _kText75 = Color(0xBFFFFFFF);
const _kText50 = Color(0x80FFFFFF);
const _kText35 = Color(0x59FFFFFF);

Border _detailHeaderBorder(BuildContext context, ThemePreset preset) {
  final base = preset.borderParsed ?? context.cs.onSurface;
  return Border.all(
    color: base.withValues(alpha: preset.borderOpacity.clamp(0.0, 1.0)),
    width: preset.borderWidth,
  );
}

// ─── Tabs ──────────────────────────────────────────────────────────────────

// Info (with comments folded in under the bio), Prompt Blocks (with lorebooks
// folded in under the prompts), and the character's image gallery.
List<GlazeTabItem> _detailTabs(BuildContext context) => [
  GlazeTabItem(label: 'section_info'.tr(), icon: Icons.info_outline_rounded),
  GlazeTabItem(
    label: 'section_prompt_blocks'.tr(),
    icon: Icons.description_outlined,
  ),
  GlazeTabItem(
    label: 'section_images'.tr(),
    icon: Icons.photo_library_outlined,
  ),
];

// ─── Screen ────────────────────────────────────────────────────────────────

class CharacterDetailSheetLauncher extends StatefulWidget {
  final String charId;
  const CharacterDetailSheetLauncher({super.key, required this.charId});

  @override
  State<CharacterDetailSheetLauncher> createState() =>
      _CharacterDetailSheetLauncherState();
}

class _CharacterDetailSheetLauncherState
    extends State<CharacterDetailSheetLauncher> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  Future<void> _show() async {
    final location = GoRouterState.of(context).uri.path;
    final isSubRoute =
        location.endsWith('/edit') ||
        location.endsWith('/gallery') ||
        location.startsWith('/character/${widget.charId}/rewrite/');
    if (isSubRoute) return;
    String? navTarget;
    try {
      navTarget = await showGlazeSheet<String>(
        context: context,
        isScrollControlled: true,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        builder: (_) => CharacterDetailScreen(charId: widget.charId),
      );
    } catch (_) {}
    if (!mounted) return;
    if (navTarget != null && navTarget.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go(navTarget!);
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/characters');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(child: GlazeSpinner()),
    );
  }
}

class CharacterDetailScreen extends ConsumerStatefulWidget {
  final String charId;

  /// When set, the screen runs in catalog preview mode: it skips the DB
  /// lookup, shows an Import FAB instead of Open Chat, and hides destructive
  /// actions like edit/delete/gallery.
  final Character? previewCharacter;
  final String? previewAvatarUrl;

  /// Preview-only: draw the hero image and the images inside the bio through a
  /// blur. Set by the catalog when the global blur setting is on and this is an
  /// adult row; it changes nothing about the character or the import.
  final bool previewBlurNsfwImages;

  /// External URL of the character's source page (e.g. its Janitor page).
  /// When set in preview mode, an "open in browser" button appears in the
  /// floating header, next to the three-dots menu a blurred preview adds.
  final String? previewSourceUrl;

  /// External URL of the creator's profile page. When set, tapping the
  /// `@creator` label in the hero opens it in the browser.
  final String? previewAuthorUrl;

  /// JanitorAI character id used to fetch this character's comments. Set only
  /// for JanitorAI catalog previews; when non-null a "Comments" tab is shown
  /// and its pages are loaded lazily as the sheet scrolls.
  final String? janitorReviewCharId;

  /// JanitorAI catalog-preview lorebook context. When non-null a "Lorebooks"
  /// tab is shown listing public lorebooks (downloadable) and offering local
  /// extraction + LLM build of the closed lorebook.
  final JanitorLorebookArgs? janitorLorebookArgs;

  /// DataCat kudos and comments for this preview, when it is a DataCat
  /// character. Its own section rather than the comment list above: it also
  /// writes, so it owns its loading, its composer and the account state they
  /// depend on.
  final DatacatCommunityArgs? datacatCommunityArgs;

  /// Opens the creator inside the app instead of in a browser. Set for a
  /// source that has a creator screen of its own; when null the author line
  /// falls back to [previewAuthorUrl] and the system browser.
  final VoidCallback? onOpenCreator;

  /// Runs the import in the given [CatalogImportMode], chosen via the
  /// import-options bottom sheet when the previewed character has attached
  /// lorebooks (it starts immediately in [CatalogImportMode.character] when it
  /// has none).
  final Future<void> Function({CatalogImportMode mode})? onImport;

  /// Asked once when the Import button is tapped, before the mode is chosen.
  /// Returning false aborts the tap — the source uses it to explain that this
  /// character cannot be imported the way the user expects (JanitorAI cards
  /// that forbid proxies), so the warning lands on the first tap instead of
  /// after the options sheet.
  final Future<bool> Function()? onBeforeImport;

  final bool importing;

  /// Current phase label while [importing] (e.g. local extraction progress).
  final String? importPhase;

  const CharacterDetailScreen({
    super.key,
    required this.charId,
    this.previewCharacter,
    this.previewAvatarUrl,
    this.previewBlurNsfwImages = false,
    this.previewSourceUrl,
    this.previewAuthorUrl,
    this.janitorReviewCharId,
    this.janitorLorebookArgs,
    this.datacatCommunityArgs,
    this.onOpenCreator,
    this.onImport,
    this.onBeforeImport,
    this.importing = false,
    this.importPhase,
  });

  bool get isPreview => previewCharacter != null;

  @override
  ConsumerState<CharacterDetailScreen> createState() =>
      _CharacterDetailScreenState();
}

class _CharacterDetailScreenState extends ConsumerState<CharacterDetailScreen> {
  int _activeTabIndex = 0;

  /// Whether the reader has revealed the adult imagery for this preview view.
  /// The blur setting still applies to the grid and to the next preview; this
  /// only lifts it here, and the sheet's menu can put it back.
  bool _nsfwRevealed = false;

  /// The blur actually painted: the setting's answer unless revealed here.
  bool get _blurNsfwActive => widget.previewBlurNsfwImages && !_nsfwRevealed;

  /// Owns the body's scroll so we can drive lazy comment paging from the
  /// near-bottom position (see [_onScroll]).
  final ScrollController _scrollController = ScrollController();

  // ─── Comments paging state (JanitorAI previews only) ──────────────────────
  final List<CatalogComment> _comments = [];
  int _commentPage = 1;
  bool _commentsLoading = false;
  bool _commentsHasMore = true;
  Object? _commentsError;

  bool get _hasComments => widget.janitorReviewCharId != null;
  bool get _hasLorebooks => widget.janitorLorebookArgs != null;
  bool get _hasDatacatCommunity => widget.datacatCommunityArgs != null;

  /// Stand-in URL for an author line that navigates in-app. The hero only
  /// checks that the target is non-empty before making the name tappable; the
  /// value itself is never opened.
  static const _inAppAuthorTarget = 'in-app';

  /// Whether the previewed character actually lists attached lorebooks (not just
  /// that it is a JanitorAI preview). Drives the import-options bottom sheet.
  bool get _previewHasLorebooks =>
      widget.janitorLorebookArgs != null &&
      lorebookScriptRefs(widget.janitorLorebookArgs!.meta).isNotEmpty;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Comments live under the Info tab (the default tab), so start paging as
    // soon as the sheet opens rather than waiting for a tab switch.
    if (_hasComments) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadMoreComments();
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    // Comments are folded into the Info tab (index 0); page them as it scrolls.
    if (!_hasComments || _activeTabIndex != 0) return;
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 600) {
      _loadMoreComments();
    }
  }

  Future<void> _loadMoreComments() async {
    final charId = widget.janitorReviewCharId;
    if (charId == null || _commentsLoading || !_commentsHasMore) return;
    setState(() {
      _commentsLoading = true;
      _commentsError = null;
    });
    try {
      final batch = await janitorFetchReviews(charId, page: _commentPage);
      if (!mounted) return;
      setState(() {
        _comments.addAll(batch);
        // A full page means there may be more; a short page is the end.
        _commentsHasMore = batch.length >= kCatalogCommentsPageSize;
        _commentPage += 1;
        _commentsLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _commentsError = e;
        _commentsLoading = false;
      });
    }
  }

  void _onTabChanged(int i) {
    setState(() => _activeTabIndex = i);
  }

  /// Pops the GlazeBottomSheet, then pops this modal sheet returning [route]
  /// so the caller (launcher / card / drawer) can navigate safely.
  void _closeSheetAndNavigate(String route) {
    final nav = Navigator.of(context, rootNavigator: true);
    nav.pop(); // pop the top-most sheet
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        nav.pop<String>(route); // pop CharacterDetailScreen modal
      }
    });
  }

  Future<void> _openExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// The preview sheet's three-dots menu: open the character on its source
  /// site, and lift (or restore) the blur on this adult preview's imagery for
  /// this view only.
  void _openPreviewActionsMenu() {
    final rootNav = Navigator.of(context, rootNavigator: true);
    final revealed = _nsfwRevealed;
    final sourceUrl = widget.previewSourceUrl;
    GlazeBottomSheet.show<void>(
      context,
      items: [
        if (sourceUrl != null)
          BottomSheetItem(
            icon: Icons.open_in_new_rounded,
            label: 'catalog_open_source'.tr(),
            onTap: () {
              rootNav.pop();
              _openExternal(sourceUrl);
            },
          ),
        if (widget.previewBlurNsfwImages)
          BottomSheetItem(
            icon: revealed
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            label: (revealed ? 'catalog_nsfw_reblur' : 'catalog_nsfw_unblur')
                .tr(),
            onTap: () {
              rootNav.pop();
              if (!mounted) return;
              setState(() => _nsfwRevealed = !revealed);
            },
          ),
      ],
    );
  }

  /// Opens the character editor stacked ABOVE this detail sheet.
  ///
  /// The detail sheet is itself an imperative modal route (opened via
  /// `showModalBottomSheet(useRootNavigator: true)`). Routing to the editor
  /// through GoRouter (`context.push`) would insert it as a declarative *page*,
  /// which the Navigator always stacks BELOW an imperatively-pushed route — so
  /// the editor appeared underneath the sheet. Pushing it imperatively on the
  /// same root navigator puts it on top; popping it (its own back button, the
  /// system back gesture, or `context.pop`) returns to the still-open sheet.
  void _openEditor() {
    // On desktop the editor is a floating window, and those sit under a
    // modal one like this: step aside for it.
    if (isDesktopLayout(context)) {
      unawaited(openCharacterEditor(context, widget.charId));
      Navigator.of(context).pop();
      return;
    }
    final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final editor = CharacterEditorScreen(charId: widget.charId);
    Navigator.of(context, rootNavigator: true).push(
      isIos
          ? CupertinoPageRoute<void>(builder: (_) => editor)
          : MaterialPageRoute<void>(builder: (_) => editor),
    );
  }

  void _openActionsMenu() {
    final rootNav = Navigator.of(context, rootNavigator: true);
    final char = ref.read(characterByIdProvider(widget.charId));
    final isHidden = char?.hidden ?? false;
    final catalogUrl = char?.extensions['catalogUrl'];
    final hasCatalogUrl = catalogUrl is String && catalogUrl.isNotEmpty;
    final variantCount = _variantCount(char);
    GlazeBottomSheet.show<void>(
      context,
      items: [
        if (char != null)
          BottomSheetItem(
            icon: Icons.share_rounded,
            label: 'action_export'.tr(),
            onTap: () {
              rootNav.pop();
              if (!mounted) return;
              _showExportOptions(char);
            },
          ),
        if (char != null)
          BottomSheetItem(
            icon: Icons.upload_file_rounded,
            label: 'action_update_from_file'.tr(),
            onTap: () {
              rootNav.pop();
              if (!mounted) return;
              _updateFromFile(char);
            },
          ),
        BottomSheetItem(
          icon: Icons.edit_outlined,
          label: 'action_edit'.tr(),
          onTap: () {
            rootNav.pop();
            if (!mounted) return;
            _openEditor();
          },
        ),
        BottomSheetItem(
          icon: isHidden
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
          label: isHidden ? 'action_unhide'.tr() : 'action_hide'.tr(),
          onTap: () {
            rootNav.pop();
            _toggleHidden(isHidden);
          },
        ),
        BottomSheetItem(
          icon: Icons.dynamic_feed_rounded,
          label: 'variations_title'.tr(),
          // Surface the group size on the entry point itself, so the menu says
          // whether there is anything behind it before you tap.
          hint: variantCount > 1
              ? 'variations_count'.plural(variantCount)
              : 'variations_hint_single'.tr(),
          onTap: () {
            rootNav.pop();
            if (!mounted) return;
            _showVariations(context);
          },
        ),
        if (hasCatalogUrl)
          BottomSheetItem(
            icon: Icons.travel_explore_outlined,
            label: 'action_open_in_catalog'.tr(),
            onTap: () {
              rootNav.pop();
              _openExternal(catalogUrl);
            },
          ),
        BottomSheetItem(
          icon: Icons.badge_outlined,
          label: 'action_convert_to_persona'.tr(),
          onTap: () async {
            rootNav.pop();
            if (char == null || !mounted) return;
            await convertCharacterToPersona(ref, char);
            if (!mounted) return;
            GlazeToast.show(context, 'convert_to_persona_done'.tr());
          },
        ),
        BottomSheetItem(
          icon: Icons.delete_outline,
          label: 'action_delete_msg'.tr(),
          isDestructive: true,
          onTap: () {
            rootNav.pop();
            if (!mounted) return;
            _confirmDelete(context);
          },
        ),
      ],
    );
  }

  void _showExportOptions(Character char) {
    final name = char.displayName?.trim().isNotEmpty == true
        ? char.displayName!.trim()
        : char.name;
    final rootNav = Navigator.of(context, rootNavigator: true);
    GlazeBottomSheet.show<void>(
      context,
      title: 'Export $name',
      items: [
        BottomSheetItem(
          icon: Icons.image_outlined,
          label: 'label_export_png'.tr(),
          onTap: () {
            rootNav.pop();
            _export(char, 'png');
          },
        ),
        BottomSheetItem(
          icon: Icons.code_rounded,
          label: 'label_export_json'.tr(),
          onTap: () {
            rootNav.pop();
            _export(char, 'json');
          },
        ),
        BottomSheetItem(
          icon: Icons.folder_zip_rounded,
          label: 'label_export_zip'.tr(),
          onTap: () {
            rootNav.pop();
            _export(char, 'zip');
          },
        ),
      ],
    );
  }

  Future<void> _export(Character char, String format) async {
    try {
      final savedPath = await exportCharacterToFile(
        ref: ref,
        character: char,
        format: format,
      );
      if (savedPath.isEmpty) return; // user cancelled the save dialog
      if (mounted) {
        GlazeToast.show(
          context,
          'Exported ${format.toUpperCase()} to $savedPath',
        );
      }
    } catch (e) {
      if (mounted) {
        GlazeErrorDialog.show(
          context,
          e,
          prefix: 'error_export_failed_prefix'.tr(),
        );
      }
    }
  }

  Future<void> _updateFromFile(Character char) async {
    try {
      final result = await FilePicker.pickFiles(
        type: Platform.isIOS ? FileType.any : FileType.custom,
        allowedExtensions: Platform.isIOS
            ? null
            : ['png', 'json', 'charx', 'zip'],
        allowMultiple: false,
        withData: false,
      );
      if (result == null || result.files.isEmpty || !mounted) return;

      final picked = result.files.single;
      final importer = await ref.read(characterImporterProvider.future);
      final ParsedCharacterCard parsed;
      if (picked.path != null) {
        parsed = await importer.parseFromFile(picked.path!);
      } else if (picked.bytes != null) {
        parsed = await importer.parseFromBytes(picked.bytes!, picked.name);
      } else {
        return;
      }
      if (!mounted) return;

      final confirmed = await _confirmUpdateFromFile(char, parsed);
      if (!confirmed || !mounted) return;

      final updater = await ref.read(characterCardUpdaterProvider.future);
      final updated = await updater.apply(existing: char, parsed: parsed);
      if (updated.avatarUpdated) {
        bumpAvatarVersion(ref);
      }
      if (mounted) {
        GlazeToast.show(context, 'update_from_file_done'.tr());
      }
    } catch (e) {
      if (mounted) {
        GlazeErrorDialog.show(
          context,
          e,
          prefix: 'error_update_from_file_failed_prefix'.tr(),
        );
      }
    }
  }

  Future<bool> _confirmUpdateFromFile(
    Character existing,
    ParsedCharacterCard parsed,
  ) async {
    final currentName = existing.displayName?.trim().isNotEmpty == true
        ? existing.displayName!.trim()
        : existing.name;
    final incomingName = parsed.character.name;
    final details = <String>[
      if (incomingName.trim().toLowerCase() !=
          existing.name.trim().toLowerCase())
        'update_from_file_name_mismatch'.tr(
          namedArgs: {'incoming': incomingName, 'current': currentName},
        ),
      'update_from_file_confirm_desc'.tr(namedArgs: {'name': incomingName}),
      if (parsed.hasAvatar) 'update_from_file_replaces_avatar'.tr(),
      if (parsed.characterBookData != null)
        'update_from_file_replaces_lorebook'.tr(),
      'update_from_file_keeps_chats'.tr(),
    ];

    final rootNav = Navigator.of(context, rootNavigator: true);
    final confirmed = await GlazeBottomSheet.show<bool>(
      context,
      title: 'action_update_from_file'.tr(),
      bigInfo: BottomSheetBigInfo(
        icon: Icons.upload_file_rounded,
        description: details.join('\n\n'),
      ),
      items: [
        BottomSheetItem(
          icon: Icons.check_rounded,
          label: 'update_from_file_confirm_action'.tr(),
          onTap: () => rootNav.pop(true),
        ),
        BottomSheetItem(
          icon: Icons.close_rounded,
          label: 'action_cancel'.tr(),
          onTap: () => rootNav.pop(false),
        ),
      ],
    );
    return confirmed == true;
  }

  void _confirmDelete(BuildContext context) async {
    final char = widget.isPreview
        ? widget.previewCharacter
        : ref.read(characterByIdProvider(widget.charId));
    if (char == null) return;
    if (!context.mounted) return;

    final rootNav = Navigator.of(context, rootNavigator: true);
    unawaited(
      GlazeBottomSheet.show<void>(
        context,
        title: 'action_delete_char'.tr(),
        bigInfo: BottomSheetBigInfo(
          icon: Icons.delete_outline,
          description:
              '${'confirm_delete_character'.tr().replaceAll('?', '')} "${char.displayName?.trim().isNotEmpty == true ? char.displayName!.trim() : char.name}"?',
        ),
        items: [
          BottomSheetItem(
            label: 'action_delete_msg'.tr(),
            isDestructive: true,
            centered: true,
            onTap: () async {
              await ref.read(charactersProvider.notifier).remove(char.id);
              if (!context.mounted) return;
              _closeSheetAndNavigate('/characters');
            },
          ),
          BottomSheetItem(
            label: 'btn_cancel'.tr(),
            centered: true,
            onTap: () => rootNav.pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleHidden(bool wasHidden) async {
    await ref
        .read(charactersProvider.notifier)
        .setHidden(widget.charId, !wasHidden);
    if (!mounted) return;
    GlazeToast.show(
      context,
      wasHidden ? 'char_unhidden_toast'.tr() : 'char_hidden_toast'.tr(),
    );
    if (!wasHidden) {
      await maybeShowCharacterHidingOnboarding(context);
    }
  }

  /// Label of the variation this sheet shows, or null when the character has no
  /// variations and there is nothing to disambiguate — same rule as the card.
  String? _variationLabelOf(Character char) =>
      _variantCount(char) > 1 ? variantLabel(char) : null;

  /// Number of variations in [char]'s group (1 for a standalone character).
  int _variantCount(Character? char) {
    if (char == null) return 1;
    final groupId = char.variantGroupId.isEmpty ? char.id : char.variantGroupId;
    return ref.read(variantGroupStatsProvider).value?[groupId]?.count ?? 1;
  }

  /// Opens the variations grid for this character's group. Picking a card there
  /// opens that variation's own sheet on top of this one, so nothing comes back.
  void _showVariations(BuildContext context) {
    final char = ref.read(characterByIdProvider(widget.charId));
    final groupId = (char == null || char.variantGroupId.isEmpty)
        ? widget.charId
        : char.variantGroupId;
    showCharacterVariationsSheet(
      context,
      groupId: groupId,
      sourceId: widget.charId,
    );
  }

  /// Import FAB tap. When the previewed character ships attached lorebooks the
  /// user first picks what to pull; otherwise the import starts immediately.
  Future<void> _handleImportTap() async {
    if (widget.importing) return;
    final gate = widget.onBeforeImport;
    if (gate != null && !await gate()) return;
    if (!mounted) return;
    if (_previewHasLorebooks) {
      _showImportOptions();
    } else {
      await widget.onImport?.call(mode: CatalogImportMode.character);
    }
  }

  void _showImportOptions() {
    final rootNav = Navigator.of(context, rootNavigator: true);
    void run(CatalogImportMode mode) {
      rootNav.pop();
      widget.onImport?.call(mode: mode);
    }

    GlazeBottomSheet.show<void>(
      context,
      title: 'catalog_import_options_title'.tr(),
      items: [
        BottomSheetItem(
          icon: Icons.auto_stories_outlined,
          label: 'catalog_import_with_lorebooks'.tr(),
          hint: 'catalog_import_with_lorebooks_hint'.tr(),
          onTap: () => run(CatalogImportMode.characterAndLorebooks),
        ),
        BottomSheetItem(
          icon: Icons.person_outline_rounded,
          label: 'catalog_import_char_only'.tr(),
          hint: 'catalog_import_char_only_hint'.tr(),
          onTap: () => run(CatalogImportMode.character),
        ),
        // Lorebooks on their own: the character is already in the library (or
        // the user only wants the world info), so nothing is added to it.
        BottomSheetItem(
          icon: Icons.menu_book_outlined,
          label: 'catalog_import_lorebooks_only'.tr(),
          hint: 'catalog_import_lorebooks_only_hint'.tr(),
          onTap: () => run(CatalogImportMode.lorebooks),
        ),
      ],
    );
  }

  /// Opens a chat with [cId], asking only which *session* to open.
  ///
  /// It no longer asks which variation: this sheet now belongs to exactly one
  /// variation (the library opens the variations grid first, and picking a card
  /// there opens that variation's sheet), so a prompt here would be the same
  /// question twice.
  Future<void> _openChat(BuildContext context, String cId) async {
    // The same picker the magic drawer opens — see `showSessionPickerSheet`.
    // This sheet used to list bare "Session #N" entries with a message count
    // and no name, preview, time or actions, which made the same list look
    // like two different features depending on where you opened it.
    //
    // The picker resolves after its own route is gone; the outer
    // CharacterDetailScreen modal is popped exactly once afterwards. Two
    // chained Navigator.pop() calls (one immediate + one via
    // addPostFrameCallback) race against the inner sheet's exit animation and
    // can drop the route on the floor.
    final result = await showSessionPickerSheet(context, charId: cId);
    if (result == null || !context.mounted) return;

    if (result.action == SessionPickerAction.importChat) {
      unawaited(_importChat(cId));
      return;
    }

    final String route;
    if (result.action == SessionPickerAction.newSession) {
      // `?new=1` asks the chat screen to *add* a session; a character with none
      // yet gets its first one from the plain route instead. Re-read the count
      // here rather than before the sheet — the picker can delete sessions.
      final hasSessions =
          (await ref
                  .read(chatSessionOpsProvider.notifier)
                  .getSessionMetadataByCharacter(cId))
              .isNotEmpty;
      if (!context.mounted) return;
      route = hasSessions ? '/chat/$cId?new=1' : '/chat/$cId';
    } else {
      route = '/chat/$cId?session=${result.session!.sessionIndex}';
    }
    Navigator.of(context, rootNavigator: true).pop<String>(route);
  }

  Future<void> _importChat(String charId) async {
    final result = await FilePicker.pickFiles(
      type: Platform.isIOS ? FileType.any : FileType.custom,
      allowedExtensions: Platform.isIOS ? null : ['jsonl', 'json'],
      allowMultiple: false,
      withData: false,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final filePath = file.path;
    try {
      ChatImportSaveResult saveResult;
      if (file.bytes != null) {
        final importResult = importChatFromJsonlString(
          utf8.decode(file.bytes!),
        );
        saveResult = await ref
            .read(chatActionsServiceProvider)
            .importChatFromResult(charId, importResult);
      } else if (filePath != null) {
        saveResult = await ref
            .read(chatActionsServiceProvider)
            .importChat(charId, filePath);
      } else {
        return;
      }
      if (!mounted) return;
      final count = saveResult.count;
      final sessionIndex = saveResult.sessionIndex;
      GlazeToast.show(
        context,
        count == 0 ? 'no_results'.tr() : 'import_success'.tr(),
      );
      if (count > 0 && sessionIndex != null) {
        // The inner "Open chat" sheet was already popped (with the value
        // 'import') before _importChat ran, so only the outer
        // CharacterDetailScreen modal remains. Pop it once, returning the chat
        // route so the launcher (_showDetailSheet) navigates via context.go.
        // Using _closeSheetAndNavigate here popped twice — the first pop closed
        // the modal with a null result, so the launcher never navigated and the
        // chat opened as a blank dark screen.
        Navigator.of(
          context,
          rootNavigator: true,
        ).pop<String>('/chat/$charId?session=$sessionIndex');
      }
    } catch (e) {
      if (mounted) {
        GlazeErrorDialog.show(
          context,
          e,
          prefix: '${'settings_err_failed'.tr()} ',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final charactersAsync = widget.isPreview
        ? const AsyncData<List<Character>>(<Character>[])
        : ref.watch(charactersProvider);
    final char = widget.isPreview
        ? widget.previewCharacter
        : ref.watch(characterByIdProvider(widget.charId));

    return SheetView(
      floating: _buildFloatingHeader(char),
      bodyPadding: EdgeInsets.zero,
      body: _buildBody(charactersAsync, char),
      floatingActionButton: char == null
          ? null
          : widget.isPreview
          ? _ImportFab(
              importing: widget.importing,
              phase: widget.importPhase,
              onTap: _handleImportTap,
            )
          : _ChatFab(onTap: () => _openChat(context, char.id)),
    );
  }

  Widget _buildBody(
    AsyncValue<List<Character>> charactersAsync,
    Character? char,
  ) {
    if (!widget.isPreview && charactersAsync.isLoading && char == null) {
      return const Center(child: GlazeSpinner());
    }
    if (char == null) {
      return Center(
        child: Text(
          'no_results'.tr(),
          style: TextStyle(color: context.cs.onSurface),
        ),
      );
    }
    final safeBottom = MediaQuery.of(context).padding.bottom;
    final tabs = _detailTabs(context);
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeroSection(
              character: char,
              previewAvatarUrl: widget.previewAvatarUrl,
              blurNsfw: _blurNsfwActive,
              // An in-app creator screen wins over the external link: the
              // author line is the same affordance either way, it just lands
              // somewhere better when the source has a page for it.
              authorUrl: widget.onOpenCreator != null
                  ? _inAppAuthorTarget
                  : widget.previewAuthorUrl,
              onOpenAuthor: widget.onOpenCreator != null
                  ? (_) => widget.onOpenCreator!()
                  : _openExternal,
              variationLabel: _variationLabelOf(char),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: GlazeTabBar(
                tabs: tabs,
                activeIndex: _activeTabIndex,
                onChanged: _onTabChanged,
              ),
            ),
            SwipeTabSwitcher(
              index: _activeTabIndex,
              length: tabs.length,
              onChanged: _onTabChanged,
              child: TabSlideSwitcher(
                index: _activeTabIndex,
                child: _buildTabContent(char),
              ),
            ),
            SizedBox(height: 100 + safeBottom),
          ],
        ),
      ),
    );
  }

  Widget _buildTabContent(Character char) {
    if (_activeTabIndex == 2) {
      // Gallery. In preview mode the character is not in the DB, so the entries
      // come from the in-memory card instead of a query that would find nothing.
      return KeyedSubtree(
        key: const ValueKey('gallery'),
        child: CharacterGalleryView(
          charId: widget.charId,
          shrinkWrap: true,
          entries: widget.isPreview ? char.gallery : null,
        ),
      );
    }
    if (_activeTabIndex == 0) {
      // Info tab: bio/tags, with the character's comments folded in below it.
      return KeyedSubtree(
        key: const ValueKey('info'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _InfoTab(
              character: char,
              blurNsfwImages: _blurNsfwActive,
            ),
            if (_hasDatacatCommunity) ...[
              _TabSectionHeader(
                icon: Icons.forum_outlined,
                label: 'section_community'.tr(),
              ),
              DatacatCommunitySection(args: widget.datacatCommunityArgs!),
            ],
            if (_hasComments) ...[
              _TabSectionHeader(
                icon: Icons.forum_outlined,
                label: 'section_comments'.tr(),
              ),
              CatalogCommentsView(
                comments: _comments,
                loading: _commentsLoading,
                hasMore: _commentsHasMore,
                error: _commentsError,
                onRetry: _loadMoreComments,
              ),
            ],
          ],
        ),
      );
    }
    // Prompt Blocks tab: prompt accordions, with the lorebooks folded in below.
    return KeyedSubtree(
      key: const ValueKey('prompts'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PromptsTab(character: char),
          if (_hasLorebooks) ...[
            _TabSectionHeader(
              icon: Icons.menu_book_outlined,
              label: 'section_lorebooks'.tr(),
            ),
            JanitorLorebooksTab(args: widget.janitorLorebookArgs!),
          ],
        ],
      ),
    );
  }

  Widget _buildFloatingHeader(Character? char) {
    final safeTop = MediaQueryData.fromView(View.of(context)).padding.top;
    return IgnorePointer(
      ignoring: char == null,
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(top: safeTop + 12, left: 16, right: 16),
          child: Row(
            children: [
              _DetailHeaderButton(
                icon: Icons.arrow_back,
                onTap: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/characters');
                  }
                },
              ),
              const Spacer(),
              if (!widget.isPreview && char != null)
                _DetailHeaderButton(
                  icon: Icons.more_vert_rounded,
                  onTap: _openActionsMenu,
                )
              else if (widget.isPreview &&
                  char != null &&
                  (widget.previewBlurNsfwImages ||
                      widget.previewSourceUrl != null))
                _DetailHeaderButton(
                  icon: Icons.more_vert_rounded,
                  onTap: _openPreviewActionsMenu,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Chat FAB ──────────────────────────────────────────────────────────────

class _ChatFab extends StatelessWidget {
  final VoidCallback onTap;
  const _ChatFab({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GlazeFab(
      icon: Icons.chat_bubble_rounded,
      label: 'btn_open_chat'.tr(),
      tooltip: 'btn_open_chat'.tr(),
      onTap: onTap,
    );
  }
}

class _ImportFab extends StatelessWidget {
  final bool importing;
  final String? phase;
  final VoidCallback onTap;
  const _ImportFab({required this.importing, this.phase, required this.onTap});

  @override
  Widget build(BuildContext context) {
    // Busy, the label says what is happening and the line under it which step
    // of it — the raw extractor step alone ("configuring proxy") did not say
    // that an import was running at all.
    final step = importing ? janitorPhaseLabel(phase) : '';
    return GlazeFab(
      icon: Icons.download_rounded,
      label: importing
          ? 'catalog_import_busy'.tr()
          : 'catalog_import'.tr(),
      subtitle: step.isEmpty ? null : step,
      tooltip: 'catalog_import'.tr(),
      busy: importing,
      onTap: onTap,
    );
  }
}

// ─── Hero ──────────────────────────────────────────────────────────────────

class _DetailHeaderButton extends ConsumerStatefulWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _DetailHeaderButton({required this.icon, this.onTap});

  @override
  ConsumerState<_DetailHeaderButton> createState() =>
      _DetailHeaderButtonState();
}

class _DetailHeaderButtonState extends ConsumerState<_DetailHeaderButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _press = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 80),
      reverseDuration: const Duration(milliseconds: 150),
    );
    _scale = Tween<double>(
      begin: 1.0,
      end: 0.82,
    ).animate(CurvedAnimation(parent: _press, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preset = ref.watch(themeProvider.select((s) => s.activePreset));
    return MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(
      onTap: widget.onTap,
      onTapDown: widget.onTap != null ? (_) => _press.forward() : null,
      onTapUp: widget.onTap != null ? (_) => _press.reverse() : null,
      onTapCancel: widget.onTap != null ? () => _press.reverse() : null,
      child: ScaleTransition(
        scale: _scale,
        child: SizedBox(
          width: 40,
          height: 40,
          child: GlassSurface(
            borderRadius: BorderRadius.circular(20),
            tint: context.cs.surface,
            border: _detailHeaderBorder(context, preset),
            child: Center(
              child: Icon(widget.icon, color: context.cs.primary, size: 20),
            ),
          ),
        ),
      ),
    ));
  }
}

class _HeroSection extends StatelessWidget {
  final Character character;
  final String? previewAvatarUrl;

  /// Draw the hero image through [NsfwBlur]. Only ever set on an adult catalog
  /// preview while the blur setting is on.
  final bool blurNsfw;
  final String? authorUrl;
  final void Function(String url)? onOpenAuthor;

  /// Name of the variation this sheet belongs to, or null when the character
  /// has none. Shown as a plain chip above the name, mirroring the card you
  /// arrived from; it is a label, not a control — the sheet is already the
  /// variation it names.
  final String? variationLabel;

  const _HeroSection({
    required this.character,
    this.previewAvatarUrl,
    this.blurNsfw = false,
    this.authorUrl,
    this.onOpenAuthor,
    this.variationLabel,
  });

  String get _displayName {
    final displayName = character.displayName?.trim();
    return (displayName != null && displayName.isNotEmpty)
        ? displayName
        : character.name;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 310,
      width: double.infinity,
      child: MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(
        onTap: () {
          ImageProvider? provider;
          if (previewAvatarUrl != null && previewAvatarUrl!.isNotEmpty) {
            provider = CachedNetworkImageProvider(previewAvatarUrl!);
          } else if (character.avatarPath != null &&
              character.avatarPath!.isNotEmpty) {
            provider = FileImage(
              File(resolveGlazeFilePath(character.avatarPath!)!),
            );
          }
          if (provider != null) {
            ImageViewer.show(
              context,
              imageProvider: provider,
              description: _displayName,
            );
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            NsfwBlur(enabled: blurNsfw, child: _buildImage()),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.35, 0.60, 1.0],
                  colors: [
                    Colors.transparent,
                    Color(0x33000000),
                    Color(0xBF000000),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (variationLabel != null) ...[
                    VariationChip(name: variationLabel!, maxWidth: 180),
                    const SizedBox(height: 6),
                  ],
                  _HeroName(name: _displayName),
                  if (character.creator != null &&
                      character.creator!.isNotEmpty)
                    _buildAuthorLabel(context),
                ],
              ),
            ),
          ],
        ),
      ),
    ));
  }

  Widget _buildAuthorLabel(BuildContext context) {
    final hasLink =
        authorUrl != null && authorUrl!.isNotEmpty && onOpenAuthor != null;
    final label = Text(
      '@${character.creator}',
      style: TextStyle(
        fontSize: 13,
        color: hasLink ? context.cs.primary : _kText50,
        fontWeight: hasLink ? FontWeight.w600 : FontWeight.w400,
        shadows: const [Shadow(blurRadius: 3, color: Color(0xCC000000))],
      ),
    );
    if (!hasLink) return label;
    return MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(
      onTap: () => onOpenAuthor!(authorUrl!),
      behavior: HitTestBehavior.opaque,
      child: label,
    ));
  }

  Widget _buildImage() {
    if (previewAvatarUrl != null && previewAvatarUrl!.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: previewAvatarUrl!,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        placeholder: (_, _) => _HeroPlaceholder(name: _displayName),
        errorWidget: (_, _, _) => _HeroPlaceholder(name: _displayName),
      );
    }
    if (character.avatarPath != null && character.avatarPath!.isNotEmpty) {
      return Image.file(
        File(resolveGlazeFilePath(character.avatarPath!)!),
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        errorBuilder: (_, _, _) => _HeroPlaceholder(name: _displayName),
      );
    }
    return _HeroPlaceholder(name: _displayName);
  }
}

/// The character's name over the hero image.
///
/// The caption column is pinned to the *bottom* of a fixed-height image, so
/// every extra line a long name wraps onto pushes the name upward — past the
/// top of the hero and under the back button. This caps it at
/// [_kHeroNameMaxLines] and, when the name needs more room than that, scrolls
/// it from the top to the bottom and starts over instead of growing.
class _HeroName extends StatefulWidget {
  final String name;

  const _HeroName({required this.name});

  @override
  State<_HeroName> createState() => _HeroNameState();
}

const _kHeroNameMaxLines = 2;
const _kHeroNameStyle = TextStyle(
  fontSize: 22,
  fontWeight: FontWeight.w700,
  color: Colors.white,
  shadows: [Shadow(blurRadius: 6, color: Color(0xCC000000))],
);

/// How long the name rests at each end before the next leg of the loop.
const _kHeroNameHold = Duration(milliseconds: 1600);

/// Scroll speed, in logical pixels per second. Slow enough to read.
const _kHeroNameSpeed = 26.0;

/// Measures a hero name capped to [maxLines] and reports the height of that
/// cap ([viewport]) plus how much taller the name is than the cap ([overflow]).
///
/// The measurement has to use the *rendered* style and text scale. A bare
/// [TextPainter] ignores both the ambient [DefaultTextStyle] (which [Text]
/// merges in, including any `height`) and the accessibility text scale [Text]
/// applies — so at a larger system font the painter thinks a name needs two
/// lines while it is really laid out taller, and the fixed clip cuts through
/// the second line.
({double viewport, double overflow}) measureHeroName({
  required String name,
  required TextStyle style,
  required double maxWidth,
  required ui.TextDirection textDirection,
  required TextScaler textScaler,
  int maxLines = _kHeroNameMaxLines,
}) {
  final painter = TextPainter(
    text: TextSpan(text: name, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout(maxWidth: maxWidth);
  final viewport = painter.preferredLineHeight * maxLines;
  final overflow = painter.height - viewport;
  painter.dispose();
  return (viewport: viewport, overflow: overflow);
}

/// Where the name sits in its loop after [elapsedMs]: held at the top for
/// [holdMs], scrolled down over [scrollMs], held at the bottom for another
/// [holdMs], then back to the top. Returns the distance scrolled, from 0 to
/// [overflow].
double heroNameScrollOffset({
  required double elapsedMs,
  required double overflow,
  required double holdMs,
  required double scrollMs,
}) {
  if (overflow <= 0 || scrollMs <= 0) return 0;
  final t = elapsedMs % (holdMs * 2 + scrollMs);
  if (t < holdMs) return 0;
  if (t >= holdMs + scrollMs) return overflow;
  return overflow * ((t - holdMs) / scrollMs);
}

class _HeroNameState extends State<_HeroName>
    with SingleTickerProviderStateMixin {
  late final _ticker = createTicker(_onTick);

  /// Milliseconds since the ticker started. A plain notifier rather than
  /// setState: the offset changes every frame and nothing else in the hero
  /// needs to rebuild for it.
  final ValueNotifier<double> _elapsedMs = ValueNotifier(0);

  void _onTick(Duration elapsed) {
    _elapsedMs.value = elapsed.inMicroseconds / 1000.0;
  }

  /// Whether the name is long enough to scroll is known only once it has been
  /// laid out, so the ticker is started (and stopped again) after the frame
  /// that measured it rather than from [initState].
  void _setTicking(bool ticking) {
    if (ticking == _ticker.isActive) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ticking == _ticker.isActive) return;
      if (ticking) {
        _ticker.start();
      } else {
        _ticker.stop();
        _elapsedMs.value = 0;
      }
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _elapsedMs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A reader who has asked the platform to reduce motion gets the name
    // clipped to the same height instead — still better than a name climbing
    // off the top of the image. Battery Saver is deliberately *not* consulted:
    // it defaults to on, so honouring it here would leave the overflowing name
    // unreadable for almost everyone, and this ticker only runs while a sheet
    // whose name actually overflows is on screen.
    final animate = !MediaQuery.disableAnimationsOf(context);
    // Match what [Text] actually renders: the ambient style merged with the
    // hero style, at the ambient text scale.
    final style = DefaultTextStyle.of(context).style.merge(_kHeroNameStyle);

    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = measureHeroName(
          name: widget.name,
          style: style,
          maxWidth: constraints.maxWidth,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        );

        final text = Text(widget.name, style: style);
        if (layout.overflow <= 0.5) {
          _setTicking(false);
          return text;
        }

        // The text has to lay out at its full height inside the capped box:
        // squeezed to the viewport, [Text] clips its own paint to that height
        // and the scroll would only move the already-cut-off first lines.
        final clipped = SizedBox(
          height: layout.viewport,
          child: OverflowBox(
            alignment: AlignmentDirectional.topStart,
            minHeight: 0,
            maxHeight: double.infinity,
            child: text,
          ),
        );
        if (!animate) {
          _setTicking(false);
          return ClipRect(child: clipped);
        }

        _setTicking(true);
        final scrollMs = layout.overflow / _kHeroNameSpeed * 1000.0;
        final holdMs = _kHeroNameHold.inMilliseconds.toDouble();

        return ClipRect(
          child: ValueListenableBuilder<double>(
            valueListenable: _elapsedMs,
            child: clipped,
            builder: (context, elapsed, child) => Transform.translate(
              offset: Offset(
                0,
                -heroNameScrollOffset(
                  elapsedMs: elapsed,
                  overflow: layout.overflow,
                  holdMs: holdMs,
                  scrollMs: scrollMs,
                ),
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _HeroPlaceholder extends StatelessWidget {
  final String name;
  const _HeroPlaceholder({required this.name});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0x14C42A4A),
      child: Center(
        child: Text(
          name.isNotEmpty ? name[0].toUpperCase() : '?',
          style: const TextStyle(
            fontSize: 64,
            fontWeight: FontWeight.w700,
            color: _kText35,
          ),
        ),
      ),
    );
  }
}

// ─── Folded-in section header ────────────────────────────────────────────────

/// Header that separates a folded-in section (comments under the Info tab,
/// lorebooks under the Prompt Blocks tab) from the tab's primary content.
class _TabSectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  const _TabSectionHeader({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Row(
        children: [
          Icon(icon, size: 15, color: context.cs.primary),
          const SizedBox(width: 8),
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.77,
              color: context.cs.primary,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Info tab ──────────────────────────────────────────────────────────────

class _InfoTab extends StatelessWidget {
  final Character character;
  final bool blurNsfwImages;
  const _InfoTab({required this.character, this.blurNsfwImages = false});

  @override
  Widget build(BuildContext context) {
    final tags = character.tags;
    final notes = character.creatorNotes;
    final hasNotes = notes != null && notes.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: tags.map((t) => _TagChip(tag: t)).toList(),
            ),
          ),
        if (hasNotes) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Text(
              'label_description'.tr().toUpperCase(),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.77,
                color: _kText35,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: _BioMarkdown(
              notes,
              // Rebuild the markdown when the blur is toggled so the image
              // builder is re-run instead of keeping the blurred subtree.
              key: ValueKey('bio-blur-$blurNsfwImages'),
              blurImages: blurNsfwImages,
            ),
          ),
        ],
        if (tags.isEmpty && !hasNotes)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Text(
                'no_preview_available'.tr(),
                style: const TextStyle(color: _kText35),
              ),
            ),
          ),
      ],
    );
  }
}

/// Renders a character bio (JanitorAI `creatorNotes`, which is HTML) inside the
/// site's default markdown block. HTML is converted to markdown, then split into
/// alignment runs ([splitBioAlignment]) so each `<p style="text-align:…">` gets
/// its own `GptMarkdown` with the matching `textAlign` — unaligned text stays
/// left, exactly as before. gpt_markdown has no block-alignment of its own, so
/// this keeps alignment out of its parser (worst case: a run isn't centred).
class _BioMarkdown extends StatelessWidget {
  final String notes;
  final bool blurImages;
  const _BioMarkdown(this.notes, {super.key, this.blurImages = false});

  TextAlign? _mapAlign(String a) {
    switch (a) {
      case 'center':
        return TextAlign.center;
      case 'right':
        return TextAlign.right;
      case 'justify':
        return TextAlign.justify;
      default:
        return null;
    }
  }

  Widget _segment(BuildContext context, BioSegment seg) {
    return GptMarkdown(
      seg.text,
      textAlign: _mapAlign(seg.align),
      style: const TextStyle(fontSize: 13.5, height: 1.55, color: _kText75),
      onLinkTap: (url, title) async {
        final uri = Uri.tryParse(url);
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      },
      imageBuilder: (context, url, width, height) =>
          _bioImageBuilder(context, url, width, height, blur: blurImages),
      // A custom inlineComponents list replaces gpt_markdown's built-in inline
      // set, so emphasis parsers are listed explicitly. LinkedImageMd MUST come
      // before LinkMd (see its doc). Colours are left null so emphasis inherits
      // the bio text colour.
      inlineComponents: [
        HtmlColorMd(),
        GlowTextMd(),
        ColorGlowTextMd(),
        GradientTextMd(),
        BackgroundTextMd(),
        ColoredBoldMd(),
        ColoredUnderscoreBoldMd(),
        ColoredItalicMd(),
        ColoredUnderscoreItalicMd(),
        LinkedImageMd(),
        LinkMd(),
        ImageMd(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final md = hasHtmlTags(notes) ? htmlToMarkdown(notes) : notes;
    final segments = splitBioAlignment(md);
    // The bio is selectable so its text can be copied; gpt_markdown's rich
    // text only joins a selection when a [SelectionArea] is above it.
    return SelectionArea(
      child: Container(
        // JanitorAI's default bio block (`.characterInfoMarkdownContent`):
        // translucent black panel, faint purple border, rounded, 1rem pad.
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0x7B000000),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0x1A8B5CF6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < segments.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _segment(context, segments[i]),
            ],
          ],
        ),
      ),
    );
  }
}

/// Shared image renderer for bio markdown: network (`http`/`https`), `data:`
/// URIs, and local files. Used by every bio segment's `GptMarkdown`. When
/// [blur] is set (an adult catalog preview with the blur setting on), the image
/// is drawn through [NsfwBlur] before it is clipped.
Widget _bioImageBuilder(
  BuildContext context,
  String url,
  double? width,
  double? height, {
  bool blur = false,
}) {
  if (url.startsWith('http://') || url.startsWith('https://')) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: NsfwBlur(
        enabled: blur,
        child: CachedNetworkImage(
          imageUrl: url,
          width: width,
          height: height,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
  if (url.startsWith('data:')) {
    final commaIdx = url.indexOf(',');
    if (commaIdx > 0) {
      try {
        final bytes = Uri.parse(url).data!.contentAsBytes();
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: NsfwBlur(
            enabled: blur,
            child: Image.memory(
              bytes,
              width: width,
              height: height,
              fit: BoxFit.contain,
            ),
          ),
        );
      } catch (_) {}
    }
  }
  final file = File(url);
  if (file.existsSync()) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: NsfwBlur(
        enabled: blur,
        child: Image.file(
          file,
          width: width,
          height: height,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
  return const SizedBox.shrink();
}

class _TagChip extends StatelessWidget {
  final String tag;
  const _TagChip({required this.tag});

  @override
  Widget build(BuildContext context) {
    final Color bg, fg, border;
    if (tag == 'NSFW') {
      bg = _kNsfwBg;
      fg = _kNsfw;
      border = _kNsfwBorder;
    } else if (tag == 'SFW') {
      bg = _kSfwBg;
      fg = _kSfw;
      border = _kSfwBorder;
    } else if (tag.startsWith('#')) {
      bg = const Color(0x1A00FFFF);
      fg = const Color(0xFF00CCCC);
      border = const Color(0x3300FFFF);
    } else {
      bg = _kAccentDim;
      fg = context.cs.primary;
      border = _kAccentBorder;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Text(
        tag,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

// ─── Prompts tab ───────────────────────────────────────────────────────────

class _PromptsTab extends StatefulWidget {
  final Character character;
  const _PromptsTab({required this.character});

  @override
  State<_PromptsTab> createState() => _PromptsTabState();
}

class _PromptsTabState extends State<_PromptsTab> {
  final Map<String, bool> _expanded = {};

  List<({String key, String label, String text})> get _sections {
    final c = widget.character;
    return [
      (
        key: 'description',
        label: 'label_description'.tr(),
        text: c.description ?? '',
      ),
      (
        key: 'personality',
        label: 'label_personality'.tr(),
        text: c.personality ?? '',
      ),
      (key: 'scenario', label: 'label_scenario'.tr(), text: c.scenario ?? ''),
      (
        key: 'appearance',
        label: 'label_appearance'.tr(),
        text: c.appearance ?? '',
      ),
      (
        key: 'mesExample',
        label: 'label_mes_example'.tr(),
        text: c.mesExample ?? '',
      ),
      (
        key: 'systemPrompt',
        label: 'role_system'.tr(),
        text: c.systemPrompt ?? '',
      ),
      (
        key: 'postHistory',
        label: 'role_system'.tr(),
        text: c.postHistoryInstructions ?? '',
      ),
    ].where((s) => s.text.isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) {
    final sections = _sections;
    final firstMessages = characterFirstMessages(widget.character);

    return Column(
      children: [
        ...sections.map(
          (s) => _AccordionCard(
            key: ValueKey(s.key),
            label: s.label,
            text: s.text,
            expanded: _expanded[s.key] ?? false,
            onToggle: () =>
                setState(() => _expanded[s.key] = !(_expanded[s.key] ?? false)),
          ),
        ),
        if (firstMessages.isNotEmpty)
          _FirstMessagesCard(
            key: const ValueKey('firstMessages'),
            messages: firstMessages,
            expanded: _expanded['firstMessages'] ?? false,
            onToggle: () => setState(
              () => _expanded['firstMessages'] =
                  !(_expanded['firstMessages'] ?? false),
            ),
            isMessageExpanded: (n) => _expanded['firstMessage_$n'] ?? false,
            onToggleMessage: (n) => setState(
              () => _expanded['firstMessage_$n'] =
                  !(_expanded['firstMessage_$n'] ?? false),
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// The opening lines a character carries, numbered the way the character
/// editor numbers them: slot 1 is `firstMes`, the alternate greetings follow.
/// Empty slots are dropped but do not renumber the ones after them, so the
/// message shown as "#3" in the sheet is the one the editor opens as "#3".
List<({int number, String text})> characterFirstMessages(Character c) {
  final all = [c.firstMes ?? '', ...c.alternateGreetings];
  return [
    for (var i = 0; i < all.length; i++)
      if (all[i].isNotEmpty) (number: i + 1, text: all[i]),
  ];
}

/// Every opening line in one card instead of one loose card per greeting, each
/// numbered `First message #N`. The old layout gave the character's own first
/// message a different label from the alternates that follow it, and labelled
/// those with the *placeholder* string, ellipsis and all ("Greeting... 2").
class _FirstMessagesCard extends StatelessWidget {
  final List<({int number, String text})> messages;
  final bool expanded;
  final VoidCallback onToggle;
  final bool Function(int number) isMessageExpanded;
  final ValueChanged<int> onToggleMessage;

  const _FirstMessagesCard({
    super.key,
    required this.messages,
    required this.expanded,
    required this.onToggle,
    required this.isMessageExpanded,
    required this.onToggleMessage,
  });

  @override
  Widget build(BuildContext context) {
    // A character with a single opening line has nothing to choose between, so
    // opening the card shows it rather than asking for a second tap.
    final single = messages.length == 1;
    return _AccordionShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AccordionHeader(
            label: 'label_first_messages'.tr(),
            expanded: expanded,
            onToggle: onToggle,
            badge: messages.length > 1 ? '${messages.length}' : null,
          ),
          AnimatedCrossFade(
            crossFadeState: expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 280),
            sizeCurve: Curves.easeOutCubic,
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final m in messages)
                  _FirstMessageRow(
                    key: ValueKey(m.number),
                    number: m.number,
                    text: m.text,
                    expanded: single || isMessageExpanded(m.number),
                    onToggle: single ? null : () => onToggleMessage(m.number),
                  ),
                const SizedBox(height: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One opening line inside [_FirstMessagesCard]. Collapsible in its own right —
/// a character with a dozen greetings is a wall of text otherwise — unless it
/// is the only one, in which case [onToggle] is null and it stays open.
class _FirstMessageRow extends StatelessWidget {
  final int number;
  final String text;
  final bool expanded;
  final VoidCallback? onToggle;

  const _FirstMessageRow({
    super.key,
    required this.number,
    required this.text,
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 1, thickness: 1, color: _kBorderLine),
        GestureDetector(
          onTap: onToggle,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'label_first_message_n'.tr(args: ['$number']),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                      color: _kText50,
                    ),
                  ),
                ),
                if (onToggle != null)
                  AnimatedRotation(
                    turns: expanded ? 0.0 : 0.5,
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    child: const Icon(
                      Icons.keyboard_arrow_up_rounded,
                      color: _kText35,
                      size: 20,
                    ),
                  ),
              ],
            ),
          ),
        ),
        _CollapsibleText(text: text, expanded: expanded),
      ],
    );
  }
}

class _AccordionCard extends StatelessWidget {
  final String label;
  final String text;
  final bool expanded;
  final VoidCallback onToggle;

  const _AccordionCard({
    super.key,
    required this.label,
    required this.text,
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return _AccordionShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AccordionHeader(
            label: label,
            expanded: expanded,
            onToggle: onToggle,
          ),
          _CollapsibleText(text: text, expanded: expanded),
        ],
      ),
    );
  }
}

/// The card the prompt accordions are drawn on.
class _AccordionShell extends StatelessWidget {
  final Widget child;

  const _AccordionShell({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      decoration: BoxDecoration(
        color: _kSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorderLine),
      ),
      child: child,
    );
  }
}

/// Title row of a prompt accordion: the label, an optional count, and the
/// chevron that turns as the card opens.
class _AccordionHeader extends StatelessWidget {
  final String label;
  final bool expanded;
  final VoidCallback onToggle;
  final String? badge;

  const _AccordionHeader({
    required this.label,
    required this.expanded,
    required this.onToggle,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(
      onTap: onToggle,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label.toUpperCase(),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.65,
                  color: context.cs.primary,
                ),
              ),
            ),
            if (badge != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: _kAccentDim,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _kAccentBorder),
                ),
                child: Text(
                  badge!,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: context.cs.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            AnimatedRotation(
              turns: expanded ? 0.0 : 0.5,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              child: const Icon(
                Icons.keyboard_arrow_up_rounded,
                color: _kText50,
                size: 24,
              ),
            ),
          ],
        ),
      ),
    ));
  }
}

/// Body of a prompt accordion: a faded three-line taste when closed, the whole
/// selectable text when open.
class _CollapsibleText extends StatelessWidget {
  final String text;
  final bool expanded;

  const _CollapsibleText({required this.text, required this.expanded});

  @override
  Widget build(BuildContext context) {
    return AnimatedCrossFade(
      crossFadeState: expanded
          ? CrossFadeState.showSecond
          : CrossFadeState.showFirst,
      duration: const Duration(milliseconds: 280),
      sizeCurve: Curves.easeOutCubic,
      firstChild: ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.45, 1.0],
          colors: [Colors.white, Colors.transparent],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Text(
            text,
            maxLines: 3,
            overflow: TextOverflow.clip,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: _kText75,
            ),
          ),
        ),
      ),
      secondChild: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: SelectableText(
          text,
          style: const TextStyle(
            fontSize: 13.5,
            height: 1.55,
            color: _kText75,
          ),
        ),
      ),
    );
  }
}
