import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/character.dart';
import '../../../core/utils/error_format.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/glaze_error_dialog.dart';
import '../../../shared/widgets/glaze_spinner.dart';
import '../../character_list/character_detail_screen.dart';
import '../../settings/app_settings_provider.dart';
import '../catalog_models.dart';
import '../catalog_provider.dart';
import '../chub_account_provider.dart';
import '../janitor_account_provider.dart';
import '../services/catalog_creators.dart';
import '../services/chub_provider.dart';
// `ExtractionResult` here is DataCat's own; the one this file uses is
// JanitorExtractor's, so the DataCat name is hidden to keep it unambiguous.
import '../services/datacat_provider.dart' hide ExtractionResult;
import '../services/janitor_extractor.dart';
import '../services/datacat/datacat_cards.dart';
import '../services/janitor_provider.dart';
import '../services/janitor_public_lorebook.dart';
import '../services/janitor_waiting_room.dart';
import '../services/janitor_webview_proxy.dart';
import '../services/janny_provider.dart';
import '../third_party_providers_provider.dart';
import 'catalog_creator_screen.dart';
import 'chub_login_sheet.dart';
import 'datacat_phase_label.dart';
import 'janitor_login_sheet.dart';
import 'janitor_lorebook_capture_sheet.dart';
import 'janitor_refused_sheet.dart';
import 'datacat/datacat_community_section.dart';
import 'datacat/datacat_verification_sheet.dart';
import 'janitor_lorebooks_tab.dart';

/// Thrown when a JanitorAI card could be read from neither source because its
/// creator restricted it to logged-in visitors and DataCat has no copy.
class _JanitorLoginRequired implements Exception {
  const _JanitorLoginRequired();
}

/// Fetches a catalog item's full character data and presents
/// `CharacterDetailScreen` in preview mode (Import FAB, no destructive
/// actions).
class CatalogDetailLauncher extends ConsumerStatefulWidget {
  final CatalogItem item;
  final CatalogProvider provider;

  const CatalogDetailLauncher({
    super.key,
    required this.item,
    required this.provider,
  });

  @override
  ConsumerState<CatalogDetailLauncher> createState() =>
      _CatalogDetailLauncherState();
}

