import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show NotificationResponse;

import '../platform/haptics.dart';
import 'background_work/background_task.dart';
import 'background_work/background_work.dart';
import 'notifications/message_notification_presenter.dart';

class NotificationNavigationData {
  final String charId;
  final String? sessionId;
  final String? msgId;

  const NotificationNavigationData({
    required this.charId,
    this.sessionId,
    this.msgId,
  });
}

/// Immutable authority for work that may only target the chat currently
/// visible to the user. [revision] invalidates snapshots on context changes.
class ActiveChatContext {
  const ActiveChatContext({
    required this.charId,
    required this.sessionId,
    required this.revision,
  });

  final String charId;
  final String sessionId;
  final int revision;
}

/// Held by the pipeline for as long as one reply is being made.
class GenerationForegroundLease {
  GenerationForegroundLease._(this._service, this._work);

  final GenerationNotificationService _service;
  final BackgroundWorkHandle _work;
  bool _released = false;

  /// Names who is writing, once the character is loaded.
  void describe(String? charName) => _work.detail = charName;

  Future<void> release() async {
    if (_released) return;
    _released = true;
    _service._generationLeaseCount--;
    _work.end();
  }
}

/// Held by detached work that follows a reply.
class PostGenerationForegroundLease {
  PostGenerationForegroundLease._(this._work);

  final BackgroundWorkHandle _work;

  Future<void> release() async => _work.end();
}

/// Decides when the user should be told a reply landed.
///
/// Presentation lives in [MessageNotificationPresenter], and keeping the app
/// alive while something is generated in [BackgroundWork]; this class owns the
/// policy around messages — app lifecycle and which chat is on screen — and
/// hands the generation pipeline its leases.
class GenerationNotificationService {
  GenerationNotificationService._();
  static final GenerationNotificationService instance =
      GenerationNotificationService._();

  MessageNotificationPresenter _presenter = MessageNotificationPresenter();
  final StreamController<NotificationNavigationData> _navigationController =
      StreamController<NotificationNavigationData>.broadcast();
  final StreamController<void> _activeContextChanges =
      StreamController<void>.broadcast();

  int _generationLeaseCount = 0;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  NotificationNavigationData? _pendingNotificationData;
  String? _activeCharId;
  String? _activeSessionId;
  int _activeContextRevision = 0;

  Stream<NotificationNavigationData> get navigationStream =>
      _navigationController.stream;

  /// Emits whenever an active-chat authority snapshot becomes stale.
  Stream<void> get activeChatContextChanges => _activeContextChanges.stream;

  /// Why the last message notification failed to reach the OS, if it did.
  String? get lastNotificationError => _presenter.lastError;

  /// Which form of the notification the OS accepted last — "plain" means this
  /// device refused the messaging style or the sender avatar.
  String? get lastDeliveredNotificationForm => _presenter.lastDeliveredForm;

  /// Whether this platform has a notification backend at all.
  bool get notificationsSupported => _presenter.isSupported;

  /// Swaps in a fake presenter so the notification *policy* — which reply
  /// warrants telling the user — can be tested without a platform channel.
  @visibleForTesting
  void debugSetPresenter(MessageNotificationPresenter presenter) {
    _presenter = presenter;
  }

  /// Stable notification ID in range 1..2147483646, mirrors Vue stableIdFromString.
  int _stableId(String str) {
    int hash = 0;
    for (int i = 0; i < str.length; i++) {
      hash = ((hash << 5) - hash) + str.codeUnitAt(i);
      hash = hash.toSigned(32);
    }
    return (hash.abs() % 2147483646) + 1;
  }

  Future<void> init() async {
    if (!_presenter.isSupported) return;
    await _presenter.ensureInitialized(onTap: _onNotificationTapped);

    // Restore pending data when app is cold-launched from a notification tap.
    final payload = await _presenter.consumeLaunchPayload();
    if (payload != null) _pendingNotificationData = _parsePayload(payload);
  }

