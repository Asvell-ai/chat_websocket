# Loyiha Bo'yicha Muhim Kodlar va Texnik Qo'llanma (Templates)

Ushbu qo'llanmada loyihadagi eng muhim, kelajakda boshqa loyihalarda yoki o'zgartirishlar kiritishda foydalaniladigan yirik kod bo'laklari (templates) o'zbek tilida batafsil tushuntirilgan.

---

## 1. Firebase Cloud Functions (FCM Xabarnomalar Jo'natish)
Foydalanuvchi xona ichida yangi xabar yozganda Firebase Realtime Database o'zgarishini kuzatib boradi va boshqa foydalanuvchilarga darhol bildirishnoma yuboradi.

**Fayl:** `functions/index.js`

```javascript
const admin = require("firebase-admin");
const functions = require("firebase-functions/v1");

admin.initializeApp();

exports.sendChatMessageNotification = functions.database
  .ref("/rooms/main/messages/{messageId}")
  .onCreate(async (snapshot) => {
    const message = snapshot.val();
    if (!message || !message.senderId) {
      return null;
    }

    const usersSnapshot = await admin.database().ref("/users").get();
    if (!usersSnapshot.exists()) {
      return null;
    }

    const users = usersSnapshot.val() || {};
    const messages = [];
    const messageTargets = [];

    for (const [userId, user] of Object.entries(users)) {
      const token = user && typeof user.fcmToken === "string"
        ? user.fcmToken.trim()
        : "";

      // O'zimizga xabar yubormaslik va tokenni tekshirish
      if (!user || userId === message.senderId || !token) {
        continue;
      }

      // Xabarlar sonini transaction yordamida yangilash
      const notificationRef = admin.database().ref(`/notification_data/${userId}`);
      let nextUnreadCount = 1;
      await notificationRef.transaction((currentValue) => {
        const currentData = currentValue && typeof currentValue === "object" ? currentValue : {};
        const currentUnreadCount = Number(currentData.unreadCount || 0);
        const updatedUnreadCount = currentUnreadCount + 1;
        nextUnreadCount = updatedUnreadCount;

        return {
          ...currentData,
          unreadCount: updatedUnreadCount,
          fcmToken: token,
          updatedAt: admin.database.ServerValue.TIMESTAMP,
        };
      });

      const title = String(message.senderName || "Yangi xabar");
      const messageType = String(message.type || "text");
      const isVoiceMessage = messageType === "voice";
      const body = isVoiceMessage ? "Ovozli xabar" : String(message.text || "");

      // FCM payload tuzilishi
      messages.push({
        token,
        notification: {
          title,
          body,
        },
        data: {
          messageId: snapshot.key || "",
          senderId: String(message.senderId || ""),
          senderName: String(message.senderName || ""),
          roomId: "main",
          type: messageType,
          title,
          body,
          badgeCount: String(nextUnreadCount),
          quantity: String(nextUnreadCount),
        },
        android: {
          priority: "high", // Doze modeni chetlab o'tish uchun yuqori ustuvorlik
          notification: {
            channelId: "chat_messages",
            color: "#ff0000",
            notificationCount: nextUnreadCount,
            sound: "default",
            defaultSound: true,
            defaultVibrateTimings: true,
            notificationPriority: "PRIORITY_MAX", // Lock ekranda ovoz bilan chiqishi uchun
            visibility: "PUBLIC", // Lock ekranda to'liq kontentni ko'rsatish
            tag: snapshot.key || String(Date.now()),
          },
        },
        apns: {
          headers: {
            "apns-priority": "10",
            "apns-push-type": "alert",
          },
          payload: {
            aps: {
              alert: { title, body },
              badge: nextUnreadCount,
              contentAvailable: true,
              sound: "default",
            },
          },
        },
      });
      messageTargets.push(userId);
    }

    if (messages.length === 0) return null;

    // Xabarlarni yuborish va eskirgan tokenlarni tozalash
    const response = await admin.messaging().sendEach(messages);
    // (Xatolar tahlili va tozalash kodlari...)
  });
```

---

## 2. Flutter Notification Service (FCM & Local Notifications)
Ilova ichida Firebase xabarnomalari, mahalliy bildirishnomalar (`flutter_local_notifications`) va iOS xabarnomalarini boshqaruvchi asosiy servis.

**Fayl:** `lib/feature/chat/services/notification_service.dart`

### Muhim nuqtalari:
*   **Android Channel yaratish:** Yuqori ahamiyatga ega bo'lgan bildirishnoma kanalini ochish.
*   **Waking Screen ruxsati:** Ekranni qulflangan holatda ham yoqish uchun `fullScreenIntent` parametridan foydalanish.

