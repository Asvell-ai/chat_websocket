import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';

import '../../../cubit/chat_cubit.dart';
import '../../../cubit/chat_state.dart';
import '../models/chat_message.dart';
import '../models/chat_user.dart';
import '../services/socket_status.dart';

const _badgeRed = Color(0xFFFF0000);

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final isSent = await context.read<ChatCubit>().sendMessage(
      _messageController.text,
    );
    if (!mounted || !isSent) {
      return;
    }

    _messageController.clear();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) {
        return;
      }

      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ChatCubit, ChatState>(
      listenWhen: (previous, current) {
        return previous.messages.length != current.messages.length ||
            previous.errorMessage != current.errorMessage;
      },
      listener: (context, state) {
        _scrollToBottom();

        final errorMessage = state.errorMessage;
        if (errorMessage == null) {
          return;
        }

        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage)));
        context.read<ChatCubit>().clearError();
      },
      builder: (context, state) {
        return Scaffold(
          appBar: AppBar(
            title: _ChatAppBarTitle(unreadCount: state.unreadCount),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(
                  child: Text(
                    state.profile.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                _InfoPanel(
                  state: state,
                  onMarkAsRead: () {
                    context.read<ChatCubit>().markUnreadAsRead();
                  },
                ),
                Expanded(
                  child: _MessagesList(
                    state: state,
                    scrollController: _scrollController,
                  ),
                ),
                _Composer(
                  controller: _messageController,
                  enabled: state.canChat && state.isConnected,
                  disabledHint: state.canChat
                      ? 'WebSocket ulanmagan. Connect bosing'
                      : 'Avval username kiriting',
                  isSending: state.isSending,
                  isRecordingVoice: state.isRecordingVoice,
                  isUploadingVoice: state.isUploadingVoice,
                  recordingDuration: state.recordingDuration,
                  onSend: _sendMessage,
                  onVoicePressed: () {
                    context.read<ChatCubit>().toggleVoiceRecording();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({
    required this.state,
    required this.onMarkAsRead,
  });

  final ChatState state;
  final VoidCallback onMarkAsRead;

  @override
  Widget build(BuildContext context) {
    final onlineUsers = state.onlineUsers;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
        color: Colors.white,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StatusDot(color: _socketStatusColor(state.socketStatus)),
              const SizedBox(width: 8),
              Text(
                _socketStatusLabel(state.socketStatus),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                'Online: ${onlineUsers.length}',
                style: TextStyle(color: Colors.grey.shade700),
              ),
            ],
          ),
          if (!state.isConnected) ...[
            const SizedBox(height: 8),
            Text(
              'Socket ulanmagan. Settings sahifasidan Connect bosing.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
          ],
          if (state.unreadCount > 0) ...[
            const SizedBox(height: 12),
            const SizedBox(height: 12),
            Row(
              children: [
                _UnreadBadge(count: state.unreadCount),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${state.unreadCount} ta xabar hali o‘qilmagan.',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: onMarkAsRead,
                  child: const Text('O‘qildi'),
                ),
              ],
            ),
          ],
          if (onlineUsers.isNotEmpty) ...[
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 72),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: onlineUsers
                      .map(
                        (user) => _UserChip(
                          user: user,
                          isMe: user.id == state.profile.userId,
                        ),
                      )
                      .toList(growable: false),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChatAppBarTitle extends StatelessWidget {
  const _ChatAppBarTitle({required this.unreadCount});

  final int unreadCount;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            const Icon(Icons.chat_bubble_rounded, color: Color(0xFF2563EB)),
            if (unreadCount > 0)
              Positioned(
                top: -8,
                right: -10,
                child: _UnreadBadge(
                  count: unreadCount,
                  diameter: 18,
                  fontSize: 9,
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                ),
              ),
          ],
        ),
        const SizedBox(width: 10),
        const Text('Simple Chat'),
      ],
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({
    required this.count,
    this.diameter = 30,
    this.fontSize = 12,
    this.padding,
  });

  final int count;
  final double diameter;
  final double fontSize;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final label = count > 99 ? '99+' : '$count';

    return Container(
      constraints: BoxConstraints(minWidth: diameter, minHeight: diameter),
      padding: padding ?? const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _badgeRed,
        borderRadius: BorderRadius.circular(diameter),
      ),
      child: Text(
        label,
        maxLines: 1,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
        ).copyWith(fontSize: fontSize),
      ),
    );
  }
}

class _MessagesList extends StatelessWidget {
  const _MessagesList({required this.state, required this.scrollController});

