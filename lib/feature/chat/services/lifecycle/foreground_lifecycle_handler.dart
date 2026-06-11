import 'package:flutter/foundation.dart';

import '../notification_service.dart';
import 'app_presence_state.dart';
import 'lifecycle_behavior_config.dart';

/// FOREGROUND holati uchun WebSocket va notification qoidalarini boshqaradi.
///
/// Ilova ekranda ochiq bo'lganda Flutter WebSocket ishlatiladi.
/// Native background service esa foregroundda socketni uzmasligi kerak.
class ForegroundLifecycleHandler {
  ForegroundLifecycleHandler(this._notificationService);

  final NotificationService _notificationService;

  Future<void> onEnterForeground({
    required LifecycleBehaviorConfig config,
    required bool connectionDesired,
  }) async {
    debugPrint('[ForegroundHandler] ilova foregroundga kirdi');
    await _notificationService.setAppInForeground(true);
    await _notificationService.syncLifecycleConfig(config);
    await _notificationService.setDevicePresenceState(
      AppPresenceState.foreground,
      connectionDesired: connectionDesired,
    );
  }

  bool shouldKeepSocket(LifecycleBehaviorConfig config) {
    return config.socketInForeground;
  }

  bool shouldShowNotification(LifecycleBehaviorConfig config) {
    return config.notifyInForeground;
  }
}
