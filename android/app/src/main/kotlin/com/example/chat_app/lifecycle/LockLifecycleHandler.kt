package com.example.chat_app.lifecycle

import android.content.Context
import android.util.Log
import com.example.chat_app.TAG

/**
 * LOCK holati uchun WebSocket va notification qoidalari.
 *
 * Telefon qulflanganda socket uziladi.
 * Unlock bo'lganda foreground yoki background handler ishga tushadi.
 */
object LockLifecycleHandler {
  fun shouldKeepSocket(config: LifecycleBehaviorConfig): Boolean {
    return config.socketWhenLocked
  }

  fun shouldShowNotification(config: LifecycleBehaviorConfig): Boolean {
    return config.notifyWhenLocked
  }

  fun onDeviceLocked(
    config: LifecycleBehaviorConfig,
    controller: LifecycleSocketController,
    connectionDesired: Boolean,
  ) {
    Log.d(TAG, "[LockHandler] telefon qulflandi / ekran o'chdi")
    applySocketPolicy(config, controller, connectionDesired)
  }

  fun onDeviceUnlocked(
    context: Context,
    config: LifecycleBehaviorConfig,
    controller: LifecycleSocketController,
    connectionDesired: Boolean,
    isAppInForeground: Boolean,
  ): PresenceState {
    Log.d(TAG, "[LockHandler] telefon ochildi (unlock)")

    val nextState = resolveUnlockedState(context, isAppInForeground)
    when (nextState) {
      PresenceState.FOREGROUND -> ForegroundLifecycleHandler.onEnter(
        config,
        controller,
        connectionDesired,
      )
      PresenceState.BACKGROUND -> BackgroundLifecycleHandler.onEnter(
        config,
        controller,
        connectionDesired,
      )
      PresenceState.LOCKED -> applySocketPolicy(config, controller, connectionDesired)
    }
    return nextState
  }

  fun resolveUnlockedState(context: Context, isAppInForeground: Boolean): PresenceState {
    if (DeviceLockDetector.isDeviceLocked(context)) {
      return PresenceState.LOCKED
    }
    return if (isAppInForeground) {
      PresenceState.FOREGROUND
    } else {
      PresenceState.BACKGROUND
    }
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

    disconnectIfNeeded(controller, "lock holatida socket uziladi")
  }

  private fun connectIfNeeded(controller: LifecycleSocketController) {
    if (!controller.isSocketConnected()) {
      Log.d(TAG, "[LockHandler] socket ulanmoqda")
      controller.connectSocket()
    }
  }

  private fun disconnectIfNeeded(controller: LifecycleSocketController, reason: String) {
    if (controller.isSocketConnected()) {
      Log.d(TAG, "[LockHandler] socket uzilmoqda sabab=$reason")
      controller.disconnectSocket(sendOffline = true)
    }
  }
}
