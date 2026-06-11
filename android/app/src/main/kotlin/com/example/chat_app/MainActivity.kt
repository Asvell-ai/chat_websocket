package com.example.chat_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import com.example.chat_app.lifecycle.LifecycleStateManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val backgroundNotificationsChannel = "chat_app/background_notifications"

    override fun onCreate(savedInstanceState: Bundle?) {
        MainActivity.isFlutterUiReady = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val splashScreen = installSplashScreen()
            splashScreen.setKeepOnScreenCondition { !MainActivity.isFlutterUiReady }
        }
        super.onCreate(savedInstanceState)
        createNotificationChannel()
    }

    override fun onResume() {
        super.onResume()
        ChatBackgroundListenerService.isAppInForeground = true
        LifecycleStateManager.isAppInForeground = true
        LifecycleStateManager.refreshDeviceState()
        ChatBackgroundListenerService.instance?.applyLifecycleSocketPolicy()
    }

    override fun onPause() {
        ChatBackgroundListenerService.isAppInForeground = false
        LifecycleStateManager.isAppInForeground = false
        LifecycleStateManager.refreshDeviceState()
        ChatBackgroundListenerService.instance?.applyLifecycleSocketPolicy()
        super.onPause()
    }

    override fun onDestroy() {
        ChatBackgroundListenerService.isAppInForeground = false
        LifecycleStateManager.isAppInForeground = false
        ChatBackgroundListenerService.flutterMethodChannel = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ChatBackgroundListenerService.isAppInForeground = true
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            backgroundNotificationsChannel
        )
        ChatBackgroundListenerService.flutterMethodChannel = channel
        channel.setMethodCallHandler { call, result ->
            runCatching {
                when (call.method) {
                    "setAppInForeground" -> {
                        val inForeground = call.argument<Boolean>("inForeground") ?: true
                        ChatBackgroundListenerService.isAppInForeground = inForeground
                        LifecycleStateManager.isAppInForeground = inForeground
                        LifecycleStateManager.refreshDeviceState()
                        ChatBackgroundListenerService.instance?.applyLifecycleSocketPolicy()
                        result.success(null)
                    }
                    "syncLifecycleConfig" -> {
                        val config = call.argument<Map<String, Any>>("config")
                        if (config != null) {
                            val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                            prefs.edit()
                                .putString(KEY_LIFECYCLE_CONFIG, org.json.JSONObject(config).toString())
                                .apply()
                            LifecycleStateManager.updateBehaviorConfigFromJson(config)
                            ChatBackgroundListenerService.instance?.applyLifecycleSocketPolicy()
                        }
                        result.success(null)
                    }
                    "setPresenceState" -> {
                        val state = call.argument<String>("state").orEmpty()
                        val connectionDesired = call.argument<Boolean>("connectionDesired") ?: false
                        LifecycleStateManager.setPresenceStateFromFlutter(state, connectionDesired)
                        ChatBackgroundListenerService.instance?.applyLifecycleSocketPolicy()
                        result.success(null)
                    }
                    "setCustomNotificationSound" -> {
                        val filePath = call.argument<String>("filePath").orEmpty()
                        if (filePath.isBlank()) {
                            result.success(CHAT_CHANNEL_ID)
                            return@runCatching
                        }
                        val internalSoundFile = copySoundToInternalStorage(filePath)
                        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                            .edit()
                            .putString(KEY_CUSTOM_NOTIFICATION_SOUND, internalSoundFile.absolutePath)
                            .apply()
                        val service = ChatBackgroundListenerService.instance
                        val channelId = if (service != null) {
                            service.notificationHelperForBridge.applyCustomNotificationSound(
                                internalSoundFile.absolutePath
                            )
                        } else {
                            NotificationHelper(applicationContext).applyCustomNotificationSound(
                                internalSoundFile.absolutePath
                            )
                        }
                        result.success(channelId)
                    }
                    "clearCustomNotificationSound" -> {
                        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                            .edit()
                            .remove(KEY_CUSTOM_NOTIFICATION_SOUND)
                            .apply()
                        ChatBackgroundListenerService.instance
                            ?.notificationHelperForBridge
                            ?.resetToDefaultNotificationSound()
                            ?: NotificationHelper(applicationContext).resetToDefaultNotificationSound()
                        result.success(null)
                    }
                    "isSocketConnected" -> {
                        val connected = ChatBackgroundListenerService.isSocketConnected()
                        result.success(connected)
                    }
                    "sendSocketPayload" -> {
                        val payload = call.argument<String>("payload").orEmpty()
                        val sent = ChatBackgroundListenerService.sendSocketPayload(payload)
                        result.success(sent)
                    }
                    "start" -> {
                        val userId = call.argument<String>("userId").orEmpty()
                        if (userId.isBlank()) {
                            throw IllegalArgumentException("userId is required")
                        }

                        ChatBackgroundListenerService.start(
                            context = applicationContext,
                            userId = userId,
                            displayName = call.argument<String>("displayName").orEmpty(),
                            platform = call.argument<String>("platform").orEmpty(),
                            lastMessageId = call.argument<String>("lastMessageId").orEmpty(),
                            lastMessageCreatedAt = call.argument<Any>(
                                "lastMessageCreatedAt"
                            ).toLongCompat()
                        )
                        result.success(null)
                    }
                    "stop" -> {
                        ChatBackgroundListenerService.stop(applicationContext)
                        result.success(null)
                    }
                    "takeMessages" -> {
                        val prefs = getSharedPreferences(
                            "chat_background_listener",
                            Context.MODE_PRIVATE
                        )
                        val messages = prefs.getString("pending_messages", "[]") ?: "[]"
                        prefs.edit().putString("pending_messages", "[]").apply()
                        result.success(messages)
                    }
                    "notifyFlutterReady" -> {
                        MainActivity.isFlutterUiReady = true
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }.onFailure { error ->
                result.error("background_listener_error", error.message, null)
            }
        }
    }

    private fun copySoundToInternalStorage(sourcePath: String): File {
        val source = File(sourcePath)
        val extension = source.extension.ifBlank { "mp3" }
        val targetDir = File(filesDir, "notification_sounds")
        if (!targetDir.exists()) {
            targetDir.mkdirs()
        }
        val target = File(targetDir, "custom_notification.$extension")
        if (source.absolutePath != target.absolutePath) {
            source.copyTo(target, overwrite = true)
        }
        return target
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }

        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        // Delete old channels (Android caches channel settings)
        runCatching { manager.deleteNotificationChannel("chat_messages") }
        runCatching { manager.deleteNotificationChannel("chat_messages_v2") }
        runCatching { manager.deleteNotificationChannel("chat_messages_v3") }

        val channel = NotificationChannel(
            "chat_messages_v3",
            "Chat Messages",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Incoming chat message notifications"
            setShowBadge(true)
            enableLights(true)
            lightColor = Color.RED
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 300, 200, 300)
            setSound(
                android.provider.Settings.System.DEFAULT_NOTIFICATION_URI,
                android.media.AudioAttributes.Builder()
                    .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
        }

        manager.createNotificationChannel(channel)
    }

    companion object {
        @JvmStatic
        var isFlutterUiReady: Boolean = false
    }
}

private fun Any?.toLongCompat(): Long {
    return when (this) {
        is Int -> toLong()
        is Long -> this
        is Double -> toLong()
        is Float -> toLong()
        is String -> toLongOrNull() ?: 0L
        else -> 0L
    }
}
