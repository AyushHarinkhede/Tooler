package com.tooler.tooler

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import androidx.core.app.NotificationCompat
import java.io.File

/**
 * Foreground Service responsible for:
 *  - Playing continuous loud USAGE_ALARM audio + hardware vibration even after RAM kill
 *  - Waking the screen and posting fullScreenIntent for Lock Screen & Home Screen display
 *  - Launching ToolerAlertActivity directly over Lock Screen & Home Screen
 */
class ToolerAlertService : Service() {

    companion object {
        const val CHANNEL_ID = "tooler_native_alert_channel"
        const val NOTIF_ID = 7701

        const val EXTRA_ALERT_TYPE = "alertType" // "alarm" | "timer"
        const val EXTRA_ALERT_ID = "alertId"
        const val EXTRA_LABEL = "label"
        const val EXTRA_SOUND = "sound"
        const val EXTRA_VIBRATE = "vibrate"
        const val EXTRA_SOUND_KEY = "soundKey"
        const val EXTRA_CUSTOM_PATH = "customPath"
        const val EXTRA_SNOOZE_MINS = "snoozeMinutes"
        const val EXTRA_MISSION = "mission"
        const val EXTRA_MATH_DIFF = "mathDifficulty"
        const val EXTRA_SHAKE_TARGET = "shakeTarget"
        const val EXTRA_IS_REPEAT = "isRepeat"
        const val EXTRA_TRIGGER_MS = "triggerMs"

        @Volatile
        var isRinging: Boolean = false
            private set

        @Volatile
        var activeAlertType: String? = null
            private set

        @Volatile
        var activeAlertId: String? = null
            private set

        fun stopIfRunning(context: Context) {
            if (!isRinging) return
            try {
                context.applicationContext.stopService(
                    Intent(context.applicationContext, ToolerAlertService::class.java)
                )
            } catch (_: Exception) {
            }
        }
    }

    private var mediaPlayer: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var screenWakeLock: PowerManager.WakeLock? = null
    private val autoSilenceHandler = Handler(Looper.getMainLooper())
    private val autoSilenceRunnable = Runnable {
        stopSelf()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            stopSelf()
            return START_NOT_STICKY
        }

        val alertType = intent.getStringExtra(EXTRA_ALERT_TYPE) ?: "alarm"
        val alertId = intent.getStringExtra(EXTRA_ALERT_ID) ?: "alert"
        val label = intent.getStringExtra(EXTRA_LABEL)
            ?: if (alertType == "timer") "Countdown Complete" else "Alarm"
        val sound = intent.getBooleanExtra(EXTRA_SOUND, true)
        val vibrate = intent.getBooleanExtra(EXTRA_VIBRATE, true)
        val soundKey = intent.getStringExtra(EXTRA_SOUND_KEY) ?: "alarm"
        val customPath = intent.getStringExtra(EXTRA_CUSTOM_PATH) ?: ""
        val snoozeMins = intent.getIntExtra(EXTRA_SNOOZE_MINS, 5)
        val mission = intent.getStringExtra(EXTRA_MISSION) ?: "math"
        val mathDiff = intent.getIntExtra(EXTRA_MATH_DIFF, 1)
        val shakeTarget = intent.getIntExtra(EXTRA_SHAKE_TARGET, 20)
        val isRepeat = intent.getBooleanExtra(EXTRA_IS_REPEAT, false)

        isRinging = true
        activeAlertType = alertType
        activeAlertId = alertId

        createAlertChannel()

