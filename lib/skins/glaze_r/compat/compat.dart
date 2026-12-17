/// Bridges the Glaze-R fork's interface (mirrored into lib/skins/glaze_r by
/// tools/glaze_r/sync.dart) to this app's core where the two differ: getters
/// the fork added to shared models, constants, and providers it renamed.
///
/// Every mirrored library imports this file, so whatever it declares is in
/// scope there. Hand-written; the sync never touches it. When a new fork
/// version fails to compile, the missing names land here (or, when a call
/// site has to change, in `rewrites` of tools/glaze_r/sync_config.json).
library;

// One router provider and one root navigator serve both layouts: the
// provider builds the skin's router while the Glaze R layout is active.
export 'package:glaze_flutter/core/navigation/router.dart'
    show rootNavigatorKey, routerProvider;
// Per-screen styling (a theme's layout.app.screens) for the skin's scaffold
// and glass panels, as for Glaze's own.
export 'package:glaze_flutter/shared/theme/screen_style.dart'
    show ScreenPreset, ScreenStyleScope;

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:glaze_flutter/core/llm/transport/endpoint_normalizer.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/core/state/shared_prefs_provider.dart';
import 'package:glaze_flutter/features/chat/bridge/chat_webview_bridge_host.dart';
import 'package:glaze_flutter/features/cloud_sync/services/sync_service.dart';
import 'package:glaze_flutter/features/extensions/services/js_bridge/js_bridge_service.dart';
import 'package:glaze_flutter/features/plugins/models/installed_plugin.dart';
import 'package:glaze_flutter/features/plugins/providers/plugin_library_provider.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';
import 'package:glaze_flutter/features/settings/app_settings_provider.dart';
import 'package:glaze_flutter/shared/shell/desktop/desktop_floating_provider.dart';
import 'package:glaze_flutter/shared/shell/nav_retap_provider.dart';
import 'package:glaze_flutter/shared/theme/app_layout.dart';
import 'package:glaze_flutter/shared/theme/built_in_themes.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';
import 'package:glaze_flutter/shared/theme/theme_provider.dart';

// ── Sizes ──────────────────────────────────────────────────────────────────

const double kGlazeControlRadius = 10;
const double kGlazeCardRadius = 16;
const double kGlazeSheetRadius = 22;
const double kGlazePillRadius = 999;

// ── Shell ──────────────────────────────────────────────────────────────────

/// The skin's tabs. Dialogs (0) and Characters (1) match Glaze's own.
const int kSetupBranchIndex = 2;
const int kSettingsBranchIndex = 3;
const int kBrowseBranchIndex = 4;

/// Selecting Chats always shows the history list, not the last open chat.
void selectShellBranch(StatefulNavigationShell shell, int index) {
  shell.goBranch(
    index,
    initialLocation:
        index == kDialogsBranchIndex || index == shell.currentIndex,
  );
}

/// The desktop window keyboard shortcuts act on.
final activeDesktopWindowProvider = Provider<DesktopWindow?>(
  (ref) => topmostVisibleWindow(ref.watch(desktopWindowsProvider)),
);

extension GlazeRDesktopWindows on DesktopWindowsNotifier {
  /// A close the user asked for: steps back with [back], else closes.
  void requestClose(int id, {bool back = false}) => back ? pop(id) : close(id);
}

// ── Theme ──────────────────────────────────────────────────────────────────

const kGlazeAmberHex = '#FFB347';

/// The fork's factory theme is the Glaze R built-in here. Code that looks
/// for the user's copy of it is rewritten to `glazeRPreset` (sync_config).
const ThemePreset kGlazeDefault = kGlazeRTheme;

extension GlazeRThemePreset on ThemePreset {
  /// A theme drawn in this layout: the Glaze R built-in or any copy of it.
  bool get usesGlazePalette => appLayoutValue.base == kAppLayoutGlazeR;

