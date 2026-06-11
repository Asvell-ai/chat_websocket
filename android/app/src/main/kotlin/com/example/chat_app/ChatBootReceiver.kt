package com.example.chat_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

class ChatBootReceiver : BroadcastReceiver() {
    private companion object {
        private const val TAG = "ChatBootReceiver"
        private const val PREFS_NAME = "chat_background_listener"
        private const val KEY_USER_ID = "user_id"
        private const val KEY_DISPLAY_NAME = "display_name"
        private const val KEY_LAST_MESSAGE_ID = "last_message_id"
        private const val KEY_LAST_MESSAGE_CREATED_AT = "last_message_created_at"
        private const val KEY_PLATFORM = "platform"
        private const val KEY_CONNECTION_DESIRED = "connection_desired"
        private const val DEFAULT_PLATFORM = "Android"
    }

    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != Intent.ACTION_BOOT_COMPLETED &&
            intent?.action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            return
        }

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val userId = prefs.getString(KEY_USER_ID, "").orEmpty()
        if (userId.isBlank() || !prefs.getBoolean(KEY_CONNECTION_DESIRED, false)) {
            Log.d(TAG, "boot/replaced event keldi, lekin ulanish kerak emas")
            return
        }

        ChatBackgroundListenerService.start(
            context = context,
            userId = userId,
            displayName = prefs.getString(KEY_DISPLAY_NAME, "").orEmpty(),
            platform = prefs.getString(KEY_PLATFORM, DEFAULT_PLATFORM).orEmpty(),
            lastMessageId = prefs.getString(KEY_LAST_MESSAGE_ID, "").orEmpty(),
            lastMessageCreatedAt = prefs.getLong(KEY_LAST_MESSAGE_CREATED_AT, 0L)
        )
    }
}
