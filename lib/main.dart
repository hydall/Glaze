import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/app_runtime.dart';
import 'core/debug/perf_debug.dart';
import 'core/diagnostics/app_log.dart';
import 'core/platform/desktop_window.dart';
import 'core/platform/screen_orientation.dart';
import 'core/services/dev_mode_flag_migration.dart';
import 'core/services/preset_seeder.dart';
import 'core/services/windows_preferences_migration.dart';
import 'core/utils/layered_asset_loader.dart';
import 'skins/installed_skins.dart';
import 'features/catalog/services/janitor_webview_proxy.dart';
import 'features/catalog/services/janny_webview_proxy.dart';
import 'features/extensions/services/js_engine_service.dart';

final _appKey = GlobalKey<_RestartableAppState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppRuntime.markStarted();
  // First, so the startup steps below are already captured if they fail.
  AppLog.install();
  unawaited(AppLog.start());
  PerfDebug.installFrameLoggerIfEnabled();
  // App layouts declare themselves; this only hands them to the framework.
  registerInstalledSkins();
  try {
    await migrateLegacyWindowsPreferences();
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'startup',
        context: ErrorDescription('Windows preferences migration failed'),
      ),
    );
  }
  // After the Windows migration: that one rewrites the preferences file on
  // disk, so it has to land before SharedPreferences is first opened here.
  try {
    await resetLegacyDevModeFlag();
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'startup',
        context: ErrorDescription('dev mode flag reset failed'),
      ),
    );
  }
  // Before the app opens: it reads `activePresetId` during startup, and a
  // first run has to find the choice already made rather than watch it change
  // underneath the first frames.
  try {
    await applyFirstRunPresetChoice();
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'startup',
        context: ErrorDescription('first-run preset choice failed'),
      ),
    );
  }
  await EasyLocalization.ensureInitialized();
  try {
    await initDesktopWindow(prepareWindowsClose: _disposeWindowsWebViews);
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'startup',
        context: ErrorDescription('desktop window setup failed'),
      ),
    );
  }
  // Phones and tablets both rotate. A phone turned sideways keeps the phone
  // layout in its landscape form (side navigation rail); a tablet turned
  // sideways gets the desktop layout. See `isDesktopViewportSize`.
  try {
    await ScreenOrientation.allowAll();
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'startup',
        context: ErrorDescription('orientation lock failed'),
      ),
    );
  }
  // Draw the app's own background behind the system status/navigation bars and
  // keep those bars transparent. Without this the OS paints the navigation bar
  // with the Android *window* background, which follows the system light/dark
  // setting (see android/.../values*/styles.xml). On a device whose OS is in
  // light mode while the app is forced dark (e.g. MIUI/HyperOS on Poco), that
  // left a light strip behind the navigation bar; some OEMs additionally force
  // a contrast scrim there. `edgeToEdge` + transparent bars + contrast disabled
  // lets [GlazeBackground] paint edge-to-edge instead. The floating nav bar and
  // other bottom UI already offset themselves by MediaQuery.padding.bottom.
  try {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        systemStatusBarContrastEnforced: false,
      ),
    );
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'startup',
        context: ErrorDescription('system UI overlay setup failed'),
      ),
    );
  }
  runApp(
    EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('ru')],
      path: 'assets/translations',
      assetLoader: const LayeredAssetLoader(),
      fallbackLocale: const Locale('en'),
      child: _RestartableApp(key: _appKey),
    ),
  );
}

Future<void> _disposeWindowsWebViews() async {
  // Unmount the routed views, then let the headless owners unregister their
  // channels while the Flutter messenger is still valid.
  _appKey.currentState?.unmountForClose();
  await WidgetsBinding.instance.endOfFrame;
  await Future.wait([
    JanitorWebViewProxy.instance.closeForAppExit(),
    JannyWebViewProxy.instance.closeForAppExit(),
    JsEngineService.disposeSharedInstance(),
  ]);
}

class _RestartableApp extends StatefulWidget {
  const _RestartableApp({super.key});

  @override
  State<_RestartableApp> createState() => _RestartableAppState();
}

class _RestartableAppState extends State<_RestartableApp> {
  Key _key = UniqueKey();
  bool _closing = false;

  void restart() => setState(() => _key = UniqueKey());

  void unmountForClose() => setState(() => _closing = true);

  @override
  Widget build(BuildContext context) {
    if (_closing) return const SizedBox.shrink();
    return KeyedSubtree(
      key: _key,
      child: ProviderScope(child: GlazeApp(restart: restart)),
    );
  }
}
