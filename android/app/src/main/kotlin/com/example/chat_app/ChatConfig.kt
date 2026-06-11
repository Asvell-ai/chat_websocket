package com.example.chat_app

// --- WebSocket Configurations ---
// Base URL va token alohida qilib olindi va global holatda chiqarildi.
const val WS_BASE_URL = "wss://lidertaxi.uz/connect"
const val WS_TOKEN = "2:IBcrqHAXjOaJ-G8rtMZQkq8iMnvo0xEr"
const val PRIMARY_WEB_SOCKET_URL = "$WS_BASE_URL?token=$WS_TOKEN"
val WEB_SOCKET_URLS = listOf(PRIMARY_WEB_SOCKET_URL)
const val ROOM_ID = "main"

// --- Intent Actions and Extras ---
const val ACTION_STOP = "com.example.chat_app.STOP_CHAT_BACKGROUND_LISTENER"
const val EXTRA_USER_ID = "userId"
const val EXTRA_DISPLAY_NAME = "displayName"
const val EXTRA_PLATFORM = "platform"
const val EXTRA_LAST_MESSAGE_ID = "lastMessageId"
const val EXTRA_LAST_MESSAGE_CREATED_AT = "lastMessageCreatedAt"

// --- SharedPreferences Keys ---
const val PREFS_NAME = "chat_background_listener"
const val KEY_USER_ID = "user_id"
const val KEY_DISPLAY_NAME = "display_name"
const val KEY_PLATFORM = "platform"
const val KEY_CONNECTION_DESIRED = "connection_desired"
const val DEFAULT_PLATFORM = "Android"
const val KEY_LAST_MESSAGE_ID = "last_message_id"
const val KEY_LAST_MESSAGE_CREATED_AT = "last_message_created_at"
const val KEY_UNREAD_COUNT = "unread_count"
const val KEY_PENDING_MESSAGES = "pending_messages"
const val KEY_CUSTOM_NOTIFICATION_SOUND = "custom_notification_sound_path_v1"
const val KEY_LIFECYCLE_CONFIG = "lifecycle_behavior_config_v1"

// --- Notification IDs and Channel Names ---
const val CHAT_CHANNEL_ID = "chat_messages_v3"
const val CHAT_CUSTOM_SOUND_CHANNEL_PREFIX = "chat_messages_custom_"
const val BACKGROUND_CHANNEL_ID = "chat_background_listener"
const val FOREGROUND_NOTIFICATION_ID = 4021

// --- Log tag ---
const val TAG = "ChatBgWebSocket"