```dart
class NotificationService {
  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'chat_messages',
    'Chat Messages',
    description: 'Realtime chat xabarlari uchun kanal',
    importance: Importance.max, // Bildirishnoma darajasi eng yuqori
  );

  // Mahalliy bildirishnomani ko'rsatish
  Future<void> _showLocalNotification({
    required int notificationId,
    required String? notificationTag,
    required String? title,
    required String? body,
    required int? badgeCount,
  }) async {
    await _localNotifications.show(
      notificationId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.max,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          fullScreenIntent: true, // Qulflangan ekranda bildirishnomani ochish/ekranni yoqish
          channelShowBadge: true,
          color: const Color(0xFFFF0000),
          enableLights: true,
          number: badgeCount,
          tag: notificationTag,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          badgeNumber: badgeCount,
        ),
      ),
    );
  }
}
```

---

## 3. Flutter Web Socket Ulanishi (Realtime Chat)
Ilova yoniq turganda server bilan realtime xabar almashish uchun WebSocket ulanishi.

**Fayl:** `lib/feature/chat/services/chat_service.dart`

```dart
import 'dart:io';

class ChatService {
  static const _webSocketToken = '2:IBcrqHAXjOaJ-G8rtMZQkq8iMnvo0xEr';
  static const _primaryWebSocketUrl = 'wss://lidertaxi.uz/connect?token=$_webSocketToken';
  
  WebSocket? _socket;
  String? _connectedWebSocketUrl;

  Future<void> connect() async {
    try {
      final connection = await _openWebSocket();
      _socket = connection.socket;
      _connectedWebSocketUrl = connection.url;

      // Serverdan kelayotgan xabarlarni eshitish (Stream)
      _socket!.listen(
        (data) => _onSocketData(data),
        onError: (err) => _onSocketError(err),
        onDone: () => _onSocketDone(),
        cancelOnError: true,
      );
    } catch (e) {
      print("Ulanishda xato: $e");
    }
  }

  Future<({WebSocket socket, String url})> _openWebSocket() async {
    final socket = await WebSocket.connect(_primaryWebSocketUrl);
    return (socket: socket, url: _primaryWebSocketUrl);
  }

  void sendMessage(String text) {
    if (_socket != null && _socket!.readyState == WebSocket.open) {
      _socket!.add(text);
    }
  }
}
```

---

## 4. Android Native Background WebSocket Service
Ilova yopilganda ham WebSocket orqali xabarlarni kuzatish uchun maxsus Android Foreground Service. Ilova fonda (recent) o'chirilganda ham bu servis qayta ishga tushadi (`onTaskRemoved` orqali) va OkHttp kutubxonasi yordamida WebSocketni ochiq saqlaydi.

**Fayl:** `android/app/src/main/kotlin/com/example/chat_app/ChatBackgroundListenerService.kt`

```kotlin
class ChatBackgroundListenerService : Service() {
    private val client = OkHttpClient.Builder()
        .pingInterval(20, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()
    private var socket: WebSocket? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannels()
        acquireWakeLock() // CPU uyquga ketib qolmasligi uchun
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startAsForegroundService()
        startListening()
        return START_STICKY // Tizim tomonidan o'chirilsa avtomatik qayta tiklanadi
    }

    // Recent ilovalar ro'yxatidan o'chirib yuborilganda qayta ishga tushirish
    override fun onTaskRemoved(rootIntent: Intent?) {
        log("♻️ Ilova yopildi, background xizmat qayta ishga tushirilmoqda...")
        // Service qayta ishga tushiriladi
    }

    private fun connectWebSocket() {
        val request = Request.Builder().url(URL).build()
        socket = client.newWebSocket(request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                // Ulanganda roomga a'zo bo'lish signali yuboriladi
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                // Xabarni parse qilish va bildirishnoma ko'rsatish
                showIncomingNotification(text)
            }
        })
    }

    // WakeLock olish (qurilma CPU holatini ochiq saqlash)
    private fun acquireWakeLock() {
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "chat_app:background_websocket"
        ).apply {
            acquire(60 * 60 * 1000L) // 1 soat
        }
    }
}
```

---

## 5. Muhim Manifest Ruxsatnomalari (Permissions)
Ekranni yoqish, bildirishnomalar chiqarish va orqa fonda xizmat ko'rsatish uchun ruxsatnomalar.

**Fayl:** `android/app/src/main/AndroidManifest.xml`

