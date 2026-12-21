package ru.myfamily.app

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.Ringtone
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.WindowManager
import java.io.File

/**
 * Рингтон, вибрация, гудки и полноэкранное уведомление о входящем звонке.
 * Без сторонних плагинов: только системные API Android. Все методы вызываются из главного потока.
 */
class CallAlertManager(private val activity: Activity) {
    companion object {
        const val CHANNEL_ID = "mf_incoming_calls"
        const val INCOMING_CALL_NOTIF_ID = 4201
        const val EXTRA_CALL_ACTION = "call_action"
        private const val TONE_PERIOD_MS = 3500L
        private const val TONE_LENGTH_MS = 1000
        private const val PREVIEW_MAX_MS = 8000L
    }

    private val ctx: Context get() = activity.applicationContext
    private val handler = Handler(Looper.getMainLooper())

    private var player: MediaPlayer? = null
    private var ringtone: Ringtone? = null
    private var tone: ToneGenerator? = null
    private var toneRunnable: Runnable? = null
    private var previewStop: Runnable? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var vibrating = false

    private val ringAttrs: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    // ---------- входящий звонок ----------

    fun startIncomingRing(callerName: String, ringtoneUri: String?, isVideo: Boolean = false) {
        stopAll()
        wakeScreen()
        playRingtone(ringtoneUri)
        startVibration()
        showIncomingNotification(callerName, isVideo)
    }

    /** Пробное прослушивание мелодии в настройках (без вибрации и уведомления). */
    fun previewRingtone(ringtoneUri: String?) {
        stopSound()
        playRingtone(ringtoneUri)
        val stop = Runnable { stopSound() }
        previewStop = stop
        handler.postDelayed(stop, PREVIEW_MAX_MS)
    }

    fun stopPreview() = stopSound()

    private fun resolveUri(raw: String?): Uri? {
        if (raw.isNullOrBlank()) return null
        return when {
            raw.startsWith("content://") || raw.startsWith("file://") ||
                raw.startsWith("android.resource://") -> Uri.parse(raw)
            else -> Uri.fromFile(File(raw))
        }
    }

    private fun playRingtone(ringtoneUri: String?) {
        val custom = resolveUri(ringtoneUri)
        if (custom != null && playWithMediaPlayer(custom)) return
        // Своя мелодия не открылась или не выбрана: системная мелодия телефона.
        val system = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        if (system != null && playWithMediaPlayer(system)) return
        playWithRingtone(custom ?: system)
    }

    private fun playWithMediaPlayer(uri: Uri): Boolean {
        var mp: MediaPlayer? = null
        return try {
            mp = MediaPlayer()
            mp.setAudioAttributes(ringAttrs)
            mp.setDataSource(ctx, uri)
            mp.isLooping = true
            mp.prepare()
            mp.start()
            player = mp
            true
        } catch (e: Exception) {
            try { mp?.release() } catch (_: Exception) {}
            false
        }
    }

    private fun playWithRingtone(uri: Uri?) {
        try {
            val target = uri ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            val r = RingtoneManager.getRingtone(ctx, target) ?: return
            r.audioAttributes = ringAttrs
            if (Build.VERSION.SDK_INT >= 28) r.isLooping = true
            r.play()
            ringtone = r
        } catch (_: Exception) {
        }
    }

