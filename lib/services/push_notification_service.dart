import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../firebase_options.dart';
import '../models/app_update_info.dart';
import '../models/chat_models.dart';
import '../models/leaderboard_models.dart';
import '../models/user_profile.dart';
import 'firestore_service.dart';

// DO NOT REMOVE OR BYPASS: Lerno Notification Icon & Channel Guard
// Keep `@drawable/ic_notification` (monochrome app logo) and channel ID
// `lerno_alerts` synchronized with `android/app/src/main/AndroidManifest.xml`.

/// Top-level background FCM handler required by `firebase_messaging`.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
  } catch (e) {
    debugPrint('Background FCM init skipped: $e');
  }
  debugPrint('Background FCM message received: ${message.messageId}');
}

/// Supported notification route types for tap handling.
abstract final class NotificationTypes {
  static const String chatMessage = 'chat_message';
  static const String leaderboardUpdate = 'leaderboard_update';
  static const String appUpdate = 'app_update';
  static const String aiUpdate = 'ai_update';
}

/// Compact serializable tap payload for deep routing inside `MainShellScreen`.
class NotificationRoute {
  const NotificationRoute({
    required this.type,
    this.notificationId = '',
    this.chatId = '',
    this.peerUid = '',
    this.peerName = '',
    this.peerGrade = '',
    this.isGroup = false,
    this.versionCode = 0,
  });

  final String type;
  final String notificationId;
  final String chatId;
  final String peerUid;
  final String peerName;
  final String peerGrade;
  final bool isGroup;
  final int versionCode;

  Map<String, dynamic> toJson() => {
        'type': type,
        if (notificationId.isNotEmpty) 'notificationId': notificationId,
        if (chatId.isNotEmpty) 'chatId': chatId,
        if (peerUid.isNotEmpty) 'peerUid': peerUid,
        if (peerName.isNotEmpty) 'peerName': peerName,
        if (peerGrade.isNotEmpty) 'peerGrade': peerGrade,
        if (isGroup) 'isGroup': true,
        if (versionCode > 0) 'versionCode': versionCode,
      };

  String encode() => jsonEncode(toJson());

