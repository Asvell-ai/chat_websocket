package com.example.chat_app

import android.content.Context
import android.os.PowerManager
import android.util.Log

/**
 * Ushbu klass dasturning lock (ekran o'chgan/bloklangan) holatida ham 
 * to'g'ri ishlashi uchun WakeLock ni boshqaradi. Protsessor uxlab qolmasligini ta'minlaydi.
 */
class WakeLockManager(private val context: Context) {
    private var wakeLock: PowerManager.WakeLock? = null
    private val tag = "WakeLockManager"

    fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) {
            return
        }
        val powerManager = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "chat_app:background_websocket"
        ).apply {
            setReferenceCounted(false)
            acquire(86400000L) 
        }
        Log.d(tag, "WakeLock acquired: CPU lock olingan, telefon qulflangan holatda ham ishlaydi")
    }

    fun renewWakeLock() {
        acquireWakeLock()
    }

    fun releaseWakeLock() {
        wakeLock?.let { lock ->
            if (lock.isHeld) {
                lock.release()
            }
        }
        wakeLock = null
        Log.d(tag, "WakeLock released: CPU lock bo'shatildi")
    }
}
