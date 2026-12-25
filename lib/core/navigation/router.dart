import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../utils/id_generator.dart';
import '../../shared/shell/desktop/desktop_layout_provider.dart';
import '../../features/character_list/character_detail_screen.dart';
import '../../features/character_list/character_editor_screen.dart';
import '../../features/character_list/character_list_screen.dart';
import '../../features/card_rewrite/rewrite_review_screen.dart';
import '../../features/character_gallery/gallery_screen.dart';
import '../../features/chat/chat_screen.dart';
import '../../features/chat_history/chat_history_screen.dart';
import '../../features/lorebooks/lorebook_list_screen.dart';
import '../../features/embeddings/embeddings_screen.dart';
import '../../features/diagnostics/log_viewer_screen.dart';
import '../../features/diagnostics/logs_screen.dart';
import '../../features/menu/about_screen.dart';
import '../../features/menu/hall_of_fame_screen.dart';
import '../../features/menu/menu_screen.dart';
import '../../features/personas/persona_list_screen.dart';
import '../../features/presets/preset_list_screen.dart';
import '../../features/regex/regex_sheet.dart';
import '../../features/settings/api_settings_screen.dart';
import '../../features/cloud_sync/widgets/sync_sheet.dart';
import '../../features/settings/app_settings_screen.dart';
import '../../features/settings/theme_preset_screen.dart';
import '../../features/tools/tools_screen.dart';
import '../../features/glossary/glossary_sheet.dart';
import '../../shared/shell/shell_screen.dart';
import '../../shared/shell/desktop/desktop_shell.dart';
import '../../shared/theme/screen_style.dart';
import '../../shared/shell/shell_tabs.dart';
import '../../shared/theme/theme_widgets/theme_widget_view.dart';
import '../../shared/theme/theme_widgets/theme_widgets_spec.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

CustomTransitionPage<void> _noTransitionPage({
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    child: ThemeScreen(child: child),
    transitionsBuilder: (_, _, _, child) => child,
  );
}

CustomTransitionPage<void> _overlayPage({
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    child: ThemeScreen(child: child),
    // This page's own enter/exit stays instant (zero duration, ignoring
    // `animation`) — that's the point of `_overlayPage`. But `secondaryAnimation`
    // drives THIS route while a child route (e.g. /menu/settings) is pushed on
    // top of it, using the child route's own transition duration. Discarding it
    // (as a plain `child` passthrough) left this page fully opaque underneath
    // the child's push transition, so it wasn't covered until the child's
    // animation fully completed — it then popped out of view in the last
    // frame instead of cross-fading out in step with the child fading in.
    transitionsBuilder: (_, _, secondaryAnimation, child) => FadeTransition(
      opacity: Tween<double>(begin: 1.0, end: 0.0).animate(secondaryAnimation),
      child: child,
    ),
  );
}

