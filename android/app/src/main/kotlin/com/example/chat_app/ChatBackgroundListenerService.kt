package com.example.chat_app

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import com.example.chat_app.lifecycle.DeviceLockDetector
import com.example.chat_app.lifecycle.LifecycleBehaviorConfig
import com.example.chat_app.lifecycle.LifecycleSocketController
import com.example.chat_app.lifecycle.LifecycleStateManager
import com.example.chat_app.lifecycle.PresenceState
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * ChatBackgroundListenerService - Android tizimi fonda ishlashini ta'minlovchi Service.
 * Barcha asosiy vazifalar (WakeLock, SharedPreferences, Ovozli xabarlar, WebSocket, Bildirishnomalar)
 * alohida menejer klasslarga topshirilib, Service o'zi esa juda soddalashtirilgan.
 */
class ChatBackgroundListenerService : Service() {
    private lateinit var prefsManager: ChatPrefsManager
    private lateinit var wakeLockManager: WakeLockManager
    private lateinit var voicePlayerManager: VoicePlayerManager
    private lateinit var notificationHelper: NotificationHelper

    /** MainActivity dan custom ovozni yangilash uchun */
    val notificationHelperForBridge: NotificationHelper
        get() = notificationHelper
    private lateinit var socketManager: ChatSocketManager

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate() {
        super.onCreate()
        instance = this
        prefsManager = ChatPrefsManager(this)
        wakeLockManager = WakeLockManager(this)
        voicePlayerManager = VoicePlayerManager(this)
        notificationHelper = NotificationHelper(this)
        socketManager = ChatSocketManager(
            this,
            prefsManager,
            wakeLockManager,
            { message -> notifyIncomingMessage(message) },
            {}
        )

        notificationHelper.createNotificationChannels()
        val customSoundPath = prefsManager.getCustomNotificationSoundPath()
        if (customSoundPath.isNotBlank()) {
            notificationHelper.applyCustomNotificationSound(customSoundPath)
        }
        LifecycleStateManager.initialize(
            context = this,
            controller = lifecycleSocketController,
            onPresenceChanged = { state ->
                forwardPresenceStateToFlutter(state)
            }
        )
        loadLifecycleConfigFromPrefs()
        wakeLockManager.acquireWakeLock()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            socketManager.isStoppedByUser = true
            if (socketManager.isSocketConnected()) {
                requestGracefulDisconnect()
            } else {
                stopSelf()
            }
            return START_NOT_STICKY
        }

