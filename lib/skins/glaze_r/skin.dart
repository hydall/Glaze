// Hand-written: the Glaze R layout declares itself to the app. The app picks
// up the top-level `skin` below through lib/skins/installed_skins.dart.
// tools/skins/sync.dart never touches this file.
import '../../shared/theme/app_layout.dart';
import '../../shared/theme/theme_preset.dart';
import '../../shared/theme/app_skin.dart';
import 'core/navigation/router.dart';
import 'features/onboarding/onboarding_screen.dart';

/// What a theme writes in `layout.app.base` for this layout.
const kAppLayoutGlazeR = 'glaze-r';

/// The switches of RafiHDW's Glaze-R fork: a solid tab bar with the active
/// tab in an accent capsule, sentence-case captions, accent-edged sheets,
/// calm error cards and fading page transitions.
const glazeRLayout = GlazeAppLayout(
  base: kAppLayoutGlazeR,
  navBar: AppNavBarStyle.bar,
  headers: AppHeaderCase.sentence,
  sheetEdge: AppSheetEdge.accent,
  errors: AppErrorStyle.calm,
  transitions: AppTransitions.fade,
);

/// Glaze R — the look of RafiHDW's Glaze-R fork: pure black with warm amber,
/// solid surfaces instead of glass, the Geist font and the fork's screens.
const kGlazeRTheme = ThemePreset(
  id: 'builtin_glaze_r',
  name: 'Glaze R',
  author: 'RafiHDW',
  themeMode: kThemeModeDark,
  accentColor: '#FFB347',
  bgColor: '#000000',
  uiColor: '#0D0C0A',
  uiTextColor: '#F2EDE8',
  uiTextGrayColor: '#BDB6AC',
  userBubbleColor: '#191612',
  charBubbleColor: '#0D0C0A',
  borderColor: '#262320',
  borderOpacity: 1,
  elementOpacity: 1,
  elementBlur: 0,
  bgBlur: 0,
  bgDim: 0,
  noiseOpacity: 0,
  bgNoiseOpacity: 0,
  uiFontWeight: 500,
  // Geist: the open (SIL OFL) stand-in for the fork's Neue Montreal, which is
  // not licensed for redistribution and has no Cyrillic.
  uiFontMode: 'geist',
  appLayout: <String, dynamic>{'base': kAppLayoutGlazeR},
);

/// The Glaze-R fork's screens (mirrored by tools/skins/sync.dart), its
/// switches and its theme.
final skin = AppSkin(
  id: kAppLayoutGlazeR,
  name: 'Glaze R',
  author: 'RafiHDW',
  source: 'https://github.com/RafiHDW/Glaze-R',
  layout: glazeRLayout,
  router: buildRouter,
  onboarding: () => const OnboardingScreen(),
  translations: 'assets/skins/glaze_r/translations',
  shellBranches: const {'setup': 2, 'settings': 3, 'browse': 4},
  themes: const [kGlazeRTheme],
);
