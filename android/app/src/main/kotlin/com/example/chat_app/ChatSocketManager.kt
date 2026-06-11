package com.example.chat_app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import com.example.chat_app.lifecycle.LifecycleStateManager
import okhttp3.WebSocketListener
import okio.ByteString
import org.json.JSONObject
import java.util.concurrent.TimeUnit

/**
 * WebSocket ulanishlarini boshqaruvchi klass (OkHttp WebSocket orqali).
 * Ulanish, uzilish, qayta ulanish va presence yuborish vazifalarini bajaradi.
 */
class ChatSocketManager(
    private val context: Context,
    private val prefsManager: ChatPrefsManager,
    private val wakeLockManager: WakeLockManager,
    private val onMessageReceived: (ChatBackgroundListenerService.IncomingMessage) -> Unit,
    private val onConnectionClosed: () -> Unit
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val client = OkHttpClient.Builder()
        .pingInterval(20, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    private var socket: WebSocket? = null
    private var activeUserId: String? = null
    private var socketUrlIndex = 0
    private var reconnectRunnable: Runnable? = null
    
    var isStoppedByUser = false
    var isConnecting = false
    private var hasRegisteredPresence = false
    var isGracefulDisconnectInProgress = false

    fun startListening() {
        val userId = prefsManager.getUserId()
        if (userId.isBlank()) {
            Log.d(TAG, "⚠️ userId yo‘q, background WebSocket to‘xtadi")
            return
        }

        if (socket != null && activeUserId == userId) {
            Log.d(TAG, "✅ background WebSocket allaqachon ishlayapti")
            return
        }

        stopListening()
        activeUserId = userId
        connectWebSocket()
    }

    fun isSocketConnected(): Boolean = socket != null

    fun sendSocketPayload(payload: String): Boolean {
        val webSocket = socket ?: return false
        return runCatching { webSocket.send(payload) }.getOrDefault(false)
    }

    fun connectWebSocket() {
        if (isStoppedByUser || socket != null || isConnecting) {
            return
        }

        if (!LifecycleStateManager.shouldKeepSocket(connectionDesired = true)) {
            Log.d(TAG, "⏸️ lifecycle sababli socket ulanmadi holat=${LifecycleStateManager.currentState.name}")
            return
        }

        isConnecting = true
        hasRegisteredPresence = false
        val url = WEB_SOCKET_URLS[socketUrlIndex.coerceIn(WEB_SOCKET_URLS.indices)]
        Log.d(TAG, "🟡 background WebSocket ulanmoqda url=$url")
        val request = Request.Builder().url(url).build()
        socket = client.newWebSocket(request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                isConnecting = false
                reconnectRunnable?.let { mainHandler.removeCallbacks(it) }
                reconnectRunnable = null
                wakeLockManager.renewWakeLock()
                Log.d(TAG, "✅ background WebSocket ulandi url=$url code=${response.code}")
                webSocket.send(
                    JSONObject()
                        .put("event", "subscribe")
                        .put("action", "subscribe")
                        .put("room", ROOM_ID)
                        .toString()
                )
                registerPresence(webSocket, isOnline = true)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                Log.d(TAG, "⬅️ BACKGROUND SERVERDAN XABAR KELDI text=$text")
                handleSocketText(text)
            }

            override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                val text = runCatching { bytes.utf8() }.getOrDefault("")
                Log.d(TAG, "⬅️ BACKGROUND SERVERDAN BYTES KELDI text=$text")
                if (text.isNotBlank()) {
                    handleSocketText(text)
                }
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                Log.d(TAG, "🔴 background WebSocket yopildi url=$url code=$code reason=$reason")
                isConnecting = false
                hasRegisteredPresence = false
                socket = null
                onConnectionClosed()
                scheduleReconnectIfNeeded()
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                Log.d(TAG, "❌ background WebSocket xato url=$url xato=${t.message} code=${response?.code}")
                isConnecting = false
                hasRegisteredPresence = false
                socket = null
                onConnectionClosed()
                scheduleReconnectIfNeeded()
            }
        })
    }

    private fun handleSocketText(text: String) {
        MessageParser.handleSocketText(text) { message ->
            onMessageReceived(message)
        }
    }

    fun registerPresence(webSocket: WebSocket, isOnline: Boolean) {
        if (isOnline && hasRegisteredPresence) {
            Log.d(TAG, "ℹ️ presence allaqachon yuborilgan, qayta yuborilmaydi")
            return
        }

        val userId = prefsManager.getUserId()
        if (userId.isBlank()) {
            Log.d(TAG, "⚠️ presence yuborilmadi: userId yo‘q")
            return
        }

        val displayName = prefsManager.getDisplayName()
        val platform = prefsManager.getPlatform()
        val now = System.currentTimeMillis()
        val userData = JSONObject()
            .put("id", userId)
            .put("name", displayName)
            .put("platform", platform)
            .put("isOnline", isOnline)
            .put("lastSeen", now)
            .put("updatedAt", now)

        runCatching {
            webSocket.send(
                JSONObject()
                    .put("event", "presence.update")
                    .put("action", "presence_update")
                    .put("room", ROOM_ID)
                    .put("data", userData)
                    .toString()
            )
            if (isOnline) {
                hasRegisteredPresence = true
            } else {
                hasRegisteredPresence = false
            }
            Log.d(TAG, "🟢 background presence yuborildi userId=$userId online=$isOnline")
        }.onFailure { error ->
            Log.d(TAG, "❌ background presence yuborilmadi xato=${error.message}")
        }
    }

    fun sendOfflinePresence() {
        val webSocket = socket ?: return
        hasRegisteredPresence = false
        val userId = prefsManager.getUserId()
        if (userId.isBlank()) {
            return
        }

        val displayName = prefsManager.getDisplayName()
        val platform = prefsManager.getPlatform()
        val now = System.currentTimeMillis()
        val userData = JSONObject()
            .put("id", userId)
            .put("name", displayName)
            .put("platform", platform)
            .put("isOnline", false)
            .put("lastSeen", now)
            .put("updatedAt", now)

        runCatching {
            webSocket.send(
                JSONObject()
                    .put("event", "presence.update")
                    .put("action", "presence_update")
                    .put("room", ROOM_ID)
                    .put("data", userData)
                    .toString()
            )
            Log.d(TAG, "🔴 background offline presence yuborildi userId=$userId")
        }.onFailure { error ->
            Log.d(TAG, "❌ background offline presence yuborilmadi xato=${error.message}")
        }
    }

    fun sendConfigureDisconnect() {
        val webSocket = socket ?: return
        val userId = prefsManager.getUserId()
        if (userId.isBlank()) {
            return
        }

        val displayName = prefsManager.getDisplayName()
        val platform = prefsManager.getPlatform()
        val userData = JSONObject()
            .put("id", userId)
            .put("name", displayName)
            .put("platform", platform)

        runCatching {
            webSocket.send(
                JSONObject()
                    .put("event", "configure_disconnect")
                    .put("action", "configure_disconnect")
                    .put("room", ROOM_ID)
                    .put("data", userData)
                    .toString()
            )
            Log.d(TAG, "🔌 configure_disconnect yuborildi userId=$userId")
        }.onFailure { error ->
            Log.d(TAG, "❌ configure_disconnect yuborilmadi xato=${error.message}")
        }
    }

    fun stopListening(sendOffline: Boolean = false) {
        reconnectRunnable?.let { mainHandler.removeCallbacks(it) }
        reconnectRunnable = null
        if (sendOffline) {
            sendOfflinePresence()
        }
        isConnecting = false
        hasRegisteredPresence = false
        socket?.close(1000, "service stopped")
        socket = null
        activeUserId = null
    }

    fun scheduleReconnectIfNeeded() {
        if (isStoppedByUser || !prefsManager.isConnectionDesired() || reconnectRunnable != null) {
            return
        }

        if (!LifecycleStateManager.shouldKeepSocket(connectionDesired = true)) {
            Log.d(TAG, "⏸️ lifecycle sababli qayta ulanish kechiktirildi holat=${LifecycleStateManager.currentState.name}")
            return
        }

        val delayMillis = 5_000L
        Log.d(TAG, "⏱️ background WebSocket $delayMillis ms dan keyin qayta ulanadi")
        reconnectRunnable = Runnable {
            reconnectRunnable = null
            if (!isStoppedByUser && socket == null && prefsManager.isConnectionDesired()) {
                connectWebSocket()
            }
        }
        mainHandler.postDelayed(reconnectRunnable!!, delayMillis)
    }

    fun onDestroy() {
        reconnectRunnable?.let { mainHandler.removeCallbacks(it) }
        reconnectRunnable = null
    }
}
