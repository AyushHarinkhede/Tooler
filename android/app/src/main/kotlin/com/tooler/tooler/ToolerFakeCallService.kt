package com.tooler.tooler

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Color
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
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import androidx.core.app.NotificationCompat
import java.io.File
import kotlin.math.abs

/**
 * Foreground Service managing Clone Incoming Call ringing, hardware vibration,
 * lock-screen wake, situational full-screen vs heads-up popup delivery, and ongoing call status.
 */
class ToolerFakeCallService : Service() {

    companion object {
        const val CHANNEL_ID = "tooler_clone_call_channel"
        const val ONGOING_CHANNEL_ID = "tooler_clone_ongoing_channel"
        const val NOTIF_ID = 7751

        @Volatile
        var isActive: Boolean = false
            private set

        @Volatile
        var isRinging: Boolean = false
            private set

        @Volatile
        var activeCallId: String? = null
            private set

        @Volatile
        private var instance: ToolerFakeCallService? = null

        fun stopRingingOnly(context: Context) {
            instance?.stopMediaAndVibration()
            isRinging = false
        }

        fun switchToOngoingCall(
            context: Context,
            callId: String,
            callerName: String,
            callerNumber: String,
            dpPath: String,
            accentHex: String
        ) {
            val svc = instance ?: return
            svc.stopMediaAndVibration()
            isRinging = false
            svc.postOngoingCallNotification(callId, callerName, callerNumber, dpPath, accentHex)
        }

        fun stopIfRunning(context: Context) {
            isRinging = false
            isActive = false
            activeCallId = null
            try {
                instance?.stopMediaAndVibration()
            } catch (_: Exception) {
            }
            try {
                val nm = context.applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                nm?.cancel(NOTIF_ID)
            } catch (_: Exception) {
            }
            try {
                context.applicationContext.stopService(
                    Intent(context.applicationContext, ToolerFakeCallService::class.java)
                )
            } catch (_: Exception) {
            }
        }
    }