  /// The fork draws its own themes flat: no blur, noise or see-through panels.
  bool get usesSolidSurfaces => isBuiltIn || usesGlazePalette;
  bool get pureBlack => (bgColor ?? '').toUpperCase() == '#000000';
  double get surfaceOpacity => usesSolidSurfaces ? 1.0 : elementOpacity;
  double get surfaceBlur => usesSolidSurfaces ? 0.0 : elementBlur;
  double get surfaceNoise => usesSolidSurfaces ? 0.0 : noiseOpacity;
  double get backgroundNoiseOpacity => usesSolidSurfaces ? 0.0 : bgNoiseOpacity;
}

extension GlazeRThemeSettings on ThemeSettings {
  String get effectiveThemeMode =>
      followSystem ? kThemeModeSystem : activePreset.themeMode;

  /// The user's Glaze R theme: the active one when it is drawn in this
  /// layout, else the first such in their list, else the built-in template.
  ThemePreset get glazeRPreset => activePreset.usesGlazePalette
      ? activePreset
      : presets.firstWhere(
          (p) => p.usesGlazePalette,
          orElse: () => kGlazeRTheme,
        );
}

/// The fork edits one "Default" theme in place. Here that is the user's
/// Glaze R theme ([GlazeRThemeSettings.glazeRPreset]); edits made while
/// another theme is active go to that one.
extension GlazeRThemeNotifier on ThemeNotifier {
  // The notifier's own state; an extension counts as outside it.
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  ThemeSettings get _settings => state;
  ThemePreset get _active => _settings.activePreset;

  Future<void> setThemeMode(String mode) async {
    if (mode == kThemeModeSystem) return setFollowSystem(true);
    await setFollowSystem(false);
    await updatePreset(_active.copyWith(themeMode: mode));
  }

  Future<void> setAccentHex(String hex) =>
      updatePreset(_active.copyWith(accentColor: hex));

  /// Back to the Glaze R theme with its amber accent, installing a copy of
  /// the built-in first when the user has none.
  Future<void> selectGlaze() async {
    var preset = _settings.glazeRPreset;
    if (preset.id == kGlazeRTheme.id) {
      preset = kGlazeRTheme.copyWith(
        id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      );
      await importPreset(preset);
    }
    await applyPreset(preset);
    await updatePreset(preset.copyWith(accentColor: kGlazeAmberHex));
  }

  Future<void> setPureBlack(bool enabled) => updatePreset(
    _active.copyWith(bgColor: enabled ? '#000000' : kGlazeRTheme.uiColor),
  );

  Future<void> setChatLayout(String layout) =>
      updatePreset(_active.copyWith(chatLayout: layout));
}

/// Status colours that keep their contrast on black and on light themes.
class GlazeSemanticColors {
  GlazeSemanticColors._();

  static Color success(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF4ADE80) : const Color(0xFF166534);
  static Color onSuccess(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF052E16) : const Color(0xFFFFFFFF);
  static Color warning(Brightness b) =>
      b == Brightness.dark ? const Color(0xFFFBBF24) : const Color(0xFF92400E);
  static Color onWarning(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF291A00) : const Color(0xFFFFFFFF);
}

extension GlazeRSemanticContext on BuildContext {
  Color get semanticSuccess =>
      GlazeSemanticColors.success(Theme.of(this).brightness);
  Color get semanticOnSuccess =>
      GlazeSemanticColors.onSuccess(Theme.of(this).brightness);
  Color get semanticWarning =>
      GlazeSemanticColors.warning(Theme.of(this).brightness);
  Color get semanticOnWarning =>
      GlazeSemanticColors.onWarning(Theme.of(this).brightness);
}

// ── Settings ───────────────────────────────────────────────────────────────

extension GlazeRAppSettings on AppSettings {
  /// Per-character accents are a fork setting Glaze does not store yet.
  bool get characterColors => false;
}

/// Sets and persists the active chat API preset.
Future<void> setActiveApiConfig(WidgetRef ref, String? id) async {
  ref.read(activeApiPresetIdProvider.notifier).state = id;
  final prefs = await ref.read(sharedPreferencesProvider.future);
  if (id != null) {
    await prefs.setString('activeApiConfigId', id);
  } else {
    await prefs.remove('activeApiConfigId');
  }
}