        val uiIntent = Intent(this, ToolerAlertActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_NO_USER_ACTION
            )
            putExtras(intent)
            putExtra(EXTRA_ALERT_TYPE, alertType)
            putExtra(EXTRA_ALERT_ID, alertId)
            putExtra(EXTRA_LABEL, label)
            putExtra(EXTRA_SOUND, sound)
            putExtra(EXTRA_VIBRATE, vibrate)
            putExtra(EXTRA_SOUND_KEY, soundKey)
            putExtra(EXTRA_CUSTOM_PATH, customPath)
            putExtra(EXTRA_SNOOZE_MINS, snoozeMins)
            putExtra(EXTRA_MISSION, mission)
            putExtra(EXTRA_MATH_DIFF, mathDiff)
            putExtra(EXTRA_SHAKE_TARGET, shakeTarget)
            putExtra(EXTRA_IS_REPEAT, isRepeat)
        }

        val fullScreenPi = PendingIntent.getActivity(
            this,
            91001,
            uiIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val dismissIntent = Intent(this, ToolerAlertReceiver::class.java).apply {
            action = ToolerAlertReceiver.ACTION_DISMISS
            putExtra(EXTRA_ALERT_TYPE, alertType)
            putExtra(EXTRA_ALERT_ID, alertId)
            putExtra(EXTRA_IS_REPEAT, isRepeat)
        }
        val dismissPi = PendingIntent.getBroadcast(
            this,
            91002,
            dismissIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val secondaryIntent = Intent(this, ToolerAlertReceiver::class.java).apply {
            action = if (alertType == "timer") {
                ToolerAlertReceiver.ACTION_TIMER_PLUS_ONE
            } else {
                ToolerAlertReceiver.ACTION_SNOOZE
            }
            putExtras(intent)
        }
        val secondaryPi = PendingIntent.getBroadcast(
            this,
            91003,
            secondaryIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val title = if (alertType == "timer") "Time's Up!" else label
        val body = if (alertType == "timer") {
            "Timer ($label) finished • Tap to stop"
        } else {
            "Tooler Alarm is ringing • Tap to dismiss or snooze"
        }

        val notifBuilder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_step_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setContentIntent(fullScreenPi)
            .setFullScreenIntent(fullScreenPi, true)
            .addAction(
                0,
                if (alertType == "timer") "STOP" else "DISMISS",
                dismissPi
            )
            .addAction(
                0,
                if (alertType == "timer") "+1 MIN" else "SNOOZE ${snoozeMins}M",
                secondaryPi
            )

        startForeground(NOTIF_ID, notifBuilder.build())

        acquireScreenWakeLock()
        startRinging(sound, vibrate, soundKey, customPath)
        launchAlertUiIfEligible(uiIntent)

        // Safety auto-silence timeout after 10 minutes
        autoSilenceHandler.removeCallbacks(autoSilenceRunnable)
        autoSilenceHandler.postDelayed(autoSilenceRunnable, 10 * 60_000L)

        return START_NOT_STICKY
    }

    private fun launchAlertUiIfEligible(uiIntent: Intent) {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
            val isLockedOrOff = !pm.isInteractive || km.isKeyguardLocked
            val canOverlay = Settings.canDrawOverlays(this)
            if (isLockedOrOff || canOverlay) {
                startActivity(uiIntent)
            }
            // When unlocked without Display over other apps (e.g. Android 15 Restricted Settings),
            // foreground service + PRIORITY_MAX CATEGORY_ALARM notification with DISMISS/SNOOZE &
            // fullScreenIntent delivers the alert banner cleanly without requiring overlay access.
        } catch (_: Exception) {
        }
    }

    private fun acquireScreenWakeLock() {
        try {
            screenWakeLock?.let {
                if (it.isHeld) it.release()
            }
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            @Suppress("DEPRECATION")
            val wl = pm.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                    PowerManager.ACQUIRE_CAUSES_WAKEUP or
                    PowerManager.ON_AFTER_RELEASE,
                "Tooler:AlertScreenWake"
            )
            wl.acquire(5 * 60_000L)
            screenWakeLock = wl
        } catch (_: Exception) {
        }
    }

    private fun startRinging(
        sound: Boolean,
        vibrate: Boolean,
        soundKey: String,
        customPath: String
    ) {
        stopMediaAndVibration()

        if (vibrate) {
            try {
                vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vm?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
                val pattern = longArrayOf(0, 650, 280, 650, 280, 850)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vibrator?.vibrate(VibrationEffect.createWaveform(pattern, 0))
                } else {
                    @Suppress("DEPRECATION")
                    vibrator?.vibrate(pattern, 0)
                }
            } catch (_: Exception) {
            }
        }

        if (sound) {
            try {
                val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                val curVol = audioManager.getStreamVolume(AudioManager.STREAM_ALARM)
                if (curVol < (maxVol * 0.75).toInt()) {
                    try {
                        audioManager.setStreamVolume(AudioManager.STREAM_ALARM, (maxVol * 0.85).toInt(), 0)
                    } catch (_: Exception) {
                    }
                }

                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()

                val player = MediaPlayer().apply {
                    setAudioAttributes(attrs)
                    isLooping = true
                }

                val customFile = if (customPath.isNotBlank()) File(customPath) else null
                val builtInFile = ToolerAlertEngine.resolveSoundFile(this, soundKey)

                when {
                    customFile != null && customFile.exists() && customFile.length() > 0 -> {
                        player.setDataSource(customFile.absolutePath)
                    }
                    soundKey != "system_alarm" && builtInFile != null -> {
                        player.setDataSource(builtInFile.absolutePath)
                    }
                    else -> {
                        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                        if (uri != null) {
                            player.setDataSource(applicationContext, uri)
                        } else if (builtInFile != null) {
                            player.setDataSource(builtInFile.absolutePath)
                        }
                    }
                }

                player.prepare()
                player.start()
                mediaPlayer = player
            } catch (_: Exception) {
                try {
                    val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    if (uri != null) {
                        val fallback = MediaPlayer().apply {
                            setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_ALARM)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                    .build()
                            )
                            isLooping = true
                            setDataSource(applicationContext, uri)
                            prepare()
                            start()
                        }
                        mediaPlayer = fallback
                    }
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun stopMediaAndVibration() {
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {
        }
        try {
            mediaPlayer?.release()
        } catch (_: Exception) {
        }
        mediaPlayer = null

        try {
            vibrator?.cancel()
        } catch (_: Exception) {
        }
        vibrator = null
    }

    private fun createAlertChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Tooler Alarms & Timers",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Full-screen Lock Screen & Home Screen alerts for Alarms and Timers"
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    setBypassDnd(true)
                    setSound(null, null)
                    enableVibration(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    override fun onDestroy() {
        autoSilenceHandler.removeCallbacks(autoSilenceRunnable)
        stopMediaAndVibration()
        try {
            screenWakeLock?.let {
                if (it.isHeld) it.release()
            }
        } catch (_: Exception) {
        }
        screenWakeLock = null
        isRinging = false
        activeAlertType = null
        activeAlertId = null
        super.onDestroy()
    }
}
