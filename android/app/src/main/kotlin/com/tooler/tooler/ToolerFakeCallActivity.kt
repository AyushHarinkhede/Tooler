package com.tooler.tooler

import android.animation.ObjectAnimator
import android.animation.PropertyValuesHolder
import android.animation.ValueAnimator
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import java.io.File
import java.util.Locale
import kotlin.math.abs
import kotlin.math.hypot

/**
 * Full-screen native Simulated Call Screen supporting 4 handcrafted UIs:
 *  - "google"  : Google Dialer / Pixel Phone Material You UI (Default)
 *  - "apple"   : Apple iOS Contact Poster + Slide-to-Answer + Frosted Circles UI
 *  - "samsung" : Samsung One UI Aurora Gradient + Drag Ripples + Rounded Card UI
 *  - "tooler"  : Tooler Stationery Notebook Signature UI
 *
 * Includes working in-call controls (Live Timer, DTMF Keypad, Mute, Speaker,
 * Hold, Record Timer, Bluetooth, Add Call, In-Call Notes, Quick Replies,
 * Proximity Ear Guard) and clean shutdown of all audio/services on End Call.
 */
class ToolerFakeCallActivity : Activity(), SensorEventListener {

    private var callId = ""
    private var callerName = "Unknown"
    private var callerNumber = "+91 98765 43210"
    private var callerSubtitle = "Mobile"
    private var dpPath = ""
    private var bgPath = ""
    private var uiStyle = "google" // google | apple | samsung | tooler
    private var accentHex = "#3B82F6"
    private var themeMode = "auto" // auto | light | dark
    private var appIsDark = false
    private var isPreview = false

    private enum class CallPhase { INCOMING, CONNECTED, ENDED }
    private var phase = CallPhase.INCOMING

    // Working active-call feature states
    private var isMuted = false
    private var isSpeaker = false
    private var isOnHold = false
    private var isRecording = false
    private var isBluetoothRouted = false
    private var isKeypadOpen = false
    private var isMoreOpen = false
    private var isNotesOpen = false
    private var isSecondLineActive = false
    private var secondLineLabel = ""
    private var dtmfTyped = StringBuilder()
    private var notesDraft = ""
    private var statusBannerText: String? = null

    private var callSeconds = 0
    private var recSeconds = 0

    // Audio & Sensors
    private var audioManager: AudioManager? = null
    private var prevAudioMode: Int = AudioManager.MODE_NORMAL
    private var prevSpeakerOn: Boolean = false
    private var prevMicMute: Boolean = false
    private var toneGenerator: ToneGenerator? = null
    private var sensorManager: SensorManager? = null
    private var proximitySensor: Sensor? = null

    // UI References
    private lateinit var rootFrame: FrameLayout
    private lateinit var contentContainer: FrameLayout
    private lateinit var overlayContainer: FrameLayout
    private lateinit var earGuardView: View

    private var timerTextView: TextView? = null
    private var recBadgeView: TextView? = null
    private var statusSubView: TextView? = null
    private var dtmfInputView: TextView? = null
    private var pulseAnimators = ArrayList<ObjectAnimator>()

    // Safe insets
    private var topInsetPx = 0
    private var bottomInsetPx = 0

    private val uiHandler = Handler(Looper.getMainLooper())
    private val callTickRunnable = object : Runnable {
        override fun run() {
            if (phase == CallPhase.CONNECTED) {
                if (!isOnHold) {
                    callSeconds++
                }
                if (isRecording) {
                    recSeconds++
                }
                refreshLiveTimers()
                uiHandler.postDelayed(this, 1000L)
            }
        }
    }