  static NotificationRoute? tryParsePayload(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return fromMap(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  static NotificationRoute? fromMap(Map<String, dynamic> data) {
    final type = (data['type'] ?? data['notificationType'] ?? '')
        .toString()
        .trim();
    if (type.isEmpty) return null;
    final roomId = (data['chatId'] ?? data['roomId'] ?? '').toString().trim();
    final isGroup = data['isGroup'] == true ||
        data['isGroup'] == 'true' ||
        roomId == AppConstants.globalGroupRoomId;
    final rawCode = data['versionCode'];
    final versionCode = rawCode is num
        ? rawCode.toInt()
        : int.tryParse(rawCode?.toString() ?? '') ?? 0;

    return NotificationRoute(
      type: type,
      notificationId:
          (data['notificationId'] ?? data['messageId'] ?? '').toString().trim(),
      chatId: isGroup ? AppConstants.globalGroupRoomId : roomId,
      peerUid: (data['peerUid'] ?? data['senderId'] ?? '').toString().trim(),
      peerName: (data['peerName'] ?? data['senderName'] ?? '').toString().trim(),
      peerGrade: (data['peerGrade'] ?? '').toString().trim(),
      isGroup: isGroup,
      versionCode: versionCode,
    );
  }
}

/// Deduplicates notification IDs within a cooldown window so FCM pushes and
/// Firestore realtime listeners never spam the Android notification shade.
class NotificationDeduplicator {
  NotificationDeduplicator({
    this.idCooldown = const Duration(minutes: 2),
    this.maxEntries = 150,
  });

  final Duration idCooldown;
  final int maxEntries;
  final Map<String, DateTime> _seenAt = {};

  /// Returns `true` if this [notificationId] should be shown now.
  bool shouldShow(String notificationId, {DateTime? now}) {
    final key = notificationId.trim();
    if (key.isEmpty) return true;
    final ts = now ?? DateTime.now();
    final last = _seenAt[key];
    if (last != null && ts.difference(last) < idCooldown) {
      return false;
    }
    _seenAt[key] = ts;
    if (_seenAt.length > maxEntries) {
      final cutoff = ts.subtract(idCooldown);
      _seenAt.removeWhere((_, time) => time.isBefore(cutoff));
    }
    return true;
  }

  void clear() => _seenAt.clear();
}

/// Manages Firebase Cloud Messaging, high-importance Android notification
/// channel (`lerno_alerts`) with monochrome app logo (`@drawable/ic_notification`),
/// FCM token sync under `users/{uid}.fcmTokens`, realtime chat/leaderboard/update
/// alerts, foreground active-chat suppression, deduplication, and tap routing.
class PushNotificationService {
  PushNotificationService({
    FlutterLocalNotificationsPlugin? localNotifications,
    NotificationDeduplicator? deduplicator,
    bool? isAndroidOverride,
  })  : _local = localNotifications ?? FlutterLocalNotificationsPlugin(),
        _deduper = deduplicator ?? NotificationDeduplicator(),
        _isAndroidOverride = isAndroidOverride;

  // DO NOT REMOVE OR BYPASS: Lerno Notification Icon & Channel Guard
  static const String notificationIcon = '@drawable/ic_notification';
  static const Color notificationAccentColor = Color(0xFF0EA5E9);
  static const AndroidNotificationChannel alertsChannel =
      AndroidNotificationChannel(
    AppConstants.notificationChannelId,
    AppConstants.notificationChannelName,
    description: AppConstants.notificationChannelDescription,
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
    showBadge: true,
  );

  final FlutterLocalNotificationsPlugin _local;
  final NotificationDeduplicator _deduper;
  final bool? _isAndroidOverride;

  bool _initialized = false;
  bool _fcmListenersBound = false;
  String? _activeUid;
  String? _currentToken;
  String? _activeChatId;
  NotificationRoute? _pendingRoute;
  void Function(NotificationRoute route)? _onRoute;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _fgMsgSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;
  StreamSubscription<List<DirectChatRoom>>? _directChatsSub;
  StreamSubscription<GroupChatSummary?>? _groupSummarySub;
  StreamSubscription<LeaderboardEntry?>? _leaderboardSub;

  // Baseline caches to suppress launch-time historical replay spam
  bool _directSeeded = false;
  final Map<String, int> _directLastSeenMs = {};
  bool _groupSeeded = false;
  int _groupLastSeenMs = 0;
  bool _lbSeeded = false;
  int _lastPoints = 0;

  bool get _isAndroid => _isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  /// Active chat ID currently open in foreground (suppresses duplicate banners).
  String? get activeChatId => _activeChatId;

  /// Marks the chat room currently visible on screen (or `null` on exit).
  void setActiveChat(String? chatId) {
    final trimmed = chatId?.trim();
    _activeChatId = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// Registers the UI tap router and immediately drains any cold-start route.
  void attachRouter(void Function(NotificationRoute route) onRoute) {
    _onRoute = onRoute;
    final pending = _pendingRoute;
    if (pending != null) {
      _pendingRoute = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => onRoute(pending));
    }
  }

  void detachRouter() {
    _onRoute = null;
  }

  /// Pure helper to test whether a foreground notification should be suppressed.
  bool shouldSuppressForeground({
    required NotificationRoute route,
  }) {
    if (route.type != NotificationTypes.chatMessage) return false;
    final active = _activeChatId;
    if (active == null || active.isEmpty) return false;
    final target = route.isGroup ? AppConstants.globalGroupRoomId : route.chatId;
    return target.isNotEmpty && target == active;
  }

  /// Initializes local notification plugin, Android channel, safe Android 13+
  /// permission prompt (at most once), FCM listeners, token sync, and realtime
  /// Firestore alert listeners for [profile].
  Future<void> initializeForUser({
    required UserProfile profile,
    required FirestoreService firestore,
    bool enableFcm = true,
  }) async {
    if (kIsWeb || AppConstants.deferAuth) return;

    await _ensureLocalInitialized();

    final uidChanged = _activeUid != profile.uid;
    _activeUid = profile.uid;

    if (enableFcm) {
      await _requestPermissionOnce();
      await _bindFcmListeners(firestore);
      await _syncFcmTokenAndTopic(profile.uid, firestore);
    }

    if (uidChanged || _directChatsSub == null) {
      _startRealtimeListeners(profile: profile, firestore: firestore);
    }
  }

  Future<void> _ensureLocalInitialized() async {
    if (_initialized) return;
    _initialized = true;
    try {
      // DO NOT REMOVE OR BYPASS: Lerno Notification Icon & Channel Guard
      const androidInit = AndroidInitializationSettings(notificationIcon);
      const initSettings = InitializationSettings(android: androidInit);

      await _local.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (response) {
          final route = NotificationRoute.tryParsePayload(response.payload);
          if (route != null) _dispatchRoute(route);
        },
      );

      if (_isAndroid) {
        final androidPlugin = _local
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        await androidPlugin?.createNotificationChannel(alertsChannel);
      }

      // Check cold-start tap from local notification
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        final route = NotificationRoute.tryParsePayload(
          launch?.notificationResponse?.payload,
        );
        if (route != null) _dispatchRoute(route);
      }
    } catch (e) {
      debugPrint('Local notification init skipped: $e');
    }
  }

