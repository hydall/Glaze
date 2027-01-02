import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'background_work_notice.dart';

/// Platform half of `BackgroundWork`: what actually keeps the process alive.
abstract interface class BackgroundWorkSurface {
  /// Whether this platform needs keeping alive at all. Where it does not, the
  /// other methods are never called.
  bool get isSupported;

  /// Puts [notice] up, or rewrites the one already there. Returns whether the
  /// platform now holds the app.
  Future<bool> show(BackgroundWorkNotice notice);

  Future<void> hide();
}

/// Android: a `dataSync` foreground service with its ongoing notification.
/// iOS: a silent audio loop — the system has no ongoing notification there.
class ForegroundServiceSurface implements BackgroundWorkSurface {
  /// The id differs from the previous `glaze_generation` because an importance
  /// is fixed when a channel is created: that one was made with MIN, which
  /// hides the notification at the very bottom of the shade and shows no icon
  /// in the status bar.
  static const _channelId = 'glaze_background_work';

  /// See [_channelId]; removed on startup so the system settings do not list a
  /// channel nothing posts to.
  static const retiredChannelId = 'glaze_generation';

  static const _iosAudioChannel = MethodChannel(
    'com.hydall.glaze/background_audio',
  );

  bool _configured = false;

  @override
  bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  Future<bool> show(BackgroundWorkNotice notice) async {
    _configure();
    final result = await FlutterForegroundTask.isRunningService
        ? await FlutterForegroundTask.updateService(
            notificationTitle: notice.title,
            notificationText: notice.text,
          )
        : await FlutterForegroundTask.startService(
            // Must match android:foregroundServiceType in the manifest.
            serviceTypes: const [ForegroundServiceTypes.dataSync],
            notificationTitle: notice.title,
            notificationText: notice.text,
            notificationIcon: const NotificationIcon(
              metaDataName: 'com.hydall.glaze.ic_generation',
            ),
            callback: _foregroundTaskCallback,
          );
    if (result case ServiceRequestFailure(:final error)) {
      debugPrint('[background_work] foreground service refused: $error');
    }
    // On iOS the audio loop is what keeps the app running, service or not.
    if (Platform.isIOS) return _setSilentAudio(true);
    return result is ServiceRequestSuccess;
  }

  @override
  Future<void> hide() async {
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.stopService();
    }
    if (Platform.isIOS) await _setSilentAudio(false);
  }

  void _configure() {
    if (_configured) return;
    _configured = true;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: _channelId,
        channelName: 'background_work_channel'.tr(),
        channelDescription: 'background_work_channel_desc'.tr(),
        // LOW: visible in the status bar and the shade, never a sound or a
        // pop-up.
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  Future<bool> _setSilentAudio(bool playing) async {
    try {
      await _iosAudioChannel.invokeMethod<void>(playing ? 'start' : 'stop');
      return true;
    } catch (error) {
      debugPrint('[background_work] silent audio failed: $error');
      return false;
    }
  }
}

@pragma('vm:entry-point')
void _foregroundTaskCallback() {}