/// Transparent cross-fade page for overlay sub-routes (e.g. `/menu/settings`).
///
/// The parent overlay (`_overlayPage`, e.g. `/menu`) fades itself out via
/// `secondaryAnimation` while a child is pushed on top. That fade-out only
/// reads visually if the incoming child is transparent during its transition.
/// `_adaptivePage` (MaterialPage) uses the platform's default
/// `ZoomPageTransitionsBuilder` on desktop, which composites the incoming page
/// over an OPAQUE background/snapshot — that opaque layer hides the parent's
/// fade-out, so the parent looked frozen and then snapped away in the final
/// frame instead of cross-fading. A plain `FadeTransition` keeps the incoming
/// page transparent throughout, so the parent's fade-out shows through and the
/// two pages actually cross-fade over the shared shell background.
CustomTransitionPage<void> _fadePage({
  required GoRouterState state,
  required Widget child,
}) {
  const duration = Duration(milliseconds: 220);
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    child: ThemeScreen(child: child),
    // Drive the incoming page's own fade off `animation`; the parent overlay's
    // fade-out is driven off its `secondaryAnimation` (see `_overlayPage`), and
    // both run over this same duration, producing a symmetric cross-fade.
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

Page<void> _adaptivePage({
  required GoRouterState state,
  required Widget child,
}) {
  final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  if (isIos) {
    return CupertinoPage<void>(
      key: state.pageKey,
      child: ThemeScreen(child: child),
    );
  }
  // On Android/macOS/other, use a real platform page transition (MaterialPage) so the
  // forward (open) navigation animates instead of snapping in. Previously this
  // fell back to `_overlayPage` (zero-duration), which made opening a route —
  // e.g. a chat — flicker into place while closing still animated (the
  // underlying MaterialPage shell reappears with its default transition),
  // leaving the open/close pair visibly asymmetric.
  return MaterialPage<void>(
    key: state.pageKey,
    child: ThemeScreen(child: child),
  );
}

/// Constructs a [GoRouter] with the given [navigatorKey].
///
/// Extracted so tests can call `buildRouter(GlobalKey())` to get a fresh
/// router with a fresh key per test — sharing [rootNavigatorKey] across
/// tests causes GoRouter to silently skip navigation after the first test.
GoRouter buildRouter(
  GlobalKey<NavigatorState> navigatorKey, {
  bool Function()? isForceMobile,
}) => GoRouter(
  navigatorKey: navigatorKey,
  redirect: (context, state) {
    if (state.matchedLocation == '/') {
      final forceMobile = isForceMobile?.call() ?? false;
      if (!forceMobile && isDesktopViewportSize(MediaQuery.sizeOf(context))) {
        return '/characters';
      }
    }
    return null;
  },
  onException: (_, state, router) {
    final uri = state.uri;
    if (uri.scheme.isNotEmpty &&
        uri.scheme != 'http' &&
        uri.scheme != 'https') {
      return;
    }
    router.go('/');
  },
  routes: [
    ShellRoute(
      builder: (_, state, child) => DesktopShell(child: child),
      routes: [
        StatefulShellRoute(
          builder: (_, _, navigationShell) => ScreenStyleScope.router(
            child: ShellScreen(navigationShell: navigationShell),
          ),
          navigatorContainerBuilder: (_, navigationShell, children) =>
              FadeBranchContainer(
                currentIndex: navigationShell.currentIndex,
                children: children,
              ),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (_, _) =>
                      const ThemeScreen(child: ChatHistoryScreen()),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/characters',
                  builder: (_, state) => ThemeScreen(
                    child: CharacterListScreen(
                      initialCharacterId: state.uri.queryParameters['open'],
                    ),
                  ),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/tools',
                  pageBuilder: (_, state) =>
                      _overlayPage(state: state, child: const ToolsScreen()),
                  routes: [
                    GoRoute(
                      path: 'api',
                      pageBuilder: (_, state) => _fadePage(
                        state: state,
                        child: const ApiSettingsScreen(startExpanded: true),
                      ),
                    ),
                    GoRoute(
                      path: 'personas',
                      pageBuilder: (_, state) => _fadePage(
                        state: state,
                        child: const PersonaListScreen(startExpanded: true),
                      ),
                    ),
                    GoRoute(
                      path: 'presets',
                      pageBuilder: (_, state) => _fadePage(
                        state: state,
                        child: const PresetListScreen(startExpanded: true),
                      ),
                    ),
                    GoRoute(
                      path: 'regex',
                      pageBuilder: (_, state) => _fadePage(
                        state: state,
                        child: const RegexSheet(startExpanded: true),
                      ),
                    ),
                    GoRoute(
                      path: 'lorebooks',
                      pageBuilder: (_, state) => _fadePage(
                        state: state,
                        child: const LorebookListScreen(startExpanded: true),
                      ),
                    ),
                    GoRoute(
                      path: 'embeddings',
                      pageBuilder: (_, state) => _fadePage(
                        state: state,
                        child: const EmbeddingsScreen(startExpanded: true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/menu',
                  pageBuilder: (_, state) =>
                      _overlayPage(state: state, child: const MenuScreen()),
                  routes: [
                    GoRoute(
                      path: 'settings',
                      pageBuilder: (_, state) => _fadePage(
                        state: state,
                        // `?highlight=` deep-links a More-tab search hit
                        // straight to the row that matched.
                        child: AppSettingsScreen(
                          highlightId: state.uri.queryParameters['highlight'],
                        ),
                      ),
                    ),
                    GoRoute(
                      path: 'themes',
                      pageBuilder: (_, state) => _fadePage(
                        state: state,
                        child: const ThemePresetScreen(),
                      ),
                    ),
                    GoRoute(
                      path: 'about',
                      pageBuilder: (_, state) =>
                          _fadePage(state: state, child: const AboutScreen()),
                      routes: [
                        GoRoute(
                          path: 'hall-of-fame',
                          pageBuilder: (_, state) => _noTransitionPage(
                            state: state,
                            child: const HallOfFameScreen(),
                          ),
                        ),
                      ],
                    ),
                    GoRoute(
                      path: 'logs',
                      pageBuilder: (_, state) =>
                          _fadePage(state: state, child: const LogsScreen()),
                      routes: [
                        GoRoute(
                          path: 'view',
                          pageBuilder: (_, state) => _fadePage(
                            state: state,
                            child: LogViewerScreen(
                              path: state.uri.queryParameters['path'] ?? '',
                            ),
                          ),
                        ),
                      ],
                    ),
                    GoRoute(
                      path: 'glossary',
                      pageBuilder: (_, state) => _fadePage(
                        state: state,
                        child: const GlossarySheet(startExpanded: true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            // A theme's own tabs (layout.app.tabs pages), drawn by
            // ThemeScreen; empty while the theme has no such tab.
            for (var n = 0; n < kMaxThemePageTabs; n++)
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: themeTabRoute(n),
                    builder: (_, _) =>
                        const ThemeScreen(child: SizedBox.shrink()),
                  ),
                ],
              ),
          ],
        ),
        GoRoute(
          path: '/chat/:charId',
          pageBuilder: (_, state) {
            final charId = state.pathParameters['charId']!;
            final sessionIdx = int.tryParse(
              state.uri.queryParameters['session'] ?? '',
            );
            final isNew = state.uri.queryParameters['new'] == '1';
            final targetMsgId = state.uri.queryParameters['msg'];
            return _adaptivePage(
              state: state,
              child: ChatScreen(
                charId: charId,
                initialSessionIndex: sessionIdx,
                forceNewSession: isNew,
                targetMessageId: (targetMsgId != null && targetMsgId.isNotEmpty)
                    ? targetMsgId
                    : null,
              ),
            );
          },
        ),
        GoRoute(
          path: '/character/create',
          pageBuilder: (_, state) => _adaptivePage(
            state: state,
            child: CharacterEditorScreen(charId: generateId(), isNew: true),
          ),
        ),
        GoRoute(
          path: '/character/:charId',
          pageBuilder: (_, state) => _adaptivePage(
            state: state,
            child: CharacterDetailSheetLauncher(
              charId: state.pathParameters['charId']!,
            ),
          ),
        ),
        GoRoute(
          path: '/character/:charId/edit',
          pageBuilder: (_, state) => _adaptivePage(
            state: state,
            child: CharacterEditorScreen(
              charId: state.pathParameters['charId']!,
            ),
          ),
        ),
        GoRoute(
          path: '/character/:charId/gallery',
          pageBuilder: (_, state) => _adaptivePage(
            state: state,
            child: GalleryScreen(charId: state.pathParameters['charId']!),
          ),
        ),
        GoRoute(
          path: '/character/:charId/rewrite/:jobId',
          pageBuilder: (_, state) => _adaptivePage(
            state: state,
            child: RewriteReviewScreen(
              charId: state.pathParameters['charId']!,
              jobId: state.pathParameters['jobId']!,
            ),
          ),
        ),
        // The active theme's own pages (layout.app.pages), drawn by
        // ThemeScreen; a page the theme lacks shows an empty screen.
        GoRoute(
          path: kThemePageRoute,
          pageBuilder: (_, state) =>
              _adaptivePage(state: state, child: const MissingThemePage()),
        ),
        GoRoute(
          path: '/sync',
          pageBuilder: (_, state) =>
              _overlayPage(state: state, child: const SyncSheet()),
        ),
      ],
    ),
  ],
);

final routerProvider = Provider<GoRouter>(
  (ref) => buildRouter(
    rootNavigatorKey,
    isForceMobile: () => ref.read(forceMobileLayoutProvider),
  ),
);