class _CatalogDetailLauncherState
    extends ConsumerState<CatalogDetailLauncher> {
  DownloadedCharacter? _downloaded;
  String? _error;
  bool _importing = false;
  String? _importPhase;

  /// Set once the user has seen the "proxies are forbidden" sheet and asked for
  /// the public part anyway, so the import that follows skips the capture that
  /// cannot work instead of showing the same sheet again.
  bool _refusalAcknowledged = false;

  /// Progress text for the initial load, set only while the DataCat copy of a
  /// closed JanitorAI card is being fetched — that one can take a while.
  String? _loadPhase;

  /// Raw JanitorAI metadata (only for the janitor provider) — drives the
  /// public-vs-closed decision and the Lorebooks tab.
  Map<String, dynamic>? _janitorMeta;
  bool _definitionPublic = false;

  /// The creator restricted this card to logged-in visitors, we are not one,
  /// and DataCat has no copy either — so there is nothing to preview and the
  /// notice replaces the card.
  bool _loginRequired = false;

  /// chub.ai refused this character to us in the visitor's region; drives the
  /// sign-in / verify-age notice. See [ChubAccessRestricted].
  ChubAccessRestricted? _chubRestricted;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    // A retry starts from scratch: a DataCat miss last time (or a login that
    // has happened since) must not be remembered as settled.
    _datacatTried = false;
    _datacatResult = null;
    try {
      DownloadedCharacter result;
      switch (widget.provider) {
        case CatalogProvider.janitor:
          result = await _fetchJanitorCard();
        case CatalogProvider.janny:
          result = await jannyFetchCharacter(widget.item.id, widget.item.slug);
        case CatalogProvider.datacat:
          result = await _fetchDatacatCard();
        case CatalogProvider.chub:
          result = await chubGetCharacter(
            widget.item.fullPath ?? widget.item.id,
            apiKey: ref.read(chubAccountProvider).apiKey,
          );
      }
      if (mounted) setState(() => _downloaded = result);
    } on _JanitorLoginRequired {
      if (mounted) setState(() => _loginRequired = true);
    } on ChubAccessRestricted catch (e) {
      if (mounted) setState(() => _chubRestricted = e);
    } catch (e) {
      if (mounted) setState(() => _error = formatError(e));
    }
  }

  /// The DataCat card, through the Client API's protected transfer.
  ///
  /// Needs a human-verification lease, which is why the preview asks for one
  /// here rather than at import time: a card that cannot be transferred is a
  /// card there is nothing to preview of, and finding that out after the user
  /// has read the page and pressed Import is worse. One lease covers twenty
  /// characters, so browsing a few in a row verifies once.
  Future<DownloadedCharacter> _fetchDatacatCard() {
    return datacatFetchCard(
      widget.item.id,
      sourceKind: widget.item.sourceKind,
      obtainLease: () =>
          ensureDatacatLease(context, characterId: widget.item.id),
    );
  }

  /// The JanitorAI card, from whichever source "Extract JanitorAI cards with"
  /// points at.
  ///
  /// The card and the metadata are two different things: the metadata
  /// (`/hampter/characters/{id}`, read through the WebView proxy) carries the
  /// lorebook scripts, `allow_proxy` and the public blurb, so it is read on
  /// both paths — best effort in DataCat mode, where a proxy failure must not
  /// cost us a card DataCat can serve anyway.
  Future<DownloadedCharacter> _fetchJanitorCard() async {
    final datacatFirst = _source == ExtractionSource.datacat;
    // The restriction that sent us to DataCat, and the metadata failure we are
    // tolerating — kept apart because only the first one ends in the login
    // notice.
    Object? hidden;
    Object? metaError;

    try {
      await _loadJanitorMeta();
    } catch (e) {
      if (datacatFirst) {
        metaError = e;
      } else if (_janitorRestricted(e) && !_janitorLoggedIn) {
        hidden = e;
      } else {
        rethrow;
      }
    }

    if (datacatFirst || hidden != null) {
      // A card we could not read because we are anonymous is exactly what
      // DataCat is for: name that reason instead of the generic opening line.
      final card = await _datacatCard(
        openingLabel: hidden != null
            ? 'catalog_datacat_anonymous_fallback'.tr()
            : null,
      );
      if (card != null) return card;
      // Hidden from us here AND unknown to DataCat: the card exists, we simply
      // may not see it. Say that instead of an HTTP status.
      if (hidden != null) throw const _JanitorLoginRequired();
    }

    final meta = _janitorMeta;
    // DataCat mode with nothing on either side — surface the proxy's own error.
    if (meta == null) throw metaError ?? const _JanitorLoginRequired();

    // The card as the proxy has it. A closed definition leaves it empty (only
    // the public blurb, no prompt); DataCat mode already had its chance above
    // and had no copy, so there is nothing left to fill it in with.
    return janitorCharacterFromMeta(meta);
  }

  /// Reads `/hampter/characters/{id}` through the WebView proxy and records what
  /// the rest of the preview needs from it.
  Future<void> _loadJanitorMeta() async {
    final meta = await janitorFetchCharacterMeta(widget.item.id);
    _janitorMeta = meta;
    _definitionPublic = janitorDefinitionPublic(meta);
  }

  /// Whether [e] is JanitorAI saying "not for you" — the card is restricted to
  /// logged-in visitors, or gone. A Cloudflare challenge or a transport failure
  /// is neither, and must not be papered over with a login notice.
  bool _janitorRestricted(Object e) {
    if (e is JanitorAuthException) return true;
    if (e is JanitorCfException) return false;
    final text = e.toString();
    return text.contains('HTTP 401') ||
        text.contains('HTTP 403') ||
        text.contains('HTTP 404');
  }

  bool get _janitorLoggedIn => ref.read(janitorAccountProvider).isLoggedIn;

  /// Whether importing should run the local JanitorAI extraction (proxy capture
  /// + LLM lorebook rebuild) instead of a plain catalog import: only for a
  /// JanitorAI character whose definition is closed, when the source is Local.
  bool get _useLocalExtraction {
    if (widget.provider != CatalogProvider.janitor) return false;
    if (_definitionPublic) return false;
    return _source == ExtractionSource.local;
  }

  AppSettings? get _settings => ref.read(appSettingsProvider).value;

  /// Where the card, its closed definition and its closed lorebooks all come
  /// from ("Extract JanitorAI cards with").
  ExtractionSource get _source =>
      _settings?.janitorSource ?? const AppSettings().janitorSource;

  /// [_datacatCard]'s answer, kept so the two questions it can be asked in one
  /// load ("is the card here at all?" and "does it carry the closed prompt?")
  /// cost one extraction, not two. Cleared by [_fetch] so a retry re-asks.
  DownloadedCharacter? _datacatResult;
  bool _datacatTried = false;

  /// The same JanitorAI character as DataCat has it: DataCat scrapes closed
  /// cards, so its copy carries the prompt the hampter endpoint withholds.
  ///
  /// Best-effort — a card DataCat has never seen is extracted on demand (slow,
  /// hence the phase text), and anything that fails or comes back without a
  /// prompt leaves the hampter card in place rather than making the preview an
  /// error.
  Future<DownloadedCharacter?> _datacatCard({String? openingLabel}) async {
    if (_datacatTried) return _datacatResult;
    _datacatTried = true;
    final url = _sourceUrl();
    if (url == null) return null;
    if (mounted) {
      setState(
        () => _loadPhase = openingLabel ?? 'catalog_datacat_card_phase'.tr(),
      );
    }
    try {
      final res = await datacatExtractAndPoll(
        url,
        // DataCat reports its own phase names, and sends an empty one between
        // steps — keep the opening line rather than blanking the label.
        onPhaseChange: (p) {
          if (mounted && p.trim().isNotEmpty) {
            setState(() => _loadPhase = datacatPhaseLabel(p));
          }
        },
      );
      final data = res.charData;
      if (data == null || data.description.trim().isEmpty) return null;
      return _datacatResult = DownloadedCharacter(
        charData: data,
        avatarUrl: res.avatarUrl,
      );
    } catch (e) {
      debugPrint('[catalog] DataCat fallback failed: $e');
      return null;
    } finally {
      if (mounted) setState(() => _loadPhase = null);
    }
  }

  Character _toCharacter(DownloadedCharacter d) {
    final data = d.charData;
    // A closed JanitorAI definition hides the real prompt (it isn't in the
    // public card, only in the blurb which we keep out of the description).
    // Show a hint in the preview's prompt slot instead of a blank field.
    // Display-only: _doImport imports `downloaded` (empty description), not
    // this preview object, so the hint text is never written to the library.
    final janitorClosed =
        widget.provider == CatalogProvider.janitor && !_definitionPublic;
    final description = janitorClosed && data.description.trim().isEmpty
        ? 'catalog_janitor_closed_prompt'.tr()
        : data.description;
    return Character(
      id: 'preview:${widget.item.id}',
      name: data.name.isEmpty ? widget.item.name : data.name,
      description: description,
      personality: data.personality,
      scenario: data.scenario,
      firstMes: data.firstMes,
      mesExample: data.mesExample,
      systemPrompt: data.systemPrompt,
      postHistoryInstructions: data.postHistoryInstructions,
      creator:
          data.creator.isEmpty ? widget.item.creator : data.creator,
      creatorNotes: data.creatorNotes,
      tags: data.tags.isEmpty ? widget.item.tags : data.tags,
      alternateGreetings: data.alternateGreetings,
    );
  }

  /// The JanitorAI lorebook context, when this preview has one. Lorebook work
  /// (downloading the public books, capturing and rebuilding the closed one)
  /// runs in the capture sheet, which owns the context choices the automatic
  /// rebuild would have to guess at.
  JanitorLorebookArgs? get _lorebookArgs =>
      widget.provider == CatalogProvider.janitor
          ? JanitorLorebookArgs(
              characterId: widget.item.id,
              sourceUrl: _sourceUrl() ?? widget.item.id,
              meta: _janitorMeta ?? const {},
              definitionPublic: _definitionPublic,
            )
          : null;

  /// Whether the character has any lorebook at all — public, private or
  /// scripted. "Character + lorebooks" hands every one of them to the capture
  /// sheet (nothing is attached silently during the import), so this is the
  /// condition for opening it; a character with no books never does.
  ///
  /// Deliberately the same test the preview uses to decide whether to offer the
  /// "Character + lorebooks" choice at all (`_previewHasLorebooks`): if the
  /// question was asked, the sheet that answers it must open.
  bool get _hasAnyLorebooks => lorebookScriptRefs(_janitorMeta).isNotEmpty;

  /// [skipExtraction] runs the plain catalog import even for a closed JanitorAI
  /// card: the path taken after the user acknowledged that JanitorAI refuses to
  /// assemble this character's prompt and asked for the public part anyway.
  Future<void> _doImport({
    CatalogImportMode mode = CatalogImportMode.character,
    bool skipExtraction = false,
  }) async {
    final downloaded = _downloaded;
    if (downloaded == null || _importing) return;

    // Normally the Import tap already cleared this (see _confirmImportPossible);
    // this is the backstop for a lorebooks-only import reached from elsewhere.
    if (!skipExtraction && !_refusalAcknowledged && _capturesLocally(mode)) {
      final refused = _importRefusal ??
          JanitorWebViewProxy.instance.refusalFor(widget.item.id);
      if (refused != null) {
        final anyway = await showJanitorRefusedSheet(
          context,
          refused,
          // Lorebooks-only imports nothing into the library, so there is no
          // public part left to fall back to.
          offerImportAnyway: mode != CatalogImportMode.lorebooks,
        );
        if (!mounted || !anyway) return;
        return _doImport(mode: mode, skipExtraction: true);
      }
    }

    // Lorebooks only: nothing is added to the character library, so hand
    // straight over to the capture sheet without an import at all.
    final lorebookArgs = _lorebookArgs;
    if (mode == CatalogImportMode.lorebooks) {
      if (lorebookArgs == null) return;
      await showJanitorLorebookCaptureSheet(context, args: lorebookArgs);
      return;
    }

    setState(() {
      _importing = true;
      _importPhase = null;
    });
    // The extractor's live step, for the FAB under the sheet and for the
    // capture sheet's own "importing the character" view. Not disposed: the
    // sheet may still be tearing down its listener after this method returns,
    // and a notifier holds nothing that needs releasing.
    final phase = ValueNotifier<String?>(null);
    void onPhase(String p) {
      phase.value = p;
      if (mounted) setState(() => _importPhase = p);
    }

    try {
      final imported = _importCharacter(
        downloaded,
        skipExtraction: skipExtraction,
        onPhase: onPhase,
      );
      // Character + lorebooks: the capture sheet goes up straight away, over
      // the preview, and shows the character import running. Once it lands the
      // sheet offers the lorebook options — including what to send to make the
      // closed entries fire — with the books scoped to the imported character.
      // The preview closes once the user is done with the sheet.
      if (mode.importsLorebooks && lorebookArgs != null && _hasAnyLorebooks) {
        await showJanitorLorebookCaptureSheet(
          context,
          args: lorebookArgs,
          pendingCharacter: JanitorPendingCharacter(
            phase: phase,
            result: imported,
          ),
        );
      }
      // Closing the sheet does not cancel the import: the FAB keeps showing it
      // until it is done.
      final result = await imported;
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop(result.characterId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _importing = false);
      // The account session went stale mid-import. Ask for a fresh login and
      // pick the import back up once it is done.
      if (e is JanitorAuthException) {
        // The session survived neither the refresh nor the retry, so stop
        // claiming an account is signed in while every call to it 401s.
        await ref.read(janitorAccountProvider.notifier).setUserName(null);
        if (!mounted) return;
        final loggedIn = await showJanitorSessionExpiredSheet(context);
        if (mounted && loggedIn) {
          await _doImport(mode: mode, skipExtraction: skipExtraction);
        }
        return;
      }
      // A refusal is JanitorAI's policy, not a failure to retry: explain it and
      // offer the public part instead of an error dialog.
      if (e is JanitorRefusedException) {
        final anyway = await showJanitorRefusedSheet(context, e);
        if (mounted && anyway) {
          await _doImport(mode: mode, skipExtraction: true);
        }
        return;
      }
      GlazeErrorDialog.show(
        context,
        e,
        prefix: 'error_import_failed_prefix'.tr(),
      );
    }
  }

  /// Puts the previewed character in the library. A closed JanitorAI card with
  /// the opt-in on only exists inside the assembled prompt, so it is captured
  /// locally through the proxy; anything else is a plain catalog import.
  ///
  /// Lorebooks are never attached here, not even the public ones: with
  /// "Character + lorebooks" every book — public, private or scripted — goes
  /// through the capture sheet, so it is the single place they are saved from
  /// and nothing lands in the library twice.
  Future<JanitorImportedCharacter> _importCharacter(
    DownloadedCharacter downloaded, {
    required bool skipExtraction,
    required void Function(String) onPhase,
  }) async {
    if (_useLocalExtraction && !skipExtraction && !_refusalAcknowledged) {
      final extractor = ref.read(janitorExtractorProvider);
      final result = await extractor.extract(
        _sourceUrl() ?? widget.item.id,
        onPhase: onPhase,
      );
      final commit = await extractor.commit(
        result,
        rebuildLorebook: false,
        attachPublicLorebooks: false,
        janitorMeta: _janitorMeta,
        onPhase: onPhase,
      );
      // The capture is handed on so the sheet can offer its entries instead of
      // making a second capture mandatory.
      return JanitorImportedCharacter(
        characterId: commit.glazeCharacterId,
        extraction: result,
      );
    }
    final id = await ref
        .read(catalogProvider.notifier)
        .importCharacter(
          downloaded,
          sourceUrl: _sourceUrl(),
          attachLorebooks: false,
          janitorMeta: _janitorMeta,
        );
    return JanitorImportedCharacter(characterId: id);
  }

  /// Whether [mode] would run the local JanitorAI capture — the step a refusal
  /// makes impossible.
  bool _capturesLocally(CatalogImportMode mode) =>
      mode == CatalogImportMode.lorebooks
          ? widget.provider == CatalogProvider.janitor &&
                _source == ExtractionSource.local
          : _useLocalExtraction;

  /// The refusal standing in the way of a capture-backed import, if any: the
  /// character's own metadata (`allow_proxy: false`), or a refusal JanitorAI
  /// returned earlier this session for a reason the metadata does not carry
  /// (a ban, a limit).
  JanitorRefusedException? get _importRefusal {
    if (!_useLocalExtraction || _refusalAcknowledged) return null;
    if (!janitorAllowsProxy(_janitorMeta)) {
      return const JanitorRefusedException.proxyForbidden();
    }
    return JanitorWebViewProxy.instance.refusalFor(widget.item.id);
  }

  /// The action on the "logged-in visitors only" notice: log in, then read the
  /// card again — this time as someone allowed to see it. Also the way back for
  /// a user who logs in and finds DataCat had a copy after all.
  Future<void> _loginAndRetry() async {
    await openJanitorAccountSheet(context, ref);
    if (!mounted) return;
    setState(() {
      _loginRequired = false;
      _error = null;
    });
    await _fetch();
  }

  /// The action on the Chub restriction notice: sign in, or — when the refused
  /// request was already signed in — verify the account's age on chub.ai, then
  /// read the card again.
  Future<void> _chubUnlockAndRetry() async {
    final signedIn = _chubRestricted?.signedIn ?? false;
    await showChubLoginSheet(context, verifyAge: signedIn);
    if (!mounted) return;
    setState(() {
      _chubRestricted = null;
      _error = null;
    });
    await _fetch();
  }

  /// Runs on the Import tap, before the mode is chosen: a character JanitorAI
  /// will not assemble a prompt for cannot be recovered at all, so say that
  /// first rather than after the user has picked what to pull. Returns whether
  /// the import should go ahead.
  Future<bool> _confirmImportPossible() async {
    final refusal = _importRefusal;
    if (refusal == null) return true;
    final anyway = await showJanitorRefusedSheet(context, refusal);
    if (!mounted || !anyway) return false;
    setState(() => _refusalAcknowledged = true);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final chubRestricted = _chubRestricted;
    if (chubRestricted != null) {
      return _ErrorView(
        icon: Icons.lock_outline_rounded,
        message: chubRestricted.signedIn
            ? 'catalog_chub_age_required'.tr()
            : 'catalog_chub_login_required'.tr(),
        actionLabel: chubRestricted.signedIn
            ? 'catalog_chub_age_required_btn'.tr()
            : 'catalog_chub_login_required_btn'.tr(),
        onRetry: _chubUnlockAndRetry,
      );
    }
    if (_loginRequired) {
      return _ErrorView(
        icon: Icons.lock_outline_rounded,
        message: 'catalog_janitor_login_required'.tr(),
        actionLabel: 'catalog_janitor_login_required_btn'.tr(),
        onRetry: _loginAndRetry,
      );
    }
    if (_error != null) {
      return _ErrorView(message: _error!, onRetry: () {
        setState(() => _error = null);
        _fetch();
      });
    }
    final downloaded = _downloaded;
    if (downloaded == null) {
      if (widget.provider != CatalogProvider.janitor) {
        return _LoadingView(phase: _loadPhase);
      }
      // The JanitorAI proxy may be sitting in the admission queue; name that
      // instead of leaving a spinner with no explanation.
      return ValueListenableBuilder<JanitorWaitingRoom?>(
        valueListenable: JanitorWebViewProxy.instance.waitingRoom,
        builder: (context, room, _) => _LoadingView(
          phase: room == null
              ? _loadPhase
              : room.estimatedWait == null
              ? 'catalog_janitor_queue'.tr()
              : 'catalog_janitor_queue_wait'.tr(
                  namedArgs: {'wait': room.estimatedWait!},
                ),
        ),
      );
    }
    final char = _toCharacter(downloaded);
    final avatarUrl =
        downloaded.avatarUrl ?? widget.item.avatarUrl;
    // Adult imagery on this row with the blur setting on: the hero image and
    // the images inside the bio are drawn blurred. Results and imports are
    // untouched, and the sheet's menu can reveal them for this view.
    final blurNsfwImages =
        ref.watch(blurNsfwImagesProvider) && shouldBlurNsfwItem(widget.item);
    return CharacterDetailScreen(
      charId: char.id,
      previewCharacter: char,
      previewAvatarUrl: avatarUrl,
      previewBlurNsfwImages: blurNsfwImages,
      previewSourceUrl: _sourceUrl(),
      previewAuthorUrl: _authorUrl(),
      // Only JanitorAI exposes a comments/reviews endpoint keyed by character id.
      janitorReviewCharId: widget.provider == CatalogProvider.janitor
          ? widget.item.id
          : null,
      // JanitorAI previews get a Lorebooks tab (public + closed lorebooks).
      janitorLorebookArgs: _lorebookArgs,
      datacatCommunityArgs: _communityArgs,
      onOpenCreator: _openCreator,
      onImport: _doImport,
      onBeforeImport: _confirmImportPossible,
      importing: _importing,
      importPhase: _importPhase,
    );
  }

  /// The creator's own screen, for a source that has one (DataCat, JanitorAI,
  /// Chub). A row that does not say who its creator is has no page to open,
  /// and the author line stays plain text.
  VoidCallback? get _openCreator {
    final chub = ref.read(chubAccountProvider);
    final feed = catalogCreatorFeedFor(
      widget.item,
      widget.provider,
      chubApiKey: chub.apiKey,
      chubAccountNsfl: chub.nsfl,
    );
    if (feed == null) return null;
    return () => openCatalogCreatorScreen(
      context,
      feed: feed,
      creatorName: widget.item.creator,
    );
  }

  /// Kudos and comments, for a source that exposes them.
  DatacatCommunityArgs? get _communityArgs =>
      widget.provider == CatalogProvider.datacat
      ? DatacatCommunityArgs(characterId: widget.item.id)
      : null;

  /// External URL of the character's page on its source site. Only Janitor
  /// exposes a stable per-character web URL today; other providers return null
  /// (the "open in browser" button is then hidden).
  String? _sourceUrl() {
    if (widget.provider != CatalogProvider.janitor) return null;
    final id = widget.item.id;
    if (id.isEmpty) return null;
    final slug = widget.item.slug;
    if (slug != null && slug.isNotEmpty && slug != id) {
      return 'https://janitorai.com/characters/${id}_$slug';
    }
    return 'https://janitorai.com/characters/$id';
  }

  /// External URL of the creator's profile page on its source site.
  String? _authorUrl() {
    if (widget.provider != CatalogProvider.janitor) return null;
    final creatorId = widget.item.creatorId;
    if (creatorId == null || creatorId.isEmpty) return null;
    return 'https://janitorai.com/profiles/$creatorId';
  }
}

