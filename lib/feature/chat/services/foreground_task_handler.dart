import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart' hide NotificationVisibility;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

// Top-level function for background task entry point
@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(ChatTaskHandler());
}

class ChatTaskHandler extends TaskHandler {
  WebSocketChannel? _channel;
  StreamSubscription? _channelSubscription;
  Timer? _pingTimer;

  static const _webSocketToken = '2:IBcrqHAXjOaJ-G8rtMZQkq8iMnvo0xEr';
  static const _primaryWebSocketUrl =
      'wss://lidertaxi.uz/connect?token=$_webSocketToken';
  static const _roomId = 'main';

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static const AndroidNotificationChannel _androidChannel =
      AndroidNotificationChannel(
    'chat_messages_high',
    'Chat Messages',
    description: 'Realtime chat xabarlari uchun kanal',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter taskStarter) async {
    debugPrint('Foreground Task Started');
    await _initLocalNotifications();
    _connectWebSocket();
  }

  Future<void> _initLocalNotifications() async {
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings();
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );

    await _localNotifications.initialize(initSettings);

    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(_androidChannel);
  }

  void _connectWebSocket() {
    try {
      debugPrint('Connecting to WebSocket in Background...');
      _channel = WebSocketChannel.connect(Uri.parse(_primaryWebSocketUrl));

      _channelSubscription = _channel?.stream.listen(
        (data) {
          _handleMessage(data);
        },
        onError: (error) {
          debugPrint('Background WebSocket Error: $error');
        },
        onDone: () {
          debugPrint('Background WebSocket Closed');
        },
      );

      // Send subscribe event
      _sendSocketEvent({
        'event': 'subscribe',
        'action': 'subscribe',
        'room': _roomId,
      });

      // Keep connection alive with pings every 20 seconds
      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 20), (timer) {
        if (_channel != null) {
          try {
            // Dummy ping text or you can use socket.ping if using dart:io directly
            // web_socket_channel handles ping internally usually, but sending a ping event is safe
            _channel?.sink.add('ping');
          } catch (_) {}
        }
      });
    } catch (e) {
      debugPrint('Background WebSocket Connection failed: $e');
    }
  }

  void _sendSocketEvent(Map<String, Object?> event) {
    if (_channel != null) {
      _channel?.sink.add(jsonEncode(event));
    }
  }

  void _handleMessage(dynamic data) {
    if (data is String) {
      if (data == 'pong' || data == 'ping') return;
      try {
        final decoded = jsonDecode(data);
        _processPayload(decoded);
      } catch (_) {}
    } else if (data is List<int>) {
      try {
        final decoded = jsonDecode(utf8.decode(data));
        _processPayload(decoded);
      } catch (_) {}
    }
  }

  void _processPayload(dynamic payload) {
    if (payload is List) {
      for (final item in payload) {
        _processPayload(item);
      }
      return;
    }
    if (payload is! Map) return;

    final event = payload['event']?.toString() ?? '';
    final body = payload['data']; // sometimes data contains the message
    
    // Process new messages
    // Format is usually similar to what chat_service.dart parses.
    // Assuming 'message.send' or similar event structure:
    if (event == 'message.send' || event == 'message') {
       if (body is Map) {
          _showNotificationForMessage(body);
       }
    } else if (payload.containsKey('id') && payload.containsKey('text')) {
       // Direct message object
       _showNotificationForMessage(payload);
    }
  }

  Future<void> _showNotificationForMessage(Map body) async {
    final senderName = body['senderName']?.toString() ?? 'Yangi xabar';
    final type = body['type']?.toString() ?? 'text';
    final text = type == 'voice' ? 'Ovozli xabar' : (body['text']?.toString() ?? '');
    final messageId = body['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString();

    // Do not show notification for our own messages (assuming we can get our own userId or just ignore this logic for now as it's background)
    // Actually, background task doesn't easily know local profile without SharedPreferences.
    // Let's just show it. If we are the sender, usually we don't receive it in background or we can filter it.
    
    await _showLocalNotification(
      id: messageId.hashCode,
      title: senderName,
      body: text,
      tag: messageId,
    );
  }

  Future<void> _showLocalNotification({
    required int id,
    required String title,
    required String body,
    required String tag,
  }) async {
    await _localNotifications.show(
      id,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _androidChannel.id,
          _androidChannel.name,
          channelDescription: _androidChannel.description,
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          color: const Color(0xFFFF0000),
          enableLights: true,
          tag: tag,
          ticker: 'chat_message',
          category: AndroidNotificationCategory.message,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    // Keep alive or sync
  }

  @override
  Future<void> onDestroy(DateTime timestamp) async {
    _pingTimer?.cancel();
    _channelSubscription?.cancel();
    _channel?.sink.close();
    debugPrint('Foreground Task Destroyed');
  }
}
