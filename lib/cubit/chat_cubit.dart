import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../feature/chat/models/chat_message.dart';
import '../feature/chat/models/chat_user.dart';
import '../feature/chat/models/local_profile.dart';
import '../feature/chat/services/chat_service.dart';
import '../feature/chat/services/lifecycle/app_presence_state.dart';
import '../feature/chat/services/lifecycle/lifecycle_config_repository.dart';
import '../feature/chat/services/lifecycle/lifecycle_orchestrator.dart';
import '../feature/chat/services/notification/custom_notification_sound_service.dart';
import '../feature/chat/services/notification_service.dart';
import '../feature/chat/services/socket_status.dart';
import 'chat_state.dart';

class ChatCubit extends Cubit<ChatState> {
  static const _maxVoiceMessageDuration = Duration(seconds: 20);

  ChatCubit({
    required ChatService chatService,
    required NotificationService notificationService,
    required LifecycleConfigRepository lifecycleConfigRepository,
    required CustomNotificationSoundService customNotificationSoundService,
    required LocalProfile initialProfile,
  }) : _chatService = chatService,
       _notificationService = notificationService,
       _customNotificationSoundService = customNotificationSoundService,
       super(
         ChatState.initial(
           profile: initialProfile,
           platform: ChatService.currentPlatformLabel(),
           socketStatus: chatService.socketStatus,
         ),
       ) {
    _lifecycleOrchestrator = LifecycleOrchestrator(
      notificationService: notificationService,
      configRepository: lifecycleConfigRepository,
      startBackgroundListener: _startBackgroundListener,
      syncNativeSocket: () => _chatService.syncNativeSocketStatus(),
      isConnectionDesired: _chatService.loadSocketConnectionDesired,
    );
    _lifecycleListener = AppLifecycleListener(
      onResume: () => unawaited(_handleAppResumed()),
      onInactive: () => unawaited(_handleAppBackgrounded()),
      onHide: () => unawaited(_handleAppBackgrounded()),
      onPause: () => unawaited(_handleAppBackgrounded()),
      onDetach: () => unawaited(_handleAppBackgrounded()),
    );
    unawaited(_initializeNotifications());
    _bindStreams();
    _bindLifecycleStreams();
  }

  final ChatService _chatService;
  final NotificationService _notificationService;
  final CustomNotificationSoundService _customNotificationSoundService;
  late final LifecycleOrchestrator _lifecycleOrchestrator;
  final AudioRecorder _voiceRecorder = AudioRecorder();
  late final AppLifecycleListener _lifecycleListener;
  StreamSubscription<SocketStatus>? _connectionSubscription;
  StreamSubscription<List<ChatUser>>? _usersSubscription;
  StreamSubscription<List<ChatMessage>>? _messagesSubscription;
  StreamSubscription<int>? _unreadCountSubscription;
  final Set<String> _seenMessageIds = <String>{};
  Timer? _recordingTimer;
  DateTime? _recordingStartedAt;
  String? _recordingFilePath;
  bool _hasReceivedMessageSnapshot = false;
  bool _isClearingUnreadCount = false;
  // Eski foreground flag — endi LifecycleOrchestrator boshqaradi.
  // bool _isForeground = true;
  int? _lastResumedAt;
  bool _ignoreBackgroundLifecycleEvents = true;
  StreamSubscription<AppPresenceState>? _presenceSubscription;

  Future<void> signIn(String nextName) async {
    final trimmed = nextName.trim();
    if (trimmed.isEmpty) {
      emit(state.copyWith(errorMessage: 'Username kiriting.'));
      return;
    }

    try {
      final profile = await _chatService.saveDisplayName(
        state.profile,
        trimmed,
      );
      emit(state.copyWith(profile: profile, clearError: true));
      if (state.isConnected) {
        await _chatService.registerSessionPresenceIfNeeded(
          profile: profile,
          platform: state.platform,
        );
      }
      await _syncPushToken(profile);
      _bindUnreadCount(profile);
      await _clearUnreadCount(forceRemote: true);

      final desired = await _chatService.loadSocketConnectionDesired();
      if (desired) {
        await connectSocket();
      }
    } catch (_) {
      emit(state.copyWith(errorMessage: 'Username saqlab bo‘lmadi.'));
    }
  }

