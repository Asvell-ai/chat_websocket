package com.example.chat_app.lifecycle

import android.app.KeyguardManager
import android.content.Context
import android.os.Build
import android.os.PowerManager

/**
 * Telefon qulflanganmi yoki ekran o'chiqmi — shuni aniqlaydi.
 */
object DeviceLockDetector {
  fun isDeviceLocked(context: Context): Boolean {
    val powerManager = context.getSystemService(Context.POWER_SERVICE) as PowerManager
    val keyguardManager = context.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager

    val isScreenOff = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
      !powerManager.isInteractive
    } else {
      @Suppress("DEPRECATION")
      !powerManager.isScreenOn
    }

    return isScreenOff || keyguardManager.isKeyguardLocked
  }
}
