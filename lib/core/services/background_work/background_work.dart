import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';

import 'background_task.dart';
import 'background_work_notice.dart';
import 'background_work_surface.dart';

/// One running piece of work. Ends exactly once; calling [end] again is safe.
class BackgroundWorkHandle {
  BackgroundWorkHandle._(this._owner, this.task, this._detail);

  final BackgroundWork _owner;
  final BackgroundTask task;
  String? _detail;

  /// What exactly is being worked on: a character's name, "3 / 20", "45%".
  String? get detail => _detail;

  set detail(String? value) {
    if (_detail == value) return;
    _detail = value;
    _owner._changed();
  }

  void end() => _owner._end(this);
}

/// Keeps the app alive while it generates or transfers anything.
///
/// A phone freezes or kills a process the user has left, and the request it was
/// waiting on dies with it. Work registered here holds the platform's
/// permission to go on — an ongoing notification on Android, silent audio on
/// iOS — for as long as at least one piece of it is running. Desktop needs
/// none of that, so there the registry only keeps its list.
///
/// Registration sits at the points every request passes through (chat
/// transports, the embedding service, image generation), so a new feature is
/// covered without asking. Workflows that pause between requests, and
/// downloads, register themselves on top.
///
/// [begin] never waits for the platform: callers keep their ordering, and a
/// notification the system refuses costs nothing but itself.
class BackgroundWork {
  BackgroundWork(
    this._surface, {
    NoticeTranslate? translate,
    this.appearDelay = const Duration(milliseconds: 600),
    this.updateGap = const Duration(seconds: 1),
    this.foregroundLinger = const Duration(seconds: 1),
    this.backgroundLinger = const Duration(seconds: 10),
  }) : _translate = translate ?? _tr;

  static final BackgroundWork instance = BackgroundWork(
    ForegroundServiceSurface(),
  );

  final BackgroundWorkSurface _surface;
  final NoticeTranslate _translate;

  /// How long work must last before the notification appears while the app is
  /// open, so a request of a few hundred milliseconds does not blink one.
  /// Leaving the app shows it at once.
  final Duration appearDelay;

  /// Shortest time between two rewrites of the notification.
  final Duration updateGap;

  /// How long the notification outlives the last piece of work.
  ///
  /// In the background it is long on purpose: Android 12+ refuses to start the
  /// service again from there, so a workflow with a short gap between two
  /// requests would lose its protection halfway.
  final Duration foregroundLinger;
  final Duration backgroundLinger;

  final List<BackgroundWorkHandle> _running = [];
  bool _appInForeground = true;

  /// The platform holds the app, as far as its last answer goes.
  bool _up = false;

  /// The platform was asked to hold the app since it was last told to stop.
  /// Kept apart from [_up]: a rewrite that fails says nothing about the
  /// notification being gone, and it must not stay up after the work.
  bool _needsHide = false;

  /// The platform said no. Not asked again until more work begins or the user
  /// comes or goes, so a refusal is never retried on every progress tick.
  bool _refused = false;
  BackgroundWorkNotice? _shown;
  bool _syncing = false;
  Timer? _timer;
  _Step? _scheduled;

  static String _tr(String key, {Map<String, String>? namedArgs}) =>
      key.tr(namedArgs: namedArgs);

  /// The tasks running right now.
  Iterable<BackgroundTask> get running => _running.map((work) => work.task);

  BackgroundWorkHandle begin(BackgroundTask task, {String? detail}) {
    final handle = BackgroundWorkHandle._(this, task, detail);
    _running.add(handle);
    _refused = false;
    _changed();
    return handle;
  }

  /// Runs [body] as [task], whatever way it ends.
  Future<T> run<T>(
    BackgroundTask task,
    Future<T> Function() body, {
    String? detail,
  }) async {
    final handle = begin(task, detail: detail);
    try {
      return await body();
    } finally {
      handle.end();
    }
  }

  /// Tells the registry whether the user is looking at the app.
  void setAppInForeground(bool value) {
    if (_appInForeground == value) return;
    _appInForeground = value;
    _refused = false;
    // Android may have ended the service meanwhile (the daily limit on
    // background data transfer); writing the text again finds that out.
    if (value) _shown = null;
    _cancelTimer();
    _changed();
  }

  void _end(BackgroundWorkHandle handle) {
    if (_running.remove(handle)) _changed();
  }

  void _changed() {
    // A sync in progress looks at the list again when it is done.
    if (!_surface.isSupported || _syncing) return;
    final step = _nextStep();
    if (step == _scheduled) return;
    _cancelTimer();
    if (step == null) return;
    _scheduled = step;
    _timer = Timer(_delayOf(step), _sync);
  }

  _Step? _nextStep() {
    if (_running.isEmpty) return _needsHide ? _Step.drop : null;
    if (!_up) return _refused ? null : _Step.appear;
    return _describe() == _shown ? null : _Step.update;
  }

  Duration _delayOf(_Step step) => switch (step) {
    _Step.appear => _appInForeground ? appearDelay : Duration.zero,
    _Step.update => updateGap,
    _Step.drop => _appInForeground ? foregroundLinger : backgroundLinger,
  };

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
    _scheduled = null;
  }

  BackgroundWorkNotice? _describe() => BackgroundWorkNotice.describe(
    _running.map((work) => (task: work.task, detail: work.detail)),
    _translate,
  );

  /// Brings the platform in line with [_running]. One at a time: starting and
  /// stopping the service are several round trips each.
  Future<void> _sync() async {
    _cancelTimer();
    _syncing = true;
    try {
      final notice = _describe();
      if (notice == null) {
        _up = _needsHide = false;
        _shown = null;
        await _surface.hide();
      } else {
        _needsHide = true;
        _up = await _surface.show(notice);
        _shown = _up ? notice : null;
        _refused = !_up;
      }
    } catch (error) {
      debugPrint('[background_work] sync failed: $error');
      _up = false;
      _shown = null;
      _refused = true;
    } finally {
      _syncing = false;
    }
    _changed();
  }
}

enum _Step { appear, update, drop }
