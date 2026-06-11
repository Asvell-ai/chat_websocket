import 'app_presence_state.dart';

/// Har bir holat uchun WebSocket va notification qoidalari.
class LifecycleBehaviorConfig {
  const LifecycleBehaviorConfig({
    this.socketInForeground = true,
    this.socketInBackground = true,
    this.socketWhenLocked = false,
    this.notifyInForeground = true,
    this.notifyInBackground = true,
    this.notifyWhenLocked = false,
  });

  /// Foreground holatida WebSocket ulangan bo'lishi kerakmi
  final bool socketInForeground;

  /// Background holatida WebSocket ulangan bo'lishi kerakmi
  final bool socketInBackground;

  /// Lock holatida WebSocket ulangan bo'lishi kerakmi (default: yo'q)
  final bool socketWhenLocked;

  /// Foreground holatida notification chiqadimi
  final bool notifyInForeground;

  /// Background holatida notification chiqadimi
  final bool notifyInBackground;

  /// Lock holatida notification chiqadimi
  final bool notifyWhenLocked;

  bool socketEnabledFor(AppPresenceState state) => switch (state) {
    AppPresenceState.foreground => socketInForeground,
    AppPresenceState.background => socketInBackground,
    AppPresenceState.locked => socketWhenLocked,
  };

  bool notificationEnabledFor(AppPresenceState state) => switch (state) {
    AppPresenceState.foreground => notifyInForeground,
    AppPresenceState.background => notifyInBackground,
    AppPresenceState.locked => notifyWhenLocked,
  };

  Set<AppPresenceState> get notificationStates => {
    if (notifyInForeground) AppPresenceState.foreground,
    if (notifyInBackground) AppPresenceState.background,
    if (notifyWhenLocked) AppPresenceState.locked,
  };

  LifecycleBehaviorConfig copyWith({
    bool? socketInForeground,
    bool? socketInBackground,
    bool? socketWhenLocked,
    bool? notifyInForeground,
    bool? notifyInBackground,
    bool? notifyWhenLocked,
  }) {
    return LifecycleBehaviorConfig(
      socketInForeground: socketInForeground ?? this.socketInForeground,
      socketInBackground: socketInBackground ?? this.socketInBackground,
      socketWhenLocked: socketWhenLocked ?? this.socketWhenLocked,
      notifyInForeground: notifyInForeground ?? this.notifyInForeground,
      notifyInBackground: notifyInBackground ?? this.notifyInBackground,
      notifyWhenLocked: notifyWhenLocked ?? this.notifyWhenLocked,
    );
  }

  LifecycleBehaviorConfig enableSocketFor(AppPresenceState state) {
    return setSocketEnabledFor(state, true);
  }

  LifecycleBehaviorConfig disableSocketFor(AppPresenceState state) {
    return setSocketEnabledFor(state, false);
  }

  LifecycleBehaviorConfig setSocketEnabledFor(
    AppPresenceState state,
    bool enabled,
  ) {
    return switch (state) {
      AppPresenceState.foreground => copyWith(socketInForeground: enabled),
      AppPresenceState.background => copyWith(socketInBackground: enabled),
      AppPresenceState.locked => copyWith(socketWhenLocked: enabled),
    };
  }

  LifecycleBehaviorConfig setNotificationEnabledFor(
    AppPresenceState state,
    bool enabled,
  ) {
    final states = Set<AppPresenceState>.from(notificationStates);
    if (enabled) {
      states.add(state);
    } else {
      states.remove(state);
    }
    return setNotificationStates(states);
  }

  LifecycleBehaviorConfig setNotificationStates(Set<AppPresenceState> states) {
    return copyWith(
      notifyInForeground: states.contains(AppPresenceState.foreground),
      notifyInBackground: states.contains(AppPresenceState.background),
      notifyWhenLocked: states.contains(AppPresenceState.locked),
    );
  }

  Map<String, dynamic> toJson() => {
    'socketInForeground': socketInForeground,
    'socketInBackground': socketInBackground,
    'socketWhenLocked': socketWhenLocked,
    'notifyInForeground': notifyInForeground,
    'notifyInBackground': notifyInBackground,
    'notifyWhenLocked': notifyWhenLocked,
  };

  factory LifecycleBehaviorConfig.fromJson(Map<String, dynamic> json) {
    return LifecycleBehaviorConfig(
      socketInForeground: json['socketInForeground'] as bool? ?? true,
      socketInBackground: json['socketInBackground'] as bool? ?? true,
      socketWhenLocked: json['socketWhenLocked'] as bool? ?? false,
      notifyInForeground: json['notifyInForeground'] as bool? ?? true,
      notifyInBackground: json['notifyInBackground'] as bool? ?? true,
      notifyWhenLocked: json['notifyWhenLocked'] as bool? ?? false,
    );
  }
}
