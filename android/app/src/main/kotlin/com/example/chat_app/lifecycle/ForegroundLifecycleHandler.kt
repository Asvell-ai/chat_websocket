package com.example.chat_app.lifecycle

import android.util.Log
import com.example.chat_app.TAG

/**
 * FOREGROUND holati uchun WebSocket va notification qoidalari.
 *
 * Ilova ekranda ochiq bo'lganda ishlaydi.
 */
object ForegroundLifecycleHandler {
  fun shouldKeepSocket(config: LifecycleBehaviorConfig): Boolean {
    return config.socketInForeground
  }

  fun shouldShowNotification(config: LifecycleBehaviorConfig): Boolean {
    return config.notifyInForeground
  }

  fun onEnter(
    config: LifecycleBehaviorConfig,
    controller: LifecycleSocketController,
    connectionDesired: Boolean,
  ) {
    Log.d(TAG, "[ForegroundHandler] ilova foregroundga kirdi")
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

    disconnectIfNeeded(controller, "foreground socket o'chirilgan")
  }

  private fun connectIfNeeded(controller: LifecycleSocketController) {
    if (!controller.isSocketConnected()) {
      Log.d(TAG, "[ForegroundHandler] socket ulanmoqda")
      controller.connectSocket()
    }
  }

  private fun disconnectIfNeeded(controller: LifecycleSocketController, reason: String) {
    if (controller.isSocketConnected()) {
      Log.d(TAG, "[ForegroundHandler] socket uzilmoqda sabab=$reason")
      controller.disconnectSocket(sendOffline = true)
    }
  }
}
