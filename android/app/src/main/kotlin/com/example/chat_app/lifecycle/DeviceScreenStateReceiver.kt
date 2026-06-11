package com.example.chat_app.lifecycle

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.example.chat_app.TAG

/**
 * Ekran o'chishi (lock) va ochilishi (unlock) hodisalarini tinglaydi.
 *
 * Lock logikasi: LockLifecycleHandler.kt
 */
class DeviceScreenStateReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent?) {
    when (intent?.action) {
      Intent.ACTION_SCREEN_OFF -> {
        Log.d(TAG, "ACTION_SCREEN_OFF -> LockLifecycleHandler")
        LifecycleStateManager.onScreenOff()
      }
      Intent.ACTION_SCREEN_ON, Intent.ACTION_USER_PRESENT -> {
        Log.d(TAG, "ACTION_SCREEN_ON / USER_PRESENT -> LockLifecycleHandler unlock")
        LifecycleStateManager.onScreenOnOrUnlocked()
      }
    }
  }
}
