package com.example.chat_app.lifecycle

import org.json.JSONObject

/**
 * Har bir holat uchun WebSocket va notification qoidalari.
 */
data class LifecycleBehaviorConfig(
  val socketInForeground: Boolean = true,
  val socketInBackground: Boolean = true,
  val socketWhenLocked: Boolean = false,
  val notifyInForeground: Boolean = true,
  val notifyInBackground: Boolean = true,
  val notifyWhenLocked: Boolean = false,
) {
  fun socketEnabledFor(state: PresenceState): Boolean = when (state) {
    PresenceState.FOREGROUND -> socketInForeground
    PresenceState.BACKGROUND -> socketInBackground
    PresenceState.LOCKED -> socketWhenLocked
  }

  fun notificationEnabledFor(state: PresenceState): Boolean = when (state) {
    PresenceState.FOREGROUND -> notifyInForeground
    PresenceState.BACKGROUND -> notifyInBackground
    PresenceState.LOCKED -> notifyWhenLocked
  }

  fun toJson(): JSONObject {
    return JSONObject()
      .put("socketInForeground", socketInForeground)
      .put("socketInBackground", socketInBackground)
      .put("socketWhenLocked", socketWhenLocked)
      .put("notifyInForeground", notifyInForeground)
      .put("notifyInBackground", notifyInBackground)
      .put("notifyWhenLocked", notifyWhenLocked)
  }

  companion object {
    fun fromJson(raw: Map<*, *>): LifecycleBehaviorConfig {
      return LifecycleBehaviorConfig(
        socketInForeground = raw["socketInForeground"] as? Boolean ?: true,
        socketInBackground = raw["socketInBackground"] as? Boolean ?: true,
        socketWhenLocked = raw["socketWhenLocked"] as? Boolean ?: false,
        notifyInForeground = raw["notifyInForeground"] as? Boolean ?: true,
        notifyInBackground = raw["notifyInBackground"] as? Boolean ?: true,
        notifyWhenLocked = raw["notifyWhenLocked"] as? Boolean ?: false,
      )
    }

    fun fromJsonObject(json: JSONObject): LifecycleBehaviorConfig {
      return LifecycleBehaviorConfig(
        socketInForeground = json.optBoolean("socketInForeground", true),
        socketInBackground = json.optBoolean("socketInBackground", true),
        socketWhenLocked = json.optBoolean("socketWhenLocked", false),
        notifyInForeground = json.optBoolean("notifyInForeground", true),
        notifyInBackground = json.optBoolean("notifyInBackground", true),
        notifyWhenLocked = json.optBoolean("notifyWhenLocked", false),
      )
    }
  }
}
