import 'dart:async';

import '../notification_service.dart';
import 'app_presence_state.dart';
import 'background_lifecycle_handler.dart';
import 'foreground_lifecycle_handler.dart';
import 'lifecycle_behavior_config.dart';
import 'lifecycle_config_repository.dart';
import 'lock_lifecycle_handler.dart';

/// Barcha lifecycle handlerlarni bir joyda boshqaradi.
class LifecycleOrchestrator {
  LifecycleOrchestrator({
    required NotificationService notificationService,
    required LifecycleConfigRepository configRepository,
    required Future<void> Function() startBackgroundListener,
    required Future<void> Function() syncNativeSocket,
    required Future<bool> Function() isConnectionDesired,
  }) : _notificationService = notificationService,
       _configRepository = configRepository,
       _startBackgroundListener = startBackgroundListener,
       _syncNativeSocket = syncNativeSocket,
       _isConnectionDesired = isConnectionDesired,
       _foregroundHandler = ForegroundLifecycleHandler(notificationService),
       _backgroundHandler = BackgroundLifecycleHandler(notificationService),
       _lockHandler = LockLifecycleHandler(notificationService) {
    _registerNativeCallbacks();
  }

  final NotificationService _notificationService;
  final LifecycleConfigRepository _configRepository;
  final Future<void> Function() _startBackgroundListener;
  final Future<void> Function() _syncNativeSocket;
  final Future<bool> Function() _isConnectionDesired;

  final ForegroundLifecycleHandler _foregroundHandler;
  final BackgroundLifecycleHandler _backgroundHandler;
  final LockLifecycleHandler _lockHandler;

  LifecycleBehaviorConfig _config = const LifecycleBehaviorConfig();
  /// Global disconnect dan oldingi config snapshot — reconnect da tiklanadi.
  LifecycleBehaviorConfig? _preDisconnectConfig;
  AppPresenceState _currentState = AppPresenceState.foreground;
  bool _isAppInForeground = true;
  StreamSubscription<AppPresenceState>? _nativeStateSubscription;

  LifecycleBehaviorConfig get config => _config;
  AppPresenceState get currentState => _currentState;

  Future<void> initialize() async {
    _config = await _configRepository.load();
    await _notificationService.syncLifecycleConfig(_config);
    final customSound = await _notificationService.loadCustomSoundPath();
    if (customSound != null) {
      await _notificationService.syncCustomNotificationSound(customSound);
    }
  }

  void _registerNativeCallbacks() {
    _nativeStateSubscription = _notificationService
        .watchNativePresenceState()
        .listen((state) {
          unawaited(_handleNativePresenceChange(state));
        });
  }

  Future<void> _handleNativePresenceChange(AppPresenceState state) async {
    if (state == AppPresenceState.locked) {
      _currentState = AppPresenceState.locked;
      final desired = await _isConnectionDesired();
      await _lockHandler.onDeviceLocked(
        config: _config,
        connectionDesired: desired,
      );
      return;
    }

    if (_currentState == AppPresenceState.locked) {
      final desired = await _isConnectionDesired();
      await _lockHandler.onDeviceUnlocked(
        config: _config,
        connectionDesired: desired,
        isAppInForeground: _isAppInForeground,
        startBackgroundListener: _startBackgroundListener,
        syncNativeSocket: _syncNativeSocket,
      );
    }

    _currentState = state;
  }

  Future<void> onAppResumed() async {
    _isAppInForeground = true;
    _currentState = AppPresenceState.foreground;
    final desired = await _isConnectionDesired();
    await _foregroundHandler.onEnterForeground(
      config: _config,
      connectionDesired: desired,
    );
  }

  Future<void> onAppBackgrounded() async {
    _isAppInForeground = false;
    if (_currentState != AppPresenceState.locked) {
      _currentState = AppPresenceState.background;
    }
    final desired = await _isConnectionDesired();
    await _backgroundHandler.onEnterBackground(
      config: _config,
      connectionDesired: desired,
      startBackgroundListener: _startBackgroundListener,
    );
    if (desired) {
      await _syncNativeSocket();
    }
  }

  bool shouldShowNotificationForCurrentState() {
    return _config.notificationEnabledFor(_currentState);
  }