    private fun vibrator(): Vibrator? = try {
        if (Build.VERSION.SDK_INT >= 31) {
            (ctx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            ctx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    } catch (_: Exception) {
        null
    }

    private fun startVibration() {
        val v = vibrator() ?: return
        try {
            if (!v.hasVibrator()) return
            val pattern = longArrayOf(0, 800, 1000)
            if (Build.VERSION.SDK_INT >= 26) {
                val effect = VibrationEffect.createWaveform(pattern, 0)
                when {
                    Build.VERSION.SDK_INT >= 33 ->
                        v.vibrate(
                            effect,
                            VibrationAttributes.createForUsage(VibrationAttributes.USAGE_RINGTONE)
                        )
                    else -> {
                        @Suppress("DEPRECATION")
                        v.vibrate(effect, ringAttrs)
                    }
                }
            } else {
                @Suppress("DEPRECATION")
                v.vibrate(pattern, 0)
            }
            vibrating = true
        } catch (_: Exception) {
            try {
                if (Build.VERSION.SDK_INT >= 26) {
                    v.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 800, 1000), 0))
                    vibrating = true
                }
            } catch (_: Exception) {
            }
        }
    }

    // ---------- исходящий звонок: гудки ----------

    fun startOutgoingTone() {
        stopAll()
        try {
            tone = ToneGenerator(AudioManager.STREAM_VOICE_CALL, 70)
        } catch (_: Exception) {
            tone = null
            return
        }
        val r = object : Runnable {
            override fun run() {
                val t = tone ?: return
                try {
                    t.startTone(ToneGenerator.TONE_SUP_RINGTONE, TONE_LENGTH_MS)
                } catch (_: Exception) {
                    try { t.startTone(ToneGenerator.TONE_SUP_DIAL, TONE_LENGTH_MS) } catch (_: Exception) {}
                }
                handler.postDelayed(this, TONE_PERIOD_MS)
            }
        }
        toneRunnable = r
        handler.post(r)
    }

    // ---------- остановка ----------

    private fun stopSound() {
        previewStop?.let { handler.removeCallbacks(it) }
        previewStop = null
        player?.let {
            try { it.stop() } catch (_: Exception) {}
            try { it.release() } catch (_: Exception) {}
        }
        player = null
        ringtone?.let { try { it.stop() } catch (_: Exception) {} }
        ringtone = null
    }

    fun stopAll() {
        stopSound()
        toneRunnable?.let { handler.removeCallbacks(it) }
        toneRunnable = null
        tone?.let {
            try { it.stopTone() } catch (_: Exception) {}
            try { it.release() } catch (_: Exception) {}
        }
        tone = null
        if (vibrating) {
            try { vibrator()?.cancel() } catch (_: Exception) {}
            vibrating = false
        }
        wakeLock?.let { try { if (it.isHeld) it.release() } catch (_: Exception) {} }
        wakeLock = null
        try {
            (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .cancel(INCOMING_CALL_NOTIF_ID)
        } catch (_: Exception) {
        }
        try {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } catch (_: Exception) {
        }
    }

    // ---------- экран блокировки ----------

    @Suppress("DEPRECATION")
    private fun wakeScreen() {
        try {
            if (Build.VERSION.SDK_INT >= 27) {
                activity.setShowWhenLocked(true)
                activity.setTurnScreenOn(true)
            } else {
                activity.window.addFlags(
                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                )
            }
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } catch (_: Exception) {
        }
        try {
            val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
            val wl = pm.newWakeLock(
                PowerManager.FULL_WAKE_LOCK or
                    PowerManager.ACQUIRE_CAUSES_WAKEUP or
                    PowerManager.ON_AFTER_RELEASE,
                "myfamily:incoming_call"
            )
            wl.acquire(5000L)
            wakeLock = wl
        } catch (_: Exception) {
        }
    }

    // ---------- уведомление ----------

    private fun actionIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(ctx, MainActivity::class.java).apply {
            this.action = "ru.myfamily.app.CALL_" + action.uppercase()
            putExtra(EXTRA_CALL_ACTION, action)
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getActivity(ctx, requestCode, intent, flags)
    }

    private fun showIncomingNotification(callerName: String, isVideo: Boolean) {
        try {
            val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val builder: Notification.Builder
            if (Build.VERSION.SDK_INT >= 26) {
                val ch = NotificationChannel(
                    CHANNEL_ID, "Входящие звонки", NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Звонки близких из «Моя семья»"
                    setSound(null, null)
                    enableVibration(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
                nm.createNotificationChannel(ch)
                builder = Notification.Builder(ctx, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                builder = Notification.Builder(ctx).setPriority(Notification.PRIORITY_MAX)
            }
            val open = actionIntent("open", 1)
            builder
                .setSmallIcon(ctx.applicationInfo.icon)
                .setContentTitle(if (isVideo) "Входящий видеозвонок • Моя семья" else "Входящий звонок • Моя семья")
                .setContentText("Звонит $callerName")
                .setCategory(Notification.CATEGORY_CALL)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setOngoing(true)
                .setAutoCancel(false)
                .setContentIntent(open)
                .setFullScreenIntent(open, true)
                .addAction(
                    @Suppress("DEPRECATION")
                    Notification.Action.Builder(ctx.applicationInfo.icon, "Принять", actionIntent("accept", 2)).build()
                )
                .addAction(
                    @Suppress("DEPRECATION")
                    Notification.Action.Builder(ctx.applicationInfo.icon, "Сбросить", actionIntent("decline", 3)).build()
                )
            if (Build.VERSION.SDK_INT >= 26) builder.setTimeoutAfter(60000L)
            nm.notify(INCOMING_CALL_NOTIF_ID, builder.build())
        } catch (_: Exception) {
        }
    }
}