        socketManager.isStoppedByUser = false
        socketManager.isGracefulDisconnectInProgress = false
        prefsManager.saveIntentData(intent)
        loadLifecycleConfigFromPrefs()
        LifecycleStateManager.refreshDeviceState(notifyFlutter = false)
        applyForegroundNotificationPolicy()
        checkListeningState()
        return START_STICKY
    }

    override fun onDestroy() {
        socketManager.onDestroy()
        voicePlayerManager.releaseVoicePlayer()

        if (socketManager.isStoppedByUser && !socketManager.isGracefulDisconnectInProgress && socketManager.isSocketConnected()) {
            socketManager.stopListening(sendOffline = true)
        }

        if (socketManager.isStoppedByUser) {
            wakeLockManager.releaseWakeLock()
        }

        if (instance == this) {
            instance = null
        }
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!socketManager.isStoppedByUser && prefsManager.isConnectionDesired()) {
            Log.d(TAG, "♻️ app recentlardan olib tashlandi, WebSocket service ochiq qoladi")
            wakeLockManager.renewWakeLock()
            // Eski kod — har doim foreground notification ko'rsatilardi:
            // startAsForegroundService()
            if (LifecycleStateManager.shouldKeepSocket(connectionDesired = true)) {
                startAsForegroundService()
                if (!socketManager.isSocketConnected()) {
                    checkListeningState()
                }
            } else {
                syncForegroundNotification(connectionDesired = true)
            }
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun startAsForegroundService() {
        val notification = notificationHelper.getSimpleForegroundNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                FOREGROUND_NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
            return
        }

        startForeground(FOREGROUND_NOTIFICATION_ID, notification)
    }

    fun checkListeningState() {
        mainHandler.post {
            if (socketManager.isStoppedByUser) {
                return@post
            }
            Log.d(TAG, "ℹ️ checkListeningState: WebSocket ulanish holati tekshirilmoqda")
            val userId = prefsManager.getUserId()
            if (userId.isBlank()) {
                Log.d(TAG, "⚠️ userId yo‘q, background WebSocket to‘xtadi")
                stopSelf()
                return@post
            }
            applyLifecycleSocketPolicy()
        }
    }

    fun applyLifecycleSocketPolicy() {
        LifecycleStateManager.applySocketPolicy()
    }

    /**
     * Socket holatiga qarab "Running in background" pinned notificationni boshqaradi.
     * Background/foreground/lock uchun socket o'chirilganda pinned notification chiqmaydi.
     */
    fun syncForegroundNotification(connectionDesired: Boolean = prefsManager.isConnectionDesired()) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            applyForegroundNotificationPolicy(connectionDesired)
            return
        }

        mainHandler.post { applyForegroundNotificationPolicy(connectionDesired) }
    }

    private fun applyForegroundNotificationPolicy(
        connectionDesired: Boolean = prefsManager.isConnectionDesired(),
    ) {
        if (socketManager.isStoppedByUser) {
            return
        }

        val shouldKeepSocket = LifecycleStateManager.shouldKeepSocket(connectionDesired)
        if (shouldKeepSocket) {
            startAsForegroundService()
            return
        }

        Log.d(TAG, "🔕 socket uzilgan, foreground notification o'chirilmoqda")
        stopForegroundNotificationIfActive()
    }

    private fun stopForegroundNotificationIfActive() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    private fun loadLifecycleConfigFromPrefs() {
        val raw = prefsManager.getLifecycleConfigJson() ?: return
        runCatching {
            val json = org.json.JSONObject(raw)
            LifecycleStateManager.updateBehaviorConfig(
                LifecycleBehaviorConfig.fromJsonObject(json)
            )
        }
    }

    private val lifecycleSocketController = object : LifecycleSocketController {
        override fun connectSocket() {
            socketManager.isStoppedByUser = false
            socketManager.startListening()
        }

        override fun disconnectSocket(sendOffline: Boolean) {
            socketManager.stopListening(sendOffline = sendOffline)
        }

        override fun isSocketConnected(): Boolean = socketManager.isSocketConnected()
    }

    private fun forwardPresenceStateToFlutter(state: PresenceState) {
        mainHandler.post {
            runCatching {
                flutterMethodChannel?.invokeMethod(
                    "onPresenceStateChanged",
                    state.storageKey()
                )
            }
        }
    }

    private fun requestGracefulDisconnect() {
        if (socketManager.isGracefulDisconnectInProgress) {
            return
        }

        socketManager.isGracefulDisconnectInProgress = true
        socketManager.isStoppedByUser = true

        socketManager.sendConfigureDisconnect()
        socketManager.sendOfflinePresence()

        mainHandler.postDelayed({
            socketManager.stopListening(sendOffline = false)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            stopSelf()
        }, 350L)
    }

    private fun notifyIncomingMessage(message: IncomingMessage) {
        val userId = prefsManager.getUserId()
        if (message.senderId.isNotBlank() && message.senderId == userId) {
            Log.d(TAG, "ℹ️ o‘zimiz yuborgan xabar, notification qilinmadi id=${message.id}")
            prefsManager.markMessageSeen(message.id, message.createdAt)
            return
        }

        if (prefsManager.isMessageSeen(message.id, message.createdAt)) {
            Log.d(TAG, "ℹ️ oldin ko‘rilgan background xabar, notification qilinmadi id=${message.id}")
            return
        }

        // Eski kod — lock holatida har doim notificationni o'tkazib yuborardi.
        // val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        // val keyguardManager = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        // val isScreenOff = ...
        // if (isScreenOff || isLocked) { return }

        LifecycleStateManager.refreshDeviceState(notifyFlutter = false)

        prefsManager.markMessageSeen(message.id, message.createdAt)
        prefsManager.appendPendingMessage(message)
        forwardMessageToFlutter(message)

        if (isAppInForeground) {
            Log.d(TAG, "ℹ️ ilova foregroundda, faqat Flutter ga yuborildi id=${message.id}")
            return
        }

        if (!LifecycleStateManager.shouldShowNotification()) {
            Log.d(
                TAG,
                "ℹ️ notification lifecycle sozlamasi bo'yicha o'tkazib yuborildi holat=${LifecycleStateManager.currentState.name}"
            )
            return
        }

        val unreadCount = prefsManager.incrementUnreadCount()

        Log.d(TAG, "🔔 background notification chiqyapti id=${message.id} title=${message.senderName} body=${message.body}")
        notificationHelper.showIncomingNotification(
            messageId = message.id,
            title = message.senderName,
            body = message.body,
            unreadCount = unreadCount
        )

        if (message.type == "voice" && message.audioBase64.isNotBlank()) {
            voicePlayerManager.playIncomingVoiceMessage(message.id, message.audioBase64, message.audioFileExtension)
        }
    }

    private fun forwardMessageToFlutter(message: IncomingMessage) {
        val payload = JSONObject()
            .put("id", message.id)
            .put("messageId", message.id)
            .put("text", message.body)
            .put("type", message.type)
            .put("senderId", message.senderId)
            .put("senderName", message.senderName)
            .put("platform", "WebSocket")
            .put("createdAt", message.createdAt)
            .put("audioBase64", message.audioBase64)
            .put("audioFileExtension", message.audioFileExtension)
            .toString()

        mainHandler.post {
            runCatching {
                flutterMethodChannel?.invokeMethod("onSocketMessage", payload)
            }.onFailure { error ->
                Log.d(TAG, "⚠️ Flutter ga xabar yuborilmadi xato=${error.message}")
            }
        }
    }

    data class IncomingMessage(
        val id: String,
        val senderId: String,
        val senderName: String,
        val body: String,
        val type: String,
        val createdAt: Long,
        val audioBase64: String = "",
        val audioFileExtension: String = ""
    )

    companion object {
        @JvmStatic
        var isAppInForeground: Boolean = false
            set(value) {
                field = value
                Log.d(TAG, "isAppInForeground set: $value")
            }

        @JvmStatic
        var flutterMethodChannel: MethodChannel? = null

        @Deprecated("Use isAppInForeground", ReplaceWith("isAppInForeground"))
        @JvmStatic
        var isFlutterActive: Boolean
            get() = isAppInForeground
            set(value) {
                isAppInForeground = value
            }

        @JvmStatic
        var instance: ChatBackgroundListenerService? = null
            private set

        fun start(
            context: Context,
            userId: String,
            displayName: String,
            platform: String,
            lastMessageId: String,
            lastMessageCreatedAt: Long
        ) {
            val appContext = context.applicationContext
            val intent = Intent(appContext, ChatBackgroundListenerService::class.java).apply {
                putExtra(EXTRA_USER_ID, userId)
                putExtra(EXTRA_DISPLAY_NAME, displayName)
                putExtra(EXTRA_PLATFORM, platform.ifBlank { DEFAULT_PLATFORM })
                putExtra(EXTRA_LAST_MESSAGE_ID, lastMessageId)
                putExtra(EXTRA_LAST_MESSAGE_CREATED_AT, lastMessageCreatedAt)
            }

            val shouldPromoteToForeground = shouldPromoteToForegroundService(appContext)
            if (shouldPromoteToForeground && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                appContext.startForegroundService(intent)
                return
            }

            appContext.startService(intent)
        }

        private fun shouldPromoteToForegroundService(context: Context): Boolean {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val connectionDesired = prefs.getBoolean(KEY_CONNECTION_DESIRED, false)
            if (!connectionDesired) {
                return false
            }

            val config = prefs.getString(KEY_LIFECYCLE_CONFIG, null)?.let { raw ->
                runCatching {
                    LifecycleBehaviorConfig.fromJsonObject(JSONObject(raw))
                }.getOrNull()
            } ?: LifecycleBehaviorConfig()

            val state = when {
                DeviceLockDetector.isDeviceLocked(context) -> PresenceState.LOCKED
                isAppInForeground -> PresenceState.FOREGROUND
                else -> PresenceState.BACKGROUND
            }

            return config.socketEnabledFor(state)
        }

        fun stop(context: Context) {
            val appContext = context.applicationContext
            appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(KEY_CONNECTION_DESIRED, false)
                .apply()

            val service = instance
            if (service != null) {
                service.requestGracefulDisconnect()
                return
            }

            val intent = Intent(appContext, ChatBackgroundListenerService::class.java).apply {
                action = ACTION_STOP
            }
            appContext.startService(intent)
        }

        fun isSocketConnected(): Boolean = instance?.socketManager?.isSocketConnected() == true

        fun sendSocketPayload(payload: String): Boolean {
            return instance?.socketManager?.sendSocketPayload(payload) == true
        }
    }
}
