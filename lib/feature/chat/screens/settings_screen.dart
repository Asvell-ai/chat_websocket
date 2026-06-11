import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../cubit/chat_cubit.dart';
import '../../../cubit/chat_state.dart';
import '../services/socket_status.dart';
import '../widgets/lifecycle_settings_panel.dart';


class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ChatCubit, ChatState>(
      builder: (context, state) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Settings'),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                _SocketSection(
                  state: state,
                  onConnect: () => context.read<ChatCubit>().connectSocket(),
                  onDisconnect: () =>
                      context.read<ChatCubit>().disconnectSocket(),
                ),
                LifecycleSettingsPanel(
                  config: state.lifecycleConfig,
                  currentState: state.currentPresenceState,
                  isGlobalSocketConnected: state.isConnected,
                  customSoundName: state.customNotificationSoundName,
                  onSocketEnabledChanged: (presenceState, enabled) {
                    return context
                        .read<ChatCubit>()
                        .setSocketEnabledForPresenceState(presenceState, enabled);
                  },
                  onNotificationEnabledChanged: (presenceState, enabled) {
                    return context.read<ChatCubit>().setNotificationEnabledForPresenceState(
                      presenceState,
                      enabled,
                    );
                  },
                  onPickNotificationSound: () {
                    return context
                        .read<ChatCubit>()
                        .pickCustomNotificationSound();
                  },
                  onClearNotificationSound: () {
                    return context
                        .read<ChatCubit>()
                        .clearCustomNotificationSound();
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

class _SocketSection extends StatelessWidget {
  const _SocketSection({
    required this.state,
    required this.onConnect,
    required this.onDisconnect,
  });

  final ChatState state;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'WebSocket',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _StatusDot(color: _socketStatusColor(state.socketStatus)),
              const SizedBox(width: 8),
              Text(
                _socketStatusLabel(state.socketStatus),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: state.canConnectSocket ? onConnect : null,
                icon: const Icon(Icons.power_settings_new_rounded, size: 18),
                label: const Text('Connect'),
              ),
              OutlinedButton.icon(
                onPressed: state.canDisconnectSocket ? onDisconnect : null,
                icon: const Icon(Icons.link_off_rounded, size: 18),
                label: const Text('Disconnect'),
              ),
            ],
          ),
        ],
      ),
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