class _LoadingView extends StatelessWidget {
  /// What the wait is for, when it is long enough to need saying (the DataCat
  /// card fetch). Null renders the bare spinner.
  final String? phase;

  const _LoadingView({this.phase});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 360,
      decoration: BoxDecoration(
        color: context.cs.surfaceContainerHighest,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlazeSpinner(color: context.cs.primary),
            if (phase != null) ...[
              const SizedBox(height: 12),
              Text(
                phase!,
                style: TextStyle(
                  fontSize: 12,
                  color: context.cs.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The card that could not be shown, and the one thing to do about it. Doubles
/// as the "visible to logged-in visitors only" notice, which is not a failure
/// to retry but a login to make — hence the icon and the action label.
class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final IconData icon;
  final String? actionLabel;

  const _ErrorView({
    required this.message,
    required this.onRetry,
    this.icon = Icons.error_outline_rounded,
    this.actionLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 360,
      decoration: BoxDecoration(
        color: context.cs.surfaceContainerHighest,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 48, color: context.cs.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(
            message,
            style: TextStyle(
              color: context.cs.onSurfaceVariant,
              fontSize: 13,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(
            onTap: onRetry,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: context.cs.primary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                actionLabel ?? 'Retry',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          )),
        ],
      ),
    );
  }
}