  Future<void> _requestPermissionOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastPrompt =
          prefs.getInt(AppConstants.notifPermissionPromptedKey) ?? 0;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      // Never spam OS permission dialogs (prompt at most once per 14 days).
      const cooldownMs = 14 * 24 * 60 * 60 * 1000;
      if (lastPrompt > 0 && (nowMs - lastPrompt) < cooldownMs) return;

      await prefs.setInt(AppConstants.notifPermissionPromptedKey, nowMs);

      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (_isAndroid) {
        final androidPlugin = _local
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        await androidPlugin?.requestNotificationsPermission();
      }
    } catch (e) {
      debugPrint('Notification permission request skipped: $e');
    }
  }

  Future<void> _bindFcmListeners(FirestoreService firestore) async {
    if (_fcmListenersBound) return;
    _fcmListenersBound = true;

    try {
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(
        (newToken) async {
          _currentToken = newToken;
          final uid = _activeUid;
          if (uid != null && uid.isNotEmpty) {
            await firestore.addFcmToken(uid, newToken).catchError((Object e) {
              debugPrint('FCM token refresh save skipped: $e');
            });
          }
        },
      );

      _fgMsgSub = FirebaseMessaging.onMessage.listen((message) {
        unawaited(_handleForegroundRemoteMessage(message));
      });

      _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
        final route = NotificationRoute.fromMap(message.data);
        if (route != null) _dispatchRoute(route);
      });

      // Cold-start tap from terminated FCM push
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) {
        final route = NotificationRoute.fromMap(initial.data);
        if (route != null) _dispatchRoute(route);
      }
    } catch (e) {
      debugPrint('FCM listener binding skipped: $e');
    }
  }

  Future<void> _syncFcmTokenAndTopic(
    String uid,
    FirestoreService firestore,
  ) async {
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.trim().isNotEmpty) {
        _currentToken = token.trim();
        await firestore.addFcmToken(uid, _currentToken!);
      }
    } catch (e) {
      debugPrint('FCM token sync skipped: $e');
    }

    try {
      await FirebaseMessaging.instance
          .subscribeToTopic(AppConstants.fcmUpdatesTopic);
    } catch (e) {
      debugPrint('FCM topic subscribe skipped: $e');
    }
  }

  Future<void> _handleForegroundRemoteMessage(RemoteMessage message) async {
    final data = message.data;
    final route = NotificationRoute.fromMap(data) ??
        const NotificationRoute(type: NotificationTypes.aiUpdate);

    if (shouldSuppressForeground(route: route)) return;

    final notifId = route.notificationId.isNotEmpty
        ? route.notificationId
        : (message.messageId ?? '${route.type}_${data['title'] ?? ''}');
    final title = (message.notification?.title ?? data['title'] ?? AppConstants.appName)
        .toString()
        .trim();
    final body = (message.notification?.body ?? data['body'] ?? '')
        .toString()
        .trim();
    if (body.isEmpty && title.isEmpty) return;

    await showSystemNotification(
      notificationId: notifId,
      title: title.isEmpty ? AppConstants.appName : title,
      body: body,
      route: route,
    );
  }

  void _startRealtimeListeners({
    required UserProfile profile,
    required FirestoreService firestore,
  }) {
    _cancelRealtimeListeners();
    _directSeeded = false;
    _directLastSeenMs.clear();
    _groupSeeded = false;
    _groupLastSeenMs = 0;
    _lbSeeded = false;
    _lastPoints = 0;

    // 1. Direct chat real-time alerts
    _directChatsSub = firestore.streamDirectChats(profile.uid).listen(
      (rooms) {
        if (!_directSeeded) {
          for (final r in rooms) {
            _directLastSeenMs[r.chatId] = r.lastMessageAt.millisecondsSinceEpoch;
          }
          _directSeeded = true;
          return;
        }
        for (final room in rooms) {
          final tsMs = room.lastMessageAt.millisecondsSinceEpoch;
          final prevMs = _directLastSeenMs[room.chatId] ?? 0;
          _directLastSeenMs[room.chatId] = tsMs;
          if (tsMs <= prevMs) continue;
          if (room.lastSenderId.isEmpty || room.lastSenderId == profile.uid) {
            continue;
          }
          final preview = room.lastMessage.trim();
          if (preview.isEmpty) continue;
          final peerUid = room.peerUid(profile.uid);
          final peerName = room.peerName(profile.uid);
          final peerGrade = room.peerGrade(profile.uid);
          final route = NotificationRoute(
            type: NotificationTypes.chatMessage,
            notificationId: 'chat_${room.chatId}_$tsMs',
            chatId: room.chatId,
            peerUid: peerUid,
            peerName: peerName,
            peerGrade: peerGrade,
            isGroup: false,
          );
          if (shouldSuppressForeground(route: route)) continue;
          unawaited(
            showSystemNotification(
              notificationId: route.notificationId,
              title: peerName,
              body: _clip(preview, 110),
              route: route,
            ),
          );
        }
      },
      onError: (Object e) => debugPrint('Direct chat alert stream skipped: $e'),
    );

    // 2. AARTAV Community group chat real-time alerts
    _groupSummarySub = firestore.streamGroupSummary().listen(
      (summary) {
        if (summary == null) return;
        final tsMs = summary.lastMessageAt.millisecondsSinceEpoch;
        if (!_groupSeeded) {
          _groupLastSeenMs = tsMs;
          _groupSeeded = true;
          return;
        }
        if (tsMs <= _groupLastSeenMs) return;
        _groupLastSeenMs = tsMs;
        final sender = summary.lastSenderName.trim();
        final preview = summary.lastMessage.trim();
        if (preview.isEmpty) return;
        // Skip own messages when display name matches cleanly
        if (sender.isNotEmpty &&
            sender.toLowerCase() == profile.fullName.trim().toLowerCase()) {
          return;
        }
        final route = NotificationRoute(
          type: NotificationTypes.chatMessage,
          notificationId: 'group_${summary.roomId}_$tsMs',
          chatId: AppConstants.globalGroupRoomId,
          peerName: 'AARTAV Community',
          isGroup: true,
        );
        if (shouldSuppressForeground(route: route)) return;
        unawaited(
          showSystemNotification(
            notificationId: route.notificationId,
            title: sender.isEmpty ? 'AARTAV Community' : '$sender • Community',
            body: _clip(preview, 110),
            route: route,
          ),
        );
      },
      onError: (Object e) => debugPrint('Group chat alert stream skipped: $e'),
    );

    // 3. Leaderboard points/rank delta real-time alerts
    _leaderboardSub = firestore.streamLeaderboardEntry(profile.uid).listen(
      (entry) {
        if (entry == null) return;
        if (!_lbSeeded) {
          _lastPoints = entry.totalPoints;
          _lbSeeded = true;
          return;
        }
        final delta = entry.totalPoints - _lastPoints;
        _lastPoints = entry.totalPoints;
        if (delta <= 0) return;
        final route = NotificationRoute(
          type: NotificationTypes.leaderboardUpdate,
          notificationId: 'lb_${profile.uid}_${entry.totalPoints}',
        );
        unawaited(
          showSystemNotification(
            notificationId: route.notificationId,
            title: 'Leaderboard Update',
            body: '+$delta pts! Your score is now ${entry.totalPoints} pts.',
            route: route,
          ),
        );
      },
      onError: (Object e) => debugPrint('Leaderboard alert stream skipped: $e'),
    );
  }

  /// Shows a one-time notification when a newer `version.json` release exists.
  Future<void> notifyAppUpdate(AppUpdateInfo info) async {
    if (kIsWeb || AppConstants.deferAuth || info.versionCode <= 0) return;
    try {
      await _ensureLocalInitialized();
      final prefs = await SharedPreferences.getInstance();
      final alreadyNotified =
          prefs.getInt(AppConstants.notifiedUpdateCodeKey) ?? 0;
      if (alreadyNotified >= info.versionCode) return;

      await prefs.setInt(AppConstants.notifiedUpdateCodeKey, info.versionCode);
      final route = NotificationRoute(
        type: NotificationTypes.appUpdate,
        notificationId: 'update_${info.versionCode}',
        versionCode: info.versionCode,
      );
      await showSystemNotification(
        notificationId: route.notificationId,
        title: 'Update Available • ${info.displayVersion}',
        body: info.changelog.trim().isNotEmpty
            ? _clip(info.changelog.trim(), 110)
            : 'Tap to install the latest AARTAV update safely.',
        route: route,
      );
    } catch (e) {
      debugPrint('App update notification skipped: $e');
    }
  }

  /// Renders a deduplicated high-importance Android notification using the
  /// monochrome Lerno logo (`@drawable/ic_notification`) and `lerno_alerts`.
  Future<void> showSystemNotification({
    required String notificationId,
    required String title,
    required String body,
    required NotificationRoute route,
  }) async {
    if (kIsWeb) return;
    if (!_deduper.shouldShow(notificationId)) return;

    await _ensureLocalInitialized();
    try {
      // DO NOT REMOVE OR BYPASS: Lerno Notification Icon & Channel Guard
      final androidDetails = AndroidNotificationDetails(
        AppConstants.notificationChannelId,
        AppConstants.notificationChannelName,
        channelDescription: AppConstants.notificationChannelDescription,
        icon: notificationIcon,
        color: notificationAccentColor,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        channelShowBadge: true,
        autoCancel: true,
        styleInformation: BigTextStyleInformation(body),
      );
      final details = NotificationDetails(android: androidDetails);
      final numericId = notificationId.hashCode & 0x7fffffff;

      await _local.show(
        id: numericId,
        title: title,
        body: body,
        notificationDetails: details,
        payload: route.encode(),
      );
    } catch (e) {
      debugPrint('Show notification skipped: $e');
    }
  }

  /// Removes this device's FCM token from `users/{uid}.fcmTokens` and stops
  /// realtime listeners on logout so signed-out devices never receive alerts.
  Future<void> removeTokenOnSignOut(
    String uid,
    FirestoreService firestore,
  ) async {
    _cancelRealtimeListeners();
    _activeUid = null;
    _activeChatId = null;

    if (kIsWeb || AppConstants.deferAuth) return;
    try {
      final token = _currentToken ?? await FirebaseMessaging.instance.getToken();
      if (token != null && token.trim().isNotEmpty) {
        await firestore.removeFcmToken(uid, token.trim());
      }
      _currentToken = null;
    } catch (e) {
      debugPrint('FCM token removal on sign-out skipped: $e');
    }
  }

  void _dispatchRoute(NotificationRoute route) {
    final router = _onRoute;
    if (router != null) {
      router(route);
    } else {
      _pendingRoute = route;
    }
  }

  void _cancelRealtimeListeners() {
    _directChatsSub?.cancel();
    _directChatsSub = null;
    _groupSummarySub?.cancel();
    _groupSummarySub = null;
    _leaderboardSub?.cancel();
    _leaderboardSub = null;
  }

  void dispose() {
    _cancelRealtimeListeners();
    _tokenRefreshSub?.cancel();
    _fgMsgSub?.cancel();
    _openedAppSub?.cancel();
    _onRoute = null;
  }

  String _clip(String text, int maxLen) {
    if (text.length <= maxLen) return text;
    return '${text.substring(0, maxLen - 1)}…';
  }
}