  bool shouldShowNotificationForState(AppPresenceState state) {
    return _config.notificationEnabledFor(state);
  }

  Future<LifecycleBehaviorConfig> enableSocketForState(
    AppPresenceState state, {
    required Set<AppPresenceState> notificationStates,
  }) async {
    var next = _config.enableSocketFor(state).setNotificationStates(
      notificationStates,
    );
    _config = next;
    await _configRepository.save(_config);
    await _notificationService.syncLifecycleConfig(_config);
    await _applyCurrentStatePolicy();
    return _config;
  }

  Future<LifecycleBehaviorConfig> setSocketEnabledForState(
    AppPresenceState state,
    bool enabled,
  ) async {
    var next = _config.setSocketEnabledFor(state, enabled);

    // Socket o'chganda — o'sha holatdagi notification ham avtomatik o'chsin.
    if (!enabled) {
      next = next.setNotificationEnabledFor(state, false);
    }

    _config = next;
    await _configRepository.save(_config);
    await _notificationService.syncLifecycleConfig(_config);
    await _applyCurrentStatePolicy();
    return _config;
  }

  Future<LifecycleBehaviorConfig> setNotificationEnabledForState(
    AppPresenceState state,
    bool enabled,
  ) async {
    // Socket o'chiq bo'lsa notification yoqib bo'lmaydi.
    if (enabled && !_config.socketEnabledFor(state)) {
      return _config;
    }

    _config = _config.setNotificationEnabledFor(state, enabled);
    await _configRepository.save(_config);
    await _notificationService.syncLifecycleConfig(_config);
    return _config;
  }

  Future<LifecycleBehaviorConfig> updateNotificationStates(
    Set<AppPresenceState> states,
  ) async {
    _config = _config.setNotificationStates(states);
    await _configRepository.save(_config);
    await _notificationService.syncLifecycleConfig(_config);
    return _config;
  }

  Future<LifecycleBehaviorConfig> updateConfig(
    LifecycleBehaviorConfig config,
  ) async {
    _config = config;
    await _configRepository.save(_config);
    await _notificationService.syncLifecycleConfig(_config);
    await _applyCurrentStatePolicy();
    return _config;
  }

  /// Global socket uzilganda barcha 3 holat uchun socket va notification
  /// avtomatik o'chadi va saqlanadi. Qayta yoqish faqat global socket
  /// connect bo'lgandan keyin mumkin bo'ladi (UI tomondan boshqariladi).
  Future<LifecycleBehaviorConfig> disableAllForGlobalDisconnect() async {
    // Avvalgi configni saqlab qo'yamiz — reconnect da tiklanadi.
    _preDisconnectConfig = _config;
    var next = _config;
    for (final s in AppPresenceState.values) {
      next = next.setSocketEnabledFor(s, false);
      next = next.setNotificationEnabledFor(s, false);
    }
    _config = next;
    await _configRepository.save(_config);
    await _notificationService.syncLifecycleConfig(_config);
    return _config;
  }

  /// Global socket qayta ulanayotganda, disconnect dan oldingi configni
  /// tiklaydi. Agar snapshot bo'lmasa, default config ishlatiladi.
  Future<LifecycleBehaviorConfig> restoreConfigAfterReconnect() async {
    final restored = _preDisconnectConfig ?? const LifecycleBehaviorConfig();
    _preDisconnectConfig = null;
    _config = restored;
    await _configRepository.save(_config);
    await _notificationService.syncLifecycleConfig(_config);
    return _config;
  }

  Future<void> _applyCurrentStatePolicy() async {
    final desired = await _isConnectionDesired();
    if (!desired) {
      return;
    }

    switch (_currentState) {
      case AppPresenceState.foreground:
        await _foregroundHandler.onEnterForeground(
          config: _config,
          connectionDesired: desired,
        );
      case AppPresenceState.background:
        await _backgroundHandler.onEnterBackground(
          config: _config,
          connectionDesired: desired,
          startBackgroundListener: _startBackgroundListener,
        );
      case AppPresenceState.locked:
        await _lockHandler.onDeviceLocked(
          config: _config,
          connectionDesired: desired,
        );
    }
  }

  Future<void> dispose() async {
    await _nativeStateSubscription?.cancel();
  }
}