    private var mediaPlayer: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var screenWakeLock: PowerManager.WakeLock? = null
    private val autoTimeoutHandler = Handler(Looper.getMainLooper())
    private val autoTimeoutRunnable = Runnable {
        if (isRinging) {
            val id = activeCallId ?: ""
            if (id.isNotBlank()) {
                ToolerCloneEngine.recordStatusUpdate(applicationContext, "call", id, "missed")
            }
            sendBroadcast(Intent(ToolerCloneReceiver.ACTION_CLOSE_CALL_UI).setPackage(packageName))
            stopSelf()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            stopSelf()
            return START_NOT_STICKY
        }

        val callId = intent.getStringExtra(ToolerCloneEngine.EXTRA_CALL_ID) ?: "call_${System.currentTimeMillis()}"
        val callerName = intent.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_NAME) ?: "Unknown"
        val callerNumber = intent.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_NUMBER) ?: "+91 98765 43210"
        val callerSubtitle = intent.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_SUBTITLE) ?: "Mobile"
        val dpPath = intent.getStringExtra(ToolerCloneEngine.EXTRA_DP_PATH) ?: ""
        val bgPath = intent.getStringExtra(ToolerCloneEngine.EXTRA_BG_PATH) ?: ""
        val uiStyle = intent.getStringExtra(ToolerCloneEngine.EXTRA_UI_STYLE) ?: "google"
        val deliveryMode = intent.getStringExtra(ToolerCloneEngine.EXTRA_DELIVERY_MODE) ?: "smart"
        val ringtoneKey = intent.getStringExtra(ToolerCloneEngine.EXTRA_RINGTONE_KEY) ?: "system_ringtone"
        val customRingtone = intent.getStringExtra(ToolerCloneEngine.EXTRA_CUSTOM_RINGTONE) ?: ""
        val sound = intent.getBooleanExtra(ToolerCloneEngine.EXTRA_SOUND, true)
        val vibrate = intent.getBooleanExtra(ToolerCloneEngine.EXTRA_VIBRATE, true)
        val accentHex = intent.getStringExtra(ToolerCloneEngine.EXTRA_ACCENT_HEX) ?: "#3B82F6"
        val themeMode = intent.getStringExtra(ToolerCloneEngine.EXTRA_THEME_MODE) ?: "auto"
        val appIsDark = intent.getBooleanExtra(ToolerCloneEngine.EXTRA_APP_IS_DARK, false)
        val isPreview = intent.getBooleanExtra(ToolerCloneEngine.EXTRA_IS_PREVIEW, false)

        isActive = true
        isRinging = true
        activeCallId = callId

        createChannels()

        val uiIntent = Intent(this, ToolerFakeCallActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_NO_USER_ACTION
            )
            putExtras(intent)
            putExtra(ToolerCloneEngine.EXTRA_CALL_ID, callId)
            putExtra(ToolerCloneEngine.EXTRA_CALLER_NAME, callerName)
            putExtra(ToolerCloneEngine.EXTRA_CALLER_NUMBER, callerNumber)
            putExtra(ToolerCloneEngine.EXTRA_CALLER_SUBTITLE, callerSubtitle)
            putExtra(ToolerCloneEngine.EXTRA_DP_PATH, dpPath)
            putExtra(ToolerCloneEngine.EXTRA_BG_PATH, bgPath)
            putExtra(ToolerCloneEngine.EXTRA_UI_STYLE, uiStyle)
            putExtra(ToolerCloneEngine.EXTRA_DELIVERY_MODE, deliveryMode)
            putExtra(ToolerCloneEngine.EXTRA_RINGTONE_KEY, ringtoneKey)
            putExtra(ToolerCloneEngine.EXTRA_CUSTOM_RINGTONE, customRingtone)
            putExtra(ToolerCloneEngine.EXTRA_SOUND, sound)
            putExtra(ToolerCloneEngine.EXTRA_VIBRATE, vibrate)
            putExtra(ToolerCloneEngine.EXTRA_ACCENT_HEX, accentHex)
            putExtra(ToolerCloneEngine.EXTRA_THEME_MODE, themeMode)
            putExtra(ToolerCloneEngine.EXTRA_APP_IS_DARK, appIsDark)
            putExtra(ToolerCloneEngine.EXTRA_IS_PREVIEW, isPreview)
            putExtra(ToolerCloneEngine.EXTRA_AUTO_ANSWER, false)
        }

        val answerIntent = Intent(uiIntent).apply {
            putExtra(ToolerCloneEngine.EXTRA_AUTO_ANSWER, true)
        }

        val reqSeed = 92000 + (abs(callId.hashCode()) % 5000) * 4

        val fullScreenPi = PendingIntent.getActivity(
            this,
            reqSeed,
            uiIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val answerPi = PendingIntent.getActivity(
            this,
            reqSeed + 1,
            answerIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val declineIntent = Intent(this, ToolerCloneReceiver::class.java).apply {
            action = ToolerCloneReceiver.ACTION_CLONE_CALL_DECLINE
            putExtra(ToolerCloneEngine.EXTRA_CALL_ID, callId)
        }
        val declinePi = PendingIntent.getBroadcast(
            this,
            reqSeed + 2,
            declineIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val surface = ToolerCloneEngine.classifyDeviceSurface(this)
        val canOverlay = Settings.canDrawOverlays(this)
        val shouldAutoFullScreen = isPreview || when (deliveryMode.lowercase()) {
            "always_popup" -> surface == ToolerCloneEngine.DeviceSurface.LOCKED_OR_SCREEN_OFF
            "always_fullscreen" -> surface == ToolerCloneEngine.DeviceSurface.LOCKED_OR_SCREEN_OFF ||
                surface == ToolerCloneEngine.DeviceSurface.TOOLER_FOREGROUND ||
                canOverlay
            else -> when (surface) {
                ToolerCloneEngine.DeviceSurface.LOCKED_OR_SCREEN_OFF -> true
                ToolerCloneEngine.DeviceSurface.TOOLER_FOREGROUND -> true
                ToolerCloneEngine.DeviceSurface.HOME_SCREEN -> canOverlay
                ToolerCloneEngine.DeviceSurface.UNLOCKED_UNKNOWN -> canOverlay
                ToolerCloneEngine.DeviceSurface.OTHER_APP_OPEN -> false
            }
        }

        val dpBmp = ToolerCloneEngine.loadCircularAvatarBitmap(dpPath, callerName, accentHex, 192)

        val declineLabel = SpannableString("Decline").apply {
            setSpan(ForegroundColorSpan(Color.parseColor("#EF4444")), 0, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        val answerLabel = SpannableString("Answer").apply {
            setSpan(ForegroundColorSpan(Color.parseColor("#16A34A")), 0, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }

        val notifBuilder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_clone_call)
            .setLargeIcon(dpBmp)
            .setContentTitle("SIMULATION · $callerName")
            .setContentText("Simulated incoming call · $callerNumber")
            .setSubText("Tooler Clone · Not a real call")
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setContentIntent(fullScreenPi)
            .addAction(0, declineLabel, declinePi)
            .addAction(0, answerLabel, answerPi)

        // Attach fullScreenIntent when locked/off or auto-fullscreen so lockscreen pops immediately,
        // while keeping OTHER_APP_OPEN strictly as a heads-up notification banner until tapped.
        if (shouldAutoFullScreen || surface == ToolerCloneEngine.DeviceSurface.LOCKED_OR_SCREEN_OFF) {
            notifBuilder.setFullScreenIntent(fullScreenPi, true)
        }

        startForeground(NOTIF_ID, notifBuilder.build())

        if (surface == ToolerCloneEngine.DeviceSurface.LOCKED_OR_SCREEN_OFF || shouldAutoFullScreen) {
            acquireScreenWakeLock()
        }
        startRingtoneAndVibration(sound, vibrate, ringtoneKey, customRingtone)
        if (shouldAutoFullScreen) {
            try {
                startActivity(uiIntent)
            } catch (_: Exception) {
            }
        }

        autoTimeoutHandler.removeCallbacks(autoTimeoutRunnable)
        autoTimeoutHandler.postDelayed(autoTimeoutRunnable, 75_000L)

        return START_NOT_STICKY
    }

    private fun postOngoingCallNotification(
        callId: String,
        callerName: String,
        callerNumber: String,
        dpPath: String,
        accentHex: String
    ) {
        autoTimeoutHandler.removeCallbacks(autoTimeoutRunnable)
        createChannels()

        val resumeIntent = Intent(this, ToolerFakeCallActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra(ToolerCloneEngine.EXTRA_CALL_ID, callId)
        }
        val resumePi = PendingIntent.getActivity(
            this,
            92004,
            resumeIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val hangUpIntent = Intent(this, ToolerCloneReceiver::class.java).apply {
            action = ToolerCloneReceiver.ACTION_CLONE_CALL_DECLINE
            putExtra(ToolerCloneEngine.EXTRA_CALL_ID, callId)
        }
        val hangUpPi = PendingIntent.getBroadcast(
            this,
            92005,
            hangUpIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val dpBmp = ToolerCloneEngine.loadCircularAvatarBitmap(dpPath, callerName, accentHex, 192)
        val notif = NotificationCompat.Builder(this, ONGOING_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_clone_call)
            .setLargeIcon(dpBmp)
            .setColor(Color.parseColor("#16A34A"))
            .setContentTitle(callerName)
            .setContentText("Ongoing call · $callerNumber")
            .setUsesChronometer(true)
            .setWhen(System.currentTimeMillis())
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setSilent(true)
            .setContentIntent(resumePi)
            .addAction(0, "Hang up", hangUpPi)
            .build()

        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIF_ID, notif)
        } catch (_: Exception) {
        }
    }

    private fun acquireScreenWakeLock() {
        try {
            screenWakeLock?.let { if (it.isHeld) it.release() }
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            @Suppress("DEPRECATION")
            val wl = pm.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                    PowerManager.ACQUIRE_CAUSES_WAKEUP or
                    PowerManager.ON_AFTER_RELEASE,
                "Tooler:CloneCallScreenWake"
            )
            wl.acquire(90_000L)
            screenWakeLock = wl
        } catch (_: Exception) {
        }
    }

    private fun startRingtoneAndVibration(
        sound: Boolean,
        vibrate: Boolean,
        ringtoneKey: String,
        customPath: String
    ) {
        stopMediaAndVibration()

        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val ringerMode = audioManager?.ringerMode ?: AudioManager.RINGER_MODE_NORMAL

        if (vibrate && ringerMode != AudioManager.RINGER_MODE_SILENT) {
            try {
                vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vm?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
                val pattern = longArrayOf(0, 800, 950)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vibrator?.vibrate(VibrationEffect.createWaveform(pattern, 0))
                } else {
                    @Suppress("DEPRECATION")
                    vibrator?.vibrate(pattern, 0)
                }
            } catch (_: Exception) {
            }
        }

        if (sound && ringerMode == AudioManager.RINGER_MODE_NORMAL) {
            try {
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()

                val player = MediaPlayer().apply {
                    setAudioAttributes(attrs)
                    isLooping = true
                }

                val customFile = if (customPath.isNotBlank()) File(customPath) else null
                val builtInFile = if (ringtoneKey != "system_ringtone") {
                    ToolerAlertEngine.resolveSoundFile(this, ringtoneKey)
                } else null

                when {
                    customFile != null && customFile.exists() && customFile.length() > 0L -> {
                        player.setDataSource(customFile.absolutePath)
                    }
                    builtInFile != null && builtInFile.exists() -> {
                        player.setDataSource(builtInFile.absolutePath)
                    }
                    else -> {
                        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                        if (uri != null) {
                            player.setDataSource(applicationContext, uri)
                        }
                    }
                }

                player.prepare()
                player.start()
                mediaPlayer = player
            } catch (_: Exception) {
                try {
                    val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                    if (uri != null) {
                        val fallback = MediaPlayer().apply {
                            setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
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

    fun stopMediaAndVibration() {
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

    private fun createChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Incoming Calls (Clone)",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Full-screen Lock & Home Screen incoming call notifications"
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    setSound(null, null)
                    enableVibration(false)
                }
                nm.createNotificationChannel(ch)
            }
            if (nm.getNotificationChannel(ONGOING_CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    ONGOING_CHANNEL_ID,
                    "Ongoing Call (Clone)",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Active simulated call timer status"
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    setSound(null, null)
                    enableVibration(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    override fun onDestroy() {
        autoTimeoutHandler.removeCallbacks(autoTimeoutRunnable)
        stopMediaAndVibration()
        try {
            screenWakeLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {
        }
        screenWakeLock = null
        isRinging = false
        isActive = false
        activeCallId = null
        if (instance === this) instance = null
        super.onDestroy()
    }
}