/// [config] as `ApiConfigRepo.put` stores it, endpoints in canonical form.
ApiConfig persistedApiConfig(ApiConfig config) => config.copyWith(
  endpoint: EndpointNormalizer.persistedLlmEndpoint(
    raw: config.endpoint,
    protocol: config.protocol,
    model: config.model,
    stream: config.stream,
    useResponsesApi: config.useResponsesApi,
  ),
  embeddingEndpoint: EndpointNormalizer.persistedEmbeddingEndpoint(
    config.embeddingEndpoint,
  ),
);

extension GlazeRSyncService on SyncService {
  /// Glaze does not count what is newer in the cloud before a pull.
  int get cloudNewerCount => 0;
}

const String kGlazeRepositoryUrl = 'https://github.com/hydall/Glaze';

// ── Chat page ──────────────────────────────────────────────────────────────

/// The fork's chat page, copied inside Glaze's own page folder so every
/// platform serves it the way it serves Glaze's (see sync.dart).
const String kGlazeRChatPage = 'skins/glaze_r/index.html';

/// The `glaze.*` script API behind the skin's chat page: the same service
/// Glaze's own chat page gets.
Future<JsBridgeService?> glazeRJsBridgeService(
  WidgetRef ref, {
  required BuildContext? Function() context,
  required String? Function() sessionId,
  required String? Function() characterId,
  required bool Function() isActive,
}) => ChatWebViewBridgeHost(
  ref: ref,
  overlayContextResolver: context,
  currentSessionId: sessionId,
  currentCharacterId: characterId,
  isActive: isActive,
).buildJsBridgeService();

// ── Characters ─────────────────────────────────────────────────────────────

String characterDisplayName(Character character) {
  final displayName = character.displayName?.trim();
  return displayName != null && displayName.isNotEmpty
      ? displayName
      : character.name;
}

/// Legacy rows have no group id and are a group of their own.
String characterGroupId(Character character) =>
    character.variantGroupId.isEmpty ? character.id : character.variantGroupId;

/// When each character was last chatted with, in milliseconds.
final characterLastChatProvider = StreamProvider.autoDispose<Map<String, int>>((
  ref,
) {
  final db = ref.read(appDbProvider);
  final previews = db.chatSessionPreviews;
  final lastChatAt = previews.updatedAt.max();
  final query = db.selectOnly(previews)
    ..addColumns([previews.characterId, lastChatAt])
    ..groupBy([previews.characterId]);
  return query.watch().map(
    (rows) => {
      for (final row in rows)
        row.read(previews.characterId)!: row.read(lastChatAt)!,
    },
  );
});

// ── Catalog ────────────────────────────────────────────────────────────────

/// Glaze loads catalog preferences synchronously: always ready.
final catalogPreferencesReadyProvider = Provider<AsyncValue<void>>(
  (ref) => const AsyncData<void>(null),
);

// ── Plugins ────────────────────────────────────────────────────────────────

/// The fork's post-install access review. Glaze asks at install time
/// instead, so nothing ever waits for review here.
class PluginAccessReview {
  const PluginAccessReview({
    this.permissions = const {},
    this.hosts = const {},
  });

  static const none = PluginAccessReview();

  final Set<String> permissions;
  final Set<String> hosts;

  bool get isEmpty => permissions.isEmpty && hosts.isEmpty;
  bool get isNotEmpty => !isEmpty;
}

extension GlazeRInstalledPlugin on InstalledPlugin {
  PluginAccessReview get review => PluginAccessReview.none;
  Set<String> get hostsFoundInCode => const {};
  bool get networkAwaitsReview => false;
  bool get canOfferHubUpdates => false;
  bool isManifestHostOn(String host) => !blockedHosts.contains(host);
}

extension GlazeRPluginLibrary on PluginLibraryNotifier {
  bool canOfferHubUpdates(InstalledPlugin imported) => false;
  Future<void> recordHubChoice(InstalledPlugin imported, String? slug) async {}
  Future<void> finishAccessReview(String id) async {}
}

/// Hosts a plugin update adds: Glaze asks for these at install time.
Set<String> newPluginHosts(Object previous, Object next, Object record) =>
    const {};
