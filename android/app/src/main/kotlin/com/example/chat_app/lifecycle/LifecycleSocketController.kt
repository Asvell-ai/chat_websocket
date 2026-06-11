package com.example.chat_app.lifecycle

/**
 * WebSocket ulanishini lifecycle handlerlar boshqaradi.
 */
interface LifecycleSocketController {
  fun connectSocket()
  fun disconnectSocket(sendOffline: Boolean = true)
  fun isSocketConnected(): Boolean
}
