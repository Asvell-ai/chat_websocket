import '../feature/chat/models/chat_message.dart';
import '../feature/chat/models/chat_user.dart';
import '../feature/chat/models/local_profile.dart';
import '../feature/chat/services/lifecycle/app_presence_state.dart';
import '../feature/chat/services/lifecycle/lifecycle_behavior_config.dart';
import '../feature/chat/services/socket_status.dart';

class ChatState {
  const ChatState({
    required this.profile,
    required this.platform,
    required this.messages,
    required this.users,
    required this.unreadCount,
    required this.socketStatus,
    required this.isSending,
    required this.isRecordingVoice,
    required this.isUploadingVoice,
    required this.recordingDuration,
    required this.isLoading,
    required this.errorMessage,
    required this.lifecycleConfig,
    required this.currentPresenceState,
    required this.customNotificationSoundName,
  });

  final LocalProfile profile;
  final String platform;
  final List<ChatMessage> messages;
  final List<ChatUser> users;
  final int unreadCount;
  final SocketStatus socketStatus;
  final bool isSending;
  final bool isRecordingVoice;
  final bool isUploadingVoice;
  final Duration recordingDuration;
  final bool isLoading;
  final String? errorMessage;
  final LifecycleBehaviorConfig lifecycleConfig;
  final AppPresenceState currentPresenceState;
  final String? customNotificationSoundName;

  bool get isAuthenticated => profile.displayName.trim().isNotEmpty;

  bool get isConnected => socketStatus == SocketStatus.connected;

  bool get canConnectSocket {
    return socketStatus == SocketStatus.disconnected ||
        socketStatus == SocketStatus.error;
  }

  bool get canDisconnectSocket {
    return socketStatus == SocketStatus.connected ||
        socketStatus == SocketStatus.connecting;
  }

  List<ChatUser> get onlineUsers {
    return users.where((user) => user.isOnline).toList(growable: false);
  }

  bool get canChat => isAuthenticated;

  factory ChatState.initial({
    required LocalProfile profile,
    required String platform,
    SocketStatus socketStatus = SocketStatus.disconnected,
  }) {
    return ChatState(
      profile: profile,
      platform: platform,
      messages: const [],
      users: const [],
      unreadCount: 0,
      socketStatus: socketStatus,
      isSending: false,
      isRecordingVoice: false,
      isUploadingVoice: false,
      recordingDuration: Duration.zero,
      isLoading: true,
      errorMessage: null,
      lifecycleConfig: const LifecycleBehaviorConfig(),
      currentPresenceState: AppPresenceState.foreground,
      customNotificationSoundName: null,
    );
  }

  ChatState copyWith({
    LocalProfile? profile,
    String? platform,
    List<ChatMessage>? messages,
    List<ChatUser>? users,
    int? unreadCount,
    SocketStatus? socketStatus,
    bool? isSending,
    bool? isRecordingVoice,
    bool? isUploadingVoice,
    Duration? recordingDuration,
    bool? isLoading,
    String? errorMessage,
    LifecycleBehaviorConfig? lifecycleConfig,
    AppPresenceState? currentPresenceState,
    String? customNotificationSoundName,
    bool clearCustomNotificationSoundName = false,
    bool clearError = false,
  }) {
    return ChatState(
      profile: profile ?? this.profile,
      platform: platform ?? this.platform,
      messages: messages ?? this.messages,
      users: users ?? this.users,
      unreadCount: unreadCount ?? this.unreadCount,
      socketStatus: socketStatus ?? this.socketStatus,
      isSending: isSending ?? this.isSending,
      isRecordingVoice: isRecordingVoice ?? this.isRecordingVoice,
      isUploadingVoice: isUploadingVoice ?? this.isUploadingVoice,
      recordingDuration: recordingDuration ?? this.recordingDuration,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      lifecycleConfig: lifecycleConfig ?? this.lifecycleConfig,
      currentPresenceState: currentPresenceState ?? this.currentPresenceState,
      customNotificationSoundName: clearCustomNotificationSoundName
          ? null
          : customNotificationSoundName ?? this.customNotificationSoundName,
    );
  }
}
