package com.example.chat_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import java.io.File
import java.util.UUID
import kotlin.math.absoluteValue

/**
 * Ushbu klass bildirishnomalar (Notifications) va ularning kanallarini (NotificationChannels)
 * yaratadi hamda boshqaradi. Admin xabarlari kelganda yuqori ustuvorlikda ovozli bildirishnoma chiqaradi.
 */
class NotificationHelper(private val context: Context) {
    private val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    @Volatile
    private var activeChatChannelId: String = CHAT_CHANNEL_ID

    fun getActiveChatChannelId(): String = activeChatChannelId

    fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }

        // Delete old channels (Android caches channel settings)
        runCatching { notificationManager.deleteNotificationChannel("chat_messages") }
        runCatching { notificationManager.deleteNotificationChannel("chat_messages_v2") }
        runCatching { notificationManager.deleteNotificationChannel(CHAT_CHANNEL_ID) }

        val chatChannel = NotificationChannel(
            CHAT_CHANNEL_ID,
            "Chat Messages",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Admin chat xabarlari uchun notification"
            setShowBadge(true)
            enableLights(true)
            lightColor = Color.RED
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 300, 200, 300)
            setSound(
                android.provider.Settings.System.DEFAULT_NOTIFICATION_URI,
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
        }
        val backgroundChannel = NotificationChannel(
            BACKGROUND_CHANNEL_ID,
            "Chat Background WebSocket",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Admin xabarlarini backgroundda WebSocket orqali kuzatadi"
            setShowBadge(false)
        }

        notificationManager.createNotificationChannel(chatChannel)
        notificationManager.createNotificationChannel(backgroundChannel)
        activeChatChannelId = CHAT_CHANNEL_ID
    }

    /**
     * Foydalanuvchi tanlagan musiqa faylini notification kanaliga bog'laydi.
     * Android kanal sozlamalarini keshlaydi, shuning uchun har safar yangi channel ID ishlatiladi.
     */
    fun applyCustomNotificationSound(filePath: String): String {
        val soundFile = File(filePath)
        if (!soundFile.exists()) {
            activeChatChannelId = CHAT_CHANNEL_ID
            return CHAT_CHANNEL_ID
        }

        val channelId = "$CHAT_CUSTOM_SOUND_CHANNEL_PREFIX${soundFile.name.hashCode().absoluteValue}"
        runCatching { notificationManager.deleteNotificationChannel(channelId) }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            activeChatChannelId = CHAT_CHANNEL_ID
            return CHAT_CHANNEL_ID
        }

        val soundUri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.fileprovider",
            soundFile
        )

        val chatChannel = NotificationChannel(
            channelId,
            "Chat Messages (Custom Sound)",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Foydalanuvchi tanlagan ovoz bilan chat xabarlari"
            setShowBadge(true)
            enableLights(true)
            lightColor = Color.RED
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 300, 200, 300)
            setSound(
                soundUri,
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
        }

        notificationManager.createNotificationChannel(chatChannel)
        activeChatChannelId = channelId
        return channelId
    }

    fun resetToDefaultNotificationSound() {
        activeChatChannelId = CHAT_CHANNEL_ID
        createNotificationChannels()
    }

    fun showIncomingNotification(
        messageId: String,
        title: String,
        body: String,
        unreadCount: Int
    ) {
        val notification = buildIncomingNotification(title, body, unreadCount)
        notificationManager.notify(messageId, notificationIdFor(messageId), notification)
    }

    // buildForegroundNotification() disabled - no foreground notification required

    // Simple foreground notification used when the detailed version is disabled
    fun getSimpleForegroundNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, BACKGROUND_CHANNEL_ID)
        } else {
            Notification.Builder(context)
        }
            .setSmallIcon(context.applicationInfo.icon)
            .setContentTitle("Chat Service")
            .setContentText("Running in background")
            .setContentIntent(openAppPendingIntent())
            .setOngoing(true)
            .setShowWhen(false)

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            builder.setPriority(Notification.PRIORITY_MIN)
        }
        return builder.build()
    }


    private fun buildIncomingNotification(
        title: String,
        body: String,
        unreadCount: Int
    ): Notification {
        val builder = notificationBuilder(activeChatChannelId)
            .setSmallIcon(context.applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(openAppPendingIntent())
            .setAutoCancel(true)
            .setColor(Color.RED)
            .setDefaults(Notification.DEFAULT_ALL)
            .setNumber(unreadCount)
            .setSubText("$unreadCount ta yangi xabar")
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setPriority(Notification.PRIORITY_HIGH)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            builder.setBadgeIconType(Notification.BADGE_ICON_SMALL)
        }

        return builder.build()
    }

    private fun notificationBuilder(channelId: String): Notification.Builder {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            Notification.Builder(context)
        }
    }

    private fun openAppPendingIntent(): PendingIntent {
        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        launchIntent.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP

        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getActivity(context, 0, launchIntent, flags)
    }

    private fun notificationIdFor(key: String): Int {
        if (key.isBlank()) {
            return (System.currentTimeMillis() % Int.MAX_VALUE).toInt()
        }
        return key.stableHash().absoluteValue.takeIf { it != 0 } ?: 1
    }

    private fun String.stableHash(): Int {
        var hash = 0
        for (char in this) {
            hash = (hash * 31 + char.code) and 0x7fffffff
        }
        return if (hash == 0) UUID.randomUUID().hashCode() and 0x7fffffff else hash
    }
}