  final ChatState state;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Birinchi xabarni yuboring.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: Colors.grey.shade700),
          ),
        ),
      );
    }

    return ListView.separated(
      controller: scrollController,
      padding: const EdgeInsets.all(16),
      itemCount: state.messages.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final message = state.messages[index];
        final isMe = message.senderId == state.profile.userId;

        return Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: _MessageBubble(message: message, isMe: isMe),
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, required this.isMe});

  final ChatMessage message;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isMe ? const Color(0xFF2563EB) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isMe ? const Color(0xFF2563EB) : const Color(0xFFE5E7EB),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isMe ? 'Siz' : message.senderName,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: isMe ? Colors.white : const Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 6),
              if (message.isVoice)
                _VoiceMessagePlayer(message: message, isMe: isMe)
              else
                Text(
                  message.text,
                  style: TextStyle(
                    fontSize: 15,
                    color: isMe ? Colors.white : const Color(0xFF111827),
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                _formatTime(message.createdAt),
                style: TextStyle(
                  fontSize: 12,
                  color: isMe ? Colors.white70 : Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.enabled,
    required this.disabledHint,
    required this.isSending,
    required this.isRecordingVoice,
    required this.isUploadingVoice,
    required this.recordingDuration,
    required this.onSend,
    required this.onVoicePressed,
  });

  final TextEditingController controller;
  final bool enabled;
  final String disabledHint;
  final bool isSending;
  final bool isRecordingVoice;
  final bool isUploadingVoice;
  final Duration recordingDuration;
  final VoidCallback onSend;
  final VoidCallback onVoicePressed;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final isTextEnabled = enabled && !isSending && !isUploadingVoice;
    final isVoiceEnabled = enabled && !isSending && !isUploadingVoice;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 8, 12, bottomInset + 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFD7DEE7)),
              ),
              child: TextField(
                controller: controller,
                enabled: isTextEnabled && !isRecordingVoice,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: InputDecoration(
                  hintText: isRecordingVoice
                      ? 'Yozilmoqda ${_formatDuration(recordingDuration)}'
                      : isUploadingVoice
                      ? 'Ovozli xabar yuborilmoqda'
                      : enabled
                      ? 'Xabar yozing yoki mic bosing'
                      : disabledHint,
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 44,
            height: 44,
            child: FilledButton(
              onPressed: isVoiceEnabled || isRecordingVoice
                  ? onVoicePressed
                  : null,
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                shape: const CircleBorder(),
                backgroundColor: isRecordingVoice
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF111827),
              ),
              child: Icon(
                isRecordingVoice
                    ? Icons.stop_rounded
                    : isUploadingVoice
                    ? Icons.more_horiz_rounded
                    : Icons.mic_rounded,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 44,
            height: 44,
            child: FilledButton(
              onPressed: isTextEnabled && !isRecordingVoice ? onSend : null,
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                shape: const CircleBorder(),
                backgroundColor: const Color(0xFF229ED9),
              ),
              child: Icon(
                isSending ? Icons.more_horiz_rounded : Icons.send_rounded,
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VoiceMessagePlayer extends StatefulWidget {
  const _VoiceMessagePlayer({required this.message, required this.isMe});

  final ChatMessage message;
  final bool isMe;

  @override
  State<_VoiceMessagePlayer> createState() => _VoiceMessagePlayerState();
}

class _VoiceMessagePlayerState extends State<_VoiceMessagePlayer> {
  late final AudioPlayer _player;
  StreamSubscription<PlayerState>? _stateSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration>? _durationSubscription;
  String? _cachedFilePath;
  bool _isPlaying = false;
  bool _isLoading = false;
  bool _isSeeking = false;
  Duration _currentPosition = Duration.zero;
  Duration _totalDuration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _player = AudioPlayer();
    unawaited(_player.setReleaseMode(ReleaseMode.stop));
    _totalDuration = Duration(milliseconds: widget.message.audioDurationMillis);
    _stateSubscription = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isPlaying = state == PlayerState.playing;
        if (state == PlayerState.completed || state == PlayerState.stopped) {
          _currentPosition = Duration.zero;
          _isLoading = false;
        }
      });
    });
    _positionSubscription = _player.onPositionChanged.listen((position) {
      if (!mounted || _isSeeking) {
        return;
      }

      setState(() {
        _currentPosition = position;
      });
    });
    _durationSubscription = _player.onDurationChanged.listen((duration) {
      if (!mounted || duration <= Duration.zero) {
        return;
      }

      setState(() {
        _totalDuration = duration;
      });
    });
  }

  @override
  void dispose() {
    _stateSubscription?.cancel();
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _player.dispose();
    final cachedFilePath = _cachedFilePath;
    if (cachedFilePath != null) {
      unawaited(_deleteCachedFile(cachedFilePath));
    }
    super.dispose();
  }

  Future<void> _togglePlayback() async {
    if (_isPlaying) {
      await _player.stop();
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      await _player.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: true,
            contentType: AndroidContentType.speech,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gain,
          ),
        ),
      );
      final filePath = await _ensureLocalAudioFile();
      final mimeType = _audioMimeTypeForExtension(filePath.split('.').last);
      await _player.play(
        DeviceFileSource(filePath, mimeType: mimeType),
        position: _currentPosition > Duration.zero ? _currentPosition : null,
      );
      final duration = await _player.getDuration();
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoading = false;
        if (duration != null && duration > Duration.zero) {
          _totalDuration = duration;
        }
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<String> _ensureLocalAudioFile() async {
    final cachedFilePath = _cachedFilePath;
    if (cachedFilePath != null && await File(cachedFilePath).exists()) {
      return cachedFilePath;
    }

    final directory = await getTemporaryDirectory();
    final audioBytes = base64Decode(widget.message.audioBase64);
    final extension = _audioFileExtensionForBytes(audioBytes);
    final file = File(
      '${directory.path}/voice_${widget.message.id}.$extension',
    );
    await file.writeAsBytes(audioBytes, flush: true);
    _cachedFilePath = file.path;
    return file.path;
  }

  Future<void> _deleteCachedFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Local playback cache cleanup should not interrupt the UI.
    }
  }

  Future<void> _seekTo(double value) async {
    final duration = _effectiveDuration;
    final clampedMillis = value.clamp(0, duration.inMilliseconds.toDouble());
    final target = Duration(milliseconds: clampedMillis.round());

    setState(() {
      _isSeeking = true;
      _currentPosition = target;
    });

    try {
      await _player.seek(target);
    } finally {
      if (mounted) {
        setState(() {
          _isSeeking = false;
        });
      }
    }
  }

  Duration get _effectiveDuration {
    if (_totalDuration > Duration.zero) {
      return _totalDuration;
    }

    return Duration(milliseconds: widget.message.audioDurationMillis);
  }

  String get _audioMimeType {
    final explicitMimeType = widget.message.audioMimeType.trim();
    if (explicitMimeType.isNotEmpty) {
      return explicitMimeType;
    }

    final extension = widget.message.audioFileExtension.trim().toLowerCase();
    return extension == 'wav' ? 'audio/wav' : 'audio/mp4';
  }

  String _audioFileExtensionForBytes(List<int> bytes) {
    if (_hasWavHeader(bytes)) {
      return 'wav';
    }
    if (_hasM4aHeader(bytes)) {
      return 'm4a';
    }

    final extension = widget.message.audioFileExtension.trim().toLowerCase();
    if (extension == 'wav' || extension == 'm4a') {
      return extension;
    }
    return _audioMimeType == 'audio/wav' ? 'wav' : 'm4a';
  }

  String _audioMimeTypeForExtension(String extension) {
    return extension.trim().toLowerCase() == 'wav' ? 'audio/wav' : 'audio/mp4';
  }

  bool _hasWavHeader(List<int> bytes) {
    return bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x41 &&
        bytes[10] == 0x56 &&
        bytes[11] == 0x45;
  }

  bool _hasM4aHeader(List<int> bytes) {
    return bytes.length >= 12 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70;
  }

  @override
  Widget build(BuildContext context) {
    final foreground = widget.isMe ? Colors.white : const Color(0xFF111827);
    final muted = widget.isMe ? Colors.white70 : Colors.grey.shade600;
    final duration = _effectiveDuration;
    final sliderMax = duration.inMilliseconds <= 0
        ? 1.0
        : duration.inMilliseconds.toDouble();
    final sliderValue = _currentPosition.inMilliseconds.toDouble().clamp(
      0.0,
      sliderMax,
    );

    return SizedBox(
      width: 220,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 36,
                height: 36,
                child: IconButton.filled(
                  onPressed: _isLoading ? null : _togglePlayback,
                  padding: EdgeInsets.zero,
                  style: IconButton.styleFrom(
                    backgroundColor: widget.isMe
                        ? Colors.white.withValues(alpha: 0.18)
                        : const Color(0xFFE5E7EB),
                  ),
                  icon: _isLoading
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              foreground,
                            ),
                          ),
                        )
                      : Icon(
                          _isPlaying
                              ? Icons.stop_rounded
                              : Icons.play_arrow_rounded,
                          color: foreground,
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Icon(
                  Icons.graphic_eq_rounded,
                  color: foreground,
                  size: 28,
                ),
              ),
              Text(
                _formatDuration(_currentPosition),
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              inactiveTrackColor: muted.withValues(alpha: 0.25),
              activeTrackColor: foreground,
              thumbColor: foreground,
            ),
            child: Slider(
              min: 0,
              max: sliderMax,
              value: sliderValue,
              onChanged: duration > Duration.zero ? _seekTo : null,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              _formatDuration(duration),
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _UserChip extends StatelessWidget {
  const _UserChip({required this.user, required this.isMe});

  final ChatUser user;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(isMe ? '${user.name} (siz)' : user.name),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

String _socketStatusLabel(SocketStatus status) {
  return switch (status) {
    SocketStatus.disconnected => 'Disconnected',
    SocketStatus.connecting => 'Connecting',
    SocketStatus.connected => 'Connected',
    SocketStatus.error => 'Error',
  };
}

Color _socketStatusColor(SocketStatus status) {
  return switch (status) {
    SocketStatus.disconnected => const Color(0xFFDC2626),
    SocketStatus.connecting => const Color(0xFFD97706),
    SocketStatus.connected => const Color(0xFF16A34A),
    SocketStatus.error => const Color(0xFF991B1B),
  };
}

String _formatTime(int millis) {
  if (millis <= 0) {
    return '--:--';
  }

  final dateTime = DateTime.fromMillisecondsSinceEpoch(millis);
  final hour = dateTime.hour.toString().padLeft(2, '0');
  final minute = dateTime.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _formatDuration(Duration duration) {
  final totalSeconds = duration.inSeconds;
  final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
