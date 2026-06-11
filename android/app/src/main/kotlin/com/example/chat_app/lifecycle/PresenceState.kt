package com.example.chat_app.lifecycle

/**
 * Ilova qaysi holatda ekanligini bildiradi.
 */
enum class PresenceState {
  /** Ilova ochiq va ekranda ko'rinmoqda */
  FOREGROUND,

  /** Ilovadan chiqilgan, lekin telefon ochiq */
  BACKGROUND,

  /** Telefon qulflangan yoki ekran o'chiq */
  LOCKED;

  fun storageKey(): String = name.lowercase()

  companion object {
    fun fromKey(key: String?): PresenceState? = when (key) {
      "foreground" -> FOREGROUND
      "background" -> BACKGROUND
      "locked" -> LOCKED
      else -> null
    }
  }
}
