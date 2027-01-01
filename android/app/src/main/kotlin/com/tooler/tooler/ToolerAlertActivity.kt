package com.tooler.tooler

import android.animation.ObjectAnimator
import android.animation.PropertyValuesHolder
import android.animation.ValueAnimator
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.sqrt
import kotlin.random.Random

/**
 * Instant Native Lock Screen & Home Screen Ringing Overlay for Alarms & Timers.
 * Opens directly over the Lock Screen (showWhenLocked + turnScreenOn) AND over the
 * Home Screen even when Tooler has been killed from RAM.
 */
class ToolerAlertActivity : Activity(), SensorEventListener {

    private var alertType = "alarm"
    private var alertId = ""
    private var alertLabel = "Alarm"
    private var sound = true
    private var vibrate = true
    private var soundKey = "alarm"
    private var customPath = ""
    private var snoozeMins = 5
    private var mission = "slide"
    private var mathDiff = 1
    private var shakeTarget = 20
    private var isRepeat = false

    private lateinit var clockText: TextView
    private lateinit var amPmText: TextView
    private lateinit var overtimeText: TextView
    private var missionStatusText: TextView? = null
    private var dismissBtn: Button? = null

    private val uiHandler = Handler(Looper.getMainLooper())
    private var startedAtMs = System.currentTimeMillis()
    private var pulseAnim: ObjectAnimator? = null

    // Math mission state
    private var mathSolved = false
    private var mathExpectedAnswer = 0

    // Shake mission state
    private var sensorManager: SensorManager? = null
    private var accelSensor: Sensor? = null
    private var shakeCount = 0
    private var lastShakeMs = 0L