    private val closeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            terminateCompletely(skipEndedFlash = true)
        }
    }

    private val screenOffReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != Intent.ACTION_SCREEN_OFF) return
            when (phase) {
                CallPhase.INCOMING -> declineCall()
                CallPhase.CONNECTED -> {
                    if (!isPreview && callId.isNotBlank()) {
                        ToolerCloneEngine.recordStatusUpdate(
                            this@ToolerFakeCallActivity,
                            "call",
                            callId,
                            "ended",
                            formatDuration(callSeconds)
                        )
                    }
                    terminateCompletely(skipEndedFlash = true)
                }
                CallPhase.ENDED -> terminateCompletely(skipEndedFlash = true)
            }
        }
    }

    private val incomingTimeoutRunnable = Runnable {
        if (phase == CallPhase.INCOMING) {
            if (!isPreview && callId.isNotBlank()) {
                ToolerCloneEngine.recordStatusUpdate(this, "call", callId, "missed")
            }
            terminateCompletely(skipEndedFlash = true)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ToolerAppShield.applyToActivity(this)

        configureWindow()
        readExtras(intent)

        audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        audioManager?.let {
            prevAudioMode = it.mode
            @Suppress("DEPRECATION")
            prevSpeakerOn = it.isSpeakerphoneOn
            prevMicMute = it.isMicrophoneMute
        }

        sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        proximitySensor = sensorManager?.getDefaultSensor(Sensor.TYPE_PROXIMITY)

        rootFrame = FrameLayout(this)
        contentContainer = FrameLayout(this)
        overlayContainer = FrameLayout(this)
        earGuardView = View(this).apply {
            setBackgroundColor(Color.BLACK)
            visibility = View.GONE
            isClickable = true
            isFocusable = true
        }

        rootFrame.addView(contentContainer, FrameLayout.LayoutParams(-1, -1))
        rootFrame.addView(overlayContainer, FrameLayout.LayoutParams(-1, -1))
        rootFrame.addView(earGuardView, FrameLayout.LayoutParams(-1, -1))
        setContentView(rootFrame)

        ViewCompat.setOnApplyWindowInsetsListener(rootFrame) { _, insets ->
            val sys = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            if (sys.top != topInsetPx || sys.bottom != bottomInsetPx) {
                topInsetPx = sys.top
                bottomInsetPx = sys.bottom
                renderCurrentPhase()
            }
            insets
        }

        val filter = IntentFilter(ToolerCloneReceiver.ACTION_CLOSE_CALL_UI)
        val screenFilter = IntentFilter(Intent.ACTION_SCREEN_OFF)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(closeReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            registerReceiver(screenOffReceiver, screenFilter, Context.RECEIVER_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(closeReceiver, filter)
            @Suppress("DEPRECATION")
            registerReceiver(screenOffReceiver, screenFilter)
        }

        if (intent.getBooleanExtra(ToolerCloneEngine.EXTRA_AUTO_ANSWER, false)) {
            answerCall()
        } else {
            renderCurrentPhase()
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (phase == CallPhase.INCOMING &&
            (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN ||
                keyCode == KeyEvent.KEYCODE_VOLUME_UP ||
                keyCode == KeyEvent.KEYCODE_VOLUME_MUTE)
        ) {
            ToolerFakeCallService.stopRingingOnly(this)
            statusBannerText = "Ringtone silenced"
            renderCurrentPhase()
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        if (intent == null) return
        setIntent(intent)
        val sameCall = intent.getStringExtra(ToolerCloneEngine.EXTRA_CALL_ID) == callId && phase == CallPhase.CONNECTED
        if (!sameCall) {
            readExtras(intent)
            if (intent.getBooleanExtra(ToolerCloneEngine.EXTRA_AUTO_ANSWER, false)) {
                answerCall()
            } else {
                phase = CallPhase.INCOMING
                renderCurrentPhase()
            }
        } else if (intent.getBooleanExtra(ToolerCloneEngine.EXTRA_AUTO_ANSWER, false) && phase == CallPhase.INCOMING) {
            answerCall()
        }
    }

    private fun configureWindow() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            )
        }
        window.addFlags(
            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
                WindowManager.LayoutParams.FLAG_ALLOW_LOCK_WHILE_SCREEN_ON
        )
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
    }

    private fun readExtras(i: Intent) {
        callId = i.getStringExtra(ToolerCloneEngine.EXTRA_CALL_ID) ?: ""
        callerName = (i.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_NAME) ?: "Unknown").ifBlank { "Unknown" }
        callerNumber = (i.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_NUMBER) ?: "+91 98765 43210").ifBlank { "+91 98765 43210" }
        callerSubtitle = (i.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_SUBTITLE) ?: "Mobile").ifBlank { "Mobile" }
        dpPath = i.getStringExtra(ToolerCloneEngine.EXTRA_DP_PATH) ?: ""
        bgPath = i.getStringExtra(ToolerCloneEngine.EXTRA_BG_PATH) ?: ""
        uiStyle = (i.getStringExtra(ToolerCloneEngine.EXTRA_UI_STYLE) ?: "google").lowercase(Locale.US)
        accentHex = i.getStringExtra(ToolerCloneEngine.EXTRA_ACCENT_HEX) ?: "#3B82F6"
        themeMode = (i.getStringExtra(ToolerCloneEngine.EXTRA_THEME_MODE) ?: "auto").lowercase(Locale.US)
        appIsDark = i.getBooleanExtra(ToolerCloneEngine.EXTRA_APP_IS_DARK, false)
        isPreview = i.getBooleanExtra(ToolerCloneEngine.EXTRA_IS_PREVIEW, false)
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()
    private fun dpF(v: Float): Float = v * resources.displayMetrics.density

    private fun isLightCallSurface(): Boolean {
        if (bgPath.isNotBlank()) return false
        return when (themeMode) {
            "light" -> true
            "dark" -> false
            else -> !isAppOrSystemDark()
        }
    }

    private fun isAppOrSystemDark(): Boolean {
        if (intent?.hasExtra(ToolerCloneEngine.EXTRA_APP_IS_DARK) == true) {
            return appIsDark
        }
        return try {
            val sp = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val mode = sp.getString("flutter.theme_mode", "") ?: ""
            if (mode == "blueprintChalkboard") return true
            if (mode == "classicDoodle") return false
            val nightMask = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
            nightMask == Configuration.UI_MODE_NIGHT_YES
        } catch (_: Exception) {
            false
        }
    }

    private fun updateSystemBarsIcons(lightIcons: Boolean) {
        val ctrl = WindowCompat.getInsetsController(window, rootFrame)
        ctrl.isAppearanceLightStatusBars = !lightIcons
        ctrl.isAppearanceLightNavigationBars = !lightIcons
    }

    // =========================================================================
    // CALL STATE TRANSITIONS
    // =========================================================================

    private fun answerCall() {
        if (phase == CallPhase.CONNECTED) return
        phase = CallPhase.CONNECTED
        callSeconds = 0
        recSeconds = 0
        isOnHold = false
        isMuted = false
        isSpeaker = false
        isRecording = false
        isKeypadOpen = false
        isMoreOpen = false
        isNotesOpen = false
        statusBannerText = null

        // Quiet haptic feedback like real dialer pickup
        try {
            rootFrame.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        } catch (_: Exception) {}

        ToolerFakeCallService.stopRingingOnly(this)
        ToolerFakeCallService.switchToOngoingCall(
            context = this,
            callId = callId,
            callerName = callerName,
            callerNumber = callerNumber,
            dpPath = dpPath,
            accentHex = accentHex
        )
        if (!isPreview && callId.isNotBlank()) {
            ToolerCloneEngine.recordStatusUpdate(this, "call", callId, "answered")
        }

        try {
            audioManager?.mode = AudioManager.MODE_IN_COMMUNICATION
            @Suppress("DEPRECATION")
            audioManager?.isSpeakerphoneOn = false
            audioManager?.isMicrophoneMute = false
        } catch (_: Exception) {
        }

        try {
            toneGenerator = ToneGenerator(AudioManager.STREAM_VOICE_CALL, 70)
        } catch (_: Exception) {
            try {
                toneGenerator = ToneGenerator(AudioManager.STREAM_DTMF, 70)
            } catch (_: Exception) {
            }
        }

        proximitySensor?.let {
            try {
                sensorManager?.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL)
            } catch (_: Exception) {
            }
        }

        uiHandler.removeCallbacks(callTickRunnable)
        uiHandler.postDelayed(callTickRunnable, 1000L)
        renderCurrentPhase()
    }

    private fun declineCall(customReason: String? = null) {
        try {
            rootFrame.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        } catch (_: Exception) {}
        if (!isPreview && callId.isNotBlank()) {
            ToolerCloneEngine.recordStatusUpdate(
                this,
                "call",
                callId,
                "declined",
                customReason ?: ""
            )
        }
        if (!customReason.isNullOrBlank()) {
            Toast.makeText(this, "Sent: \"$customReason\"", Toast.LENGTH_SHORT).show()
        }
        terminateCompletely(skipEndedFlash = true)
    }

    private fun endActiveCall() {
        if (phase == CallPhase.ENDED) return
        try {
            rootFrame.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        } catch (_: Exception) {}
        phase = CallPhase.ENDED
        uiHandler.removeCallbacks(callTickRunnable)
        stopAnimationsAndOverlays()
        ToolerFakeCallService.stopIfRunning(this)
        restoreAudioAndSensors()

        if (!isPreview && callId.isNotBlank()) {
            ToolerCloneEngine.recordStatusUpdate(
                this,
                "call",
                callId,
                "ended",
                formatDuration(callSeconds)
            )
        }

        renderCurrentPhase()
        uiHandler.postDelayed({
            terminateCompletely(skipEndedFlash = true)
        }, 720L)
    }

    private fun terminateCompletely(skipEndedFlash: Boolean) {
        uiHandler.removeCallbacksAndMessages(null)
        stopAnimationsAndOverlays()
        ToolerFakeCallService.stopIfRunning(this)
        restoreAudioAndSensors()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                finishAndRemoveTask()
            } else {
                finish()
            }
        } catch (_: Exception) {
            finish()
        }
    }

    private fun restoreAudioAndSensors() {
        try {
            sensorManager?.unregisterListener(this)
        } catch (_: Exception) {
        }
        try {
            toneGenerator?.release()
        } catch (_: Exception) {
        }
        toneGenerator = null
        try {
            audioManager?.let { am ->
                am.isMicrophoneMute = prevMicMute
                @Suppress("DEPRECATION")
                am.isSpeakerphoneOn = prevSpeakerOn
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    try {
                        am.clearCommunicationDevice()
                    } catch (_: Exception) {
                    }
                }
                am.mode = prevAudioMode
            }
        } catch (_: Exception) {
        }
    }

    // =========================================================================
    // WORKING IN-CALL CONTROLS
    // =========================================================================

    private fun toggleMute() {
        isMuted = !isMuted
        try {
            audioManager?.isMicrophoneMute = isMuted
        } catch (_: Exception) {
        }
        renderCurrentPhase()
    }

    private fun toggleSpeaker() {
        isSpeaker = !isSpeaker
        try {
            val am = audioManager
            if (am != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val devices = am.availableCommunicationDevices
                    if (isSpeaker) {
                        val spk = devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
                        if (spk != null) am.setCommunicationDevice(spk)
                    } else {
                        val ear = devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE }
                        if (ear != null) am.setCommunicationDevice(ear) else am.clearCommunicationDevice()
                    }
                }
                @Suppress("DEPRECATION")
                am.isSpeakerphoneOn = isSpeaker
            }
        } catch (_: Exception) {
        }
        if (isSpeaker) {
            earGuardView.visibility = View.GONE
        }
        renderCurrentPhase()
    }

    private fun toggleHold() {
        isOnHold = !isOnHold
        statusBannerText = if (isOnHold) "Call placed on hold" else null
        renderCurrentPhase()
    }

    private fun toggleRecord() {
        isRecording = !isRecording
        if (isRecording) {
            recSeconds = 0
            Toast.makeText(this, "Call recording started", Toast.LENGTH_SHORT).show()
        } else {
            Toast.makeText(this, "Recording saved (${formatDuration(recSeconds)})", Toast.LENGTH_SHORT).show()
        }
        renderCurrentPhase()
    }

    private fun toggleBluetooth() {
        val btInfo = probeBluetoothDeviceName()
        if (btInfo != null) {
            isBluetoothRouted = !isBluetoothRouted
            try {
                val am = audioManager
                if (am != null) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        val btDev = am.availableCommunicationDevices.firstOrNull {
                            it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                                it.type == AudioDeviceInfo.TYPE_BLE_HEADSET
                        }
                        if (isBluetoothRouted && btDev != null) {
                            am.setCommunicationDevice(btDev)
                            isSpeaker = false
                        } else {
                            am.clearCommunicationDevice()
                        }
                    } else {
                        @Suppress("DEPRECATION")
                        if (isBluetoothRouted) {
                            am.startBluetoothSco()
                            am.isBluetoothScoOn = true
                            isSpeaker = false
                        } else {
                            am.stopBluetoothSco()
                            am.isBluetoothScoOn = false
                        }
                    }
                }
            } catch (_: Exception) {
            }
            Toast.makeText(
                this,
                if (isBluetoothRouted) "Audio routed to $btInfo" else "Switched to phone audio",
                Toast.LENGTH_SHORT
            ).show()
            renderCurrentPhase()
        } else {
            Toast.makeText(this, "No Bluetooth headset connected", Toast.LENGTH_SHORT).show()
        }
    }

    private fun probeBluetoothDeviceName(): String? {
        return try {
            val am = audioManager ?: return null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                for (dev in am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
                    val t = dev.type
                    val isBt = t == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                        t == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                        (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                            (t == AudioDeviceInfo.TYPE_BLE_HEADSET || t == AudioDeviceInfo.TYPE_BLE_SPEAKER))
                    if (isBt) {
                        val name = dev.productName?.toString()?.trim()
                        return if (!name.isNullOrEmpty()) name else "Bluetooth Audio"
                    }
                }
            }
            val bm = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            if (bm?.adapter?.isEnabled == true) null else null
        } catch (_: Exception) {
            null
        }
    }

    private fun toggleKeypad() {
        isKeypadOpen = !isKeypadOpen
        isMoreOpen = false
        isNotesOpen = false
        renderCurrentPhase()
    }

    private fun playDtmfDigit(digit: String) {
        dtmfTyped.append(digit)
        dtmfInputView?.text = dtmfTyped.toString()
        val tone = when (digit) {
            "0" -> ToneGenerator.TONE_DTMF_0
            "1" -> ToneGenerator.TONE_DTMF_1
            "2" -> ToneGenerator.TONE_DTMF_2
            "3" -> ToneGenerator.TONE_DTMF_3
            "4" -> ToneGenerator.TONE_DTMF_4
            "5" -> ToneGenerator.TONE_DTMF_5
            "6" -> ToneGenerator.TONE_DTMF_6
            "7" -> ToneGenerator.TONE_DTMF_7
            "8" -> ToneGenerator.TONE_DTMF_8
            "9" -> ToneGenerator.TONE_DTMF_9
            "*" -> ToneGenerator.TONE_DTMF_S
            "#" -> ToneGenerator.TONE_DTMF_P
            else -> ToneGenerator.TONE_DTMF_0
        }
        try {
            toneGenerator?.startTone(tone, 140)
        } catch (_: Exception) {
        }
    }

    private fun triggerAddCallOverlay() {
        isMoreOpen = false
        if (isSecondLineActive) {
            isSecondLineActive = false
            secondLineLabel = ""
            Toast.makeText(this, "Ended secondary line", Toast.LENGTH_SHORT).show()
            renderCurrentPhase()
            return
        }
        showQuickAddCallModal()
    }

    // =========================================================================
    // PROXIMITY SENSOR (REAL EAR SCREEN-OFF DURING ACTIVE CALL)
    // =========================================================================

    override fun onSensorChanged(event: SensorEvent?) {
        if (event?.sensor?.type != Sensor.TYPE_PROXIMITY) return
        if (phase != CallPhase.CONNECTED || isSpeaker || isKeypadOpen || isNotesOpen || isMoreOpen) {
            if (earGuardView.visibility != View.GONE) earGuardView.visibility = View.GONE
            return
        }
        val dist = event.values.firstOrNull() ?: return
        val maxRange = proximitySensor?.maximumRange ?: 5f
        val isNear = dist < maxRange && dist < 5f
        earGuardView.visibility = if (isNear) View.VISIBLE else View.GONE
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    // =========================================================================
    // RENDERING ENGINE (4 AUTHENTIC CALL UIS)
    // =========================================================================

    private fun stopAnimationsAndOverlays() {
        for (anim in pulseAnimators) {
            try {
                anim.cancel()
            } catch (_: Exception) {
            }
        }
        pulseAnimators.clear()
        overlayContainer.removeAllViews()
    }

    private fun renderCurrentPhase() {
        stopAnimationsAndOverlays()
        contentContainer.removeAllViews()
        timerTextView = null
        recBadgeView = null
        statusSubView = null
        dtmfInputView = null

        val lightSurface = isLightCallSurface()
        updateSystemBarsIcons(lightIcons = !lightSurface)

        // 1. Background Layer (Custom BG Image OR Light/Dark Style Signature Backdrop)
        contentContainer.addView(buildBackdropView(lightSurface), FrameLayout.LayoutParams(-1, -1))

        // 2. Main Foreground Layout per Phase & Style
        val topPad = maxOf(topInsetPx, dp(28))
        val botPad = maxOf(bottomInsetPx, dp(20))

        when (phase) {
            CallPhase.ENDED -> {
                contentContainer.addView(buildEndedView(lightSurface, topPad, botPad), FrameLayout.LayoutParams(-1, -1))
            }
            CallPhase.INCOMING -> {
                val v = when (uiStyle) {
                    "apple" -> buildAppleIncomingView(lightSurface, topPad, botPad)
                    "samsung" -> buildSamsungIncomingView(lightSurface, topPad, botPad)
                    "tooler" -> buildToolerIncomingView(lightSurface, topPad, botPad)
                    else -> buildGoogleIncomingView(lightSurface, topPad, botPad)
                }
                contentContainer.addView(v, FrameLayout.LayoutParams(-1, -1))
            }
            CallPhase.CONNECTED -> {
                val v = when {
                    isKeypadOpen -> buildKeypadOverlayView(lightSurface, topPad, botPad)
                    uiStyle == "apple" -> buildAppleConnectedView(lightSurface, topPad, botPad)
                    uiStyle == "samsung" -> buildSamsungConnectedView(lightSurface, topPad, botPad)
                    uiStyle == "tooler" -> buildToolerConnectedView(lightSurface, topPad, botPad)
                    else -> buildGoogleConnectedView(lightSurface, topPad, botPad)
                }
                contentContainer.addView(v, FrameLayout.LayoutParams(-1, -1))
            }
        }

        val simulationBadge = TextView(this).apply {
            text = "TOOLER SIMULATION · NOT A REAL CALL"
            textSize = 10.5f
            setTextColor(Color.WHITE)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
            setPadding(dp(12), dp(5), dp(12), dp(5))
            background = roundedShape(Color.parseColor("#B91C1C"), 16)
            contentDescription = "Tooler simulation. This is not a real phone call."
            isClickable = false
            isFocusable = false
        }
        contentContainer.addView(
            simulationBadge,
            FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply {
                topMargin = topInsetPx + dp(2)
            }
        )
    }

    private fun refreshLiveTimers() {
        val timerStr = if (isOnHold) "On hold · ${formatDuration(callSeconds)}" else formatDuration(callSeconds)
        timerTextView?.text = timerStr
        recBadgeView?.apply {
            visibility = if (isRecording) View.VISIBLE else View.GONE
            text = "● REC ${formatDuration(recSeconds)}"
        }
    }

    private fun buildBackdropView(lightSurface: Boolean): View {
        val container = FrameLayout(this)
        val hasBg = bgPath.isNotBlank() && File(bgPath).exists()
        if (hasBg) {
            try {
                val optsBounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(bgPath, optsBounds)
                var sample = 1
                while (maxOf(optsBounds.outWidth, optsBounds.outHeight) / sample > 1600) {
                    sample *= 2
                }
                val bmp = BitmapFactory.decodeFile(bgPath, BitmapFactory.Options().apply { inSampleSize = sample })
                if (bmp != null) {
                    val img = ImageView(this).apply {
                        setImageBitmap(bmp)
                        scaleType = ImageView.ScaleType.CENTER_CROP
                    }
                    container.addView(img, FrameLayout.LayoutParams(-1, -1))

                    val scrimColors = if (uiStyle == "apple") {
                        intArrayOf(Color.parseColor("#8A000000"), Color.parseColor("#44000000"), Color.parseColor("#BF000000"))
                    } else {
                        intArrayOf(Color.parseColor("#78000000"), Color.parseColor("#38000000"), Color.parseColor("#CC000000"))
                    }
                    val scrim = View(this).apply {
                        background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, scrimColors)
                    }
                    container.addView(scrim, FrameLayout.LayoutParams(-1, -1))
                    return container
                }
            } catch (_: Exception) {
            }
        }

        val gradColors = when (uiStyle) {
            "apple" -> if (lightSurface) {
                intArrayOf(
                    Color.parseColor("#F5F5FA"),
                    Color.parseColor("#ECECF3"),
                    Color.parseColor("#E3E4EC")
                )
            } else {
                intArrayOf(
                    Color.parseColor("#1D1E26"),
                    Color.parseColor("#14151B"),
                    Color.parseColor("#0B0B0F")
                )
            }
            "samsung" -> if (lightSurface) {
                intArrayOf(
                    Color.parseColor("#F4F7FC"),
                    Color.parseColor("#E9EFFB"),
                    Color.parseColor("#DCE6F7")
                )
            } else {
                intArrayOf(
                    Color.parseColor("#0A293B"),
                    Color.parseColor("#123952"),
                    Color.parseColor("#08131E")
                )
            }
            "tooler" -> if (lightSurface) {
                intArrayOf(
                    Color.parseColor("#FFFDF7"),
                    Color.parseColor("#F6F1E5"),
                    Color.parseColor("#EFE8D8")
                )
            } else {
                intArrayOf(
                    Color.parseColor("#131622"),
                    Color.parseColor("#0E1019"),
                    Color.parseColor("#090A10")
                )
            }
            else -> if (lightSurface) {
                // Google Dialer Material 3 Expressive Light (matches Image 5)
                intArrayOf(
                    Color.parseColor("#F8F9FE"),
                    Color.parseColor("#F3F6FC"),
                    Color.parseColor("#EDF2FA")
                )
            } else {
                // Google Dialer Material 3 Expressive Dark (matches Image 6)
                intArrayOf(
                    Color.parseColor("#1E1A18"),
                    Color.parseColor("#171412"),
                    Color.parseColor("#110E0D")
                )
            }
        }
        container.background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, gradColors)

        if (uiStyle == "tooler") {
            val gridView = View(this).apply {
                background = NotebookGridDrawable(lightSurface)
            }
            container.addView(gridView, FrameLayout.LayoutParams(-1, -1))
        }
        return container
    }

    private fun createAvatarView(sizeDp: Int, borderColor: Int, borderWidthDp: Int = 2): FrameLayout {
        val sizePx = dp(sizeDp)
        val wrapper = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(sizePx, sizePx)
        }
        val bmp = ToolerCloneEngine.loadCircularAvatarBitmap(dpPath, callerName, accentHex, sizePx * 2)
        val img = ImageView(this).apply {
            setImageBitmap(bmp)
            scaleType = ImageView.ScaleType.CENTER_CROP
        }
        wrapper.addView(img, FrameLayout.LayoutParams(-1, -1))

        if (borderWidthDp > 0) {
            val ring = View(this).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.TRANSPARENT)
                    setStroke(dp(borderWidthDp), borderColor)
                }
            }
            wrapper.addView(ring, FrameLayout.LayoutParams(-1, -1))
        }
        return wrapper
    }

    private fun createHaloAvatar(sizeDp: Int, ringColor: Int): FrameLayout {
        val outerSize = dp(sizeDp + 44)
        val holder = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(outerSize, outerSize)
        }
        val halo2 = View(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.argb(24, Color.red(ringColor), Color.green(ringColor), Color.blue(ringColor)))
            }
        }
        val halo1 = View(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.argb(44, Color.red(ringColor), Color.green(ringColor), Color.blue(ringColor)))
            }
        }
        holder.addView(halo2, FrameLayout.LayoutParams(outerSize, outerSize, Gravity.CENTER))
        holder.addView(halo1, FrameLayout.LayoutParams(dp(sizeDp + 22), dp(sizeDp + 22), Gravity.CENTER))

        val avatar = createAvatarView(sizeDp, Color.argb(140, 255, 255, 255), 2)
        holder.addView(avatar, FrameLayout.LayoutParams(dp(sizeDp), dp(sizeDp), Gravity.CENTER))

        val a1 = ObjectAnimator.ofPropertyValuesHolder(
            halo1,
            PropertyValuesHolder.ofFloat(View.SCALE_X, 0.96f, 1.10f),
            PropertyValuesHolder.ofFloat(View.SCALE_Y, 0.96f, 1.10f),
            PropertyValuesHolder.ofFloat(View.ALPHA, 0.7f, 0.2f)
        ).apply {
            duration = 1200L
            repeatCount = ValueAnimator.INFINITE
            repeatMode = ValueAnimator.REVERSE
            start()
        }
        val a2 = ObjectAnimator.ofPropertyValuesHolder(
            halo2,
            PropertyValuesHolder.ofFloat(View.SCALE_X, 0.94f, 1.14f),
            PropertyValuesHolder.ofFloat(View.SCALE_Y, 0.94f, 1.14f),
            PropertyValuesHolder.ofFloat(View.ALPHA, 0.55f, 0.08f)
        ).apply {
            duration = 1500L
            repeatCount = ValueAnimator.INFINITE
            repeatMode = ValueAnimator.REVERSE
            start()
        }
        pulseAnimators.add(a1)
        pulseAnimators.add(a2)
        return holder
    }

    private fun createGoogleExpressiveAvatar(sizeDp: Int, lightSurface: Boolean): ImageView {
        val sizePx = dp(sizeDp)
        val tintCol = if (lightSurface) Color.parseColor("#C2D4EA") else Color.parseColor("#574E49")
        val bmp = ToolerCloneEngine.loadGoogleExpressiveScallopedBitmap(
            dpPath, callerName, accentHex, sizePx * 2, tintCol
        )
        return ImageView(this).apply {
            layoutParams = LinearLayout.LayoutParams(sizePx, sizePx)
            setImageBitmap(bmp)
            scaleType = ImageView.ScaleType.FIT_CENTER
        }
    }

    // =========================================================================
    // 1. GOOGLE DIALER UI (MATERIAL 3 EXPRESSIVE - LIGHT & DARK)
    // =========================================================================

    private fun buildGoogleIncomingView(lightSurface: Boolean, topPad: Int, botPad: Int): View {
        val textCol = if (lightSurface) Color.parseColor("#1F1F1F") else Color.parseColor("#F4EFEA")
        val subCol = if (lightSurface) Color.parseColor("#5F6368") else Color.parseColor("#BFB6B0")
        val pillTrackBg = if (lightSurface) Color.parseColor("#E3E8F2") else Color.parseColor("#2E2826")
        val chipBg = if (lightSurface) Color.parseColor("#FFFFFF") else Color.parseColor("#2E2826")
        val chipStroke = if (lightSurface) Color.parseColor("#E2E6F0") else Color.parseColor("#3E3734")

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(24), topPad + dp(20), dp(24), botPad + dp(20))
        }

        // Authentic Android Phone Incoming Status Label
        root.addView(TextView(this).apply {
            text = "Incoming call"
            textSize = 14f
            setTextColor(subCol)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            letterSpacing = 0.02f
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, dp(12))
        })

        // Caller Name & Number at Top (Google Dialer Material 3 Expressive)
        root.addView(TextView(this).apply {
            text = callerName
            textSize = 32f
            setTextColor(textCol)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
        })
        root.addView(TextView(this).apply {
            text = "$callerSubtitle • $callerNumber"
            textSize = 14.5f
            setTextColor(subCol)
            gravity = Gravity.CENTER
            setPadding(0, dp(6), 0, 0)
        })

        root.addView(Space(dp(34)))

        // Material 3 Expressive 10-Lobe Scalloped Avatar
        root.addView(createGoogleExpressiveAvatar(160, lightSurface))

        if (!statusBannerText.isNullOrBlank()) {
            root.addView(TextView(this).apply {
                text = statusBannerText
                textSize = 12.5f
                setTextColor(if (lightSurface) Color.parseColor("#146C2E") else Color.parseColor("#A7F3D0"))
                gravity = Gravity.CENTER
                setPadding(dp(14), dp(8), dp(14), dp(8))
                background = roundedShape(
                    if (lightSurface) Color.parseColor("#DCFCE7") else Color.parseColor("#3310B981"),
                    16
                )
            }, LinearLayout.LayoutParams(-2, -2).apply { topMargin = dp(18) })
        }

        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        // Quick Pills ("Urgent?" & "Message" — matches Images 5 & 6)
        val chipRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        chipRow.addView(buildGoogleMiniChip("Urgent?", ToolerCallIconDrawable.Kind.ALARM, chipBg, chipStroke, textCol) {
            statusBannerText = "Marked as Urgent call"
            renderCurrentPhase()
        })
        chipRow.addView(View(this), LinearLayout.LayoutParams(dp(10), 1))
        chipRow.addView(buildGoogleMiniChip("Message", ToolerCallIconDrawable.Kind.MESSAGE, chipBg, chipStroke, textCol) {
            showQuickReplyModal()
        })
        root.addView(chipRow, LinearLayout.LayoutParams(-2, -2).apply { bottomMargin = dp(20) })

        // Material 3 Expressive Horizontal Pill Slider (Decline <-- [Phone Thumb] --> Answer)
        root.addView(buildGoogleExpressiveSlider(pillTrackBg, textCol), LinearLayout.LayoutParams(-1, dp(76)).apply {
            bottomMargin = dp(12)
        })

        return root
    }

    private fun buildGoogleExpressiveSlider(trackColor: Int, labelColor: Int): FrameLayout {
        val track = FrameLayout(this).apply {
            background = roundedShape(trackColor, 38)
            clipChildren = true
        }
        val tintOverlay = View(this).apply {
            background = roundedShape(Color.TRANSPARENT, 38)
            alpha = 0f
        }
        track.addView(tintOverlay, FrameLayout.LayoutParams(-1, -1))

        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(22), 0, dp(22), 0)
        }
        val declineTv = TextView(this).apply {
            text = "‹  Decline"
            textSize = 15.5f
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            setTextColor(labelColor)
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
            setOnClickListener { declineCall() }
        }
        val answerTv = TextView(this).apply {
            text = "Answer  ›"
            textSize = 15.5f
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            setTextColor(labelColor)
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            setOnClickListener { answerCall() }
        }
        row.addView(declineTv, LinearLayout.LayoutParams(0, -1, 1f))
        row.addView(answerTv, LinearLayout.LayoutParams(0, -1, 1f))
        track.addView(row, FrameLayout.LayoutParams(-1, -1))

        val thumbW = dp(86)
        val thumbH = dp(58)
        val thumbBg = roundedShape(Color.WHITE, 29)
        val thumb = FrameLayout(this).apply {
            background = thumbBg
            elevation = dpF(4f)
        }
        val thumbIconView = ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.PHONE_ANSWER, Color.parseColor("#146C2E")))
        }
        thumb.addView(thumbIconView, FrameLayout.LayoutParams(dp(26), dp(26), Gravity.CENTER))
        track.addView(thumb, FrameLayout.LayoutParams(thumbW, thumbH, Gravity.CENTER))

        val gentlePulse = ObjectAnimator.ofPropertyValuesHolder(
            thumb,
            PropertyValuesHolder.ofFloat(View.SCALE_X, 1.0f, 1.05f),
            PropertyValuesHolder.ofFloat(View.SCALE_Y, 1.0f, 1.05f)
        ).apply {
            duration = 950L
            repeatCount = ValueAnimator.INFINITE
            repeatMode = ValueAnimator.REVERSE
            start()
        }
        pulseAnimators.add(gentlePulse)

        var startX = 0f
        var crossedThreshold = false
        thumb.setOnTouchListener { v, ev ->
            val maxOffset = ((track.width - thumbW) / 2f - dpF(8f)).coerceAtLeast(dpF(56f))
            val threshold = maxOffset * 0.48f
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    startX = ev.rawX
                    crossedThreshold = false
                    gentlePulse.pause()
                    v.animate().scaleX(1.06f).scaleY(1.06f).setDuration(90).start()
                    try { v.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK) } catch (_: Exception) {}
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (ev.rawX - startX).coerceIn(-maxOffset, maxOffset)
                    v.translationX = dx
                    val frac = (abs(dx) / threshold).coerceIn(0f, 1f)
                    if (dx >= 0f) {
                        tintOverlay.background = roundedShape(Color.parseColor("#188038"), 38)
                        tintOverlay.alpha = frac * 0.28f
                        thumbBg.setColor(blendColors(Color.WHITE, Color.parseColor("#188038"), frac))
                        thumbIconView.rotation = 0f
                        thumbIconView.setImageDrawable(
                            ToolerCallIconDrawable(
                                ToolerCallIconDrawable.Kind.PHONE_ANSWER,
                                blendColors(Color.parseColor("#146C2E"), Color.WHITE, frac)
                            )
                        )
                        declineTv.alpha = (1f - frac * 0.7f)
                        answerTv.alpha = 1f
                    } else {
                        tintOverlay.background = roundedShape(Color.parseColor("#D93025"), 38)
                        tintOverlay.alpha = frac * 0.28f
                        thumbBg.setColor(blendColors(Color.WHITE, Color.parseColor("#D93025"), frac))
                        thumbIconView.setImageDrawable(
                            ToolerCallIconDrawable(
                                ToolerCallIconDrawable.Kind.PHONE_HANGUP,
                                blendColors(Color.parseColor("#D93025"), Color.WHITE, frac)
                            )
                        )
                        answerTv.alpha = (1f - frac * 0.7f)
                        declineTv.alpha = 1f
                    }
                    val nowCrossed = abs(dx) >= threshold
                    if (nowCrossed && !crossedThreshold) {
                        crossedThreshold = true
                        try { v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY) } catch (_: Exception) {}
                    } else if (!nowCrossed) {
                        crossedThreshold = false
                    }
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val dx = ev.rawX - startX
                    when {
                        dx >= threshold -> answerCall()
                        dx <= -threshold -> declineCall()
                        abs(dx) < dpF(10f) -> answerCall()
                        else -> {
                            v.animate().translationX(0f).scaleX(1f).scaleY(1f).setDuration(180).start()
                            tintOverlay.animate().alpha(0f).setDuration(180).start()
                            thumbBg.setColor(Color.WHITE)
                            thumbIconView.setImageDrawable(
                                ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.PHONE_ANSWER, Color.parseColor("#146C2E"))
                            )
                            declineTv.alpha = 1f
                            answerTv.alpha = 1f
                            gentlePulse.resume()
                        }
                    }
                    true
                }
                else -> false
            }
        }
        return track
    }

    private fun blendColors(from: Int, to: Int, ratio: Float): Int {
        val t = ratio.coerceIn(0f, 1f)
        val a = (Color.alpha(from) + (Color.alpha(to) - Color.alpha(from)) * t).toInt()
        val r = (Color.red(from) + (Color.red(to) - Color.red(from)) * t).toInt()
        val g = (Color.green(from) + (Color.green(to) - Color.green(from)) * t).toInt()
        val b = (Color.blue(from) + (Color.blue(to) - Color.blue(from)) * t).toInt()
        return Color.argb(a, r, g, b)
    }

    private fun buildGoogleConnectedView(lightSurface: Boolean, topPad: Int, botPad: Int): View {
        val textCol = if (lightSurface) Color.parseColor("#1F1F1F") else Color.parseColor("#F4EFEA")
        val subCol = if (lightSurface) Color.parseColor("#5F6368") else Color.parseColor("#BFB6B0")
        val dockColor = if (lightSurface) Color.parseColor("#E9EEF6") else Color.parseColor("#23201F")
        val tileNormalBg = if (lightSurface) Color.parseColor("#FFFFFF") else Color.parseColor("#1B1918")
        val tileActiveBg = if (lightSurface) Color.parseColor("#0B57D0") else Color.WHITE
        val tileActiveFg = if (lightSurface) Color.WHITE else Color.parseColor("#111111")

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(0, topPad + dp(18), 0, 0)
        }

        // Top Live Timer + Rec badge
        val topRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(22), 0, dp(22), 0)
        }
        val timerTv = TextView(this).apply {
            text = if (isOnHold) "On hold · ${formatDuration(callSeconds)}" else formatDuration(callSeconds)
            textSize = 14.5f
            setTextColor(if (isOnHold) Color.parseColor("#D97706") else subCol)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        }
        timerTextView = timerTv
        topRow.addView(timerTv)

        val recTv = TextView(this).apply {
            text = "● REC ${formatDuration(recSeconds)}"
            textSize = 11.5f
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(10), dp(4), dp(10), dp(4))
            background = roundedShape(Color.parseColor("#DC2626"), 16)
            visibility = if (isRecording) View.VISIBLE else View.GONE
        }
        recBadgeView = recTv
        topRow.addView(recTv, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = dp(10) })
        root.addView(topRow)

        root.addView(Space(dp(8)))
        root.addView(TextView(this).apply {
            text = callerName
            textSize = 29f
            setTextColor(textCol)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setPadding(dp(24), 0, dp(24), 0)
        })
        root.addView(TextView(this).apply {
            text = if (isSecondLineActive) "$callerNumber • 2nd Line: $secondLineLabel" else "$callerSubtitle • $callerNumber"
            textSize = 14f
            setTextColor(subCol)
            gravity = Gravity.CENTER
            setPadding(dp(24), dp(4), dp(24), 0)
        })

        root.addView(Space(dp(28)))
        root.addView(createGoogleExpressiveAvatar(142, lightSurface))

        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        // Google Dialer Expressive Bottom Dock (Keypad | Mute | Speaker | More + Red End Pill)
        val dock = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(18), dp(22), dp(18), botPad + dp(20))
            background = GradientDrawable().apply {
                setColor(dockColor)
                cornerRadii = floatArrayOf(dpF(30f), dpF(30f), dpF(30f), dpF(30f), 0f, 0f, 0f, 0f)
            }
        }

        val btnRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        btnRow.addView(
            buildGoogleControlTile("Keypad", ToolerCallIconDrawable.Kind.KEYPAD, isKeypadOpen, tileNormalBg, textCol, tileActiveBg, tileActiveFg) { toggleKeypad() },
            LinearLayout.LayoutParams(0, -2, 1f)
        )
        btnRow.addView(
            buildGoogleControlTile(if (isMuted) "Muted" else "Mute", if (isMuted) ToolerCallIconDrawable.Kind.MIC_OFF else ToolerCallIconDrawable.Kind.MIC, isMuted, tileNormalBg, textCol, tileActiveBg, tileActiveFg) { toggleMute() },
            LinearLayout.LayoutParams(0, -2, 1f)
        )
        btnRow.addView(
            buildGoogleControlTile("Speaker", ToolerCallIconDrawable.Kind.SPEAKER, isSpeaker, tileNormalBg, textCol, tileActiveBg, tileActiveFg) { toggleSpeaker() },
            LinearLayout.LayoutParams(0, -2, 1f)
        )
        btnRow.addView(
            buildGoogleControlTile("More", ToolerCallIconDrawable.Kind.MORE_GRID, isMoreOpen || isOnHold || isRecording || isBluetoothRouted || isSecondLineActive, tileNormalBg, textCol, tileActiveBg, tileActiveFg) { showInCallMoreModal() },
            LinearLayout.LayoutParams(0, -2, 1f)
        )
        dock.addView(btnRow, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(24) })

        val endBtn = FrameLayout(this).apply {
            background = roundedShape(Color.parseColor("#DC362E"), 34)
            setOnClickListener { endActiveCall() }
        }
        endBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.PHONE_HANGUP, Color.WHITE))
        }, FrameLayout.LayoutParams(dp(28), dp(28), Gravity.CENTER))
        dock.addView(endBtn, LinearLayout.LayoutParams(dp(150), dp(62)))

        root.addView(dock, LinearLayout.LayoutParams(-1, -2))
        return root
    }

    // =========================================================================
    // 2. APPLE iOS CALL UI (DARK & LIGHT - MATCHES UPLOADED iOS SCREENSHOTS)
    // =========================================================================

    private fun buildAppleIncomingView(lightSurface: Boolean, topPad: Int, botPad: Int): View {
        val textCol = if (lightSurface) Color.parseColor("#1C1C1E") else Color.WHITE
        val subCol = if (lightSurface) Color.parseColor("#6E6E73") else Color.parseColor("#B3FFFFFF")
        val haloCol = if (lightSurface) Color.parseColor("#94A3B8") else Color.WHITE

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(24), topPad + dp(20), dp(24), botPad + dp(20))
        }

        root.addView(TextView(this).apply {
            text = callerSubtitle
            textSize = 15f
            setTextColor(subCol)
            gravity = Gravity.CENTER
        })

        root.addView(TextView(this).apply {
            text = callerName
            textSize = 35f
            setTextColor(textCol)
            typeface = Typeface.create("sans-serif-light", Typeface.NORMAL)
            gravity = Gravity.CENTER
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            setPadding(0, dp(4), 0, 0)
        })

        root.addView(TextView(this).apply {
            text = callerNumber
            textSize = 16f
            setTextColor(subCol)
            gravity = Gravity.CENTER
            setPadding(0, dp(4), 0, 0)
        })

        root.addView(Space(dp(26)))
        root.addView(createHaloAvatar(112, haloCol))

        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        // Remind Me & Message iOS translucent buttons
        val quickRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        quickRow.addView(buildAppleMiniAction("Remind Me", ToolerCallIconDrawable.Kind.ALARM, textCol) {
            declineCall("Reminder set for 1 hour")
        }, LinearLayout.LayoutParams(0, -2, 1f))
        quickRow.addView(buildAppleMiniAction("Message", ToolerCallIconDrawable.Kind.MESSAGE, textCol) {
            showQuickReplyModal()
        }, LinearLayout.LayoutParams(0, -2, 1f))
        root.addView(quickRow, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(24) })

        // Authentic iOS "slide to answer" track + accessible labeled Decline circle
        val bottomPair = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val declineCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        val declineCircle = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#FF3B30"))
            }
            elevation = dpF(3f)
            setOnClickListener { declineCall() }
        }
        declineCircle.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.PHONE_HANGUP, Color.WHITE))
        }, FrameLayout.LayoutParams(dp(26), dp(26), Gravity.CENTER))
        declineCol.addView(declineCircle, LinearLayout.LayoutParams(dp(64), dp(64)))
        declineCol.addView(TextView(this).apply {
            text = "Decline"
            textSize = 11.5f
            setTextColor(subCol)
            gravity = Gravity.CENTER
            setPadding(0, dp(6), 0, 0)
        })
        bottomPair.addView(declineCol, LinearLayout.LayoutParams(-2, -2).apply { rightMargin = dp(12) })

        val sliderWrap = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        sliderWrap.addView(buildAppleSlideToAnswer(lightSurface, textCol), LinearLayout.LayoutParams(-1, dp(64)))
        sliderWrap.addView(TextView(this).apply {
            text = " "
            textSize = 11.5f
            setPadding(0, dp(6), 0, 0)
        })
        bottomPair.addView(sliderWrap, LinearLayout.LayoutParams(0, -2, 1f))
        root.addView(bottomPair, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(6) })

        return root
    }

    private fun buildAppleSlideToAnswer(lightSurface: Boolean, textCol: Int): FrameLayout {
        val trackColor = if (lightSurface) Color.parseColor("#D5D7E0") else Color.parseColor("#38FFFFFF")
        val track = FrameLayout(this).apply {
            background = roundedShape(trackColor, 32)
            clipChildren = true
        }
        val fillOverlay = View(this).apply {
            background = roundedShape(Color.parseColor("#34C759"), 32)
            alpha = 0f
        }
        track.addView(fillOverlay, FrameLayout.LayoutParams(-1, -1))
        val label = TextView(this).apply {
            text = "slide to answer  ›"
            textSize = 16.5f
            typeface = Typeface.create("sans-serif", Typeface.NORMAL)
            setTextColor(if (lightSurface) textCol else Color.parseColor("#E6FFFFFF"))
            gravity = Gravity.CENTER
            setPadding(dp(50), 0, dp(12), 0)
        }
        track.addView(label, FrameLayout.LayoutParams(-1, -1))

        val knobSize = dp(56)
        val margin = dp(4)
        val knob = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(if (lightSurface) Color.parseColor("#34C759") else Color.WHITE)
            }
            elevation = dpF(3f)
        }
        knob.addView(ImageView(this).apply {
            setImageDrawable(
                ToolerCallIconDrawable(
                    ToolerCallIconDrawable.Kind.PHONE_ANSWER,
                    if (lightSurface) Color.WHITE else Color.parseColor("#34C759")
                )
            )
        }, FrameLayout.LayoutParams(dp(25), dp(25), Gravity.CENTER))

        track.addView(knob, FrameLayout.LayoutParams(knobSize, knobSize, Gravity.START or Gravity.CENTER_VERTICAL).apply {
            leftMargin = margin
        })

        // Shimmer alpha animation on text
        val shimmer = ObjectAnimator.ofFloat(label, View.ALPHA, 0.95f, 0.45f).apply {
            duration = 1100L
            repeatCount = ValueAnimator.INFINITE
            repeatMode = ValueAnimator.REVERSE
            start()
        }
        pulseAnimators.add(shimmer)

        var downX = 0f
        var maxSlide = 1f
        var crossed = false
        knob.setOnTouchListener { v, ev ->
            maxSlide = (track.width - knobSize - margin * 2).toFloat().coerceAtLeast(100f)
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = ev.rawX
                    crossed = false
                    shimmer.pause()
                    try { v.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK) } catch (_: Exception) {}
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (ev.rawX - downX).coerceIn(0f, maxSlide)
                    v.translationX = dx
                    val frac = (dx / maxSlide).coerceIn(0f, 1f)
                    label.alpha = (1f - frac * 1.25f).coerceIn(0f, 1f)
                    fillOverlay.alpha = frac * 0.45f
                    if (frac >= 0.50f && !crossed) {
                        crossed = true
                        try { v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY) } catch (_: Exception) {}
                    } else if (frac < 0.50f) {
                        crossed = false
                    }
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val dx = (ev.rawX - downX)
                    if (dx > maxSlide * 0.48f || abs(dx) < dp(10)) {
                        answerCall()
                    } else {
                        v.animate().translationX(0f).setDuration(180).start()
                        label.animate().alpha(0.9f).setDuration(180).start()
                        fillOverlay.animate().alpha(0f).setDuration(180).start()
                        shimmer.resume()
                    }
                    true
                }
                else -> false
            }
        }
        track.setOnClickListener { answerCall() }
        return track
    }

    private fun buildAppleConnectedView(lightSurface: Boolean, topPad: Int, botPad: Int): View {
        val textCol = if (lightSurface) Color.parseColor("#1C1C1E") else Color.WHITE
        val subCol = if (lightSurface) Color.parseColor("#6E6E73") else Color.parseColor("#CCFFFFFF")
        val avatarRing = if (lightSurface) Color.parseColor("#D1D5DB") else Color.argb(120, 255, 255, 255)

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(26), topPad + dp(18), dp(26), botPad + dp(20))
        }

        // Top caller info & compact DP
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val infoCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        infoCol.addView(TextView(this).apply {
            text = callerName
            textSize = 31f
            setTextColor(textCol)
            typeface = Typeface.create("sans-serif-light", Typeface.NORMAL)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        })
        val subRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val timerTv = TextView(this).apply {
            text = if (isOnHold) "On hold · ${formatDuration(callSeconds)}" else formatDuration(callSeconds)
            textSize = 17f
            setTextColor(if (isOnHold) Color.parseColor("#D97706") else subCol)
        }
        timerTextView = timerTv
        subRow.addView(timerTv)
        val recTv = TextView(this).apply {
            text = "● REC ${formatDuration(recSeconds)}"
            textSize = 11.5f
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(8), dp(3), dp(8), dp(3))
            background = roundedShape(Color.parseColor("#FF3B30"), 14)
            visibility = if (isRecording) View.VISIBLE else View.GONE
        }
        recBadgeView = recTv
        subRow.addView(recTv, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = dp(10) })
        infoCol.addView(subRow, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(4) })

        header.addView(infoCol, LinearLayout.LayoutParams(0, -2, 1f))
        header.addView(createAvatarView(58, avatarRing, 1), LinearLayout.LayoutParams(dp(58), dp(58)).apply {
            leftMargin = dp(12)
        })
        root.addView(header, LinearLayout.LayoutParams(-1, -2))

        if (isSecondLineActive) {
            root.addView(TextView(this).apply {
                text = "2nd Line Active: $secondLineLabel"
                textSize = 12.5f
                setTextColor(Color.parseColor("#10B981"))
                setPadding(0, dp(8), 0, 0)
            }, LinearLayout.LayoutParams(-1, -2))
        }

        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        // iOS 3x2 Circular Translucent Grid (mute, keypad, audio, add call, FaceTime/hold, notes)
        val row1 = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row1.addView(buildAppleCircleBtn("mute", if (isMuted) ToolerCallIconDrawable.Kind.MIC_OFF else ToolerCallIconDrawable.Kind.MIC, isMuted, lightSurface) { toggleMute() }, LinearLayout.LayoutParams(0, -2, 1f))
        row1.addView(buildAppleCircleBtn("keypad", ToolerCallIconDrawable.Kind.KEYPAD, isKeypadOpen, lightSurface) { toggleKeypad() }, LinearLayout.LayoutParams(0, -2, 1f))
        row1.addView(buildAppleCircleBtn("audio", ToolerCallIconDrawable.Kind.SPEAKER, isSpeaker, lightSurface) { toggleSpeaker() }, LinearLayout.LayoutParams(0, -2, 1f))

        val row2 = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row2.addView(buildAppleCircleBtn("add call", ToolerCallIconDrawable.Kind.ADD_CALL, isSecondLineActive, lightSurface) { triggerAddCallOverlay() }, LinearLayout.LayoutParams(0, -2, 1f))
        row2.addView(buildAppleCircleBtn(if (isOnHold) "resume" else "hold", ToolerCallIconDrawable.Kind.PAUSE_HOLD, isOnHold, lightSurface) { toggleHold() }, LinearLayout.LayoutParams(0, -2, 1f))
        row2.addView(buildAppleCircleBtn("record", ToolerCallIconDrawable.Kind.RECORD_DOT, isRecording, lightSurface, Color.parseColor("#FF3B30")) { toggleRecord() }, LinearLayout.LayoutParams(0, -2, 1f))

        root.addView(row1, LinearLayout.LayoutParams(-1, -2))
        root.addView(row2, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(20); bottomMargin = dp(28) })

        val bottomRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        bottomRow.addView(buildAppleSmallUtil("Notes", ToolerCallIconDrawable.Kind.NOTES, lightSurface, subCol) { showNotesModal() }, LinearLayout.LayoutParams(0, -2, 1f))

        val endBtn = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#FF3B30"))
            }
            setOnClickListener { endActiveCall() }
        }
        endBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.PHONE_HANGUP, Color.WHITE))
        }, FrameLayout.LayoutParams(dp(30), dp(30), Gravity.CENTER))
        bottomRow.addView(endBtn, LinearLayout.LayoutParams(dp(72), dp(72)))

        bottomRow.addView(buildAppleSmallUtil("Bluetooth", ToolerCallIconDrawable.Kind.BLUETOOTH, lightSurface, subCol) { toggleBluetooth() }, LinearLayout.LayoutParams(0, -2, 1f))
        root.addView(bottomRow, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(8) })

        return root
    }

    // =========================================================================
    // 3. SAMSUNG ONE UI CALL SCREEN (LIGHT & DARK)
    // =========================================================================

    private fun buildSamsungIncomingView(lightSurface: Boolean, topPad: Int, botPad: Int): View {
        val textCol = if (lightSurface) Color.parseColor("#111827") else Color.WHITE
        val subCol = if (lightSurface) Color.parseColor("#64748B") else Color.parseColor("#CBD5E1")
        val pillBg = if (lightSurface) Color.parseColor("#E2E8F0") else Color.parseColor("#2AFFFFFF")

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(24), topPad + dp(18), dp(24), botPad + dp(14))
        }

        val topBadge = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        topBadge.addView(TextView(this).apply {
            text = "Incoming call"
            textSize = 14f
            setTextColor(subCol)
        })
        topBadge.addView(pillBadge("SIM 1", pillBg, textCol), LinearLayout.LayoutParams(-2, -2).apply {
            leftMargin = dp(8)
        })
        root.addView(topBadge)

        root.addView(Space(dp(16)))

        root.addView(TextView(this).apply {
            text = callerName
            textSize = 31f
            setTextColor(textCol)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
        })
        root.addView(TextView(this).apply {
            text = "$callerSubtitle  $callerNumber"
            textSize = 15f
            setTextColor(subCol)
            gravity = Gravity.CENTER
            setPadding(0, dp(4), 0, 0)
        })

        root.addView(Space(dp(28)))
        root.addView(createHaloAvatar(116, Color.parseColor("#0381FE")))

        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        val ringRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        ringRow.addView(buildSamsungRingTarget(
            color = Color.parseColor("#1DB954"),
            iconKind = ToolerCallIconDrawable.Kind.PHONE_ANSWER,
            label = "Answer",
            labelColor = textCol
        ) { answerCall() }, LinearLayout.LayoutParams(0, -2, 1f))

        ringRow.addView(buildSamsungRingTarget(
            color = Color.parseColor("#E53935"),
            iconKind = ToolerCallIconDrawable.Kind.PHONE_HANGUP,
            label = "Decline",
            labelColor = textCol
        ) { declineCall() }, LinearLayout.LayoutParams(0, -2, 1f))

        root.addView(ringRow, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(18) })

        val msgPill = TextView(this).apply {
            text = "Send message"
            textSize = 13.5f
            setTextColor(textCol)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            gravity = Gravity.CENTER
            setPadding(dp(28), dp(11), dp(28), dp(11))
            background = roundedShape(pillBg, 24)
            setOnClickListener { showQuickReplyModal() }
        }
        root.addView(msgPill, LinearLayout.LayoutParams(-2, -2))

        return root
    }

    private fun buildSamsungRingTarget(
        color: Int,
        iconKind: ToolerCallIconDrawable.Kind,
        label: String,
        labelColor: Int = Color.parseColor("#E2E8F0"),
        onTrigger: () -> Unit
    ): LinearLayout {
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        val frame = FrameLayout(this)
        val haloDrawable = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.TRANSPARENT)
            setStroke(dp(2), Color.argb(130, Color.red(color), Color.green(color), Color.blue(color)))
        }
        val halo = View(this).apply {
            background = haloDrawable
        }
        frame.addView(halo, FrameLayout.LayoutParams(dp(96), dp(96), Gravity.CENTER))

        val circle = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(color)
            }
            elevation = dpF(4f)
        }
        circle.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(iconKind, Color.WHITE))
        }, FrameLayout.LayoutParams(dp(28), dp(28), Gravity.CENTER))
        frame.addView(circle, FrameLayout.LayoutParams(dp(64), dp(64), Gravity.CENTER))

        val anim = ObjectAnimator.ofPropertyValuesHolder(
            halo,
            PropertyValuesHolder.ofFloat(View.SCALE_X, 0.85f, 1.16f),
            PropertyValuesHolder.ofFloat(View.SCALE_Y, 0.85f, 1.16f),
            PropertyValuesHolder.ofFloat(View.ALPHA, 0.9f, 0.15f)
        ).apply {
            duration = 1200L
            repeatCount = ValueAnimator.INFINITE
            start()
        }
        pulseAnimators.add(anim)

        var sx = 0f
        var sy = 0f
        var triggeredFeedback = false
        circle.setOnTouchListener { v, ev ->
            val maxDrag = dpF(46f)
            val triggerDist = dpF(32f)
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    sx = ev.rawX
                    sy = ev.rawY
                    triggeredFeedback = false
                    anim.pause()
                    halo.scaleX = 1.0f
                    halo.scaleY = 1.0f
                    halo.alpha = 0.75f
                    v.animate().scaleX(1.08f).scaleY(1.08f).setDuration(90).start()

                    try { v.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK) } catch (_: Exception) {}
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (ev.rawX - sx).coerceIn(-maxDrag, maxDrag)
                    val dy = (ev.rawY - sy).coerceIn(-maxDrag, maxDrag)
                    v.translationX = dx
                    v.translationY = dy
                    val dist = hypot(dx.toDouble(), dy.toDouble()).toFloat()
                    val ratio = (dist / triggerDist).coerceIn(0f, 1f)
                    haloDrawable.setColor(Color.argb((ratio * 70).toInt(), Color.red(color), Color.green(color), Color.blue(color)))
                    halo.scaleX = 1.0f + ratio * 0.25f
                    halo.scaleY = 1.0f + ratio * 0.25f
                    if (dist >= triggerDist && !triggeredFeedback) {
                        triggeredFeedback = true
                        try { v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY) } catch (_: Exception) {}
                    } else if (dist < triggerDist) {
                        triggeredFeedback = false
                    }
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val dist = hypot((ev.rawX - sx).toDouble(), (ev.rawY - sy).toDouble()).toFloat()
                    if (dist > triggerDist || dist < dpF(12f)) {
                        onTrigger()
                    } else {
                        v.animate().translationX(0f).translationY(0f).scaleX(1f).scaleY(1f).setDuration(160).start()
                        haloDrawable.setColor(Color.TRANSPARENT)
                        halo.scaleX = 1f
                        halo.scaleY = 1f
                        anim.resume()
                    }
                    true
                }
                else -> false
            }
        }

        col.addView(frame, LinearLayout.LayoutParams(dp(100), dp(100)))
        col.addView(TextView(this).apply {
            text = label
            textSize = 13f
            setTextColor(labelColor)
            gravity = Gravity.CENTER
            setPadding(0, dp(4), 0, 0)
        })
        return col
    }

    private fun buildSamsungConnectedView(lightSurface: Boolean, topPad: Int, botPad: Int): View {
        val textCol = if (lightSurface) Color.parseColor("#111827") else Color.WHITE
        val subCol = if (lightSurface) Color.parseColor("#64748B") else Color.parseColor("#CBD5E1")
        val panelBg = if (lightSurface) Color.parseColor("#E8EEF9") else Color.parseColor("#24FFFFFF")
        val badgeBg = if (lightSurface) Color.parseColor("#DBE4F3") else Color.parseColor("#24FFFFFF")
        val avatarRing = if (lightSurface) Color.parseColor("#CBD5E1") else Color.argb(130, 255, 255, 255)

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(20), topPad + dp(14), dp(20), botPad + dp(18))
        }

        val statusBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        val timerTv = TextView(this).apply {
            text = if (isOnHold) "On hold · ${formatDuration(callSeconds)}" else "HD  ${formatDuration(callSeconds)}"
            textSize = 13.5f
            setTextColor(
                if (isOnHold) Color.parseColor("#D97706")
                else if (lightSurface) Color.parseColor("#047857")
                else Color.parseColor("#4ADE80")
            )
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(12), dp(5), dp(12), dp(5))
            background = roundedShape(badgeBg, 18)
        }
        timerTextView = timerTv
        statusBar.addView(timerTv)

        val recTv = TextView(this).apply {
            text = "● REC ${formatDuration(recSeconds)}"
            textSize = 12f
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(10), dp(5), dp(10), dp(5))
            background = roundedShape(Color.parseColor("#DC2626"), 18)
            visibility = if (isRecording) View.VISIBLE else View.GONE
        }
        recBadgeView = recTv
        statusBar.addView(recTv, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = dp(8) })
        root.addView(statusBar)

        root.addView(Space(dp(18)))
        root.addView(createAvatarView(82, avatarRing, 2))
        root.addView(Space(dp(12)))

        root.addView(TextView(this).apply {
            text = callerName
            textSize = 27f
            setTextColor(textCol)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        })
        root.addView(TextView(this).apply {
            text = if (isSecondLineActive) "$callerNumber  •  $secondLineLabel" else "$callerSubtitle  $callerNumber"
            textSize = 14f
            setTextColor(subCol)
            gravity = Gravity.CENTER
            setPadding(0, dp(4), 0, 0)
        })

        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(20), dp(14), dp(20))
            background = roundedShape(panelBg, 28)
        }
        val row1 = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row1.addView(buildSamsungCardItem("Record", ToolerCallIconDrawable.Kind.RECORD_DOT, isRecording, lightSurface, Color.parseColor("#EF4444")) { toggleRecord() }, LinearLayout.LayoutParams(0, -2, 1f))
        row1.addView(buildSamsungCardItem(if (isOnHold) "Resume" else "Hold", ToolerCallIconDrawable.Kind.PAUSE_HOLD, isOnHold, lightSurface) { toggleHold() }, LinearLayout.LayoutParams(0, -2, 1f))
        row1.addView(buildSamsungCardItem("Bluetooth", ToolerCallIconDrawable.Kind.BLUETOOTH, isBluetoothRouted, lightSurface) { toggleBluetooth() }, LinearLayout.LayoutParams(0, -2, 1f))

        val row2 = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row2.addView(buildSamsungCardItem("Speaker", ToolerCallIconDrawable.Kind.SPEAKER, isSpeaker, lightSurface) { toggleSpeaker() }, LinearLayout.LayoutParams(0, -2, 1f))
        row2.addView(buildSamsungCardItem(if (isMuted) "Muted" else "Mute", if (isMuted) ToolerCallIconDrawable.Kind.MIC_OFF else ToolerCallIconDrawable.Kind.MIC, isMuted, lightSurface) { toggleMute() }, LinearLayout.LayoutParams(0, -2, 1f))
        row2.addView(buildSamsungCardItem("Keypad", ToolerCallIconDrawable.Kind.KEYPAD, isKeypadOpen, lightSurface) { toggleKeypad() }, LinearLayout.LayoutParams(0, -2, 1f))

        panel.addView(row1)
        panel.addView(row2, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(18) })
        root.addView(panel, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(24) })

        val bottomRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        bottomRow.addView(buildAppleSmallUtil("Add call", ToolerCallIconDrawable.Kind.ADD_CALL, lightSurface, subCol) { triggerAddCallOverlay() }, LinearLayout.LayoutParams(0, -2, 1f))
        val endBtn = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#E53935"))
            }
            setOnClickListener { endActiveCall() }
        }
        endBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.PHONE_HANGUP, Color.WHITE))
        }, FrameLayout.LayoutParams(dp(28), dp(28), Gravity.CENTER))
        bottomRow.addView(endBtn, LinearLayout.LayoutParams(dp(68), dp(68)))

        bottomRow.addView(buildAppleSmallUtil("Notes", ToolerCallIconDrawable.Kind.NOTES, lightSurface, subCol) { showNotesModal() }, LinearLayout.LayoutParams(0, -2, 1f))
        root.addView(bottomRow, LinearLayout.LayoutParams(-1, -2))
        return root
    }

    // =========================================================================
    // 4. TOOLER STATIONERY SIGNATURE UI ("khud app ke jaissa")
    // =========================================================================

    private fun buildToolerIncomingView(lightSurface: Boolean, topPad: Int, botPad: Int): View {
        val textCol = if (lightSurface) Color.parseColor("#181826") else Color.WHITE
        val subCol = if (lightSurface) Color.parseColor("#64748B") else Color.parseColor("#94A3B8")
        val cardCol = if (lightSurface) Color.WHITE else Color.parseColor("#1B1E2C")
        val borderCol = if (lightSurface) Color.parseColor("#E2DCCF") else Color.parseColor("#2E3348")
        val accent = ToolerCloneEngine.parseColorSafe(accentHex, Color.parseColor("#A855F7"))

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(22), topPad + dp(18), dp(22), botPad + dp(20))
        }

        // Carrier / HD Incoming Tag
        root.addView(TextView(this).apply {
            text = "HD VOICE  •  INCOMING CALL"
            textSize = 11f
            typeface = Typeface.MONOSPACE
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(accent)
            setPadding(dp(14), dp(7), dp(14), dp(7))
            background = roundedBorderedShape(
                Color.argb(26, Color.red(accent), Color.green(accent), Color.blue(accent)),
                Color.argb(120, Color.red(accent), Color.green(accent), Color.blue(accent)),
                18
            )
        })

        root.addView(Space(dp(28)))

        // Framed Stationery Card
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(22), dp(28), dp(22), dp(26))
            background = roundedBorderedShape(cardCol, borderCol, 28, 2)
        }
        card.addView(createHaloAvatar(112, accent))
        card.addView(Space(dp(18)))
        card.addView(TextView(this).apply {
            text = callerName
            textSize = 28f
            setTextColor(textCol)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
        })
        card.addView(TextView(this).apply {
            text = "$callerSubtitle · $callerNumber"
            textSize = 14f
            typeface = Typeface.MONOSPACE
            setTextColor(subCol)
            gravity = Gravity.CENTER
            setPadding(0, dp(6), 0, 0)
        })
        root.addView(card, LinearLayout.LayoutParams(-1, -2))

        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        // Quick message pill
        val quickBtn = TextView(this).apply {
            text = "Quick Reply Message"
            textSize = 13f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(textCol)
            setPadding(dp(20), dp(10), dp(20), dp(10))
            background = roundedBorderedShape(cardCol, borderCol, 20, 1)
            setOnClickListener { showQuickReplyModal() }
        }
        root.addView(quickBtn, LinearLayout.LayoutParams(-2, -2).apply { bottomMargin = dp(20) })

        // Decline & Answer Stationery Pills
        val btnRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        btnRow.addView(buildPillAction(
            label = "Decline",
            bgColor = Color.parseColor("#EF4444"),
            iconKind = ToolerCallIconDrawable.Kind.PHONE_HANGUP,
            swipeUpToTrigger = false,
            textColor = textCol
        ) { declineCall() }, LinearLayout.LayoutParams(0, -2, 1f).apply { rightMargin = dp(16) })

        btnRow.addView(buildPillAction(
            label = "Answer",
            bgColor = Color.parseColor("#10B981"),
            iconKind = ToolerCallIconDrawable.Kind.PHONE_ANSWER,
            swipeUpToTrigger = true,
            textColor = textCol
        ) { answerCall() }, LinearLayout.LayoutParams(0, -2, 1f).apply { leftMargin = dp(16) })

        root.addView(btnRow, LinearLayout.LayoutParams(-1, -2))
        return root
    }

    private fun buildToolerConnectedView(lightSurface: Boolean, topPad: Int, botPad: Int): View {
        val textCol = if (lightSurface) Color.parseColor("#181826") else Color.WHITE
        val subCol = if (lightSurface) Color.parseColor("#64748B") else Color.parseColor("#94A3B8")
        val cardCol = if (lightSurface) Color.WHITE else Color.parseColor("#1B1E2C")
        val borderCol = if (lightSurface) Color.parseColor("#E2DCCF") else Color.parseColor("#2E3348")
        val accent = ToolerCloneEngine.parseColorSafe(accentHex, Color.parseColor("#A855F7"))

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(22), topPad + dp(14), dp(22), botPad + dp(20))
        }

        val topRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        val timerTv = TextView(this).apply {
            text = if (isOnHold) "ON HOLD · ${formatDuration(callSeconds)}" else "CONNECTED · ${formatDuration(callSeconds)}"
            textSize = 12f
            typeface = Typeface.MONOSPACE
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(if (isOnHold) Color.parseColor("#F59E0B") else Color.parseColor("#10B981"))
            setPadding(dp(14), dp(6), dp(14), dp(6))
            background = roundedBorderedShape(cardCol, borderCol, 18, 1)
        }
        timerTextView = timerTv
        topRow.addView(timerTv)

        val recTv = TextView(this).apply {
            text = "● REC ${formatDuration(recSeconds)}"
            textSize = 11.5f
            typeface = Typeface.MONOSPACE
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(Color.WHITE)
            setPadding(dp(10), dp(6), dp(10), dp(6))
            background = roundedShape(Color.parseColor("#EF4444"), 18)
            visibility = if (isRecording) View.VISIBLE else View.GONE
        }
        recBadgeView = recTv
        topRow.addView(recTv, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = dp(8) })
        root.addView(topRow)

        root.addView(Space(dp(18)))
        root.addView(createAvatarView(84, accent, 2))
        root.addView(Space(dp(12)))

        root.addView(TextView(this).apply {
            text = callerName
            textSize = 26f
            setTextColor(textCol)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        })
        root.addView(TextView(this).apply {
            text = if (isSecondLineActive) "$callerNumber · 2nd Line: $secondLineLabel" else "$callerSubtitle · $callerNumber"
            textSize = 13.5f
            typeface = Typeface.MONOSPACE
            setTextColor(subCol)
            gravity = Gravity.CENTER
            setPadding(0, dp(4), 0, 0)
        })

        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        // Tooler 3x2 Stationery Action Card Grid
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(14), dp(12), dp(14))
            background = roundedBorderedShape(cardCol, borderCol, 24, 2)
        }
        val row1 = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row1.addView(buildToolerActionTile("Keypad", ToolerCallIconDrawable.Kind.KEYPAD, isKeypadOpen, textCol, borderCol, accent) { toggleKeypad() })
        row1.addView(buildToolerActionTile(if (isMuted) "Muted" else "Mute", if (isMuted) ToolerCallIconDrawable.Kind.MIC_OFF else ToolerCallIconDrawable.Kind.MIC, isMuted, textCol, borderCol, accent) { toggleMute() })
        row1.addView(buildToolerActionTile("Speaker", ToolerCallIconDrawable.Kind.SPEAKER, isSpeaker, textCol, borderCol, accent) { toggleSpeaker() })

        val row2 = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        row2.addView(buildToolerActionTile(if (isOnHold) "Resume" else "Hold", ToolerCallIconDrawable.Kind.PAUSE_HOLD, isOnHold, textCol, borderCol, accent) { toggleHold() })
        row2.addView(buildToolerActionTile(if (isRecording) "Rec On" else "Record", ToolerCallIconDrawable.Kind.RECORD_DOT, isRecording, textCol, borderCol, Color.parseColor("#EF4444")) { toggleRecord() })
        row2.addView(buildToolerActionTile("More", ToolerCallIconDrawable.Kind.MORE_GRID, isBluetoothRouted || isSecondLineActive, textCol, borderCol, accent) { showInCallMoreModal() })

        panel.addView(row1)
        panel.addView(row2, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(10) })
        root.addView(panel, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(22) })

        val endBtn = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            background = roundedShape(Color.parseColor("#EF4444"), 28)
            setOnClickListener { endActiveCall() }
        }
        endBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.PHONE_HANGUP, Color.WHITE))
        }, LinearLayout.LayoutParams(dp(24), dp(24)))
        endBtn.addView(TextView(this).apply {
            text = "  END CALL"
            textSize = 14.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
        })
        root.addView(endBtn, LinearLayout.LayoutParams(dp(190), dp(58)))

        return root
    }

    // =========================================================================
    // INTERACTIVE DTMF KEYPAD OVERLAY (SHARED ACROSS ALL 4 UIS)
    // =========================================================================

    private fun buildKeypadOverlayView(lightSurface: Boolean, topPad: Int, botPad: Int): View {
        val textCol = if (lightSurface) Color.parseColor("#181826") else Color.WHITE
        val subCol = if (lightSurface) Color.parseColor("#64748B") else Color.parseColor("#CBD5E1")
        val keyBg = if (lightSurface) Color.WHITE else Color.parseColor("#2AFFFFFF")
        val keyBorder = if (lightSurface) Color.parseColor("#D8D1C2") else Color.TRANSPARENT

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(26), topPad + dp(14), dp(26), botPad + dp(18))
        }

        // Top caller & live timer strip
        val timerTv = TextView(this).apply {
            text = "$callerName  •  ${formatDuration(callSeconds)}"
            textSize = 14.5f
            setTextColor(subCol)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        }
        timerTextView = timerTv
        root.addView(timerTv)

        root.addView(Space(dp(14)))

        // Entered DTMF digits display + Backspace
        val digitsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(14), dp(8), dp(14), dp(8))
        }
        val digitsTv = TextView(this).apply {
            text = dtmfTyped.toString()
            hint = "Enter digits"
            setHintTextColor(Color.argb(90, Color.red(textCol), Color.green(textCol), Color.blue(textCol)))
            textSize = 30f
            setTextColor(textCol)
            typeface = Typeface.create("sans-serif-light", Typeface.NORMAL)
            gravity = Gravity.CENTER
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.START
        }
        dtmfInputView = digitsTv
        digitsRow.addView(digitsTv, LinearLayout.LayoutParams(0, -2, 1f))

        val bsBtn = ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.BACKSPACE, textCol))
            setPadding(dp(8), dp(8), dp(8), dp(8))
            setOnClickListener {
                if (dtmfTyped.isNotEmpty()) {
                    dtmfTyped.deleteCharAt(dtmfTyped.length - 1)
                    digitsTv.text = dtmfTyped.toString()
                }
            }
        }
        digitsRow.addView(bsBtn, LinearLayout.LayoutParams(dp(40), dp(40)))
        root.addView(digitsRow, LinearLayout.LayoutParams(-1, dp(56)))

        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        val rows = listOf(
            listOf("1" to "", "2" to "ABC", "3" to "DEF"),
            listOf("4" to "GHI", "5" to "JKL", "6" to "MNO"),
            listOf("7" to "PQRS", "8" to "TUV", "9" to "WXYZ"),
            listOf("*" to "", "0" to "+", "#" to "")
        )

        for (r in rows) {
            val rowLayout = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER
            }
            for ((digit, letters) in r) {
                val cell = LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER
                    background = GradientDrawable().apply {
                        shape = GradientDrawable.OVAL
                        setColor(keyBg)
                        if (keyBorder != Color.TRANSPARENT) setStroke(dp(1), keyBorder)
                    }
                    setOnClickListener { playDtmfDigit(digit) }
                }
                cell.addView(TextView(this).apply {
                    text = digit
                    textSize = 26f
                    setTextColor(textCol)
                    typeface = Typeface.create("sans-serif", Typeface.NORMAL)
                    gravity = Gravity.CENTER
                })
                if (letters.isNotEmpty()) {
                    cell.addView(TextView(this).apply {
                        text = letters
                        textSize = 9.5f
                        setTextColor(subCol)
                        letterSpacing = 0.12f
                        gravity = Gravity.CENTER
                    })
                }
                rowLayout.addView(cell, LinearLayout.LayoutParams(dp(74), dp(74)).apply {
                    setMargins(dp(10), dp(6), dp(10), dp(6))
                })
            }
            root.addView(rowLayout)
        }

        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        // Bottom row: Speaker shortcut | Red End Call | Hide Keypad
        val bottomRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        bottomRow.addView(TextView(this).apply {
            text = if (isSpeaker) "Speaker On" else "Speaker"
            textSize = 13.5f
            setTextColor(if (isSpeaker) Color.parseColor("#60A5FA") else textCol)
            gravity = Gravity.CENTER
            setOnClickListener { toggleSpeaker() }
        }, LinearLayout.LayoutParams(0, dp(48), 1f))

        val endBtn = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#EA4335"))
            }
            setOnClickListener { endActiveCall() }
        }
        endBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.PHONE_HANGUP, Color.WHITE))
        }, FrameLayout.LayoutParams(dp(28), dp(28), Gravity.CENTER))
        bottomRow.addView(endBtn, LinearLayout.LayoutParams(dp(66), dp(66)))

        bottomRow.addView(TextView(this).apply {
            text = "Hide"
            textSize = 14.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(textCol)
            gravity = Gravity.CENTER
            setOnClickListener { toggleKeypad() }
        }, LinearLayout.LayoutParams(0, dp(48), 1f))

        root.addView(bottomRow, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(6) })
        return root
    }

    // =========================================================================
    // CALL ENDED SCREEN
    // =========================================================================

    private fun buildEndedView(lightSurface: Boolean, topPad: Int, botPad: Int): View {
        val textCol = if (lightSurface) Color.parseColor("#181826") else Color.WHITE
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(24), topPad, dp(24), botPad)
        }
        root.addView(createAvatarView(96, Color.parseColor("#EF4444"), 2))
        root.addView(Space(dp(18)))
        root.addView(TextView(this).apply {
            text = callerName
            textSize = 26f
            setTextColor(textCol)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        })
        root.addView(TextView(this).apply {
            text = "Call ended  •  ${formatDuration(callSeconds)}"
            textSize = 15f
            setTextColor(Color.parseColor("#F87171"))
            gravity = Gravity.CENTER
            setPadding(0, dp(8), 0, 0)
        })
        return root
    }

    // =========================================================================
    // MODALS: QUICK SMS REPLY, IN-CALL MORE SHEET, NOTES, ADD CALL
    // =========================================================================

    private fun showQuickReplyModal() {
        val replies = listOf(
            "Can't talk right now. What's up?",
            "I'll call you back in a few minutes.",
            "In a meeting right now, text me.",
            "On my way!"
        )
        showBottomModal("Send quick message") { body ->
            for (msg in replies) {
                val item = TextView(this).apply {
                    text = msg
                    textSize = 14.5f
                    setTextColor(Color.WHITE)
                    setPadding(dp(16), dp(14), dp(16), dp(14))
                    background = roundedShape(Color.parseColor("#2A2D3E"), 14)
                    setOnClickListener { declineCall(msg) }
                }
                body.addView(item, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(8) })
            }
        }
    }

    private fun showInCallMoreModal() {
        isMoreOpen = true
        showBottomModal("Call options") { body ->
            val items = listOf(
                Triple(
                    if (isBluetoothRouted) "Bluetooth Audio (Connected)" else "Route via Bluetooth Audio",
                    ToolerCallIconDrawable.Kind.BLUETOOTH,
                    { overlayContainer.removeAllViews(); isMoreOpen = false; toggleBluetooth() }
                ),
                Triple(
                    if (isSecondLineActive) "End 2nd Call ($secondLineLabel)" else "Add Call / Conference",
                    ToolerCallIconDrawable.Kind.ADD_CALL,
                    { overlayContainer.removeAllViews(); isMoreOpen = false; triggerAddCallOverlay() }
                ),
                Triple(
                    "In-Call Notes Scratchpad",
                    ToolerCallIconDrawable.Kind.NOTES,
                    { overlayContainer.removeAllViews(); isMoreOpen = false; showNotesModal() }
                ),
                Triple(
                    "Switch to Video Preview",
                    ToolerCallIconDrawable.Kind.VIDEO,
                    {
                        overlayContainer.removeAllViews()
                        isMoreOpen = false
                        Toast.makeText(this, "Video stream unavailable on voice channel", Toast.LENGTH_SHORT).show()
                    }
                )
            )
            for ((title, kind, action) in items) {
                val row = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(14), dp(14), dp(14), dp(14))
                    background = roundedShape(Color.parseColor("#2A2D3E"), 14)
                    setOnClickListener { action() }
                }
                row.addView(ImageView(this).apply {
                    setImageDrawable(ToolerCallIconDrawable(kind, Color.WHITE))
                }, LinearLayout.LayoutParams(dp(22), dp(22)))
                row.addView(TextView(this).apply {
                    text = title
                    textSize = 14.5f
                    setTextColor(Color.WHITE)
                    setPadding(dp(12), 0, 0, 0)
                })
                body.addView(row, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(8) })
            }
        }
    }

    private fun showQuickAddCallModal() {
        showBottomModal("Add 2nd call") { body ->
            val input = EditText(this).apply {
                hint = "Enter name or number"
                setHintTextColor(Color.parseColor("#94A3B8"))
                setTextColor(Color.WHITE)
                setText("+91 98111 22334")
                setPadding(dp(14), dp(12), dp(14), dp(12))
                background = roundedShape(Color.parseColor("#2A2D3E"), 12)
            }
            body.addView(input, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(12) })

            val dialBtn = TextView(this).apply {
                text = "Dial & Hold Current Call"
                textSize = 14.5f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(Color.WHITE)
                gravity = Gravity.CENTER
                setPadding(dp(16), dp(14), dp(16), dp(14))
                background = roundedShape(Color.parseColor("#10B981"), 14)
                setOnClickListener {
                    secondLineLabel = input.text.toString().trim().ifEmpty { "Conference Line" }
                    isSecondLineActive = true
                    isOnHold = false
                    overlayContainer.removeAllViews()
                    Toast.makeText(this@ToolerFakeCallActivity, "Connected 2nd line: $secondLineLabel", Toast.LENGTH_SHORT).show()
                    renderCurrentPhase()
                }
            }
            body.addView(dialBtn, LinearLayout.LayoutParams(-1, -2))
        }
    }

    private fun showNotesModal() {
        isNotesOpen = true
        showBottomModal("Call notes") { body ->
            val input = EditText(this).apply {
                hint = "Type quick call notes here..."
                setHintTextColor(Color.parseColor("#94A3B8"))
                setTextColor(Color.WHITE)
                setText(notesDraft)
                minLines = 4
                gravity = Gravity.TOP or Gravity.START
                setPadding(dp(14), dp(12), dp(14), dp(12))
                background = roundedShape(Color.parseColor("#2A2D3E"), 14)
            }
            body.addView(input, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(12) })

            val saveBtn = TextView(this).apply {
                text = "Save Note"
                textSize = 14.5f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(Color.WHITE)
                gravity = Gravity.CENTER
                setPadding(dp(16), dp(13), dp(16), dp(13))
                background = roundedShape(Color.parseColor("#3B82F6"), 14)
                setOnClickListener {
                    notesDraft = input.text.toString()
                    isNotesOpen = false
                    overlayContainer.removeAllViews()
                    Toast.makeText(this@ToolerFakeCallActivity, "Note kept for this call", Toast.LENGTH_SHORT).show()
                }
            }
            body.addView(saveBtn, LinearLayout.LayoutParams(-1, -2))
        }
    }

    private fun showBottomModal(title: String, populate: (LinearLayout) -> Unit) {
        overlayContainer.removeAllViews()
        val scrim = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#99000000"))
            setOnClickListener {
                isMoreOpen = false
                isNotesOpen = false
                overlayContainer.removeAllViews()
            }
        }
        val sheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(16), dp(20), maxOf(bottomInsetPx, dp(16)) + dp(12))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#181B26"))
                cornerRadii = floatArrayOf(dpF(24f), dpF(24f), dpF(24f), dpF(24f), 0f, 0f, 0f, 0f)
            }
            isClickable = true
        }
        sheet.addView(TextView(this).apply {
            text = title
            textSize = 17f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            setPadding(0, 0, 0, dp(12))
        })
        val scroll = ScrollView(this)
        val inner = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        populate(inner)
        scroll.addView(inner)
        sheet.addView(scroll, LinearLayout.LayoutParams(-1, -2))

        scrim.addView(sheet, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        overlayContainer.addView(scrim, FrameLayout.LayoutParams(-1, -1))
    }

    // =========================================================================
    // REUSABLE UI WIDGET BUILDERS
    // =========================================================================

    private fun buildPillAction(
        label: String,
        bgColor: Int,
        iconKind: ToolerCallIconDrawable.Kind,
        swipeUpToTrigger: Boolean,
        textColor: Int = Color.WHITE,
        onClick: () -> Unit
    ): LinearLayout {
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        val pill = FrameLayout(this).apply {
            background = roundedShape(bgColor, 36)
        }
        pill.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(iconKind, Color.WHITE))
        }, FrameLayout.LayoutParams(dp(28), dp(28), Gravity.CENTER))

        if (swipeUpToTrigger) {
            var sy = 0f
            var feedbackGiven = false
            val pulse = ObjectAnimator.ofPropertyValuesHolder(
                pill,
                PropertyValuesHolder.ofFloat(View.SCALE_X, 1f, 1.035f),
                PropertyValuesHolder.ofFloat(View.SCALE_Y, 1f, 1.035f)
            ).apply {
                duration = 900L
                repeatCount = ValueAnimator.INFINITE
                repeatMode = ValueAnimator.REVERSE
                start()
            }
            pulseAnimators.add(pulse)

            pill.setOnTouchListener { v, ev ->
                when (ev.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        sy = ev.rawY
                        feedbackGiven = false
                        pulse.pause()
                        v.animate().scaleX(1.04f).scaleY(1.04f).setDuration(80).start()
                        try { v.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK) } catch (_: Exception) {}
                        true
                    }
                    MotionEvent.ACTION_MOVE -> {
                        val dy = (ev.rawY - sy).coerceIn(-dpF(64f), dpF(12f))
                        v.translationY = dy
                        if (dy < -dpF(30f) && !feedbackGiven) {
                            feedbackGiven = true
                            try { v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY) } catch (_: Exception) {}
                        } else if (dy >= -dpF(30f)) {
                            feedbackGiven = false
                        }
                        true
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        val dy = ev.rawY - sy
                        if (dy < -dpF(30f) || abs(dy) < dpF(12f)) {
                            onClick()
                        } else {
                            v.animate().translationY(0f).scaleX(1f).scaleY(1f).setDuration(160).start()
                            pulse.resume()
                        }
                        true
                    }
                    else -> false
                }
            }
        } else {
            pill.setOnTouchListener { v, ev ->
                when (ev.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        v.animate().scaleX(0.96f).scaleY(0.96f).setDuration(80).start()
                        try { v.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK) } catch (_: Exception) {}
                        true
                    }
                    MotionEvent.ACTION_UP -> {
                        v.animate().scaleX(1f).scaleY(1f).setDuration(90).start()
                        onClick()
                        true
                    }
                    MotionEvent.ACTION_CANCEL -> {
                        v.animate().scaleX(1f).scaleY(1f).setDuration(90).start()
                        true
                    }
                    else -> false
                }
            }
        }

        col.addView(pill, LinearLayout.LayoutParams(-1, dp(64)))
        col.addView(TextView(this).apply {
            text = label
            textSize = 13.5f
            setTextColor(textColor)
            gravity = Gravity.CENTER
            setPadding(0, dp(8), 0, 0)
        })
        return col
    }

    private fun buildGoogleMiniChip(
        label: String,
        kind: ToolerCallIconDrawable.Kind,
        bgCol: Int = Color.parseColor("#2AFFFFFF"),
        strokeCol: Int = Color.TRANSPARENT,
        fgCol: Int = Color.WHITE,
        onClick: () -> Unit
    ): LinearLayout {
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(16), dp(10), dp(16), dp(10))
            background = roundedBorderedShape(bgCol, strokeCol, 24, if (strokeCol == Color.TRANSPARENT) 0 else 1)
            setOnClickListener { onClick() }
            addView(ImageView(this@ToolerFakeCallActivity).apply {
                setImageDrawable(ToolerCallIconDrawable(kind, fgCol))
            }, LinearLayout.LayoutParams(dp(17), dp(17)))
            addView(TextView(this@ToolerFakeCallActivity).apply {
                text = "  $label"
                textSize = 13f
                typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                setTextColor(fgCol)
            })
        }
    }

    private fun buildGoogleControlTile(
        label: String,
        kind: ToolerCallIconDrawable.Kind,
        active: Boolean,
        normalFillColor: Int = Color.parseColor("#24FFFFFF"),
        normalTextColor: Int = Color.WHITE,
        activeFillColor: Int = Color.WHITE,
        activeTextColor: Int = Color.parseColor("#111827"),
        onClick: () -> Unit
    ): LinearLayout {
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setOnClickListener { onClick() }
        }
        val box = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(if (active) activeFillColor else normalFillColor)
            }
        }
        val iconColor = if (active) activeTextColor else normalTextColor
        box.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(kind, iconColor))
        }, FrameLayout.LayoutParams(dp(24), dp(24), Gravity.CENTER))
        col.addView(box, LinearLayout.LayoutParams(dp(60), dp(60)))
        col.addView(TextView(this).apply {
            text = label
            textSize = 12f
            setTextColor(normalTextColor)
            gravity = Gravity.CENTER
            setPadding(0, dp(6), 0, 0)
        })
        return col
    }

    private fun buildAppleMiniAction(
        label: String,
        kind: ToolerCallIconDrawable.Kind,
        fgColor: Int = Color.WHITE,
        onClick: () -> Unit
    ): LinearLayout {
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setOnClickListener { onClick() }
            addView(ImageView(this@ToolerFakeCallActivity).apply {
                setImageDrawable(ToolerCallIconDrawable(kind, fgColor))
            }, LinearLayout.LayoutParams(dp(22), dp(22)))
            addView(TextView(this@ToolerFakeCallActivity).apply {
                text = label
                textSize = 12.5f
                setTextColor(fgColor)
                gravity = Gravity.CENTER
                setPadding(0, dp(5), 0, 0)
            })
        }
    }

    private fun buildAppleCircleBtn(
        label: String,
        kind: ToolerCallIconDrawable.Kind,
        active: Boolean,
        lightSurface: Boolean = false,
        activeBg: Int = if (lightSurface) Color.parseColor("#1C1C1E") else Color.WHITE,
        onClick: () -> Unit
    ): LinearLayout {
        val textCol = if (lightSurface) Color.parseColor("#1C1C1E") else Color.WHITE
        val normalCircle = if (lightSurface) Color.parseColor("#D4D6DE") else Color.parseColor("#2DFFFFFF")
        val activeIcon = if (active && activeBg == Color.WHITE) Color.parseColor("#111111") else Color.WHITE
        val normalIcon = if (lightSurface) Color.parseColor("#1C1C1E") else Color.WHITE

        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setOnClickListener { onClick() }
        }
        val circle = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(if (active) activeBg else normalCircle)
            }
        }
        circle.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(kind, if (active) activeIcon else normalIcon))
        }, FrameLayout.LayoutParams(dp(26), dp(26), Gravity.CENTER))
        col.addView(circle, LinearLayout.LayoutParams(dp(70), dp(70)))
        col.addView(TextView(this).apply {
            text = label
            textSize = 12.5f
            setTextColor(textCol)
            gravity = Gravity.CENTER
            setPadding(0, dp(6), 0, 0)
        })
        return col
    }

    private fun buildAppleSmallUtil(
        label: String,
        kind: ToolerCallIconDrawable.Kind,
        lightSurface: Boolean = false,
        textCol: Int = Color.parseColor("#CBD5E1"),
        onClick: () -> Unit
    ): LinearLayout {
        val circleFill = if (lightSurface) Color.parseColor("#DCE0EA") else Color.parseColor("#24FFFFFF")
        val iconCol = if (lightSurface) Color.parseColor("#1C1C1E") else Color.WHITE
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setOnClickListener { onClick() }
            addView(FrameLayout(this@ToolerFakeCallActivity).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(circleFill)
                }
                addView(ImageView(this@ToolerFakeCallActivity).apply {
                    setImageDrawable(ToolerCallIconDrawable(kind, iconCol))
                }, FrameLayout.LayoutParams(dp(20), dp(20), Gravity.CENTER))
            }, LinearLayout.LayoutParams(dp(44), dp(44)))
            addView(TextView(this@ToolerFakeCallActivity).apply {
                text = label
                textSize = 11.5f
                setTextColor(textCol)
                gravity = Gravity.CENTER
                setPadding(0, dp(4), 0, 0)
            })
        }
    }

    private fun buildSamsungCardItem(
        label: String,
        kind: ToolerCallIconDrawable.Kind,
        active: Boolean,
        lightSurface: Boolean = false,
        activeColor: Int = Color.parseColor("#0381FE"),
        onClick: () -> Unit
    ): LinearLayout {
        val normalBg = if (lightSurface) Color.parseColor("#FFFFFF") else Color.parseColor("#1FFFFFFF")
        val normalIcon = if (lightSurface) Color.parseColor("#1E293B") else Color.WHITE
        val textCol = if (lightSurface) Color.parseColor("#111827") else Color.WHITE
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(4), dp(6), dp(4), dp(6))
            setOnClickListener { onClick() }
            addView(FrameLayout(this@ToolerFakeCallActivity).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(if (active) activeColor else normalBg)
                }
                addView(ImageView(this@ToolerFakeCallActivity).apply {
                    setImageDrawable(ToolerCallIconDrawable(kind, if (active) Color.WHITE else normalIcon))
                }, FrameLayout.LayoutParams(dp(24), dp(24), Gravity.CENTER))
            }, LinearLayout.LayoutParams(dp(56), dp(56)))
            addView(TextView(this@ToolerFakeCallActivity).apply {
                text = label
                textSize = 12f
                setTextColor(textCol)
                gravity = Gravity.CENTER
                setPadding(0, dp(6), 0, 0)
            })
        }
    }

    private fun buildToolerActionTile(
        label: String,
        kind: ToolerCallIconDrawable.Kind,
        active: Boolean,
        textCol: Int,
        borderCol: Int,
        accentCol: Int,
        onClick: () -> Unit
    ): LinearLayout {
        val bg = if (active) accentCol else Color.argb(18, Color.red(textCol), Color.green(textCol), Color.blue(textCol))
        val fg = if (active) Color.WHITE else textCol
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(6), dp(12), dp(6), dp(12))
            background = roundedBorderedShape(bg, if (active) accentCol else borderCol, 16, 1)
            setOnClickListener { onClick() }
            addView(ImageView(this@ToolerFakeCallActivity).apply {
                setImageDrawable(ToolerCallIconDrawable(kind, fg))
            }, LinearLayout.LayoutParams(dp(23), dp(23)))
            addView(TextView(this@ToolerFakeCallActivity).apply {
                text = label
                textSize = 12f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(fg)
                gravity = Gravity.CENTER
                setPadding(0, dp(5), 0, 0)
            })
        }.also {
            it.layoutParams = LinearLayout.LayoutParams(0, -2, 1f).apply {
                setMargins(dp(4), 0, dp(4), 0)
            }
        }
    }

    private fun pillBadge(textStr: String, fillColor: Int, textColor: Int): TextView {
        return TextView(this).apply {
            text = textStr
            textSize = 10.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(textColor)
            setPadding(dp(8), dp(2), dp(8), dp(2))
            background = roundedShape(fillColor, 10)
        }
    }

    private fun roundedShape(fillColor: Int, radiusDp: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dpF(radiusDp.toFloat())
            setColor(fillColor)
        }
    }

    private fun roundedBorderedShape(fillColor: Int, strokeColor: Int, radiusDp: Int, strokeDp: Int = 1): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dpF(radiusDp.toFloat())
            setColor(fillColor)
            setStroke(dp(strokeDp), strokeColor)
        }
    }

    private fun Space(heightDp: Int): View =
        View(this).apply { layoutParams = LinearLayout.LayoutParams(1, heightDp) }

    private fun formatDuration(totalSec: Int): String {
        val h = totalSec / 3600
        val m = (totalSec % 3600) / 60
        val s = totalSec % 60
        return if (h > 0) {
            String.format(Locale.US, "%02d:%02d:%02d", h, m, s)
        } else {
            String.format(Locale.US, "%02d:%02d", m, s)
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN) {
            when (event.keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP,
                KeyEvent.KEYCODE_VOLUME_DOWN,
                KeyEvent.KEYCODE_VOLUME_MUTE -> {
                    if (phase == CallPhase.INCOMING) {
                        // Quiet haptic feedback like real dialer pickup
        try {
            rootFrame.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        } catch (_: Exception) {}

        ToolerFakeCallService.stopRingingOnly(this)
                        return true
                    }
                }
                KeyEvent.KEYCODE_POWER -> {
                    if (phase == CallPhase.INCOMING) {
                        declineCall()
                        return true
                    } else if (phase == CallPhase.CONNECTED) {
                        terminateCompletely(skipEndedFlash = true)
                        return true
                    }
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (overlayContainer.childCount > 0) {
            isMoreOpen = false
            isNotesOpen = false
            overlayContainer.removeAllViews()
            return
        }
        if (isKeypadOpen) {
            isKeypadOpen = false
            renderCurrentPhase()
            return
        }
        if (phase == CallPhase.INCOMING) {
            // Do not dismiss incoming ringing call accidentally with back press
            return
        }
        super.onBackPressed()
    }

    override fun onDestroy() {
        uiHandler.removeCallbacksAndMessages(null)
        stopAnimationsAndOverlays()
        restoreAudioAndSensors()
        try {
            unregisterReceiver(closeReceiver)
        } catch (_: Exception) {
        }
        try {
            unregisterReceiver(screenOffReceiver)
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    private class NotebookGridDrawable(private val light: Boolean) : Drawable() {
        private val linePaint = Paint().apply {
            color = if (light) Color.parseColor("#14000000") else Color.parseColor("#12FFFFFF")
            strokeWidth = 1.5f
        }

        override fun draw(canvas: Canvas) {
            val w = bounds.width().toFloat()
            val h = bounds.height().toFloat()
            val step = 56f
            var x = 0f
            while (x < w) {
                canvas.drawLine(x, 0f, x, h, linePaint)
                x += step
            }
            var y = 0f
            while (y < h) {
                canvas.drawLine(0f, y, w, y, linePaint)
                y += step
            }
        }

        override fun setAlpha(alpha: Int) {
            linePaint.alpha = alpha
        }

        override fun setColorFilter(colorFilter: ColorFilter?) {
            linePaint.colorFilter = colorFilter
        }

        @Suppress("DEPRECATION")
        override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
    }
}
