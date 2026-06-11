import 'package:flutter/foundation.dart';

import '../notification_service.dart';
import 'app_presence_state.dart';
import 'lifecycle_behavior_config.dart';

/// BACKGROUND holati uchun WebSocket va notification qoidalarini boshqaradi.
///
/// Foydalanuvchi ilovadan chiqsa ham native ChatBackgroundListenerService
/// ishda qoladi va WebSocket ulanishini ushlab turadi.
class BackgroundLifecycleHandler {
  BackgroundLifecycleHandler(this._notificationService);

  final NotificationService _notificationService;

  Future<void> onEnterBackground({
    required LifecycleBehaviorConfig config,
    required bool connectionDesired,
    required Future<void> Function() startBackgroundListener,
  }) async {
    debugPrint('[BackgroundHandler] ilova backgroundga o\'tdi');
    await _notificationService.setAppInForeground(false);
    await _notificationService.syncLifecycleConfig(config);
    await _notificationService.setDevicePresenceState(
      AppPresenceState.background,
      connectionDesired: connectionDesired,
    );

    if (!connectionDesired || !config.socketInBackground) {
      return;
    }

    await startBackgroundListener();
  }

  bool shouldKeepSocket(LifecycleBehaviorConfig config) {
    return config.socketInBackground;
  }

  bool shouldShowNotification(LifecycleBehaviorConfig config) {
    return config.notifyInBackground;
  }
}