    private val closeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            finishAlertScreen()
        }
    }

    private val clockTickRunnable = object : Runnable {
        override fun run() {
            updateLiveClock()
            uiHandler.postDelayed(this, 1000L)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ToolerAppShield.applyToActivity(this)

        configureLockScreenWindow()
        readAlertExtras(intent)
        buildAlertUi()

        val filter = IntentFilter(ToolerAlertReceiver.ACTION_CLOSE_ALERT_UI)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(closeReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(closeReceiver, filter)
        }

        uiHandler.post(clockTickRunnable)
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        if (intent == null) return
        setIntent(intent)
        startedAtMs = System.currentTimeMillis()
        readAlertExtras(intent)
        buildAlertUi()
    }

    private fun configureLockScreenWindow() {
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
    }

    private fun readAlertExtras(i: Intent) {
        alertType = i.getStringExtra(ToolerAlertService.EXTRA_ALERT_TYPE) ?: "alarm"
        alertId = i.getStringExtra(ToolerAlertService.EXTRA_ALERT_ID) ?: ""
        alertLabel = i.getStringExtra(ToolerAlertService.EXTRA_LABEL)
            ?: if (alertType == "timer") "Countdown Finished" else "Alarm"
        sound = i.getBooleanExtra(ToolerAlertService.EXTRA_SOUND, true)
        vibrate = i.getBooleanExtra(ToolerAlertService.EXTRA_VIBRATE, true)
        soundKey = i.getStringExtra(ToolerAlertService.EXTRA_SOUND_KEY) ?: "alarm"
        customPath = i.getStringExtra(ToolerAlertService.EXTRA_CUSTOM_PATH) ?: ""
        snoozeMins = i.getIntExtra(ToolerAlertService.EXTRA_SNOOZE_MINS, 5).coerceIn(1, 60)
        mission = i.getStringExtra(ToolerAlertService.EXTRA_MISSION) ?: "slide"
        mathDiff = i.getIntExtra(ToolerAlertService.EXTRA_MATH_DIFF, 1)
        shakeTarget = i.getIntExtra(ToolerAlertService.EXTRA_SHAKE_TARGET, 20).coerceIn(5, 60)
        isRepeat = i.getBooleanExtra(ToolerAlertService.EXTRA_IS_REPEAT, false)
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    private fun roundedBg(fillColor: Int, strokeColor: Int, radiusDp: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(radiusDp).toFloat()
            setColor(fillColor)
            setStroke(dp(1), strokeColor)
        }
    }

    private fun buildAlertUi() {
        unregisterShakeSensor()
        pulseAnim?.cancel()

        val isTimer = alertType == "timer"
        val accentColor = if (isTimer) Color.parseColor("#10B981") else Color.parseColor("#FB7185")
        val bgColor = Color.parseColor("#0B0B0F")
        val cardColor = Color.parseColor("#16161D")
        val borderColor = Color.parseColor("#2A2A35")
        val subTextColor = Color.parseColor("#A1A1AA")

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(bgColor)
            setPadding(dp(24), dp(44), dp(24), dp(32))
        }

        // Top badge pill
        val badge = TextView(this).apply {
            text = if (isTimer) "TOOLER TIMER" else "TOOLER ALARM"
            textSize = 12f
            typeface = Typeface.MONOSPACE
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(accentColor)
            gravity = Gravity.CENTER
            setPadding(dp(16), dp(8), dp(16), dp(8))
            background = roundedBg(
                Color.argb(38, Color.red(accentColor), Color.green(accentColor), Color.blue(accentColor)),
                Color.argb(110, Color.red(accentColor), Color.green(accentColor), Color.blue(accentColor)),
                20
            )
        }
        root.addView(badge, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { bottomMargin = dp(24) })

        pulseAnim = ObjectAnimator.ofPropertyValuesHolder(
            badge,
            PropertyValuesHolder.ofFloat(View.SCALE_X, 1f, 1.07f),
            PropertyValuesHolder.ofFloat(View.SCALE_Y, 1f, 1.07f)
        ).apply {
            duration = 650
            repeatCount = ValueAnimator.INFINITE
            repeatMode = ValueAnimator.REVERSE
            start()
        }

        // Large Digital Clock Row
        val clockRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_HORIZONTAL or Gravity.BOTTOM
        }
        clockText = TextView(this).apply {
            textSize = 62f
            setTextColor(Color.WHITE)
            typeface = Typeface.create("sans-serif-black", Typeface.BOLD)
            letterSpacing = -0.03f
        }
        amPmText = TextView(this).apply {
            textSize = 20f
            setTextColor(accentColor)
            setTypeface(Typeface.DEFAULT_BOLD)
            setPadding(dp(8), 0, 0, dp(10))
        }
        clockRow.addView(clockText)
        clockRow.addView(amPmText)
        root.addView(clockRow)

        // Label / Title
        val titleView = TextView(this).apply {
            text = if (isTimer) "Time's Up! ($alertLabel)" else alertLabel
            textSize = 22f
            setTextColor(Color.WHITE)
            setTypeface(Typeface.DEFAULT_BOLD)
            gravity = Gravity.CENTER
        }
        root.addView(titleView, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(10) })

        overtimeText = TextView(this).apply {
            textSize = 13f
            typeface = Typeface.MONOSPACE
            setTextColor(subTextColor)
            gravity = Gravity.CENTER
        }
        root.addView(overtimeText, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(6); bottomMargin = dp(24) })

        // Optional Wake-Up Mission Card (for Alarm math / shake on Lock Screen)
        mathSolved = true
        if (!isTimer && mission == "math") {
            mathSolved = false
            val missionCard = buildMathMissionCard(cardColor, borderColor, accentColor, subTextColor)
            root.addView(missionCard, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(20) })
        } else if (!isTimer && mission == "shake") {
            val shakeCard = buildShakeMissionCard(cardColor, borderColor, accentColor, subTextColor)
            if (shakeCard != null) {
                mathSolved = false
                root.addView(shakeCard, LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { bottomMargin = dp(20) })
            }
        }

        // Primary Dismiss / Stop Button
        val primaryBtn = Button(this).apply {
            text = when {
                isTimer -> "STOP TIMER"
                mathSolved -> "DISMISS ALARM"
                else -> "COMPLETE MISSION TO DISMISS"
            }
            textSize = 15f
            isAllCaps = true
            setTypeface(Typeface.DEFAULT_BOLD)
            setTextColor(Color.WHITE)
            background = roundedBg(
                if (mathSolved) accentColor else Color.parseColor("#2A2A35"),
                accentColor,
                18
            )
            isEnabled = mathSolved
            setOnClickListener {
                onPrimaryDismissTapped()
            }
        }
        dismissBtn = primaryBtn
        root.addView(primaryBtn, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            dp(58)
        ).apply { bottomMargin = dp(12) })

        // Secondary Snooze / +1 Min Button
        val secondaryBtn = Button(this).apply {
            text = if (isTimer) "+1 MINUTE" else "SNOOZE ($snoozeMins MIN)"
            textSize = 14f
            isAllCaps = true
            setTypeface(Typeface.DEFAULT_BOLD)
            setTextColor(Color.WHITE)
            background = roundedBg(cardColor, borderColor, 18)
            setOnClickListener {
                onSecondaryTapped()
            }
        }
        root.addView(secondaryBtn, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            dp(52)
        ))

        setContentView(root)
        updateLiveClock()
    }

    private fun buildMathMissionCard(
        cardColor: Int,
        borderColor: Int,
        accentColor: Int,
        subTextColor: Int
    ): LinearLayout {
        val maxNum = when (mathDiff) {
            3 -> 45
            2 -> 25
            else -> 15
        }
        val a = Random.nextInt(4, maxNum)
        val b = Random.nextInt(3, maxNum)
        mathExpectedAnswer = a + b

        val options = HashSet<Int>().apply {
            add(mathExpectedAnswer)
            while (size < 4) {
                val delta = Random.nextInt(-8, 9)
                val cand = (mathExpectedAnswer + delta).coerceAtLeast(1)
                add(cand)
            }
        }.shuffled()

        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(16), dp(16), dp(16))
            background = roundedBg(cardColor, borderColor, 20)
        }

        val header = TextView(this).apply {
            text = "MATH WAKE-UP CHALLENGE"
            textSize = 10.5f
            typeface = Typeface.MONOSPACE
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(accentColor)
            gravity = Gravity.CENTER
        }
        card.addView(header)

        val eq = TextView(this).apply {
            text = "$a + $b = ?"
            textSize = 28f
            setTextColor(Color.WHITE)
            setTypeface(Typeface.DEFAULT_BOLD)
            gravity = Gravity.CENTER
        }
        card.addView(eq, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(8); bottomMargin = dp(12) })

        val status = TextView(this).apply {
            text = "Tap the right answer to unlock Dismiss"
            textSize = 11.5f
            setTextColor(subTextColor)
            gravity = Gravity.CENTER
        }
        missionStatusText = status

        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        for (opt in options) {
            val btn = Button(this).apply {
                text = opt.toString()
                textSize = 16f
                setTypeface(Typeface.DEFAULT_BOLD)
                setTextColor(Color.WHITE)
                background = roundedBg(Color.parseColor("#23232E"), borderColor, 12)
                setOnClickListener {
                    if (opt == mathExpectedAnswer) {
                        mathSolved = true
                        onPrimaryDismissTapped()
                    } else {
                        status.text = "Try again!"
                        status.setTextColor(Color.parseColor("#EF4444"))
                    }
                }
            }
            row.addView(btn, LinearLayout.LayoutParams(0, dp(48), 1f).apply {
                setMargins(dp(4), 0, dp(4), 0)
            })
        }
        card.addView(row)
        card.addView(status, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(8) })
        return card
    }

    private fun buildShakeMissionCard(
        cardColor: Int,
        borderColor: Int,
        accentColor: Int,
        subTextColor: Int
    ): LinearLayout? {
        val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        val accel = sm?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return null
        sensorManager = sm
        accelSensor = accel
        shakeCount = 0
        sm.registerListener(this, accel, SensorManager.SENSOR_DELAY_UI)

        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(16), dp(16), dp(16))
            background = roundedBg(cardColor, borderColor, 20)
        }
        val header = TextView(this).apply {
            text = "SHAKE TO DISMISS"
            textSize = 10.5f
            typeface = Typeface.MONOSPACE
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(accentColor)
            gravity = Gravity.CENTER
        }
        val status = TextView(this).apply {
            text = "Shake phone: 0 / $shakeTarget"
            textSize = 20f
            setTextColor(Color.WHITE)
            setTypeface(Typeface.DEFAULT_BOLD)
            gravity = Gravity.CENTER
        }
        val hint = TextView(this).apply {
            text = "Keep shaking firmly to unlock dismiss"
            textSize = 11.5f
            setTextColor(subTextColor)
            gravity = Gravity.CENTER
        }
        missionStatusText = status
        card.addView(header)
        card.addView(status, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(8); bottomMargin = dp(4) })
        card.addView(hint)
        return card
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null || mathSolved) return
        val x = event.values[0]
        val y = event.values[1]
        val z = event.values[2]
        val gForce = sqrt((x * x + y * y + z * z).toDouble()) / SensorManager.GRAVITY_EARTH
        val now = System.currentTimeMillis()
        if (gForce > 1.75 && now - lastShakeMs > 180L) {
            lastShakeMs = now
            shakeCount++
            missionStatusText?.text = "Shake phone: $shakeCount / $shakeTarget"
            if (shakeCount >= shakeTarget) {
                mathSolved = true
                onPrimaryDismissTapped()
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private fun unregisterShakeSensor() {
        try {
            sensorManager?.unregisterListener(this)
        } catch (_: Exception) {
        }
        sensorManager = null
        accelSensor = null
    }

    private fun updateLiveClock() {
        val now = Date()
        clockText.text = SimpleDateFormat("hh:mm", Locale.getDefault()).format(now)
        amPmText.text = SimpleDateFormat("a", Locale.getDefault()).format(now)
        val elapsedSec = ((System.currentTimeMillis() - startedAtMs) / 1000L).coerceAtLeast(0L)
        val mm = (elapsedSec / 60L).toString().padLeftZero()
        val ss = (elapsedSec % 60L).toString().padLeftZero()
        overtimeText.text = if (alertType == "timer") {
            "RINGING  +$mm:$ss"
        } else {
            SimpleDateFormat("EEEE, d MMM", Locale.getDefault()).format(now)
        }
    }

    private fun String.padLeftZero(): String = if (length < 2) "0$this" else this

    private fun onPrimaryDismissTapped() {
        ToolerAlertEngine.handleNativeDismiss(applicationContext, alertType, alertId, isRepeat)
        ToolerAlertService.stopIfRunning(applicationContext)
        finishAlertScreen()
    }

    private fun onSecondaryTapped() {
        if (alertType == "timer") {
            ToolerAlertEngine.handleNativeTimerPlusOneMinute(
                context = applicationContext,
                label = alertLabel,
                sound = sound,
                vibrate = vibrate
            )
        } else {
            ToolerAlertEngine.handleNativeSnooze(
                context = applicationContext,
                alertId = alertId,
                label = alertLabel,
                snoozeMinutes = snoozeMins,
                sound = sound,
                vibrate = vibrate,
                soundKey = soundKey,
                customSoundPath = customPath,
                mission = mission,
                mathDifficulty = mathDiff,
                shakeTarget = shakeTarget,
                isRepeat = isRepeat
            )
        }
        ToolerAlertService.stopIfRunning(applicationContext)
        finishAlertScreen()
    }

    private fun finishAlertScreen() {
        try {
            finishAndRemoveTask()
        } catch (_: Exception) {
            finish()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // Prevent accidental hardware back button silencing while mission is active
        if (mathSolved || alertType == "timer") {
            onPrimaryDismissTapped()
        }
    }

    override fun onDestroy() {
        uiHandler.removeCallbacks(clockTickRunnable)
        pulseAnim?.cancel()
        unregisterShakeSensor()
        try {
            unregisterReceiver(closeReceiver)
        } catch (_: Exception) {
        }
        super.onDestroy()
    }
}
