import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chat_message.dart';
import '../models/chat_user.dart';
import '../models/local_profile.dart';
import 'notification_service.dart';
import 'socket_status.dart';

class ChatService {
  ChatService({
    FirebaseAuth? auth,
    FirebaseDatabase? database,
    SharedPreferences? preferences,
    NotificationService? notificationService,
    bool initialConnectionDesired = false,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _database = database ?? FirebaseDatabase.instance,
       _preferences = preferences,
       _notificationService = notificationService,
       _status = initialConnectionDesired ? SocketStatus.connected : SocketStatus.disconnected {
    _notificationService?.registerNativeSocketMessageHandler(
      _handleNativeSocketMessage,
    );
  }

  static const _webSocketToken = '2:IBcrqHAXjOaJ-G8rtMZQkq8iMnvo0xEr';
  static const _primaryWebSocketUrl =
      'wss://lidertaxi.uz/connect?token=$_webSocketToken';
  static const _userIdKey = 'chat_user_id';
  static const _displayNameKey = 'chat_display_name';
  static const _socketConnectionDesiredKey = 'socket_connection_desired';
  static const _maxVoiceBytes = 1024 * 1024;
  static const _minVoiceBytes = 1024;
  static const _roomId = 'main';

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;
  final SharedPreferences? _preferences;
  final NotificationService? _notificationService;
  bool _nativeSocketActive = false;

  final StreamController<SocketStatus> _connectionController =
      StreamController<SocketStatus>.broadcast();
  final StreamController<List<ChatUser>> _usersController =
      StreamController<List<ChatUser>>.broadcast();
  final StreamController<List<ChatMessage>> _messagesController =
      StreamController<List<ChatMessage>>.broadcast();
  final StreamController<int> _unreadCountController =
      StreamController<int>.broadcast();
  bool _hasStartedConnection = false;
  bool _hasStartedUsers = false;
  bool _hasStartedMessages = false;
  bool _isDisposed = false;

  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSubscription;
  StreamSubscription<DatabaseEvent>? _databaseUsersSubscription;
  StreamSubscription<DatabaseEvent>? _databaseUnreadSubscription;
  String? _connectedWebSocketUrl;
  final List<ChatMessage> _messages = <ChatMessage>[];
  final Map<String, ChatUser> _usersById = <String, ChatUser>{};
  int _unreadCount = 0;
  SocketStatus _status = SocketStatus.disconnected;
  int _socketGeneration = 0;
  int _socketIncomingCount = 0;
  int _socketOutgoingCount = 0;
  bool _sessionPresenceRegistered = false;

  DatabaseReference get _usersRef => _database.ref('users');
  DatabaseReference notificationRef(String userId) =>
      _database.ref('notification_data/$userId');

  Future<LocalProfile> loadLocalProfile() async {
    final prefs = await _prefs;
    var userId = await _loadFirebaseUserId();
    userId ??= prefs.getString(_userIdKey);
    if (userId == null || userId.isEmpty) {
      userId = createUserId();
    }
    await prefs.setString(_userIdKey, userId);

    final displayName = prefs.getString(_displayNameKey)?.trim() ?? '';

    return LocalProfile(userId: userId, displayName: displayName);
  }

  Future<bool> loadSocketConnectionDesired() async {
    final prefs = await _prefs;
    return prefs.getBool(_socketConnectionDesiredKey) ?? false;
  }

  Future<void> saveSocketConnectionDesired(bool desired) async {
    final prefs = await _prefs;
    await prefs.setBool(_socketConnectionDesiredKey, desired);
  }

  Future<LocalProfile> saveDisplayName(
    LocalProfile profile,
    String nextName,
  ) async {
    final trimmed = nextName.trim();
    if (trimmed.isEmpty || trimmed == profile.displayName) {
      return profile;
    }

    final prefs = await _prefs;
    await prefs.setString(_displayNameKey, trimmed);
    final userId = await _loadFirebaseUserId() ?? profile.userId;
    await prefs.setString(_userIdKey, userId);
    return profile.copyWith(userId: userId, displayName: trimmed);
  }

  Stream<SocketStatus> watchConnection() {
    if (!_hasStartedConnection) {
      _startConnectionListener();
    }
    return _connectionController.stream;
  }

  SocketStatus get socketStatus => _status;

  bool get hasActiveSocket => _socket != null || _nativeSocketActive;

  bool get usesNativeSocket => _usesNativeSocket;

  bool get _usesNativeSocket =>
      !kIsWeb && Platform.isAndroid && _notificationService != null;

  Stream<List<ChatUser>> watchUsers() {
    if (!_hasStartedUsers) {
      _startUsersListener();
    }
    return _usersController.stream;
  }

  Stream<List<ChatMessage>> watchMessages() {
    if (!_hasStartedMessages) {
      _startMessagesListener();
    }
    return _messagesController.stream;
  }

  void _startConnectionListener() {
    _hasStartedConnection = true;
    _logSocket('👂 ulanish kuzatuvchisi ishga tushdi');
   
    _emitConnection();
  }

  void _startUsersListener() {
    _hasStartedUsers = true;
    _logDatabase(
      '👂 userlarni GET qilish kuzatuvchisi ishga tushdi path=/users',
    );
    _emitUsers();
    _listenToUsersFromDatabase();
  }

  void _startMessagesListener() {
    _hasStartedMessages = true;
    _logSocket(
      '👂 WebSocket xabar kuzatuvchisi ishga tushdi url=$_primaryWebSocketUrl',
    );
    _emitMessages();
 
  }

  Future<void> dispose() async {
    _isDisposed = true;
    final keepNativeSocketAlive =
        _usesNativeSocket && await loadSocketConnectionDesired();
    if (keepNativeSocketAlive) {
      _nativeSocketActive = false;
      _logSocket('ℹ️ ilova yopildi, native WebSocket backgroundda ochiq qoladi');
    } else {
      await disconnectWebSocket();
    }
    await _databaseUsersSubscription?.cancel();
    await _databaseUnreadSubscription?.cancel();
    await _connectionController.close();
    await _usersController.close();
    await _messagesController.close();
    await _unreadCountController.close();
  }

  Future<void> connectWebSocket() async {
    if (_usesNativeSocket) {
      await _connectNativeWebSocket();
      return;
    }

    if (_socket != null && (_status == SocketStatus.connected ||
        _status == SocketStatus.connecting)) {
      return;
    }

    if (_isDisposed) {
      _logSocket('⚠️ ulanish bekor qilindi: servis yopilgan');
      return;
    }

   
    _sessionPresenceRegistered = false;

    final generation = ++_socketGeneration;
    if (_status != SocketStatus.connected) {
      _setSocketStatus(SocketStatus.connecting);
    }

    try {
      await _cleanupSocket(closeSocket: true);
      final connection = await _openWebSocket();
      final socket = connection.socket;
      if (_isDisposed || generation != _socketGeneration) {
        await socket.close();
        return;
      }

      socket.pingInterval = const Duration(seconds: 20);
      _socket = socket;
      _connectedWebSocketUrl = connection.url;
      _logSocket('✅ WebSocket ulandi url=${connection.url}');
      _socketSubscription = socket.listen(
        _handleSocketData,
        onError: (Object error, StackTrace stackTrace) {
          _handleSocketDisconnected(error, stackTrace);
        },
        onDone: () {
          _handleSocketDisconnected();
        },
        cancelOnError: false,
      );

      _setSocketStatus(SocketStatus.connected);
      _logSocket('📡 roomga subscribe yuborilyapti room=$_roomId');
      _sendRawSocketEvent({
        'event': 'subscribe',
        'action': 'subscribe',
        'room': _roomId,
      });
    } catch (error, stackTrace) {
      if (generation != _socketGeneration) {
        return;
      }
      _logSocket('❌ WebSocket ulanmadi xato=$error');
      debugPrintStack(stackTrace: stackTrace);
      await _cleanupSocket(closeSocket: true);
      _setSocketStatus(SocketStatus.error);
    }
  }

  Future<void> disconnectWebSocket() async {
    _socketGeneration += 1;
    _nativeSocketActive = false;
    _sessionPresenceRegistered = false;
    await _cleanupSocket(closeSocket: true);
    _setSocketStatus(SocketStatus.disconnected);
  }

 
  Future<void> sendManualDisconnect({
    required LocalProfile profile,
    required String platform,
  }) async {
    if (_usesNativeSocket) {
      return;
    }

    if (_status != SocketStatus.connected) {
      return;
    }

    await _trySendConfigureDisconnect(profile: profile, platform: platform);
    await updatePresence(
      profile: profile,
      platform: platform,
      isOnline: false,
    );
    _sessionPresenceRegistered = false;
  }

  Future<void> _trySendConfigureDisconnect({
    required LocalProfile profile,
    required String platform,
  }) async {
    await _trySendSocketEvent({
      'event': 'configure_disconnect',
      'action': 'configure_disconnect',
      'room': _roomId,
      'data': {
        'id': profile.userId,
        'name': profile.displayName,
        'platform': platform,
      },
    });
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  Future<void> registerSessionPresenceIfNeeded({
    required LocalProfile profile,
    required String platform,
  }) async {
    if (_sessionPresenceRegistered) {
      _logSocket('ℹ️ session presence allaqachon yuborilgan, qayta yuborilmaydi');
      return;
    }

    if (_usesNativeSocket) {
    
      await _mirrorPresenceToFirebase(
        profile: profile,
        platform: platform,
        isOnline: true,
      );
      _sessionPresenceRegistered = true;
      return;
    }

    await updatePresence(
      profile: profile,
      platform: platform,
      isOnline: true,
      notifySocket: true,
    );
    _sessionPresenceRegistered = true;
  }

  Future<void> syncNativeSocketStatus() async {
    if (!_usesNativeSocket || _isDisposed) {
      return;
    }

    final connected =
        await _notificationService!.isNativeSocketConnected();
    if (connected) {
      _nativeSocketActive = true;
      if (_status != SocketStatus.connected) {
        _setSocketStatus(SocketStatus.connected);
      }
      return;
    }

    if (_nativeSocketActive) {
      _nativeSocketActive = false;
      if (_status == SocketStatus.connected) {
        _setSocketStatus(SocketStatus.disconnected);
      }
    }
  }

  Future<void> _connectNativeWebSocket() async {
    if (_isDisposed) {
      _logSocket('⚠️ native ulanish bekor qilindi: servis yopilgan');
      return;
    }

    _sessionPresenceRegistered = false;

    if (_nativeSocketActive &&
        await _notificationService!.isNativeSocketConnected()) {
      if (_status != SocketStatus.connected) {
        _setSocketStatus(SocketStatus.connected);
      }
      return;
    }

    if (_status != SocketStatus.connected) {
      _setSocketStatus(SocketStatus.connecting);
    }

    for (var attempt = 0; attempt < 20; attempt++) {
      if (await _notificationService!.isNativeSocketConnected()) {
        _nativeSocketActive = true;
        _setSocketStatus(SocketStatus.connected);
        _logSocket('✅ native WebSocket allaqachon ulangan');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }

    _logSocket('❌ native WebSocket ulanmadi');
    _nativeSocketActive = false;
    _setSocketStatus(SocketStatus.error);
  }

  void markNativeSocketConnected() {
    _nativeSocketActive = true;
    _setSocketStatus(SocketStatus.connected);
  }

  void _handleNativeSocketMessage(Map<String, dynamic> rawMessage) {
    ingestBackgroundSocketMessages([rawMessage]);
  }

  Future<void> configureDisconnect(LocalProfile profile) async {
    _logDatabase(
      '🔌 Firebase onDisconnect bekor qilinmoqda userId=${profile.userId}',
    );
  
    await _cancelFirebaseDisconnect(profile);
  }

  Future<void> updatePresence({
    required LocalProfile profile,
    required String platform,
    required bool isOnline,
    bool notifySocket = true,
  }) async {
    if (isOnline && _sessionPresenceRegistered && notifySocket) {
      _logSocket('ℹ️ online presence qayta yuborilmaydi userId=${profile.userId}');
      return;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final userMap = {
      'id': profile.userId,
      'name': profile.displayName,
      'platform': platform,
      'isOnline': isOnline,
      'lastSeen': now,
      'updatedAt': now,
    };

    _upsertUser(ChatUser.fromMap(profile.userId, userMap));
    _logDatabase(
      '🟢 online holat yozilyapti userId=${profile.userId} online=$isOnline',
    );
    await _saveUserToDatabase(profile.userId, userMap);

    if (!notifySocket) {
      return;
    }

    if (isOnline && _usesNativeSocket) {
      _logSocket(
        'ℹ️ native socket presence Kotlin tomonda boshqariladi, qayta yuborilmaydi',
      );
      return;
    }

    await _trySendSocketEvent({
      'event': 'presence.update',
      'action': 'presence_update',
      'room': _roomId,
      'data': userMap,
    });

    if (isOnline) {
      _sessionPresenceRegistered = true;
    } else {
      _sessionPresenceRegistered = false;
    }
  }

  Future<void> _mirrorPresenceToFirebase({
    required LocalProfile profile,
    required String platform,
    required bool isOnline,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final userMap = {
      'id': profile.userId,
      'name': profile.displayName,
      'platform': platform,
      'isOnline': isOnline,
      'lastSeen': now,
      'updatedAt': now,
    };

    _upsertUser(ChatUser.fromMap(profile.userId, userMap));
    await _saveUserToDatabase(profile.userId, userMap);
  }

  Future<void> sendMessage({
    required LocalProfile profile,
    required String platform,
    required String text,
  }) async {
    _ensureSocketCanSend();

    final now = DateTime.now().millisecondsSinceEpoch;
    final messageId = _createLocalMessageId(now);
    final messageMap = {
      'id': messageId,
      'text': text,
      'type': 'text',
      'senderId': profile.userId,
      'senderName': profile.displayName.isNotEmpty
          ? profile.displayName
          : buildGuestName(profile.userId),
      'platform': platform,
      'clientCreatedAt': now,
      'createdAt': now,
    };

    await _trySendSocketEvent({
      'event': 'message.send',
      'action': 'send_message',
      'room': _roomId,
      'type': 'text',
      'data': messageMap,
    });
    await _trySendSocketText(text);
    
    _upsertMessage(ChatMessage.fromMap(messageId, messageMap));
  }

  Future<void> sendVoiceMessage({
    required LocalProfile profile,
    required String platform,
    required String filePath,
    required int durationMillis,
  }) async {
    _ensureSocketCanSend();

    final file = File(filePath);
    if (!await file.exists()) {
      throw StateError('Voice file not found.');
    }

    final audioBytes = await file.readAsBytes();
    if (audioBytes.length < _minVoiceBytes || _isSilentWav(audioBytes)) {
      throw StateError('Voice file has no audio.');
    }
    if (audioBytes.length > _maxVoiceBytes) {
      throw StateError('Voice message is too large.');
    }

    final audioBase64 = base64Encode(audioBytes);
    final audioFileExtension = _audioFileExtension(filePath, audioBytes);
    final audioMimeType = _audioMimeType(audioFileExtension);

    final now = DateTime.now().millisecondsSinceEpoch;
    final messageId = _createLocalMessageId(now);
    final messageMap = {
      'id': messageId,
      'text': 'Ovozli xabar',
      'type': 'voice',
      'audioBase64': audioBase64,
      'audioMimeType': audioMimeType,
      'audioFileExtension': audioFileExtension,
      'audioDurationMillis': durationMillis,
      'senderId': profile.userId,
      'senderName': profile.displayName.isNotEmpty
          ? profile.displayName
          : buildGuestName(profile.userId),
      'platform': platform,
      'clientCreatedAt': now,
      'createdAt': now,
    };

    await _trySendSocketEvent({
      'event': 'message.send',
      'action': 'send_message',
      'room': _roomId,
      'type': 'voice',
      'data': messageMap,
    });
    await _trySendSocketText('Ovozli xabar');
    // Firebase message write is disabled. Chat messages go through WebSocket.
    // _logDatabase(
    //   '💾 ovozli xabar bazaga yozilyapti id=$messageId sender=${messageMap['senderId']} bytes=${audioBytes.length}',
    // );
    // await _saveMessageToDatabase(messageId, messageMap);
    _upsertMessage(ChatMessage.fromMap(messageId, messageMap));
  }

  Stream<int> watchUnreadCount(String userId) {
    _listenToUnreadCountFromDatabase(userId);
    Future<void>.microtask(() {
      if (!_unreadCountController.isClosed) {
        _unreadCountController.add(_unreadCount);
      }
    });
    return _unreadCountController.stream;
  }

  void ingestBackgroundSocketMessages(List<Map<String, dynamic>> rawMessages) {
    for (final rawMessage in rawMessages) {
      final message = _parseSocketMessage(rawMessage);
      if (message == null) {
        continue;
      }
      _logSocket(
        '📥 backgrounddan olingan xabar chatga qo‘shilyapti id=${message.id}',
      );
      _upsertMessage(message);
    }
  }

  Future<void> clearUnreadCount(LocalProfile profile) async {
    _unreadCount = 0;
    if (!_unreadCountController.isClosed) {
      _unreadCountController.add(_unreadCount);
    }

    await _trySendSocketEvent({
      'event': 'notification.read',
      'action': 'clear_unread',
      'room': _roomId,
      'data': {
        'userId': profile.userId,
        'unreadCount': 0,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      },
    });

    try {
      await notificationRef(
        profile.userId,
      ).update({'unreadCount': 0, 'updatedAt': ServerValue.timestamp});
    } on FirebaseException catch (error) {
      _logDatabase('❌ unread count 0 qilishda Firebase xato=${error.code}');
    } catch (error) {
      _logDatabase('❌ unread count 0 qilishda xato=$error');
    }
  }

  Future<String?> _loadFirebaseUserId() async {
    final currentUser = _auth.currentUser;
    if (currentUser != null) {
      return currentUser.uid;
    }

    try {
      final credential = await _auth.signInAnonymously();
      return credential.user?.uid;
    } on FirebaseAuthException catch (error) {
      _logDatabase('❌ anonim Firebase login bo‘lmadi xato=${error.code}');
      return null;
    } catch (error) {
      _logDatabase('❌ anonim Firebase login bo‘lmadi xato=$error');
      return null;
    }
  }

  Future<void> updatePushToken({
    required LocalProfile profile,
    required String token,
  }) async {
    if (token.trim().isEmpty) {
      return;
    }

    // Firebase messaging is disabled for now, custom WebSocket background is used.
    /*
    await _trySendSocketEvent({
      'event': 'push_token.update',
      'action': 'push_token_update',
      'room': _roomId,
      'data': {
        'userId': profile.userId,
        'displayName': profile.displayName,
        'fcmToken': token,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      },
    });

    try {
      await _usersRef.child(profile.userId).update({
        'fcmToken': token,
        'updatedAt': ServerValue.timestamp,
      });

      await notificationRef(
        profile.userId,
      ).update({'fcmToken': token, 'updatedAt': ServerValue.timestamp});
    } on FirebaseException catch (error) {
      _logDatabase(
        '❌ push token Firebase bilan sync bo‘lmadi xato=${error.code}',
      );
    } catch (error) {
      _logDatabase('❌ push token sync bo‘lmadi xato=$error');
    }
    */
  }

  Future<void> _saveUserToDatabase(
    String userId,
    Map<String, Object?> user,
  ) async {
    _logDatabase('➡️ UPDATE yuborildi /users/$userId ${_compact(user)}');
    await _usersRef.child(userId).update(user);
    _logDatabase('✅ UPDATE bajarildi /users/$userId');
  }

  Future<void> _cancelFirebaseDisconnect(LocalProfile profile) async {
    try {
      await _usersRef.child(profile.userId).onDisconnect().cancel();
    } on FirebaseException catch (error) {
      _logDatabase('❌ Firebase onDisconnect bekor qilinmadi: ${error.code}');
    } catch (error) {
      _logDatabase('❌ Firebase onDisconnect bekor qilinmadi: $error');
    }
  }

  void _listenToUsersFromDatabase() {
    unawaited(_databaseUsersSubscription?.cancel());
    _databaseUsersSubscription = _usersRef.onValue.listen(
      (event) {
        final childCount = event.snapshot.children.length;
        _logDatabase(
          childCount > 0
              ? '📥 GET BO‘LDI: userlar soni=$childCount'
              : '📭 GET BO‘LDI, lekin user yo‘q: soni=0',
        );
        final users = event.snapshot.children
            .map(_userFromSnapshot)
            .whereType<ChatUser>()
            .toList(growable: false);
        _logDatabase(
          '🧾 Firebase’dan o‘qilgan userlar parse bo‘ldi, soni=${users.length}',
        );
        _usersById
          ..clear()
          ..addEntries(users.map((user) => MapEntry(user.id, user)));
        _emitUsers();
      },
      onError: (Object error, StackTrace stackTrace) {
        _logDatabase('❌ userlarni GET qilishda xato=$error');
        if (!_usersController.isClosed) {
          _usersController.addError(error, stackTrace);
        }
      },
    );
  }

  ChatUser? _userFromSnapshot(DataSnapshot snapshot) {
    final value = snapshot.value;
    if (value is! Map) {
      _logDatabase(
        '⚠️ user tashlab ketildi key=${snapshot.key}, sabab=value turi ${value.runtimeType}',
      );
      return null;
    }

    final id = snapshot.key ?? '';
    if (id.isEmpty) {
      _logDatabase('⚠️ user tashlab ketildi, sabab=key bo‘sh');
      return null;
    }

    final user = ChatUser.fromMap(id, _objectMap(value));
    _logDatabase(
      '✅ Firebase user o‘qildi id=${user.id} online=${user.isOnline}',
    );
    return user;
  }

  void _listenToUnreadCountFromDatabase(String userId) {
    unawaited(_databaseUnreadSubscription?.cancel());
    _databaseUnreadSubscription = notificationRef(userId).onValue.listen(
      (event) {
        final value = event.snapshot.value;
        _logDatabase(
          value == null
              ? '📭 GET BO‘LDI, lekin unread ma’lumot yo‘q userId=$userId'
              : '📥 GET BO‘LDI: unread userId=$userId value=${_compact(value)}',
        );
        final unreadCount = value is Map
            ? _readIntValue(_stringKeyMap(value), const [
                'unreadCount',
                'unread_count',
                'badgeCount',
                'quantity',
              ])
            : null;
        _unreadCount = unreadCount ?? 0;
        if (!_unreadCountController.isClosed) {
          _unreadCountController.add(_unreadCount);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        _logDatabase('❌ unread count GET qilishda xato=$error');
        if (!_unreadCountController.isClosed) {
          _unreadCountController.addError(error, stackTrace);
        }
      },
    );
  }

  void _handleSocketDisconnected([Object? error, StackTrace? stackTrace]) {
    if (error != null) {
      _logSocket('🔴 WebSocket uzildi xato=$error');
      if (stackTrace != null) {
        debugPrintStack(stackTrace: stackTrace);
      }
    } else {
      _logSocket('🔴 WebSocket uzildi closeCode=${_socket?.closeCode}');
    }

    unawaited(_cleanupSocket(closeSocket: false));
    final shouldKeepError = error == null && _status == SocketStatus.error;
    _setSocketStatus(
      shouldKeepError
          ? SocketStatus.error
          : error == null
          ? SocketStatus.disconnected
          : SocketStatus.error,
    );
  }

  Future<({WebSocket socket, String url})> _openWebSocket() async {
    const url = _primaryWebSocketUrl;
    try {
      _logSocket('🟡 WebSocket ulanmoqda url=$url');
      final socket = await WebSocket.connect(url);
      return (socket: socket, url: url);
    } catch (error, stackTrace) {
      _logSocket('❌ WebSocket ulanish xatosi url=$url xato=$error');
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<void> _sendSocketEvent(Map<String, Object?> event) async {
    _ensureSocketCanSend();
    _sendRawSocketEvent(event);
  }

  Future<void> _trySendSocketEvent(Map<String, Object?> event) async {
    try {
      await _sendSocketEvent(event);
    } catch (error) {
      _logSocket('❌ event yuborilmadi xato=$error event=${_compact(event)}');
    }
  }

  void _sendRawSocketEvent(Map<String, Object?> event) {
    _socketOutgoingCount += 1;
    final encoded = jsonEncode(event);
    _logSocket(
      '➡️ YUBORILDI JSON #$_socketOutgoingCount url=${_connectedWebSocketUrl ?? 'native'} payload=$encoded',
    );
    if (_usesNativeSocket && _nativeSocketActive) {
      unawaited(_notificationService!.sendNativeSocketPayload(encoded));
      return;
    }
    _socket?.add(encoded);
  }

  Future<void> _trySendSocketText(String text) async {
    try {
      _ensureSocketCanSend();
      _socketOutgoingCount += 1;
      _logSocket(
        '➡️ YUBORILDI TEXT #$_socketOutgoingCount url=${_connectedWebSocketUrl ?? 'native'} text="$text"',
      );
      if (_usesNativeSocket && _nativeSocketActive) {
        await _notificationService!.sendNativeSocketPayload(text);
        return;
      }
      _socket!.add(text);
    } catch (error) {
      _logSocket('❌ text yuborilmadi xato=$error text="$text"');
    }
  }

  Future<void> _cleanupSocket({required bool closeSocket}) async {
    final subscription = _socketSubscription;
    final socket = _socket;
    _socketSubscription = null;
    _socket = null;
    _connectedWebSocketUrl = null;

    await subscription?.cancel();
    if (closeSocket) {
      await socket?.close();
    }
  }

  void _ensureSocketCanSend() {
    if (_status != SocketStatus.connected) {
      throw StateError('WebSocket is not connected.');
    }

    if (_usesNativeSocket && _nativeSocketActive) {
      return;
    }

    final socket = _socket;
    if (socket == null || socket.closeCode != null) {
      throw StateError('WebSocket is not connected.');
    }
  }

  void _setSocketStatus(SocketStatus status) {
    if (_status == status) {
      return;
    }
    _status = status;
    _emitConnection();
  }

  void _emitConnection() {
    if (!_connectionController.isClosed) {
      _logSocket('📡 ulanish holati UI ga yuborildi status=${_status.name}');
      _connectionController.add(_status);
    }
  }

  void _handleSocketData(dynamic data) {
    _socketIncomingCount += 1;
    _logSocket(
      '⬅️ SERVERDAN XABAR KELDI #$_socketIncomingCount url=${_connectedWebSocketUrl ?? '-'} turi=${data.runtimeType} raw=${_compact(data)}',
    );
    final decoded = _decodeSocketData(data);
    if (decoded == null) {
      _logSocket('⚠️ kelgan xabar decode bo‘lmadi: null, tashlab ketildi');
      return;
    }
    _logSocket(
      '🧩 decode bo‘ldi #$_socketIncomingCount turi=${decoded.runtimeType} qiymat=${_compact(decoded)}',
    );

    if (decoded is List) {
      _logSocket('📦 decode qilingan list soni=${decoded.length}');
      for (final item in decoded) {
        _handleSocketPayload(item);
      }
      return;
    }
    if (decoded is String) {
      _logSocket('💬 oddiy text keldi');
      _handlePlainSocketMessage(decoded);
      return;
    }

    _handleSocketPayload(decoded);
  }

  dynamic _decodeSocketData(dynamic data) {
    try {
      if (data is String) {
        final decoded = jsonDecode(data);
        _logSocket('✅ string JSON decode bo‘ldi');
        return decoded;
      }
      if (data is List<int>) {
        final text = utf8.decode(data);
        _logSocket('✅ bytes UTF-8 ga o‘girildi text=$text');
        final decoded = jsonDecode(text);
        _logSocket('✅ bytes JSON decode bo‘ldi');
        return decoded;
      }
    } catch (error) {
      _logSocket(
        '⚠️ JSON parse bo‘lmadi, raw holatda tekshiriladi. xato=$error',
      );
    }
    return data;
  }

  void _handleSocketPayload(dynamic payload) {
    if (payload is List) {
      _logSocket('📦 payload list ekan, soni=${payload.length}');
      for (final item in payload) {
        _handleSocketPayload(item);
      }
      return;
    }
    if (payload is! Map) {
      _logSocket(
        '⚠️ payload tashlab ketildi: Map emas turi=${payload.runtimeType} qiymat=${_compact(payload)}',
      );
      return;
    }

    final map = _stringKeyMap(payload);
    final eventName = _eventName(map);
    final body = _payloadBody(map);
    final bodyMap = body is Map ? _stringKeyMap(body) : null;
    _logSocket(
      '🔎 payload tekshirildi keys=${map.keys.join(',')} event="$eventName" bodyTuri=${body.runtimeType} body=${_compact(body)}',
    );

    final unreadCount = _readIntValue(map, const [
      'unreadCount',
      'unread_count',
      'badgeCount',
      'quantity',
    ]);
    final bodyUnreadCount = bodyMap == null
        ? null
        : _readIntValue(bodyMap, const [
            'unreadCount',
            'unread_count',
            'badgeCount',
            'quantity',
          ]);
    if (unreadCount != null || bodyUnreadCount != null) {
      _unreadCount = unreadCount ?? bodyUnreadCount ?? _unreadCount;
      _logSocket('🔔 unread count o‘qildi count=$_unreadCount');
      if (!_unreadCountController.isClosed) {
        _unreadCountController.add(_unreadCount);
      }
    }

    final messages = _extractMessages(map, body, bodyMap);
    if (messages != null) {
      _logSocket('✅ xabar ajratib olindi soni=${messages.length}');
      if (_isSnapshotEvent(eventName, map, bodyMap)) {
        _messages
          ..clear()
          ..addAll(messages);
        _logSocket('📚 xabar snapshot almashtirildi soni=${messages.length}');
        _emitMessages();
      } else {
        for (final message in messages) {
          _logSocket(
            '💬 WebSocketdan kelgan xabar chatga qo‘shilyapti id=${message.id} sender=${message.senderId} text="${message.text}"',
          );
          _upsertMessage(message);
        }
      }
    } else {
      _logSocket('⚠️ payload ichidan xabar topilmadi');
    }

    final users = _extractUsers(map, body, bodyMap);
    if (users != null) {
      _logSocket('✅ userlar ajratib olindi soni=${users.length}');
      if (_isSnapshotEvent(eventName, map, bodyMap)) {
        _usersById
          ..clear()
          ..addEntries(users.map((user) => MapEntry(user.id, user)));
        _logSocket('👥 user snapshot almashtirildi soni=${users.length}');
        _emitUsers();
      } else {
        for (final user in users) {
          _logSocket(
            '👤 WebSocketdan kelgan user yangilandi id=${user.id} online=${user.isOnline}',
          );
          _upsertUser(user);
        }
      }
    } else {
      _logSocket('ℹ️ payload ichidan user topilmadi');
    }
  }

  void _handlePlainSocketMessage(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      _logSocket('⚠️ oddiy text bo‘sh, tashlab ketildi');
      return;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final messageId = _createLocalMessageId(now);
    _logSocket(
      '💬 oddiy text xabar sifatida qabul qilindi id=$messageId text="$trimmed"',
    );
    _upsertMessage(
      ChatMessage.fromMap(messageId, {
        'text': trimmed,
        'type': 'text',
        'senderId': 'websocket',
        'senderName': 'WebSocket',
        'platform': 'Postman',
        'clientCreatedAt': now,
        'createdAt': now,
      }),
    );
  }

  List<ChatMessage>? _extractMessages(
    Map<String, dynamic> map,
    dynamic body,
    Map<String, dynamic>? bodyMap,
  ) {
    final rawMessages =
        _firstValue(map, const ['messages', 'chats', 'items']) ??
        (bodyMap == null
            ? null
            : _firstValue(bodyMap, const ['messages', 'chats', 'items']));
    if (rawMessages is List) {
      _logSocket('🔍 raw messages list topildi soni=${rawMessages.length}');
      final messages = rawMessages
          .map(_parseSocketMessage)
          .whereType<ChatMessage>()
          .toList(growable: false);
      return messages;
    }

    final rawMessage =
        _firstValue(map, const ['message', 'chat']) ??
        (bodyMap == null
            ? null
            : _firstValue(bodyMap, const ['message', 'chat']));
    _logSocket(
      '🔍 bitta raw message tekshirilyapti turi=${rawMessage.runtimeType} qiymat=${_compact(rawMessage)}',
    );
    final parsedNested = _parseSocketMessage(rawMessage);
    if (parsedNested != null) {
      _logSocket('✅ ichki message parse bo‘ldi id=${parsedNested.id}');
      return <ChatMessage>[parsedNested];
    }

    final parsedBodyDirect = bodyMap != null && _looksLikeMessage(bodyMap)
        ? _parseSocketMessage(bodyMap)
        : null;
    if (parsedBodyDirect != null) {
      _logSocket('✅ body message parse bo‘ldi id=${parsedBodyDirect.id}');
      return <ChatMessage>[parsedBodyDirect];
    }

    final eventName = _eventName(map);
    if (eventName.contains('message') || eventName.contains('chat')) {
      _logSocket('🔍 event nomi message/chatga o‘xshaydi: "$eventName"');
      final parsedBody = _parseSocketMessage(bodyMap ?? map);
      if (parsedBody != null) {
        _logSocket('✅ body/root message parse bo‘ldi id=${parsedBody.id}');
        return <ChatMessage>[parsedBody];
      }
      _logSocket(
        '⚠️ event mos, lekin body/root message sifatida parse bo‘lmadi',
      );
    }

    final parsedRoot = _looksLikeMessage(map) ? _parseSocketMessage(map) : null;
    if (parsedRoot != null) {
      _logSocket('✅ root message parse bo‘ldi id=${parsedRoot.id}');
      return <ChatMessage>[parsedRoot];
    }

    _logSocket('⚠️ message ajratib olinmadi keys=${map.keys.join(',')}');
    return null;
  }

  List<ChatUser>? _extractUsers(
    Map<String, dynamic> map,
    dynamic body,
    Map<String, dynamic>? bodyMap,
  ) {
    final rawUsers =
        _firstValue(map, const ['users', 'members']) ??
        (bodyMap == null
            ? null
            : _firstValue(bodyMap, const ['users', 'members']));
    if (rawUsers is List) {
      final users = rawUsers
          .map(_parseSocketUser)
          .whereType<ChatUser>()
          .toList(growable: false);
      return users;
    }

    final rawUser =
        _firstValue(map, const ['user', 'member']) ??
        (bodyMap == null
            ? null
            : _firstValue(bodyMap, const ['user', 'member']));
    final parsedNested = _parseSocketUser(rawUser);
    if (parsedNested != null) {
      return <ChatUser>[parsedNested];
    }

    final eventName = _eventName(map);
    if (eventName.contains('user') ||
        eventName.contains('presence') ||
        eventName.contains('online')) {
      final parsedBody = _parseSocketUser(bodyMap ?? map);
      if (parsedBody != null) {
        return <ChatUser>[parsedBody];
      }
    }

    final parsedRoot = _looksLikeUser(map) ? _parseSocketUser(map) : null;
    if (parsedRoot != null) {
      return <ChatUser>[parsedRoot];
    }

    return null;
  }

  ChatMessage? _parseSocketMessage(dynamic value) {
    if (value is! Map) {
      _logSocket('⚠️ message parse qilinmadi: value turi ${value.runtimeType}');
      return null;
    }

    final data = _stringKeyMap(value);
    if (!_looksLikeMessage(data)) {
      _logSocket(
        '⚠️ message parse qilinmadi: tanilgan message keylari yo‘q keys=${data.keys.join(',')}',
      );
      return null;
    }

    final sender = _stringKeyMapOrNull(data['sender']);
    final from = _stringKeyMapOrNull(data['from']);
    final now = DateTime.now().millisecondsSinceEpoch;
    final id =
        _readStringValue(data, const [
          'id',
          '_id',
          'key',
          'messageId',
          'message_id',
          'uuid',
        ]) ??
        _createLocalMessageId(now);
    final audioBase64 =
        _readStringValue(data, const [
          'audioBase64',
          'audio_base64',
          'voiceBase64',
          'voice_base64',
        ]) ??
        '';
    final type =
        _readStringValue(data, const ['type', 'messageType']) ??
        (audioBase64.trim().isEmpty ? 'text' : 'voice');
    final text =
        _readStringValue(data, const ['text', 'body', 'message']) ??
        (type == 'voice' ? 'Ovozli xabar' : '');
    final senderId =
        _readStringValue(data, const [
          'senderId',
          'sender_id',
          'userId',
          'user_id',
        ]) ??
        _readStringValue(sender, const ['id', '_id', 'userId']) ??
        _readStringValue(from, const ['id', '_id', 'userId']) ??
        'admin';
    final senderName =
        _readStringValue(data, const [
          'senderName',
          'sender_name',
          'name',
          'title',
        ]) ??
        _readStringValue(sender, const [
          'name',
          'displayName',
          'display_name',
        ]) ??
        _readStringValue(from, const ['name', 'displayName', 'display_name']) ??
        (senderId == 'admin' ? 'Admin' : buildGuestName(senderId));

    final message = ChatMessage.fromMap(id, {
      'text': text,
      'type': type,
      'audioBase64': audioBase64,
      'audioMimeType':
          _readStringValue(data, const ['audioMimeType', 'audio_mime_type']) ??
          '',
      'audioFileExtension':
          _readStringValue(data, const [
            'audioFileExtension',
            'audio_file_extension',
          ]) ??
          '',
      'audioDurationMillis':
          _readIntValue(data, const [
            'audioDurationMillis',
            'audio_duration_millis',
            'durationMillis',
            'duration',
          ]) ??
          0,
      'senderId': senderId,
      'senderName': senderName,
      'platform': _readStringValue(data, const ['platform', 'device']) ?? '',
      'clientCreatedAt':
          _readMillisValue(data, const ['clientCreatedAt']) ?? now,
      'createdAt':
          _readMillisValue(data, const [
            'createdAt',
            'created_at',
            'timestamp',
            'time',
            'date',
            'updatedAt',
            'updated_at',
          ]) ??
          now,
    });
    _logSocket(
      '✅ message parse bo‘ldi id=${message.id} sender=${message.senderId} turi=${message.type} text="${message.text}"',
    );
    return message;
  }

  ChatUser? _parseSocketUser(dynamic value) {
    if (value is! Map) {
      return null;
    }

    final data = _stringKeyMap(value);
    if (!_looksLikeUser(data)) {
      return null;
    }

    final id =
        _readStringValue(data, const ['id', '_id', 'userId', 'user_id']) ?? '';
    if (id.isEmpty) {
      return null;
    }

    return ChatUser.fromMap(id, {
      'name':
          _readStringValue(data, const [
            'name',
            'displayName',
            'display_name',
          ]) ??
          buildGuestName(id),
      'isOnline':
          _readBoolValue(data, const ['isOnline', 'is_online', 'online']) ??
          false,
      'platform': _readStringValue(data, const ['platform', 'device']) ?? '',
      'lastSeen':
          _readMillisValue(data, const [
            'lastSeen',
            'last_seen',
            'updatedAt',
            'updated_at',
          ]) ??
          0,
    });
  }

  void _upsertMessage(ChatMessage message) {
    final existingIndex = _messages.indexWhere((item) => item.id == message.id);
    if (existingIndex >= 0) {
      _messages[existingIndex] = message;
      _logSocket('♻️ message yangilandi id=${message.id}');
    } else {
      _messages.add(message);
      _logSocket(
        '➕ message qo‘shildi id=${message.id} jami=${_messages.length}',
      );
    }
    if (_messages.length > 100) {
      _messages.removeRange(0, _messages.length - 100);
    }
    _emitMessages();
  }

  void _upsertUser(ChatUser user) {
    if (user.id.isEmpty) {
      return;
    }
    _usersById[user.id] = user;
    _emitUsers();
  }

  void _emitMessages() {
    _messages.sort((a, b) {
      final byTime = a.createdAt.compareTo(b.createdAt);
      if (byTime != 0) {
        return byTime;
      }
      return a.id.compareTo(b.id);
    });
    if (!_messagesController.isClosed) {
      _logSocket('📤 UI ga xabarlar chiqarildi soni=${_messages.length}');
      _messagesController.add(List<ChatMessage>.unmodifiable(_messages));
    }
  }

  void _emitUsers() {
    final users = _usersById.values.toList();
    users.sort((a, b) {
      if (a.isOnline != b.isOnline) {
        return a.isOnline ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    if (!_usersController.isClosed) {
      _logDatabase('📤 UI ga userlar chiqarildi soni=${users.length}');
      _usersController.add(List<ChatUser>.unmodifiable(users));
    }
  }

  bool _looksLikeMessage(Map<String, dynamic> data) {
    return _hasAnyKey(data, const [
      'text',
      'body',
      'message',
      'senderId',
      'sender_id',
      'audioBase64',
      'audio_base64',
      'messageId',
      'message_id',
    ]);
  }

  bool _looksLikeUser(Map<String, dynamic> data) {
    return _hasAnyKey(data, const [
      'userId',
      'user_id',
      'isOnline',
      'is_online',
      'online',
      'lastSeen',
      'last_seen',
    ]);
  }

  bool _isSnapshotEvent(
    String eventName,
    Map<String, dynamic> map,
    Map<String, dynamic>? bodyMap,
  ) {
    final mode =
        _readStringValue(map, const ['mode', 'operation']) ??
        _readStringValue(bodyMap, const ['mode', 'operation']) ??
        '';
    return eventName.contains('snapshot') ||
        eventName.contains('history') ||
        eventName.contains('list') ||
        mode.toLowerCase() == 'replace';
  }

  String _eventName(Map<String, dynamic> map) {
    return (_readStringValue(map, const [
              'event',
              'action',
              'type',
              'channel',
              'key',
            ]) ??
            '')
        .toLowerCase();
  }

  dynamic _payloadBody(Map<String, dynamic> map) {
    dynamic body = map;
    for (var depth = 0; depth < 4; depth += 1) {
      if (body is! Map) {
        return body;
      }

      final bodyMap = _stringKeyMap(body);
      if (_looksLikeMessage(bodyMap) || _looksLikeUser(bodyMap)) {
        return bodyMap;
      }

      final nested = _firstValue(bodyMap, const [
        'data',
        'payload',
        'result',
        'body',
      ]);
      if (nested == null || identical(nested, body)) {
        return bodyMap;
      }
      body = nested;
    }
    return body;
  }

  Map<String, dynamic> _stringKeyMap(Map<dynamic, dynamic> data) {
    return data.map((key, value) => MapEntry(key.toString(), value));
  }

  Map<Object?, Object?> _objectMap(Map<dynamic, dynamic> data) {
    return data.map((key, value) => MapEntry<Object?, Object?>(key, value));
  }

  Map<String, dynamic>? _stringKeyMapOrNull(dynamic value) {
    if (value is Map) {
      return _stringKeyMap(value);
    }
    return null;
  }

  dynamic _firstValue(Map<String, dynamic>? data, List<String> keys) {
    if (data == null) {
      return null;
    }

    for (final key in keys) {
      if (data.containsKey(key)) {
        return data[key];
      }
    }
    return null;
  }

  bool _hasAnyKey(Map<String, dynamic> data, List<String> keys) {
    return keys.any(data.containsKey);
  }

  String? _readStringValue(Map<String, dynamic>? data, List<String> keys) {
    final value = _firstValue(data, keys);
    if (value == null) {
      return null;
    }
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  bool? _readBoolValue(Map<String, dynamic>? data, List<String> keys) {
    final value = _firstValue(data, keys);
    if (value is bool) {
      return value;
    }
    if (value is num) {
      return value != 0;
    }
    if (value is String) {
      final normalized = value.toLowerCase().trim();
      if (normalized == 'true' || normalized == '1' || normalized == 'yes') {
        return true;
      }
      if (normalized == 'false' || normalized == '0' || normalized == 'no') {
        return false;
      }
    }
    return null;
  }

  int? _readIntValue(Map<String, dynamic>? data, List<String> keys) {
    final value = _firstValue(data, keys);
    if (value is int) {
      return value;
    }
    if (value is double) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }

  int? _readMillisValue(Map<String, dynamic>? data, List<String> keys) {
    final value = _firstValue(data, keys);
    if (value is int) {
      return _normalizeMillis(value);
    }
    if (value is double) {
      return _normalizeMillis(value.toInt());
    }
    if (value is String) {
      final asInt = int.tryParse(value);
      if (asInt != null) {
        return _normalizeMillis(asInt);
      }
      return DateTime.tryParse(value)?.millisecondsSinceEpoch;
    }
    return null;
  }

  int _normalizeMillis(int value) {
    if (value > 0 && value < 100000000000) {
      return value * 1000;
    }
    return value;
  }

  String _createLocalMessageId(int millis) {
    return 'local_${millis}_${Random().nextInt(1 << 32)}';
  }

  String _audioFileExtension(String filePath, List<int> audioBytes) {
    if (_hasWavHeader(audioBytes)) {
      return 'wav';
    }
    if (_hasM4aHeader(audioBytes)) {
      return 'm4a';
    }

    final extension = filePath.split('.').last.toLowerCase();
    if (extension == 'wav' || extension == 'm4a') {
      return extension;
    }
    return 'wav';
  }

  String _audioMimeType(String extension) {
    return extension == 'wav' ? 'audio/wav' : 'audio/mp4';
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

  bool _isSilentWav(List<int> bytes) {
    if (!_hasWavHeader(bytes)) {
      return false;
    }

    final dataOffset = _wavDataOffset(bytes);
    if (dataOffset == null || dataOffset >= bytes.length - 1) {
      return true;
    }

    var maxSample = 0;
    for (var index = dataOffset; index + 1 < bytes.length; index += 2) {
      final sample = bytes[index] | (bytes[index + 1] << 8);
      final signedSample = sample >= 0x8000 ? sample - 0x10000 : sample;
      maxSample = max(maxSample, signedSample.abs());
      if (maxSample > 32) {
        return false;
      }
    }

    return true;
  }

  int? _wavDataOffset(List<int> bytes) {
    for (var index = 12; index + 8 <= bytes.length; index += 2) {
      final isDataChunk =
          bytes[index] == 0x64 &&
          bytes[index + 1] == 0x61 &&
          bytes[index + 2] == 0x74 &&
          bytes[index + 3] == 0x61;
      if (isDataChunk) {
        return index + 8;
      }
    }
    return null;
  }

  static String createUserId() {
    final random = Random();
    final millis = DateTime.now().millisecondsSinceEpoch;
    final suffix = 1000 + random.nextInt(9000);
    return 'user_$millis$suffix';
  }

  static String buildGuestName(String userId) {
    final cleanId = userId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final tail = cleanId.length <= 4
        ? cleanId
        : cleanId.substring(cleanId.length - 4);
    return 'Guest $tail';
  }

  static String currentPlatformLabel() {
    if (kIsWeb) {
      return 'Web';
    }

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'Android';
      case TargetPlatform.iOS:
        return 'iOS';
      case TargetPlatform.macOS:
        return 'macOS';
      case TargetPlatform.windows:
        return 'Windows';
      case TargetPlatform.linux:
        return 'Linux';
      case TargetPlatform.fuchsia:
        return 'Fuchsia';
    }
  }

  Future<SharedPreferences> get _prefs async {
    return _preferences ?? SharedPreferences.getInstance();
  }

  void _logSocket(String message) {
    debugPrint('[WS] $message');
  }

  void _logDatabase(String message) {
    debugPrint('[DB] $message');
  }

  String _compact(Object? value, {int maxLength = 1200}) {
    String text;
    try {
      if (value is Map || value is List) {
        text = jsonEncode(value);
      } else {
        text = value.toString();
      }
    } catch (_) {
      text = value.toString();
    }

    if (text.length <= maxLength) {
      return text;
    }
    return '${text.substring(0, maxLength)}...<trimmed ${text.length - maxLength} chars>';
  }
}
