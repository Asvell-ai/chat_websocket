import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_badge_plus/app_badge_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lifecycle/app_presence_state.dart';
import 'lifecycle/lifecycle_behavior_config.dart';

class NotificationService {
  NotificationService({SharedPreferences? preferences})
    : _preferences = preferences;

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'chat_messages_v3',
    'Chat Messages',
    description: 'Realtime chat xabarlari uchun kanal',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
    showBadge: true,
  );

  static const _customSoundPathKey = 'custom_notification_sound_path_v1';

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  final SharedPreferences? _preferences;

  static const MethodChannel _backgroundNotificationsChannel = MethodChannel(
    'chat_app/background_notifications',
  );

  bool _isInitialized = false;
  void Function(Map<String, dynamic> message)? _onNativeSocketMessage;
  final StreamController<AppPresenceState> _nativePresenceController =
      StreamController<AppPresenceState>.broadcast();
  LifecycleBehaviorConfig _lifecycleConfig = const LifecycleBehaviorConfig();
  String _activeNotificationChannelId = _channel.id;

  Future<void> initialize() async {
    if (_isInitialized) {
      return;
    }

    _isInitialized = true;
    await _initializeLocalNotifications();
    _registerNativeSocketBridge();
  }

  void registerNativeSocketMessageHandler(
    void Function(Map<String, dynamic> message) onMessage,
  ) {
    _onNativeSocketMessage = onMessage;
  }

  void _registerNativeSocketBridge() {
    if (!supportsNativeBackgroundListener) {
      return;
    }

    _backgroundNotificationsChannel.setMethodCallHandler((call) async {
      if (call.method == 'onPresenceStateChanged') {
        final rawState = call.arguments;
        if (rawState is String) {
          final state = AppPresenceState.fromKey(rawState);
          if (state != null) {
            _nativePresenceController.add(state);
          }
        }
        return;
      }

      if (call.method != 'onSocketMessage') {
        return;
      }

      final raw = call.arguments;
      if (raw is! String || raw.isEmpty) {
        return;
      }

      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _onNativeSocketMessage?.call(decoded);
          return;
        }
        if (decoded is Map) {
          _onNativeSocketMessage?.call(decoded.cast<String, dynamic>());
        }
      } catch (error, stackTrace) {
        debugPrint('Failed to parse native socket message: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    });
  }

  Future<bool> isNativeSocketConnected() async {
    if (!supportsNativeBackgroundListener) {
      return false;
    }

    try {
      final connected = await _backgroundNotificationsChannel
          .invokeMethod<bool>('isSocketConnected');
      return connected ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> sendNativeSocketPayload(String payload) async {
    if (!supportsNativeBackgroundListener) {
      return false;
    }

    try {
      final sent = await _backgroundNotificationsChannel.invokeMethod<bool>(
        'sendSocketPayload',
        {'payload': payload},
      );
      return sent ?? false;
    } catch (error, stackTrace) {
      debugPrint('Failed to send native socket payload: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<String?> getToken() async {
    await initialize();
    // Firebase token is no longer used — native WebSocket handles everything
    return null;
  }

  void listenForTokenRefresh(Future<void> Function(String token) onToken) {
    // Firebase token refresh is no longer used
  }

  Future<void> updateBadge(int count) async {
    if (kIsWeb) {
      return;
    }

    if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) {
      return;
    }

    try {
      if (!await AppBadgePlus.isSupported()) {
        return;
      }

      await AppBadgePlus.updateBadge(count < 0 ? 0 : count);
    } on MissingPluginException {
      // Ignore when the platform plugin is unavailable on the current target.
    } on PlatformException catch (error, stackTrace) {
      debugPrint('AppBadgePlus update failed: ${error.message ?? error.code}');
      debugPrintStack(stackTrace: stackTrace);
    } catch (error, stackTrace) {
      debugPrint('Unexpected badge update error: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> clearBadge() async {
    await updateBadge(0);
  }

  LifecycleBehaviorConfig get lifecycleConfig => _lifecycleConfig;

  Stream<AppPresenceState> watchNativePresenceState() {
    return _nativePresenceController.stream;
  }

  Future<void> syncLifecycleConfig(LifecycleBehaviorConfig config) async {
    _lifecycleConfig = config;
    if (!supportsNativeBackgroundListener) {
      return;
    }

    try {
      await _backgroundNotificationsChannel.invokeMethod('syncLifecycleConfig', {
        'config': config.toJson(),
      });
    } catch (error, stackTrace) {
      debugPrint('Failed to sync lifecycle config: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> setDevicePresenceState(
    AppPresenceState state, {
    required bool connectionDesired,
  }) async {
    if (!supportsNativeBackgroundListener) {
      return;
    }

    try {
      await _backgroundNotificationsChannel.invokeMethod('setPresenceState', {
        'state': state.storageKey,
        'connectionDesired': connectionDesired,
      });
    } catch (error, stackTrace) {
      debugPrint('Failed to set presence state: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<String?> loadCustomSoundPath() async {
    return _preferences?.getString(_customSoundPathKey);
  }

  Future<void> syncCustomNotificationSound(String filePath) async {
    if (!supportsNativeBackgroundListener) {
      return;
    }

    try {
      final channelId = await _backgroundNotificationsChannel.invokeMethod<String>(
        'setCustomNotificationSound',
        {'filePath': filePath},
      );
      if (channelId != null && channelId.isNotEmpty) {
        _activeNotificationChannelId = channelId;
      }
    } catch (error, stackTrace) {
      debugPrint('Failed to sync custom notification sound: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> clearCustomNotificationSound() async {
    _activeNotificationChannelId = _channel.id;
    if (!supportsNativeBackgroundListener) {
      return;
    }

    try {
      await _backgroundNotificationsChannel.invokeMethod(
        'clearCustomNotificationSound',
      );
    } catch (error, stackTrace) {
      debugPrint('Failed to clear custom notification sound: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  bool shouldShowNotificationForState(AppPresenceState state) {
    return _lifecycleConfig.notificationEnabledFor(state);
  }

  Future<void> showChatNotification({
    required String title,
    required String body,
    required int badgeCount,
    String? messageId,
    AppPresenceState? presenceState,
  }) async {
    await initialize();
    await updateBadge(badgeCount);

    if (!_supportsLocalNotifications) {
      return;
    }

    final state = presenceState ?? AppPresenceState.foreground;
    if (!shouldShowNotificationForState(state)) {
      debugPrint(
        'Notification skipped for state=${state.label} by lifecycle config',
      );
      return;
    }

    final notificationId = _notificationIdFor(messageId);
    await _showLocalNotification(
      notificationId: notificationId,
      notificationTag: messageId,
      title: title,
      body: body,
      badgeCount: badgeCount,
    );
  }

  bool get supportsNativeBackgroundListener {
    if (kIsWeb) {
      return false;
    }

    return Platform.isAndroid;
  }

  /// Syncs foreground/background state with native Android service so WebSocket
  /// handoff works when the phone is locked or app is minimized.
  Future<void> notifyFlutterUiReady() async {
    if (!supportsNativeBackgroundListener) {
      return;
    }

    try {
      await _backgroundNotificationsChannel.invokeMethod('notifyFlutterReady');
    } catch (error, stackTrace) {
      debugPrint('Failed to notify native splash ready: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> setAppInForeground(bool inForeground) async {
    if (!supportsNativeBackgroundListener) {
      return;
    }

    try {
      await _backgroundNotificationsChannel.invokeMethod('setAppInForeground', {
        'inForeground': inForeground,
      });
    } catch (error, stackTrace) {
      debugPrint('Failed to sync app foreground state: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  /// Starts the native Kotlin ChatBackgroundListenerService via MethodChannel.
  /// This service survives app kill, device reboot, and doesn't require Dart engine.
  Future<void> startBackgroundListener({
    required String userId,
    required String displayName,
    required String platform,
    String? lastMessageId,
    int? lastMessageCreatedAt,
  }) async {
    if (!supportsNativeBackgroundListener) {
      return;
    }

    try {
      await _backgroundNotificationsChannel.invokeMethod('start', {
        'userId': userId,
        'displayName': displayName,
        'platform': platform,
        'lastMessageId': lastMessageId ?? '',
        'lastMessageCreatedAt': lastMessageCreatedAt ?? 0,
      });
      debugPrint('Native background listener started for userId=$userId');
    } catch (error, stackTrace) {
      debugPrint('Failed to start native background listener: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> stopBackgroundListener() async {
    if (!supportsNativeBackgroundListener) {
      return;
    }

    try {
      await _backgroundNotificationsChannel.invokeMethod('stop');
    } catch (error, stackTrace) {
      debugPrint('Failed to stop native background listener: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  /// Takes pending messages collected by the native background service
  /// while the app was killed or in background.
  Future<List<Map<String, dynamic>>> takeBackgroundSocketMessages() async {
    if (!supportsNativeBackgroundListener) {
      return const [];
    }

    try {
      final result = await _backgroundNotificationsChannel.invokeMethod<String>(
        'takeMessages',
      );
      if (result == null || result.isEmpty || result == '[]') {
        return const [];
      }

      final parsed = jsonDecode(result);
      if (parsed is List) {
        return parsed.whereType<Map<String, dynamic>>().toList();
      }

      return const [];
    } catch (error, stackTrace) {
      debugPrint('Failed to take background socket messages: $error');
      debugPrintStack(stackTrace: stackTrace);
      return const [];
    }
  }

  Future<void> _initializeLocalNotifications() async {
    if (kIsWeb) {
      return;
    }

    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const initializationSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: darwinSettings,
      macOS: darwinSettings,
    );

    await _localNotifications.initialize(initializationSettings);

    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(_channel);
    await androidPlugin?.requestNotificationsPermission();
  }

  Future<void> _showLocalNotification({
    required int notificationId,
    required String? notificationTag,
    required String? title,
    required String? body,
    required int? badgeCount,
  }) async {
    await _localNotifications.show(
      notificationId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _activeNotificationChannelId,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          channelShowBadge: true,
          playSound: true,
          enableVibration: true,
          color: const Color(0xFFFF0000),
          enableLights: true,
          ledColor: const Color(0xFFFF0000),
          number: badgeCount,
          subText: badgeCount == null ? null : '$badgeCount ta yangi xabar',
          tag: notificationTag,
          ticker: 'chat_message',
          category: AndroidNotificationCategory.message,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          badgeNumber: badgeCount,
        ),
        macOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          badgeNumber: badgeCount,
        ),
      ),
    );
  }

  int _notificationIdFor(String? key) {
    final trimmedKey = key?.trim();
    if (trimmedKey == null || trimmedKey.isEmpty) {
      return DateTime.now().millisecondsSinceEpoch.remainder(0x7fffffff);
    }

    var hash = 0;
    for (final codeUnit in trimmedKey.codeUnits) {
      hash = (hash * 31 + codeUnit) & 0x7fffffff;
    }

    return hash == 0 ? 1 : hash;
  }

  bool get _supportsLocalNotifications {
    if (kIsWeb) {
      return false;
    }

    return Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  }

  Future<void> dispose() async {
    await _nativePresenceController.close();
  }
}
