import 'package:flutter/foundation.dart';

import '../notification_service.dart';
import 'app_presence_state.dart';
import 'lifecycle_behavior_config.dart';

/// LOCK holati uchun WebSocket va notification qoidalarini boshqaradi.
///
/// Telefon qulflanganda yoki ekran o'chganda socket uziladi.
/// Telefon ochilganda (unlock) socket qayta ulanadi — agar sozlamada ruxsat bo'lsa.
class LockLifecycleHandler {
  LockLifecycleHandler(this._notificationService);

  final NotificationService _notificationService;

  Future<void> onDeviceLocked({
    required LifecycleBehaviorConfig config,
    required bool connectionDesired,
  }) async {
    debugPrint('[LockHandler] telefon qulflandi / ekran o\'chdi');
    await _notificationService.syncLifecycleConfig(config);
    await _notificationService.setDevicePresenceState(
      AppPresenceState.locked,
      connectionDesired: connectionDesired,
    );
  }

  Future<void> onDeviceUnlocked({
    required LifecycleBehaviorConfig config,
    required bool connectionDesired,
    required bool isAppInForeground,
    required Future<void> Function() startBackgroundListener,
    required Future<void> Function() syncNativeSocket,
  }) async {
    debugPrint('[LockHandler] telefon ochildi (unlock)');
    final nextState = isAppInForeground
        ? AppPresenceState.foreground
        : AppPresenceState.background;

    await _notificationService.setDevicePresenceState(
      nextState,
      connectionDesired: connectionDesired,
    );

    if (!connectionDesired) {
      return;
    }

    final shouldConnect = config.socketEnabledFor(nextState);
    if (!shouldConnect) {
      return;
    }

    if (nextState == AppPresenceState.background) {
      await startBackgroundListener();
    }

    await syncNativeSocket();
  }

  bool shouldKeepSocket(LifecycleBehaviorConfig config) {
    return config.socketWhenLocked;
  }

  bool shouldShowNotification(LifecycleBehaviorConfig config) {
    return config.notifyWhenLocked;
  }
}