  void updateLifecycleState(AppLifecycleState state) {
    if (_lifecycleState == state) return;
    _lifecycleState = state;
    BackgroundWork.instance.setAppInForeground(
      state == AppLifecycleState.resumed,
    );
    _activeContextRevision++;
    _activeContextChanges.add(null);
  }

  /// Read-only authority snapshot for user-visible chat work.
  ActiveChatContext? get activeChatContext {
    final charId = _activeCharId;
    final sessionId = _activeSessionId;
    if (_lifecycleState != AppLifecycleState.resumed ||
        charId == null ||
        charId.isEmpty ||
        sessionId == null ||
        sessionId.isEmpty) {
      return null;
    }
    return ActiveChatContext(
      charId: charId,
      sessionId: sessionId,
      revision: _activeContextRevision,
    );
  }

  bool isCurrentActiveChatContext(ActiveChatContext context) {
    final current = activeChatContext;
    return current != null &&
        current.charId == context.charId &&
        current.sessionId == context.sessionId &&
        current.revision == context.revision;
  }

  /// True when the given character+session is the one the user currently has
  /// open and focused (app resumed). Mirrors the suppression check used for
  /// message notifications — used to decide whether a completed reply should be
  /// flagged unread in the chat list.
  bool isActiveSession(String charId, String? sessionId) {
    if (_lifecycleState != AppLifecycleState.resumed) return false;
    if (_activeCharId != charId) return false;
    return sessionId == null || _activeSessionId == sessionId;
  }

  /// Call when the user opens / focuses a chat screen to suppress redundant
  /// notifications for that character+session. Pass nulls when leaving.
  ///
  /// Focusing a chat also dismisses whatever notification that character has
  /// already posted: the user is looking at the message it points to, so
  /// leaving it in the shade would send them back to a chat they are in.
  void setActiveContext(String? charId, String? sessionId) {
    if (_activeCharId == charId && _activeSessionId == sessionId) return;
    _activeCharId = charId;
    _activeSessionId = sessionId;
    _activeContextRevision++;
    _activeContextChanges.add(null);
    if (charId != null && charId.isNotEmpty) {
      unawaited(clearMessageNotifications(charId));
    }
  }

  Future<GenerationForegroundLease> acquireGenerationLease() async {
    _generationLeaseCount++;
    return GenerationForegroundLease._(
      this,
      BackgroundWork.instance.begin(BackgroundTask.reply),
    );
  }

  Future<void> onGenerationCompleted(
    String charName,
    String charId, {
    String? messagePreview,
    String? sessionId,
    String? msgId,
    String? avatarPath,
  }) async {
    // Buzz the moment the bot's reply lands, whether the app is foregrounded
    // (user watching the chat) or backgrounded (paired with the notification
    // below). Gated by the user's incoming-message vibration toggle.
    await Haptics.messageReceived();

    // No lifecycle gate here: a reply is worth a notification whenever the user
    // is not looking at the chat it landed in, and being in *another* chat (or
    // on the character list) counts. [sendMessageNotification] owns that check
    // — it compares the target chat against the one on screen, which is the
    // only comparison that distinguishes "already read it" from "did not see
    // it". Gating on `AppLifecycleState.resumed` here made that check dead code
    // and dropped every notification while Glaze was open.
    await sendMessageNotification(
      charName,
      messagePreview ?? 'New message received',
      avatarPath,
      charId,
      sessionId: sessionId,
      msgId: msgId,
    );
  }

  /// Acquire an additional foreground hold for detached post-generation work.
  /// The main pipeline keeps its original hold through awaited post-gen phases.
  Future<PostGenerationForegroundLease> acquirePostGenerationLease() async =>
      PostGenerationForegroundLease._(
        BackgroundWork.instance.begin(BackgroundTask.replyProcessing),
      );

  bool get isGenerating => _generationLeaseCount > 0;

