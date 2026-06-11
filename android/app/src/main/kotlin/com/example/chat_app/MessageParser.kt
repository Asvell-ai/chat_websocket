package com.example.chat_app

import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.absoluteValue

/**
 * WebSocket orqali kelgan ma'lumotlarni (JSON array, JSON object yoki oddiy matn) 
 * tahlil qilib (parse), ChatBackgroundListenerService.IncomingMessage modeliga o'tkazib beruvchi helper.
 */
object MessageParser {
    private const val TAG = "MessageParser"

    fun handleSocketText(text: String, onMessageParsed: (ChatBackgroundListenerService.IncomingMessage) -> Unit) {
        val trimmed = text.trim()
        if (trimmed.isBlank()) {
            Log.d(TAG, "⚠️ background xabar bo‘sh, tashlab ketildi")
            return
        }

        val handled = runCatching {
            val parsed = when {
                trimmed.startsWith("[") -> parseJsonArray(JSONArray(trimmed), trimmed, onMessageParsed)
                trimmed.startsWith("{") -> parseJsonObject(JSONObject(trimmed), trimmed, onMessageParsed)
                else -> false
            }
            parsed
        }.getOrElse { error ->
            Log.d(TAG, "⚠️ background JSON parse bo‘lmadi, text xabar sifatida olinadi xato=${error.message}")
            false
        }

        if (!handled) {
            onMessageParsed(
                ChatBackgroundListenerService.IncomingMessage(
                    id = "ws_${trimmed.stableHash()}",
                    senderId = "admin",
                    senderName = "Admin",
                    body = trimmed,
                    type = "text",
                    createdAt = System.currentTimeMillis()
                )
            )
        }
    }

    private fun parseJsonArray(
        array: JSONArray,
        raw: String,
        onMessageParsed: (ChatBackgroundListenerService.IncomingMessage) -> Unit
    ): Boolean {
        var handled = false
        for (index in 0 until array.length()) {
            val value = array.opt(index)
            handled = when (value) {
                is JSONObject -> parseJsonObject(value, raw, onMessageParsed) || handled
                is JSONArray -> parseJsonArray(value, raw, onMessageParsed) || handled
                is String -> {
                    onMessageParsed(
                        ChatBackgroundListenerService.IncomingMessage(
                            id = "ws_${value.stableHash()}",
                            senderId = "admin",
                            senderName = "Admin",
                            body = value,
                            type = "text",
                            createdAt = System.currentTimeMillis()
                        )
                    )
                    true
                }
                else -> handled
            }
        }
        return handled
    }

    private fun parseJsonObject(
        json: JSONObject,
        raw: String,
        onMessageParsed: (ChatBackgroundListenerService.IncomingMessage) -> Unit
    ): Boolean {
        findJsonArray(json, "messages", "chats", "items")?.let { array ->
            return parseJsonArray(array, raw, onMessageParsed)
        }

        findJsonObject(json, "message", "chat")?.let { nested ->
            val message = messageFromJson(nested, raw)
            onMessageParsed(message)
            return true
        }

        val body = findJsonObject(json, "data", "payload", "result", "body")
        if (body != null && body !== json) {
            if (parseJsonObject(body, raw, onMessageParsed)) {
                return true
            }
        }

        val eventName = readString(json, "event", "action", "type", "channel").lowercase()
        if (eventName.contains("message") || eventName.contains("chat") || looksLikeMessage(json)) {
            val message = messageFromJson(json, raw)
            onMessageParsed(message)
            return true
        }

        Log.d(TAG, "⚠️ background payload ichidan message topilmadi keys=${json.keys().asSequence().joinToString(",")}")
        return false
    }

    private fun messageFromJson(json: JSONObject, raw: String): ChatBackgroundListenerService.IncomingMessage {
        val nestedSender = findJsonObject(json, "sender", "from")
        val id = readString(json, "id", "_id", "key", "messageId", "message_id", "uuid")
            .takeIf { it.isNotBlank() }
            ?: "ws_${raw.stableHash()}_${System.currentTimeMillis()}"
        val audioBase64 = readString(json, "audioBase64", "audio_base64", "voiceBase64", "voice_base64")
        val type = readString(json, "type", "messageType")
            .takeIf { it.isNotBlank() }
            ?: if (audioBase64.isBlank()) "text" else "voice"
        val body = readString(json, "text", "body", "message")
            .takeIf { it.isNotBlank() }
            ?: if (type == "voice") "Ovozli xabar" else "Yangi xabar"
        val senderId = readString(json, "senderId", "sender_id", "userId", "user_id")
            .takeIf { it.isNotBlank() }
            ?: nestedSender?.let { readString(it, "id", "_id", "userId", "user_id") }.orEmpty()
            .ifBlank { "admin" }
        val senderName = readString(json, "senderName", "sender_name", "name", "title")
            .takeIf { it.isNotBlank() }
            ?: nestedSender?.let { readString(it, "name", "displayName", "display_name") }.orEmpty()
            .ifBlank { "Admin" }

        return ChatBackgroundListenerService.IncomingMessage(
            id = id,
            senderId = senderId,
            senderName = senderName,
            body = body,
            type = type,
            createdAt = readLong(json, "createdAt", "created_at", "timestamp", "time", "date"),
            audioBase64 = audioBase64,
            audioFileExtension = readString(json, "audioFileExtension", "audio_file_extension")
        )
    }

    private fun looksLikeMessage(json: JSONObject): Boolean {
        return listOf(
            "text",
            "body",
            "message",
            "senderId",
            "sender_id",
            "audioBase64",
            "audio_base64",
            "messageId",
            "message_id"
        ).any { json.has(it) }
    }

    private fun findJsonObject(json: JSONObject, vararg keys: String): JSONObject? {
        for (key in keys) {
            val value = json.opt(key)
            if (value is JSONObject) {
                return value
            }
        }
        return null
    }

    private fun findJsonArray(json: JSONObject, vararg keys: String): JSONArray? {
        for (key in keys) {
            val value = json.opt(key)
            if (value is JSONArray) {
                return value
            }
        }
        return null
    }

    private fun readString(json: JSONObject?, vararg keys: String): String {
        if (json == null) {
            return ""
        }
        for (key in keys) {
            if (!json.has(key) || json.isNull(key)) {
                continue
            }
            val value = json.opt(key)?.toString()?.trim().orEmpty()
            if (value.isNotBlank()) {
                return value
            }
        }
        return ""
    }

    private fun readLong(json: JSONObject, vararg keys: String): Long {
        for (key in keys) {
            if (!json.has(key) || json.isNull(key)) {
                continue
            }
            val value = json.opt(key)
            val parsed = when (value) {
                is Long -> value
                is Int -> value.toLong()
                is Double -> value.toLong()
                is Float -> value.toLong()
                is String -> value.toLongOrNull() ?: 0L
                else -> 0L
            }
            if (parsed > 0L) {
                return if (parsed < 100_000_000_000L) parsed * 1000L else parsed
            }
        }
        return System.currentTimeMillis()
    }

    private fun String.stableHash(): Int {
        var hash = 0
        for (char in this) {
            hash = (hash * 31 + char.code) and 0x7fffffff
        }
        return if (hash == 0) UUID.randomUUID().hashCode() and 0x7fffffff else hash
    }
}
