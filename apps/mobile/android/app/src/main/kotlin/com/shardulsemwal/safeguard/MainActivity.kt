package com.shardulsemwal.safeguard

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.FlutterInjector
import io.flutter.plugin.common.MethodChannel
import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

class MainActivity : FlutterActivity() {
    private var player: MediaPlayer? = null
    private var foreground = false
    private val vibrator: Vibrator by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safeguard/synthetic_queue")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "flushKeyStore" -> {
                        // This barrier is tied to flutter_secure_storage 11.2.0's
                        // dedicated namespace. commit waits for earlier apply writes.
                        val namespace = "safeguard_synthetic_queue"
                        val names = listOf(namespace, "FlutterSecureKeyStorage:$namespace",
                            "FlutterSecureStorageConfiguration:$namespace")
                        val committed = names.all { name ->
                            getSharedPreferences(name, Context.MODE_PRIVATE).edit().commit()
                        }
                        if (committed) result.success(null)
                        else result.error("STORAGE_UNAVAILABLE", "Secure key persistence failed", null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safeguard/verification_feedback")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> { startFeedback(); result.success(null) }
                    "stop" -> { stopFeedback(); result.success(null) }
                    else -> result.notImplemented()
                }
            }
    }

    private fun startFeedback() {
        stopFeedback()
        if (!foreground) return
        try {
            val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/verification_alert.wav")
            assets.openFd(key).use { descriptor ->
                val audio = MediaPlayer()
                player = audio
                audio.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                audio.setDataSource(descriptor.fileDescriptor, descriptor.startOffset, descriptor.length)
                audio.isLooping = true
                audio.prepare()
                audio.start()
            }
        } catch (_: Exception) { player?.release(); player = null }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 300, 300), 0))
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(longArrayOf(0, 300, 300), 0)
            }
        } catch (_: Exception) { /* Feedback is best effort. */ }
    }

    private fun stopFeedback() {
        player?.release()
        player = null
        try { vibrator.cancel() } catch (_: Exception) { }
    }

    override fun onPause() {
        foreground = false
        stopFeedback()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        foreground = true
    }
}
