package com.example.chat_app

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.PowerManager
import android.util.Base64
import android.util.Log
import java.io.File

/**
 * Kelgan ovozli xabarlarni (base64 formatda) vaqtinchalik kesh fayliga yozib,
 * MediaPlayer orqali ijro etish va tugagandan so'ng xotirani bo'shatish vazifasini bajaradi.
 */
class VoicePlayerManager(private val context: Context) {
    private var activeVoicePlayer: MediaPlayer? = null
    private var activeVoiceFile: File? = null
    private val tag = "VoicePlayerManager"

    fun playIncomingVoiceMessage(
        messageId: String,
        audioBase64: String,
        audioFileExtension: String
    ) {
        releaseVoicePlayer()

        val decodedAudio = runCatching {
            Base64.decode(audioBase64, Base64.DEFAULT)
        }.getOrNull() ?: return

        val extension = inferAudioExtension(decodedAudio, audioFileExtension)

        val tempFile = runCatching {
            File(context.cacheDir, "voice_$messageId.$extension").apply {
                writeBytes(decodedAudio)
            }
        }.getOrNull() ?: return

        val player = MediaPlayer()
        activeVoicePlayer = player
        activeVoiceFile = tempFile

        runCatching {
            player.setWakeMode(context.applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                player.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
            }
            player.setDataSource(tempFile.absolutePath)
            player.setOnPreparedListener { preparedPlayer ->
                preparedPlayer.start()
            }
            player.setOnCompletionListener {
                releaseVoicePlayer()
            }
            player.setOnErrorListener { _, _, _ ->
                releaseVoicePlayer()
                true
            }
            player.prepareAsync()
        }.onFailure { error ->
            Log.e(tag, "MediaPlayer start error: ${error.message}")
            releaseVoicePlayer()
        }
    }

    fun releaseVoicePlayer() {
        val player = activeVoicePlayer ?: return
        runCatching {
            if (player.isPlaying) {
                player.stop()
            }
        }
        runCatching {
            player.release()
        }
        activeVoicePlayer = null
        activeVoiceFile?.let { file ->
            runCatching {
                if (file.exists()) {
                    file.delete()
                }
            }
        }
        activeVoiceFile = null
    }

    private fun sanitizeAudioExtension(extension: String): String {
        return when (extension.lowercase()) {
            "wav" -> "wav"
            "m4a" -> "m4a"
            else -> "m4a"
        }
    }

    private fun inferAudioExtension(bytes: ByteArray, fallbackExtension: String): String {
        return when {
            hasWavHeader(bytes) -> "wav"
            hasM4aHeader(bytes) -> "m4a"
            else -> sanitizeAudioExtension(fallbackExtension)
        }
    }

    private fun hasWavHeader(bytes: ByteArray): Boolean {
        return bytes.size >= 12 &&
            bytes[0] == 0x52.toByte() &&
            bytes[1] == 0x49.toByte() &&
            bytes[2] == 0x46.toByte() &&
            bytes[3] == 0x46.toByte() &&
            bytes[8] == 0x57.toByte() &&
            bytes[9] == 0x41.toByte() &&
            bytes[10] == 0x56.toByte() &&
            bytes[11] == 0x45.toByte()
    }

    private fun hasM4aHeader(bytes: ByteArray): Boolean {
        return bytes.size >= 12 &&
            bytes[4] == 0x66.toByte() &&
            bytes[5] == 0x74.toByte() &&
            bytes[6] == 0x79.toByte() &&
            bytes[7] == 0x70.toByte()
    }
}
