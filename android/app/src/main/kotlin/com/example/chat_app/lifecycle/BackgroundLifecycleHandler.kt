package com.example.chat_app.lifecycle

import android.util.Log
import com.example.chat_app.TAG

/**
 * BACKGROUND holati uchun WebSocket va notification qoidalari.
 *
 * Foydalanuvchi ilovadan chiqsa ham native service ishda qoladi.
 */
object BackgroundLifecycleHandler {
  fun shouldKeepSocket(config: LifecycleBehaviorConfig): Boolean {
    return config.socketInBackground
  }

  fun shouldShowNotification(config: LifecycleBehaviorConfig): Boolean {
    return config.notifyInBackground
  }

  fun onEnter(
    config: LifecycleBehaviorConfig,
    controller: LifecycleSocketController,
    connectionDesired: Boolean,
  ) {
    Log.d(TAG, "[BackgroundHandler] ilova backgroundga o'tdi")
    applySocketPolicy(config, controller, connectionDesired)
  }

  fun applySocketPolicy(
    config: LifecycleBehaviorConfig,
    controller: LifecycleSocketController,
    connectionDesired: Boolean,
  ) {
    if (!connectionDesired) {
      disconnectIfNeeded(controller, "connectionDesired=false")
      return
    }

    if (shouldKeepSocket(config)) {
      connectIfNeeded(controller)
      return
    }

    disconnectIfNeeded(controller, "background socket o'chirilgan")
  }

  private fun connectIfNeeded(controller: LifecycleSocketController) {
    if (!controller.isSocketConnected()) {
      Log.d(TAG, "[BackgroundHandler] socket ulanmoqda")
      controller.connectSocket()
    }
  }

  private fun disconnectIfNeeded(controller: LifecycleSocketController, reason: String) {
    if (controller.isSocketConnected()) {
      Log.d(TAG, "[BackgroundHandler] socket uzilmoqda sabab=$reason")
      controller.disconnectSocket(sendOffline = true)
      // "Running in background" notification LifecycleStateManager.applySocketPolicy
      // oxirida syncForegroundNotification() orqali avtomatik o'chiriladi.
    }
  }
}