  /// Shows a message notification. Suppressed only while the user is actually
  /// looking at that chat — the app is resumed *and* the same charId+sessionId
  /// is the one on screen (mirrors Vue.js visibility + activeContext check).
  Future<bool> sendMessageNotification(
    String title,
    String body,
    String? avatarPath,
    String charId, {
    String? sessionId,
    String? msgId,
  }) async {
    if (_lifecycleState == AppLifecycleState.resumed) {
      if (_activeCharId == charId &&
          (sessionId == null || _activeSessionId == sessionId)) {
        return false;
      }
    }
    return _post(
      title: title,
      body: body,
      avatarPath: avatarPath,
      charId: charId,
      sessionId: sessionId,
      msgId: msgId,
    );
  }

  /// Posts a notification for the user's own "test notification" action,
  /// bypassing the on-screen-chat suppression. Returns whether it reached the
  /// OS; on failure [lastNotificationError] says why.
  Future<bool> sendTestNotification(String title, String body) => _post(
    title: title,
    body: body,
    avatarPath: null,
    charId: '__glaze_notification_self_test__',
    sessionId: null,
    msgId: null,
    // No chat behind this one, so give the tap nothing to navigate to.
    payloadOverride: '',
  );

  Future<bool> _post({
    required String title,
    required String body,
    required String? avatarPath,
    required String charId,
    required String? sessionId,
    required String? msgId,
    String? payloadOverride,
  }) async {
    if (!_presenter.isSupported) return false;
    // Retry initialization rather than staying dead for the process: a failure
    // during startup (missing drawable, permission not yet granted) must not
    // cost every notification afterwards.
    if (!await _presenter.ensureInitialized(onTap: _onNotificationTapped)) {
      return false;
    }
    return _presenter.show(
      id: _stableId(charId),
      title: title,
      body: body,
      payload: payloadOverride ?? _buildPayload(charId, sessionId, msgId),
      groupKey: charId,
      avatarPath: avatarPath,
    );
  }

  /// Whether the OS currently lets Glaze post notifications (`null` where the
  /// platform cannot answer). Used by the settings self-test to tell a blocked
  /// app apart from a broken notification.
  Future<bool?> areNotificationsEnabled() =>
      _presenter.areNotificationsEnabled();

  /// Whether this platform asks the user before it will post notifications —
  /// i.e. whether onboarding has anything to offer on the subject.
  bool get notificationsNeedPermission =>
      _presenter.isSupported && MessageNotificationPresenter.promptsForPermission;

  /// Shows the OS permission dialog. Called from the onboarding slide that
  /// explains what notifications are for, and from the skip handler when the
  /// reader never reached that slide — never at startup (see
  /// [MessageNotificationPresenter.requestPermission]).
  Future<bool> requestNotificationPermission() async {
    if (!_presenter.isSupported) return false;
    await _presenter.ensureInitialized(onTap: _onNotificationTapped);
    return _presenter.requestPermission();
  }

  /// Cancels delivered notifications for a character (e.g. when the user
  /// opens that chat). Mirrors Vue.js clearMessageNotifications.
  Future<void> clearMessageNotifications(String charId) =>
      _presenter.cancel(_stableId(charId));

  /// Returns and clears the notification data from the last tap — used to
  /// navigate on app launch from a background/terminated notification.
  NotificationNavigationData? consumePendingNotificationData() {
    final data = _pendingNotificationData;
    _pendingNotificationData = null;
    return data;
  }

  void _onNotificationTapped(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null) return;
    final data = _parsePayload(payload);
    if (data != null) {
      _pendingNotificationData = data;
      _navigationController.add(data);
    }
  }

  NotificationNavigationData? _parsePayload(String payload) {
    if (!payload.startsWith('chat:')) return null;
    final parts = payload.substring(5).split(':');
    if (parts.isEmpty || parts[0].isEmpty) return null;
    return NotificationNavigationData(
      charId: parts[0],
      sessionId: parts.length > 1 && parts[1].isNotEmpty ? parts[1] : null,
      msgId: parts.length > 2 && parts[2].isNotEmpty ? parts[2] : null,
    );
  }

  String _buildPayload(String charId, String? sessionId, String? msgId) =>
      'chat:$charId:${sessionId ?? ''}:${msgId ?? ''}';

  void dispose() {
    _navigationController.close();
    _activeContextChanges.close();
  }
}
