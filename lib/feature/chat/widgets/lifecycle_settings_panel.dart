import 'package:flutter/material.dart';

import '../services/lifecycle/app_presence_state.dart';
import '../services/lifecycle/lifecycle_behavior_config.dart';

/// Background, Foreground, Lock va notification sozlamalari uchun UI panel.
class LifecycleSettingsPanel extends StatelessWidget {
  const LifecycleSettingsPanel({
    super.key,
    required this.config,
    required this.currentState,
    required this.isGlobalSocketConnected,
    required this.customSoundName,
    required this.onSocketEnabledChanged,
    required this.onNotificationEnabledChanged,
    required this.onPickNotificationSound,
    required this.onClearNotificationSound,
  });

  final LifecycleBehaviorConfig config;
  final AppPresenceState currentState;

  /// Global WebSocket (Connect/Disconnect tugmasi) ulangan yoki yo'qligi.
  /// Bu false bo'lsa barcha holat tugmalari o'chiriladi.
  final bool isGlobalSocketConnected;

  final String? customSoundName;
  final Future<void> Function(AppPresenceState state, bool enabled)
  onSocketEnabledChanged;
  final Future<void> Function(AppPresenceState state, bool enabled)
  onNotificationEnabledChanged;
  final Future<void> Function() onPickNotificationSound;
  final Future<void> Function() onClearNotificationSound;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.tune_rounded, size: 18, color: Color(0xFF2563EB)),
              const SizedBox(width: 8),
              const Text(
                'Holat boshqaruvi',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              const Spacer(),
              _CurrentStateChip(state: currentState),
            ],
          ),
          const SizedBox(height: 8),
          if (!isGlobalSocketConnected)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFED7AA)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.lock_outline_rounded, size: 16, color: Color(0xFFEA580C)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Global socket o\'chirilgan. Holat sozlamalarini boshqarish uchun avval Connect tugmasini bosing.',
                      style: const TextStyle(fontSize: 12, color: Color(0xFFEA580C)),
                    ),
                  ),
                ],
              ),
            )
          else
            Text(
              'Har bir holat uchun WebSocket va notificationni alohida yoqib yoki o\'chirib qo\'yishingiz mumkin.',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
            ),
          const SizedBox(height: 12),
          _StateControlCard(
            state: AppPresenceState.foreground,
            socketEnabled: config.socketInForeground,
            notificationEnabled: config.notifyInForeground,
            isGlobalSocketConnected: isGlobalSocketConnected,
            onSocketEnabledChanged: onSocketEnabledChanged,
            onNotificationEnabledChanged: onNotificationEnabledChanged,
          ),
          const SizedBox(height: 8),
          _StateControlCard(
            state: AppPresenceState.background,
            socketEnabled: config.socketInBackground,
            notificationEnabled: config.notifyInBackground,
            isGlobalSocketConnected: isGlobalSocketConnected,
            onSocketEnabledChanged: onSocketEnabledChanged,
            onNotificationEnabledChanged: onNotificationEnabledChanged,
          ),
          const SizedBox(height: 8),
          _StateControlCard(
            state: AppPresenceState.locked,
            socketEnabled: config.socketWhenLocked,
            notificationEnabled: config.notifyWhenLocked,
            isGlobalSocketConnected: isGlobalSocketConnected,
            onSocketEnabledChanged: onSocketEnabledChanged,
            onNotificationEnabledChanged: onNotificationEnabledChanged,
          ),
          const SizedBox(height: 12),
          _NotificationSoundRow(
            soundName: customSoundName,
            onPick: onPickNotificationSound,
            onClear: onClearNotificationSound,
          ),
        ],
      ),
    );
  }
}

class _CurrentStateChip extends StatelessWidget {
  const _CurrentStateChip({required this.state});

  final AppPresenceState state;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Text(
        'Hozir: ${state.label}',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Color(0xFF1D4ED8),
        ),
      ),
    );
  }
}

class _StateControlCard extends StatelessWidget {
  const _StateControlCard({
    required this.state,
    required this.socketEnabled,
    required this.notificationEnabled,
    required this.isGlobalSocketConnected,
    required this.onSocketEnabledChanged,
    required this.onNotificationEnabledChanged,
  });

  final AppPresenceState state;
  final bool socketEnabled;
  final bool notificationEnabled;
  final bool isGlobalSocketConnected;
  final Future<void> Function(AppPresenceState state, bool enabled)
  onSocketEnabledChanged;
  final Future<void> Function(AppPresenceState state, bool enabled)
  onNotificationEnabledChanged;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              state.label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              state.description,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _StatusPill(
                  label: socketEnabled ? 'Socket: yoqilgan' : 'Socket: o\'chiq',
                  color: socketEnabled
                      ? const Color(0xFF16A34A)
                      : const Color(0xFFDC2626),
                ),
                _StatusPill(
                  label: notificationEnabled
                      ? 'Notification: yoqilgan'
                      : 'Notification: o\'chiq',
                  color: notificationEnabled
                      ? const Color(0xFF2563EB)
                      : Colors.grey.shade600,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: socketEnabled || !isGlobalSocketConnected
                        ? null
                        : () => onSocketEnabledChanged(state, true),
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: const Text('Socket ulash'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: socketEnabled && isGlobalSocketConnected
                        ? () => onSocketEnabledChanged(state, false)
                        : null,
                    icon: const Icon(Icons.link_off_rounded, size: 18),
                    label: const Text('Socket uzish'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: notificationEnabled || !socketEnabled
                        ? null
                        : () => onNotificationEnabledChanged(state, true),
                    icon: const Icon(Icons.notifications_active_outlined, size: 18),
                    label: const Text('Notification yoqish'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: notificationEnabled
                        ? () => onNotificationEnabledChanged(state, false)
                        : null,
                    icon: const Icon(Icons.notifications_off_outlined, size: 18),
                    label: const Text('Notification o\'chirish'),
                  ),
                ),
              ],
            ),
            if (!socketEnabled)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Notification yoqish uchun avval socketni ulang.',
                  style: TextStyle(fontSize: 11, color: Colors.orange.shade700),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _NotificationSoundRow extends StatelessWidget {
  const _NotificationSoundRow({
    required this.soundName,
    required this.onPick,
    required this.onClear,
  });

  final String? soundName;
  final Future<void> Function() onPick;
  final Future<void> Function() onClear;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Notification musiqasi',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              soundName == null
                  ? 'Hozir standart ovoz ishlatilmoqda'
                  : 'Tanlangan: $soundName',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
            ),
            const SizedBox(height: 4),
            Text(
              'MP3, WAV, OGG, M4A, FLAC va boshqa audio fayllar qabul qilinadi.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: onPick,
                  icon: const Icon(Icons.library_music_outlined, size: 18),
                  label: const Text('Notification musiqasini almashtirish'),
                ),
                if (soundName != null)
                  OutlinedButton(
                    onPressed: onClear,
                    child: const Text('Standart ovoz'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