  Future<bool> sendMessage(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || state.isSending || state.isUploadingVoice) {
      return false;
    }
    if (!state.isConnected) {
      emit(
        state.copyWith(
          errorMessage: 'WebSocket ulanmagan. Avval Connect tugmasini bosing.',
        ),
      );
      return false;
    }

    emit(state.copyWith(isSending: true, clearError: true));
    try {
      await _chatService.sendMessage(
        profile: state.profile,
        platform: state.platform,
        text: text,
      );
      emit(state.copyWith(isSending: false));
      return true;
    } catch (error) {
      emit(
        state.copyWith(
          isSending: false,
          errorMessage: _buildSendErrorMessage(error),
        ),
      );
      return false;
    }
  }

  Future<void> toggleVoiceRecording() async {
    if (state.isRecordingVoice) {
      await _stopAndSendVoiceRecording();
      return;
    }

    await _startVoiceRecording();
  }

  void clearError() {
    if (state.errorMessage == null) {
      return;
    }
    emit(state.copyWith(clearError: true));
  }

  Future<void> markUnreadAsRead() async {
    await _clearUnreadCount(forceRemote: true);
  }

  Future<void> connectSocket() async {
    if (!state.isAuthenticated) {
      emit(state.copyWith(errorMessage: 'Avval username kiriting.'));
      return;
    }
    if (state.socketStatus == SocketStatus.connecting) {
      return;
    }

    await _chatService.saveSocketConnectionDesired(true);
    // Global disconnect dan keyin config tiklash (disableAllForGlobalDisconnect
    // barcha socket flaglarni o'chirib qo'ygandi).
    final restoredConfig =
        await _lifecycleOrchestrator.restoreConfigAfterReconnect();
    emit(state.copyWith(lifecycleConfig: restoredConfig));
    await _startBackgroundListener();
    await _chatService.syncNativeSocketStatus();
    if (_chatService.hasActiveSocket) {
      _chatService.markNativeSocketConnected();
      await _chatService.registerSessionPresenceIfNeeded(
        profile: state.profile,
        platform: state.platform,
      );
      return;
    }
    if (!state.canConnectSocket) {
      return;
    }

    await _chatService.connectWebSocket();
  }

  Future<void> disconnectSocket() async {
    if (!state.canDisconnectSocket) {
      return;
    }

    await _chatService.saveSocketConnectionDesired(false);

    if (state.isConnected && !_chatService.usesNativeSocket) {
      await _chatService.sendManualDisconnect(
        profile: state.profile,
        platform: state.platform,
      );
    }

    await _notificationService.stopBackgroundListener();
    await _chatService.disconnectWebSocket();

    // Global socket uzilganda barcha 3 holat ham avtomatik o'chadi.
    final config = await _lifecycleOrchestrator.disableAllForGlobalDisconnect();
    emit(state.copyWith(lifecycleConfig: config));
  }

  Future<void> _bindStreams() async {
    _connectionSubscription = _chatService.watchConnection().listen(
      (status) => unawaited(_handleConnectionChanged(status)),
      onError: (_) {
        emit(
          state.copyWith(
            socketStatus: SocketStatus.error,
            errorMessage: 'Chat server bilan ulanishda muammo bor.',
          ),
        );
      },
    );

    _usersSubscription = _chatService.watchUsers().listen(
      (users) {
        emit(state.copyWith(users: users, isLoading: false));
      },
      onError: (_) {
        emit(
          state.copyWith(
            errorMessage: 'Foydalanuvchilar holatini o‘qib bo‘lmadi.',
          ),
        );
      },
    );

    _messagesSubscription = _chatService.watchMessages().listen(
      (messages) {
        unawaited(_handleMessagesChanged(messages));
      },
      onError: (_) {
        emit(
          state.copyWith(
            isLoading: false,
            errorMessage:
                'Xabarlarni o‘qib bo‘lmadi. Chat server ulanishini tekshiring.',
          ),
        );
      },
    );
  }

  Future<void> _handleMessagesChanged(List<ChatMessage> messages) async {
    final isFirstSnapshot = !_hasReceivedMessageSnapshot;
    _hasReceivedMessageSnapshot = true;

    final newMessages = messages
        .where((message) => _seenMessageIds.add(message.id))
        .toList();

    emit(state.copyWith(messages: messages, isLoading: false));

    if (isFirstSnapshot || !state.isAuthenticated) {
      return;
    }

    final incomingMessages = newMessages
        .where((message) => message.senderId != state.profile.userId)
        .toList();
    if (incomingMessages.isEmpty) {
      return;
    }

    var nextUnreadCount = state.unreadCount;
    for (final message in incomingMessages) {
      nextUnreadCount += 1;
      if (_shouldShowLocalAlert(message) &&
          _lifecycleOrchestrator.shouldShowNotificationForCurrentState()) {
        await _notificationService.showChatNotification(
          title: message.senderName,
          body: message.text,
          badgeCount: nextUnreadCount,
          messageId: message.id,
          presenceState: _lifecycleOrchestrator.currentState,
        );
      }
    }

    emit(state.copyWith(unreadCount: nextUnreadCount));
    await _syncBadge(nextUnreadCount);
  }

  Future<void> _handleConnectionChanged(SocketStatus status) async {
    emit(
      state.copyWith(
        socketStatus: status,
        errorMessage: status == SocketStatus.error
            ? 'WebSocket ulanishida xatolik yuz berdi.'
            : null,
        clearError: status != SocketStatus.error,
      ),
    );

    if (status != SocketStatus.connected) {
      return;
    }

    if (!state.isAuthenticated) {
      return;
    }

    try {
      await _chatService.registerSessionPresenceIfNeeded(
        profile: state.profile,
        platform: state.platform,
      );
      await _syncPushToken(state.profile);
      _bindUnreadCount(state.profile);
    } catch (_) {
      emit(
        state.copyWith(errorMessage: 'Chat server bilan ulanishda muammo bor.'),
      );
    }
  }

  Future<void> enableSocketForPresenceState(
    AppPresenceState presenceState,
    Set<AppPresenceState> notificationStates,
  ) async {
    final config = await _lifecycleOrchestrator.enableSocketForState(
      presenceState,
      notificationStates: notificationStates,
    );
    emit(state.copyWith(lifecycleConfig: config));
  }

  Future<void> setSocketEnabledForPresenceState(
    AppPresenceState presenceState,
    bool enabled,
  ) async {
    final config = await _lifecycleOrchestrator.setSocketEnabledForState(
      presenceState,
      enabled,
    );
    emit(state.copyWith(lifecycleConfig: config));
  }

  Future<void> setNotificationEnabledForPresenceState(
    AppPresenceState presenceState,
    bool enabled,
  ) async {
    final config = await _lifecycleOrchestrator.setNotificationEnabledForState(
      presenceState,
      enabled,
    );
    emit(state.copyWith(lifecycleConfig: config));
  }

  Future<void> notifyFlutterUiReady() async {
    await _notificationService.notifyFlutterUiReady();
  }

  Future<void> pickCustomNotificationSound() async {
    final path = await _customNotificationSoundService.pickAndSaveSound();
    if (path == null) {
      return;
    }

    emit(
      state.copyWith(
        customNotificationSoundName:
            _customNotificationSoundService.savedSoundName,
      ),
    );
  }

  Future<void> clearCustomNotificationSound() async {
    await _customNotificationSoundService.clearCustomSound();
    emit(state.copyWith(clearCustomNotificationSoundName: true));
  }

  void _bindLifecycleStreams() {
    _presenceSubscription = _notificationService.watchNativePresenceState().listen(
      (presenceState) {
        emit(state.copyWith(currentPresenceState: presenceState));
      },
    );
  }

  Future<void> _initializeNotifications() async {
    await _lifecycleOrchestrator.initialize();
    final config = _lifecycleOrchestrator.config;
    emit(
      state.copyWith(
        lifecycleConfig: config,
        customNotificationSoundName:
            _customNotificationSoundService.savedSoundName,
      ),
    );

    await _notificationService.initialize();
    _notificationService.listenForTokenRefresh((token) async {
      if (!state.isAuthenticated) {
        return;
      }
      await _chatService.updatePushToken(profile: state.profile, token: token);
    });

    if (state.isAuthenticated) {
      await _syncPushToken(state.profile);
      _bindUnreadCount(state.profile);
      await _syncBackgroundSocketMessages();

      final desired = await _chatService.loadSocketConnectionDesired();
      if (desired) {
        await _startBackgroundListener();
        await _chatService.syncNativeSocketStatus();
        if (_chatService.hasActiveSocket) {
          _chatService.markNativeSocketConnected();
          await _chatService.registerSessionPresenceIfNeeded(
            profile: state.profile,
            platform: state.platform,
          );
        } else if (!state.isConnected &&
            state.socketStatus != SocketStatus.connecting) {
          await connectSocket();
        }
      }
    }

    await _syncBadge(state.unreadCount);
  }

  Future<void> _syncPushToken(LocalProfile profile) async {
    if (profile.displayName.trim().isEmpty) {
      return;
    }

    final token = await _notificationService.getToken();
    if (token == null || token.trim().isEmpty) {
      return;
    }

    await _chatService.updatePushToken(profile: profile, token: token);
  }

  Future<void> _handleAppResumed() async {
    _ignoreBackgroundLifecycleEvents = false;
    _lastResumedAt = DateTime.now().millisecondsSinceEpoch;
    await _lifecycleOrchestrator.onAppResumed();
    emit(
      state.copyWith(currentPresenceState: AppPresenceState.foreground),
    );

    // Eski kod — lifecycle orchestrator endi setAppInForeground ni chaqiradi.
    // _isForeground = true;
    // await _notificationService.setAppInForeground(true);

    final desired = await _chatService.loadSocketConnectionDesired();
    if (desired) {
      await _chatService.syncNativeSocketStatus();
      if (_chatService.hasActiveSocket) {
        _chatService.markNativeSocketConnected();
      }
    }

    await _syncBackgroundSocketMessages();
    await _syncBadge(state.unreadCount);
  }

  Future<void> _handleAppBackgrounded() async {
    if (_ignoreBackgroundLifecycleEvents) {
      return;
    }

    if (state.isRecordingVoice) {
      await _stopAndSendVoiceRecording();
    }

    await _lifecycleOrchestrator.onAppBackgrounded();
    emit(
      state.copyWith(currentPresenceState: AppPresenceState.background),
    );

    // Eski kod — lifecycle orchestrator endi background listener ni boshqaradi.
    // _isForeground = false;
    // await _notificationService.setAppInForeground(false);
    await _syncBadge(state.unreadCount);

    final desired = await _chatService.loadSocketConnectionDesired();
    if (!desired) {
      return;
    }

    if (_chatService.hasActiveSocket) {
      _chatService.markNativeSocketConnected();
    }
  }

  Future<void> _startVoiceRecording() async {
    if (!state.isAuthenticated) {
      emit(state.copyWith(errorMessage: 'Avval username kiriting.'));
      return;
    }
    if (state.isSending || state.isUploadingVoice) {
      return;
    }

    try {
      if (!await _voiceRecorder.hasPermission()) {
        emit(state.copyWith(errorMessage: 'Mikrofonga ruxsat berilmadi.'));
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final config = await _buildVoiceRecordConfig();
      final filePath =
          '${tempDir.path}/chat_voice_${DateTime.now().millisecondsSinceEpoch}.${_recordingFileExtension(config.encoder)}';
      await _voiceRecorder.start(config, path: filePath);

      _recordingStartedAt = DateTime.now();
      _recordingFilePath = filePath;
      _recordingTimer?.cancel();
      _recordingTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        final startedAt = _recordingStartedAt;
        if (isClosed || startedAt == null || !state.isRecordingVoice) {
          return;
        }

        emit(
          state.copyWith(
            recordingDuration: DateTime.now().difference(startedAt),
          ),
        );

        if (DateTime.now().difference(startedAt) >= _maxVoiceMessageDuration) {
          unawaited(_stopAndSendVoiceRecording());
        }
      });

      emit(
        state.copyWith(
          isRecordingVoice: true,
          recordingDuration: Duration.zero,
          clearError: true,
        ),
      );
    } catch (_) {
      _stopRecordingTimer();
      emit(state.copyWith(errorMessage: 'Ovoz yozishni boshlab bo‘lmadi.'));
    }
  }

  Future<void> _stopAndSendVoiceRecording() async {
    final startedAt = _recordingStartedAt;
    final activeFilePath = _recordingFilePath;
    _stopRecordingTimer();

    String? filePath;
    final duration = startedAt == null
        ? state.recordingDuration
        : DateTime.now().difference(startedAt);

    try {
      filePath = await _voiceRecorder.stop();
      filePath ??= activeFilePath;
      if (filePath == null || filePath.trim().isEmpty) {
        emit(
          state.copyWith(
            isRecordingVoice: false,
            recordingDuration: Duration.zero,
            errorMessage: 'Ovozli xabar saqlanmadi.',
          ),
        );
        return;
      }

      if (duration < const Duration(milliseconds: 600)) {
        await _deleteTempFile(filePath);
        emit(
          state.copyWith(
            isRecordingVoice: false,
            recordingDuration: Duration.zero,
            errorMessage: 'Ovozli xabar juda qisqa.',
          ),
        );
        return;
      }

      if (duration > _maxVoiceMessageDuration) {
        await _deleteTempFile(filePath);
        emit(
          state.copyWith(
            isRecordingVoice: false,
            recordingDuration: Duration.zero,
            errorMessage: 'Ovozli xabar 20 sekunddan oshmasin.',
          ),
        );
        return;
      }

      emit(
        state.copyWith(
          isRecordingVoice: false,
          isUploadingVoice: true,
          recordingDuration: Duration.zero,
          clearError: true,
        ),
      );

      await _chatService.sendVoiceMessage(
        profile: state.profile,
        platform: state.platform,
        filePath: filePath,
        durationMillis: duration.inMilliseconds,
      );
      await _deleteTempFile(filePath);

      if (!isClosed) {
        emit(state.copyWith(isUploadingVoice: false));
      }
    } catch (error) {
      final errorText = _buildVoiceErrorMessage(error);
      if (filePath != null) {
        await _deleteTempFile(filePath);
      }
      if (!isClosed) {
        emit(
          state.copyWith(
            isRecordingVoice: false,
            isUploadingVoice: false,
            recordingDuration: Duration.zero,
            errorMessage: errorText,
          ),
        );
      }
    }
  }

  String _buildVoiceErrorMessage(Object error) {
    if (error is StateError) {
      if (error.message == 'Voice message is too large.') {
        return 'Ovozli xabar juda katta. Qisqaroq qilib yuboring.';
      }
      if (error.message == 'Voice file not found.') {
        return 'Ovoz fayli topilmadi.';
      }
      if (error.message == 'Voice file has no audio.') {
        return 'Ovoz yozilmadi. Emulator mikrofon sozlamalarini tekshiring.';
      }
    }

    return _buildSendErrorMessage(error, fallback: 'Ovozli xabar yuborilmadi.');
  }

  String _buildSendErrorMessage(
    Object error, {
    String fallback = 'Xabar yuborib bo‘lmadi.',
  }) {
    if (error is FirebaseException) {
      final code = error.code.toLowerCase();
      if (code.contains('permission')) {
        return '$fallback Firebase notification fallback yozishga ruxsat bermayapti.';
      }
      if (code.contains('network') || code.contains('disconnected')) {
        return '$fallback Internet yoki Firebase notification ulanishini tekshiring.';
      }
      return '$fallback Firebase xatosi: ${error.code}.';
    }

    if (error is StateError && error.message == 'WebSocket is not connected.') {
      return '$fallback WebSocket ulanmagan. Internet yoki server ulanishini tekshiring.';
    }

    return fallback;
  }

  void _stopRecordingTimer() {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    _recordingStartedAt = null;
    _recordingFilePath = null;
  }

  Future<RecordConfig> _buildVoiceRecordConfig() async {
    final supportsWav = await _voiceRecorder.isEncoderSupported(
      AudioEncoder.wav,
    );
    if (supportsWav) {
      return const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
      );
    }

    return const RecordConfig(
      encoder: AudioEncoder.aacLc,
      bitRate: 64000,
      sampleRate: 44100,
      numChannels: 1,
    );
  }

  String _recordingFileExtension(AudioEncoder encoder) {
    return encoder == AudioEncoder.wav ? 'wav' : 'm4a';
  }

  Future<void> _deleteTempFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Temporary file cleanup should not block sending the message.
    }
  }

  Future<void> _startBackgroundListener() async {
    if (!state.isAuthenticated) {
      return;
    }

    final lifecycleConfig = _lifecycleOrchestrator.config;
    final presenceState = _lifecycleOrchestrator.currentState;
    if (!lifecycleConfig.socketEnabledFor(presenceState)) {
      await _notificationService.syncLifecycleConfig(lifecycleConfig);
      return;
    }

    final lastMessage = state.messages.isEmpty ? null : state.messages.last;
    await _notificationService.startBackgroundListener(
      userId: state.profile.userId,
      displayName: state.profile.displayName,
      platform: state.platform,
      lastMessageId: lastMessage?.id,
      lastMessageCreatedAt: lastMessage?.createdAt,
    );
  }

  Future<void> _syncBackgroundSocketMessages() async {
    if (!state.isAuthenticated) {
      return;
    }

    final messages = await _notificationService.takeBackgroundSocketMessages();
    if (messages.isEmpty) {
      return;
    }

    _chatService.ingestBackgroundSocketMessages(messages);
  }

  bool _shouldShowLocalAlert(ChatMessage message) {
    if (_lifecycleOrchestrator.currentState != AppPresenceState.foreground) {
      return true;
    }

    final lastResumedAt = _lastResumedAt;
    if (lastResumedAt == null) {
      return true;
    }

    return message.createdAt > lastResumedAt;
  }

  void _bindUnreadCount(LocalProfile profile) {
    if (profile.displayName.trim().isEmpty) {
      return;
    }

    _unreadCountSubscription?.cancel();
    _unreadCountSubscription = _chatService
        .watchUnreadCount(profile.userId)
        .listen(
          (unreadCount) {
            emit(state.copyWith(unreadCount: unreadCount));
            unawaited(_syncBadge(unreadCount));
          },
          onError: (_) {
            emit(
              state.copyWith(
                errorMessage: 'Notification count ni o‘qib bo‘lmadi.',
              ),
            );
          },
        );
  }

  Future<void> _clearUnreadCount({bool forceRemote = false}) async {
    if (!state.isAuthenticated) {
      return;
    }
    if (_isClearingUnreadCount) {
      return;
    }
    if (!forceRemote && state.unreadCount <= 0) {
      await _notificationService.clearBadge();
      return;
    }

    _isClearingUnreadCount = true;
    try {
      await _chatService.clearUnreadCount(state.profile);
      if (!isClosed) {
        emit(state.copyWith(unreadCount: 0));
      }
      await _notificationService.clearBadge();
    } catch (_) {
      if (isClosed) {
        return;
      }

      emit(
        state.copyWith(
          errorMessage: 'Unread notification count ni yangilab bo‘lmadi.',
        ),
      );
    } finally {
      _isClearingUnreadCount = false;
    }
  }

  Future<void> _syncBadge(int unreadCount) async {
    await _notificationService.updateBadge(unreadCount);
  }

  @override
  Future<void> close() async {
    await _connectionSubscription?.cancel();
    await _usersSubscription?.cancel();
    await _messagesSubscription?.cancel();
    await _unreadCountSubscription?.cancel();
    await _presenceSubscription?.cancel();
    _stopRecordingTimer();
    await _voiceRecorder.dispose();
    await _lifecycleOrchestrator.dispose();
    await _notificationService.dispose();
    await _chatService.dispose();
    _lifecycleListener.dispose();
    return super.close();
  }
}
