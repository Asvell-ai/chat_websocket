package com.example.chat_app

import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject

/**
 * Ushbu klass SharedPreferences bilan ishlashni o'z ichiga oladi.
 * Foydalanuvchi sozlamalari, oxirgi kelgan xabarlar statusi va
 * o'qilmagan xabarlar soni kabi ma'lumotlarni saqlaydi va o'qiydi.
 */
class ChatPrefsManager(private val context: Context) {
    private val prefs: SharedPreferences = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)



    fun saveIntentData(intent: Intent?) {
        if (intent == null) {
            return
        }

        val userId = intent.getStringExtra(EXTRA_USER_ID).orEmpty()
        if (userId.isBlank()) {
            return
        }

        val lastMessageId = intent.getStringExtra(EXTRA_LAST_MESSAGE_ID).orEmpty()
        val lastMessageCreatedAt = intent.getLongExtra(EXTRA_LAST_MESSAGE_CREATED_AT, 0L)
        val platform = intent.getStringExtra(EXTRA_PLATFORM).orEmpty().ifBlank { DEFAULT_PLATFORM }

        prefs.edit()
            .putString(KEY_USER_ID, userId)
            .putString(KEY_DISPLAY_NAME, intent.getStringExtra(EXTRA_DISPLAY_NAME).orEmpty())
            .putString(KEY_PLATFORM, platform)
            .putString(KEY_LAST_MESSAGE_ID, lastMessageId)
            .putLong(KEY_LAST_MESSAGE_CREATED_AT, lastMessageCreatedAt)
            .putBoolean(KEY_CONNECTION_DESIRED, true)
            .putInt(KEY_UNREAD_COUNT, prefs.getInt(KEY_UNREAD_COUNT, 0))
            .apply()
    }

    fun isConnectionDesired(): Boolean {
        return prefs.getBoolean(KEY_CONNECTION_DESIRED, false) &&
            prefs.getString(KEY_USER_ID, "").orEmpty().isNotBlank()
    }

    fun setConnectionDesired(desired: Boolean) {
        prefs.edit().putBoolean(KEY_CONNECTION_DESIRED, desired).apply()
    }

    fun getUserId(): String = prefs.getString(KEY_USER_ID, "").orEmpty()
    fun getDisplayName(): String = prefs.getString(KEY_DISPLAY_NAME, "").orEmpty()
    fun getPlatform(): String = prefs.getString(KEY_PLATFORM, DEFAULT_PLATFORM).orEmpty()

    fun getUnreadCount(): Int = prefs.getInt(KEY_UNREAD_COUNT, 0)
    fun incrementUnreadCount(): Int {
        val count = getUnreadCount() + 1
        prefs.edit().putInt(KEY_UNREAD_COUNT, count).apply()
        return count
    }

    fun isMessageSeen(messageId: String, createdAt: Long): Boolean {
        val lastCreatedAt = prefs.getLong(KEY_LAST_MESSAGE_CREATED_AT, 0L)
        val lastMessageId = prefs.getString(KEY_LAST_MESSAGE_ID, "").orEmpty()

        if (messageId.isNotBlank() && messageId == lastMessageId) {
            return true
        }
        if (createdAt > 0L && lastCreatedAt > 0L && createdAt < lastCreatedAt) {
            return true
        }

        return createdAt > 0L && createdAt == lastCreatedAt && messageId == lastMessageId
    }

    fun markMessageSeen(messageId: String, createdAt: Long) {
        val lastCreatedAt = prefs.getLong(KEY_LAST_MESSAGE_CREATED_AT, 0L)
        if (createdAt > 0L && lastCreatedAt > 0L && createdAt < lastCreatedAt) {
            return
        }

        prefs.edit()
            .putString(KEY_LAST_MESSAGE_ID, messageId)
            .putLong(
                KEY_LAST_MESSAGE_CREATED_AT,
                if (createdAt > 0L) createdAt else System.currentTimeMillis()
            )
            .apply()
    }

    fun saveLifecycleConfigJson(json: String) {
        prefs.edit().putString(KEY_LIFECYCLE_CONFIG, json).apply()
    }

    fun getLifecycleConfigJson(): String? = prefs.getString(KEY_LIFECYCLE_CONFIG, null)

    fun saveCustomNotificationSoundPath(path: String) {
        prefs.edit().putString(KEY_CUSTOM_NOTIFICATION_SOUND, path).apply()
    }

    fun getCustomNotificationSoundPath(): String = prefs.getString(KEY_CUSTOM_NOTIFICATION_SOUND, "").orEmpty()

    fun clearCustomNotificationSoundPath() {
        prefs.edit().remove(KEY_CUSTOM_NOTIFICATION_SOUND).apply()
    }

    fun appendPendingMessage(message: ChatBackgroundListenerService.IncomingMessage) {
        val nextMessage = JSONObject()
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

        val existing = prefs.getString(KEY_PENDING_MESSAGES, "[]").orEmpty()
        val pending = runCatching { JSONArray(existing) }.getOrDefault(JSONArray())
        val trimmed = JSONArray()
        val start = maxOf(0, pending.length() - 49)
        for (index in start until pending.length()) {
            trimmed.put(pending.opt(index))
        }
        trimmed.put(nextMessage)
        prefs.edit().putString(KEY_PENDING_MESSAGES, trimmed.toString()).apply()
    }
}
