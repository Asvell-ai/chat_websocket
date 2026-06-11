package com.example.chat_app.lifecycle

import android.content.Context
import android.util.Log
import com.example.chat_app.KEY_CONNECTION_DESIRED
import com.example.chat_app.PREFS_NAME
import com.example.chat_app.TAG

/**
 * Barcha lifecycle handlerlarni bir joyda boshqaradi.
 * Asosiy logika alohida fayllarda:
 * - ForegroundLifecycleHandler.kt
 * - BackgroundLifecycleHandler.kt
 * - LockLifecycleHandler.kt
 */
object LifecycleStateManager {
  @Volatile
  var currentState: PresenceState = PresenceState.FOREGROUND
    private set

  @Volatile
  var isAppInForeground: Boolean = true
    set(value) {
      field = value
      val context = appContext ?: return
      if (!DeviceLockDetector.isDeviceLocked(context)) {
        currentState = if (value) PresenceState.FOREGROUND else PresenceState.BACKGROUND
      }
    }

  @Volatile
  private var behaviorConfig: LifecycleBehaviorConfig = LifecycleBehaviorConfig()

  private var appContext: Context? = null
  private var socketController: LifecycleSocketController? = null
  private var onPresenceChanged: ((PresenceState) -> Unit)? = null

  fun initialize(
    context: Context,
    controller: LifecycleSocketController,
    onPresenceChanged: (PresenceState) -> Unit,
  ) {
    appContext = context.applicationContext
    socketController = controller
    this.onPresenceChanged = onPresenceChanged
    refreshDeviceState(notifyFlutter = false)
  }

  fun updateBehaviorConfig(config: LifecycleBehaviorConfig) {
    behaviorConfig = config
    applySocketPolicy()
  }

  fun updateBehaviorConfigFromJson(raw: Map<*, *>) {
    updateBehaviorConfig(LifecycleBehaviorConfig.fromJson(raw))
  }

  fun setPresenceStateFromFlutter(stateKey: String, connectionDesired: Boolean) {
    val state = PresenceState.fromKey(stateKey) ?: return
    currentState = state
    if (connectionDesired) {
      applySocketPolicy(connectionDesired = true)
    }
  }

  fun onScreenOff() {
    currentState = PresenceState.LOCKED
    notifyPresenceChanged()
    val controller = socketController ?: return
    LockLifecycleHandler.onDeviceLocked(
      behaviorConfig,
      controller,
      isConnectionDesired(),
    )
  }

  fun onScreenOnOrUnlocked() {
    val context = appContext ?: return
    val controller = socketController ?: return
    val connectionDesired = isConnectionDesired()

    currentState = LockLifecycleHandler.onDeviceUnlocked(
      context = context,
      config = behaviorConfig,
      controller = controller,
      connectionDesired = connectionDesired,
      isAppInForeground = isAppInForeground,
    )
    notifyPresenceChanged()
  }

  fun refreshDeviceState(notifyFlutter: Boolean = true) {
    val context = appContext ?: return
    currentState = when {
      DeviceLockDetector.isDeviceLocked(context) -> PresenceState.LOCKED
      isAppInForeground -> PresenceState.FOREGROUND
      else -> PresenceState.BACKGROUND
    }

    if (notifyFlutter) {
      notifyPresenceChanged()
    }
    applySocketPolicy()
  }

  fun shouldShowNotification(): Boolean {
    return when (currentState) {
      PresenceState.FOREGROUND -> ForegroundLifecycleHandler.shouldShowNotification(behaviorConfig)
      PresenceState.BACKGROUND -> BackgroundLifecycleHandler.shouldShowNotification(behaviorConfig)
      PresenceState.LOCKED -> LockLifecycleHandler.shouldShowNotification(behaviorConfig)
    }
  }

  fun shouldKeepSocket(connectionDesired: Boolean): Boolean {
    if (!connectionDesired) {
      return false
    }

    return when (currentState) {
      PresenceState.FOREGROUND -> ForegroundLifecycleHandler.shouldKeepSocket(behaviorConfig)
      PresenceState.BACKGROUND -> BackgroundLifecycleHandler.shouldKeepSocket(behaviorConfig)
      PresenceState.LOCKED -> LockLifecycleHandler.shouldKeepSocket(behaviorConfig)
    }
  }

  fun applySocketPolicy(connectionDesired: Boolean? = null) {
    val controller = socketController ?: return
    val desired = connectionDesired ?: isConnectionDesired()

    when (currentState) {
      PresenceState.FOREGROUND -> ForegroundLifecycleHandler.applySocketPolicy(
        behaviorConfig,
        controller,
        desired,
      )
      PresenceState.BACKGROUND -> BackgroundLifecycleHandler.applySocketPolicy(
        behaviorConfig,
        controller,
        desired,
      )
      PresenceState.LOCKED -> LockLifecycleHandler.applySocketPolicy(
        behaviorConfig,
        controller,
        desired,
      )
    }

    // Socket uzilganda "Running in background" pinned notification ham o'chadi.
    com.example.chat_app.ChatBackgroundListenerService.instance
      ?.syncForegroundNotification(desired)
  }

  private fun isConnectionDesired(): Boolean {
    val context = appContext ?: return false
    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    return prefs.getBoolean(KEY_CONNECTION_DESIRED, false)
  }

  private fun notifyPresenceChanged() {
    Log.d(TAG, "presence o'zgardi: ${currentState.name}")
    onPresenceChanged?.invoke(currentState)
  }
}