```xml
<!-- Internet ulanishi -->
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />

<!-- Orqa fonda ishlash va ekranni yoqish (Doze bypass) -->
<uses-permission android:name="android.permission.WAKE_LOCK" />
<uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT" />

<!-- Android 13+ da bildirishnoma yuborish ruxsati -->
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />

<!-- Foreground Service ishlashi uchun -->
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK" />
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
```

---

## 6. WebSocket Ulanish Holatini SharedPreferences Orqali Saqlash (Persistent UI State)
Ilova to'liq yopilib (recent'dan tozalab) qayta ochilganda, UI da ulanish holatini uzluksiz (`connected` holatda) saqlab qolish va vizual miltillash (flicker) ning oldini olish uchun ishlatilgan arxitektura.

### Asosiy Muammo va Yechim:
*   **Muammo:** `ChatState.initial()` holati har doim `SocketStatus.disconnected` deb boshlanar edi. Ilova ochilganda `ChatService.watchConnection()` oqimi ishga tushguncha UI bir lahzaga `Disconnected` holatini ko'rsatib, so'ngra ulanish o'rnatilgach `Connected`ga o'tardi. Bu esa foydalanuvchida ulanish uzilganday vizual shubha uyg'otardi.
*   **Yechim:** `SharedPreferences` yordamida foydalanuvchining oxirgi ulanish istagi (`socket_connection_desired`) saqlanadi. Ilova ishga tushishi bilanoq ushbu qiymat **sinxron** o'qilib, `ChatService` va `ChatCubit` boshlang'ich holatiga (state) uzatiladi.

### Muhim Kod Bo'laklari:

#### A. Ilovani Ishga Tushirish (`main.dart`)
Ilova boshlanishidan oldin `SharedPreferences`dan foydalanuvchi ulanishni xohlagan yoki xohlamaganligini aniqlaymiz va `ChatService`ga berib yuboramiz.

**Fayl:** [main.dart](file:///Users/asadulloh/Documents/chat_app/lib/main.dart)

```dart
final prefs = await SharedPreferences.getInstance();
final isDesired = prefs.getBool('socket_connection_desired') ?? false;

final chatService = ChatService(
  preferences: prefs,
  initialConnectionDesired: isDesired,
);
```

#### B. Chat Servisidagi O'zgarishlar (`chat_service.dart`)
Ulanish istagi mavjud bo'lsa, `ChatService` o'zining ichki holatini boshidanoq `SocketStatus.connected` qilib belgilaydi. Shuningdek, `connectWebSocket()` chaqirilganda, ulanish statusi `connected` bo'lsa-da, agar haqiqiy socket ochiq bo'lmasa (`_socket == null`), ulanish sokin rejimda (UI ga `connecting` holatini yubormasdan) orqa fonda amalga oshiriladi.

**Fayl:** [chat_service.dart](file:///Users/asadulloh/Documents/chat_app/lib/feature/chat/services/chat_service.dart)

```dart
class ChatService {
  ChatService({
    // ...
    bool initialConnectionDesired = false,
  }) : _status = initialConnectionDesired ? SocketStatus.connected : SocketStatus.disconnected;

  Future<void> connectWebSocket() async {
    // Agar socket ulanmagan bo'lsa, lekin status connected bo'lsa, orqa fonda sokin ulaymiz
    if (_socket != null && (_status == SocketStatus.connected || _status == SocketStatus.connecting)) {
      return;
    }
    
    final generation = ++_socketGeneration;
    // Status allaqachon connected bo'lsa, UI miltillamasligi uchun uni connecting ga o'zgartirmaymiz
    if (_status != SocketStatus.connected) {
      _setSocketStatus(SocketStatus.connecting);
    }
    
    // ... WebSocket ulanishini o'rnatish kodlari ...
  }
}
```

#### C. Cubit Boshlang'ich Holatini Sozlash (`chat_cubit.dart`)
`ChatCubit` boshlang'ich holati yaratilayotganda `ChatService.socketStatus` dan sinxron foydalanadi.

**Fayl:** [chat_cubit.dart](file:///Users/asadulloh/Documents/chat_app/lib/cubit/chat_cubit.dart)

```dart
ChatCubit({
  required ChatService chatService,
  required NotificationService notificationService,
  required LocalProfile initialProfile,
}) : super(
       ChatState.initial(
         profile: initialProfile,
         platform: ChatService.currentPlatformLabel(),
         socketStatus: chatService.socketStatus, // Servisdan sinxron holatni oladi
       ),
     ) {
       // ...
     }
```

