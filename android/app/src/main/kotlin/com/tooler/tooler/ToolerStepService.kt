package com.tooler.tooler

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.sqrt

/**
 * ---------------------------------------------------------------------------
 * TOOLER STEP SERVICE (Hardware Sensor Hub + Foreground-Only Live Listener)
 * ---------------------------------------------------------------------------
 * - Reads Android's always-on Hardware Step Counter (Sensor.TYPE_STEP_COUNTER)
 *   without locking a 24/7 foreground service or appearing in Active Apps
 * - While the app UI is visible in foreground, streams real-time step events
 * - When the app moves to background, stops the active listener and relies on
 *   the low-power hardware co-processor + JobScheduler periodic snapshot sync
 * ---------------------------------------------------------------------------
 */
class ToolerStepService : Service(), SensorEventListener {

    companion object {
        const val ACTION_START_TRACKING = "com.tooler.tooler.ACTION_START_STEP_TRACKING"
        const val ACTION_STOP_TRACKING = "com.tooler.tooler.ACTION_STOP_STEP_TRACKING"
        const val ACTION_RESET_DATA = "com.tooler.tooler.ACTION_RESET_STEP_DATA"

        // SharedPreferences Keys (Prefixed with "flutter." for Flutter's shared_preferences)
        const val PREFS_NAME = "FlutterSharedPreferences"
        const val KEY_TODAY_STEPS = "flutter.tooler_steps_today_count_v2"
        const val KEY_DAILY_GOAL = "flutter.tooler_steps_daily_goal_v2"
        const val KEY_ACTIVE_SECONDS = "flutter.tooler_steps_active_seconds_v2"
        const val KEY_LAST_DATE = "flutter.tooler_steps_last_active_date_v2"
        const val KEY_TRAIL_POINTS = "flutter.tooler_steps_today_trail_v2"
        const val KEY_HISTORY = "flutter.tooler_steps_history_records_v2"
        const val KEY_INSTALLED_TIME = "flutter.tooler_steps_installed_time_v2"
        const val KEY_HARDWARE_BASELINE = "flutter.tooler_steps_hw_baseline_v2"
        const val KEY_HAS_BASELINE = "flutter.tooler_steps_has_hw_baseline_v2"
        const val KEY_LAST_HARDWARE_VALUE = "flutter.tooler_steps_last_hw_val_v2"
        const val KEY_VEHICLE_MODE = "flutter.tooler_steps_vehicle_mode_v2"

        // Live in-memory telemetry states
        @Volatile var isServiceRunning: Boolean = false
        @Volatile var liveTodaySteps: Int = 0
        @Volatile var liveActiveSeconds: Int = 0
        @Volatile var isHardwareSynced: Boolean = false
        @Volatile var isWalkingNow: Boolean = false
        @Volatile var isVehicleMode: Boolean = false
        @Volatile var liveSpeedKmh: Double = 0.0
        @Volatile var liveDistanceKm: Double = 0.0
        @Volatile var currentActivity: String = "Stationary"
        @Volatile var hasNavicFix: Boolean = false
        @Volatile var gnssSatellitesCount: Int = 0
        @Volatile var lastLatitude: Double = 0.0
        @Volatile var lastLongitude: Double = 0.0

        private val stepLock = Any()
        var eventSink: EventChannel.EventSink? = null
        private val mainHandler = Handler(Looper.getMainLooper())
        private var lastPushTimestamp = 0L

        @Volatile var confirmedHwSteps: Int = 0
        @Volatile var pendingDetectorSteps: Int = 0
        @Volatile var hasReceivedCounterEvent: Boolean = false

        private val inactivityResetRunnable = Runnable {
            synchronized(stepLock) {
                isWalkingNow = false
                recalculateSpeedStatic()
                currentActivity = if (isVehicleMode) "Driving" else "Stationary"
                pushLiveTelemetry(force = true)
            }
        }

        private fun scheduleInactivityResetStatic() {
            mainHandler.removeCallbacks(inactivityResetRunnable)
            mainHandler.postDelayed(inactivityResetRunnable, 4500L)
        }

        fun formatDistanceKm(steps: Int): Double {
            return String.format(Locale.US, "%.2f", (steps * 0.762) / 1000.0).toDoubleOrNull() ?: 0.0
        }

        private fun activityLabelForSpeed(speedKmh: Double): String {
            return when {
                isVehicleMode -> "Driving"
                speedKmh > 7.0 -> "Running"
                speedKmh > 4.5 -> "Brisk Walk"
                else -> "Walking"
            }
        }

        /** Safely reads an integer preference regardless of whether Flutter stored it as Long, Int, or String. */
        fun readPrefInt(p: SharedPreferences, key: String, defaultVal: Int = 0): Int {
            val raw = try { p.all[key] } catch (_: Throwable) { null } ?: return defaultVal
            return when (raw) {
                is Int -> raw
                is Long -> raw.toInt()
                is Number -> raw.toInt()
                is String -> raw.toIntOrNull() ?: defaultVal
                else -> defaultVal
            }
        }

        /** Safely reads a long preference stored by either Kotlin or Flutter SharedPreferences. */
        fun readPrefLong(p: SharedPreferences, key: String, defaultVal: Long = 0L): Long {
            val raw = try { p.all[key] } catch (_: Throwable) { null } ?: return defaultVal
            return when (raw) {
                is Long -> raw
                is Int -> raw.toLong()
                is Number -> raw.toLong()
                is String -> raw.toLongOrNull() ?: defaultVal
                else -> defaultVal
            }
        }

        /** Normalizes legacy unpadded "yyyy-M-d" or ISO strings to zero-padded "yyyy-MM-dd". */
        fun normalizeDateKey(raw: String?): String? {
            if (raw.isNullOrBlank()) return null
            val clean = raw.trim().substringBefore('T')
            val parts = clean.split('-')
            if (parts.size != 3) return raw
            val y = parts[0].toIntOrNull() ?: return raw
            val m = parts[1].toIntOrNull() ?: return raw
            val d = parts[2].toIntOrNull() ?: return raw
            return String.format(Locale.US, "%04d-%02d-%02d", y, m, d)
        }

        fun pushLiveTelemetry(force: Boolean = false) {
            val now = System.currentTimeMillis()
            if (!force && (now - lastPushTimestamp < 350L)) return
            lastPushTimestamp = now

            mainHandler.post {
                try {
                    val sink = eventSink ?: return@post
                    val data = mapOf(
                        "type" to "step_telemetry",
                        "todaySteps" to liveTodaySteps,
                        "activeSeconds" to liveActiveSeconds,
                        "distanceKm" to liveDistanceKm,
                        "avgSpeedKmh" to liveSpeedKmh,
                        "isHardwareSynced" to isHardwareSynced,
                        "isWalking" to isWalkingNow,
                        "isVehicle" to isVehicleMode,
                        "activity" to currentActivity,
                        "hasNavicFix" to false,
                        "satellites" to 0,
                        "latitude" to lastLatitude,
                        "longitude" to lastLongitude
                    )
                    sink.success(data)
                } catch (_: Throwable) {}
            }
        }

        fun hasActivityPermission(context: Context): Boolean {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ContextCompat.checkSelfPermission(
                    context,
                    android.Manifest.permission.ACTIVITY_RECOGNITION
                ) == PackageManager.PERMISSION_GRANTED
            } else true
        }

        fun hasHardwareStepSensors(context: Context): Boolean {
            return try {
                val sm = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return false
                sm.getDefaultSensor(Sensor.TYPE_STEP_COUNTER) != null ||
                    sm.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR) != null
            } catch (_: Throwable) {
                false
            }
        }

        fun loadPersistedIntoMemory(context: Context) {
            synchronized(stepLock) {
                try {
                    val p = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    val persistedSteps = readPrefInt(p, KEY_TODAY_STEPS, 0).coerceAtLeast(0)
                    val persistedSecs = readPrefInt(p, KEY_ACTIVE_SECONDS, 0).coerceAtLeast(0)
                    if (persistedSteps > liveTodaySteps) {
                        liveTodaySteps = persistedSteps
                    }
                    if (persistedSteps > confirmedHwSteps && pendingDetectorSteps == 0) {
                        confirmedHwSteps = persistedSteps
                    }
                    if (persistedSecs > liveActiveSeconds) {
                        liveActiveSeconds = persistedSecs
                    }
                    liveDistanceKm = formatDistanceKm(liveTodaySteps)
                    recalculateSpeedStatic()
                } catch (_: Throwable) {}
            }
        }

        private fun recalculateSpeedStatic() {
            if (liveActiveSeconds > 10 && liveDistanceKm > 0.01) {
                val hours = liveActiveSeconds / 3600.0
                if (hours > 0) {
                    val rawSpeed = liveDistanceKm / hours
                    liveSpeedKmh = String.format(Locale.US, "%.1f", rawSpeed.coerceIn(1.5, 12.0)).toDoubleOrNull() ?: 4.5
                    return
                }
            }
            liveSpeedKmh = if (isWalkingNow) 4.5 else 0.0
        }

        fun checkDayRolloverStatic(context: Context) {
            synchronized(stepLock) {
                val p = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val todayStr = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
                val rawLastDateStr = p.getString(KEY_LAST_DATE, null)
                val lastDateStr = normalizeDateKey(rawLastDateStr)

                if (lastDateStr != null && lastDateStr != todayStr) {
                    val stepsToArchive = maxOf(liveTodaySteps, readPrefInt(p, KEY_TODAY_STEPS, 0))
                    val secsToArchive = maxOf(liveActiveSeconds, readPrefInt(p, KEY_ACTIVE_SECONDS, 0))
                    if (stepsToArchive > 0) {
                        try {
                            val rawHist = p.getString(KEY_HISTORY, "[]") ?: "[]"
                            val histArray = JSONArray(rawHist)
                            val archiveDistKm = formatDistanceKm(stepsToArchive)

                            val yesterdayObj = JSONObject().apply {
                                put("date", "${lastDateStr}T00:00:00.000Z")
                                put("steps", stepsToArchive)
                                put("distanceKm", archiveDistKm)
                                put("avgSpeedKmh", if (liveSpeedKmh > 0) liveSpeedKmh else 4.5)
                                put("caloriesKcal", (stepsToArchive * 0.042).toInt())
                                put("activeMinutes", (secsToArchive / 60))
                            }

                            val updatedArray = JSONArray()
                            updatedArray.put(yesterdayObj)
                            for (i in 0 until histArray.length()) {
                                if (i < 365) updatedArray.put(histArray.getJSONObject(i))
                            }
                            p.edit().putString(KEY_HISTORY, updatedArray.toString()).apply()
                        } catch (_: Throwable) {}
                    }

                    liveTodaySteps = 0
                    confirmedHwSteps = 0
                    pendingDetectorSteps = 0
                    liveActiveSeconds = 0
                    liveDistanceKm = 0.0
                    isWalkingNow = false
                    currentActivity = if (isVehicleMode) "Driving" else "Stationary"
                    recalculateSpeedStatic()
                    p.edit()
                        .putInt(KEY_TODAY_STEPS, 0)
                        .putInt(KEY_ACTIVE_SECONDS, 0)
                        .putString(KEY_TRAIL_POINTS, "[]")
                        .putString(KEY_LAST_DATE, todayStr)
                        .remove(KEY_HARDWARE_BASELINE)
                        .putBoolean(KEY_HAS_BASELINE, false)
                        .remove("flutter.tooler_step_goal_notif_date")
                        .putInt("flutter.tooler_last_step_milestone_notified", 0)
                        .commit()

                    pushLiveTelemetry(force = true)
                } else if (rawLastDateStr == null || rawLastDateStr != todayStr) {
                    // Preserve steps when initializing or normalizing legacy unpadded date key
                    p.edit().putString(KEY_LAST_DATE, todayStr).apply()
                }
            }
        }

        fun processHardwareStepValue(context: Context, currentHwVal: Int) {
            synchronized(stepLock) {
                loadPersistedIntoMemory(context)
                checkDayRolloverStatic(context)

                val p = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val hasBaseline = p.getBoolean(KEY_HAS_BASELINE, false) || p.contains(KEY_HARDWARE_BASELINE)
                val savedBaseline = readPrefInt(p, KEY_HARDWARE_BASELINE, 0)
                val lastHwVal = readPrefInt(p, KEY_LAST_HARDWARE_VALUE, currentHwVal)

                val baseSeed = maxOf(liveTodaySteps, confirmedHwSteps)
                val newBaseline: Int
                if (!hasBaseline || currentHwVal < lastHwVal) {
                    // Initial setup or post-reboot reset: preserve today's steps
                    newBaseline = currentHwVal - baseSeed
                    p.edit()
                        .putInt(KEY_HARDWARE_BASELINE, newBaseline)
                        .putBoolean(KEY_HAS_BASELINE, true)
                        .putInt(KEY_LAST_HARDWARE_VALUE, currentHwVal)
                        .apply()
                } else {
                    newBaseline = savedBaseline
                }

                val computedHwSteps = (currentHwVal - newBaseline).coerceAtLeast(0)
                val prevLive = liveTodaySteps
                val isFirstSync = !hasReceivedCounterEvent
                hasReceivedCounterEvent = true

                if (computedHwSteps > confirmedHwSteps) {
                    confirmedHwSteps = computedHwSteps
                    pendingDetectorSteps = 0
                } else if (computedHwSteps == confirmedHwSteps && currentHwVal > lastHwVal) {
                    pendingDetectorSteps = 0
                }

                val targetSteps = maxOf(confirmedHwSteps, liveTodaySteps)
                if (targetSteps > prevLive || currentHwVal != lastHwVal || isFirstSync) {
                    val addedSteps = (targetSteps - prevLive).coerceAtLeast(0)
                    liveTodaySteps = targetSteps
                    if (addedSteps > 0) {
                        liveActiveSeconds += (addedSteps * 0.7).toInt().coerceAtLeast(1)
                        liveDistanceKm = formatDistanceKm(liveTodaySteps)
                        isWalkingNow = true
                        recalculateSpeedStatic()
                        currentActivity = activityLabelForSpeed(liveSpeedKmh)
                        scheduleInactivityResetStatic()
                    }

                    p.edit()
                        .putInt(KEY_TODAY_STEPS, liveTodaySteps)
                        .putInt(KEY_ACTIVE_SECONDS, liveActiveSeconds)
                        .putInt(KEY_LAST_HARDWARE_VALUE, currentHwVal)
                        .apply()

                    if (addedSteps > 0) {
                        checkBackgroundStepMilestonesStatic(context, p)
                        ToolerStepWidgetProvider.updateAllWidgets(context)
                        ToolerClockWidgetProvider.updateAllWidgets(context)
                    }
                    pushLiveTelemetry(force = addedSteps > 0 || isFirstSync)
                }
            }
        }

        fun resetPersistedAndMemory(context: Context) {
            synchronized(stepLock) {
                mainHandler.removeCallbacks(inactivityResetRunnable)
                val p = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                liveTodaySteps = 0
                confirmedHwSteps = 0
                pendingDetectorSteps = 0
                liveActiveSeconds = 0
                liveDistanceKm = 0.0
                liveSpeedKmh = 0.0
                isWalkingNow = false
                currentActivity = if (isVehicleMode) "Driving" else "Stationary"
                hasReceivedCounterEvent = false
                val todayStr = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
                p.edit()
                    .putInt(KEY_TODAY_STEPS, 0)
                    .putInt(KEY_ACTIVE_SECONDS, 0)
                    .putString(KEY_TRAIL_POINTS, "[]")
                    .putString(KEY_HISTORY, "[]")
                    .putString(KEY_LAST_DATE, todayStr)
                    .remove(KEY_HARDWARE_BASELINE)
                    .putBoolean(KEY_HAS_BASELINE, false)
                    .remove(KEY_LAST_HARDWARE_VALUE)
                    .remove("flutter.tooler_step_goal_notif_date")
                    .putInt("flutter.tooler_last_step_milestone_notified", 0)
                    .commit()
                ToolerStepWidgetProvider.updateAllWidgets(context)
                ToolerClockWidgetProvider.updateAllWidgets(context)
                pushLiveTelemetry(force = true)
            }
        }

        /**
         * Reads a single batched value from the device's always-on hardware step sensor
         * without starting a foreground service, then immediately unregisters.
         */
        fun syncHardwareSnapshotOnce(context: Context, onComplete: (() -> Unit)? = null) {
            val appCtx = context.applicationContext
            if (!hasActivityPermission(appCtx)) {
                onComplete?.invoke()
                return
            }

            val sm = appCtx.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
            val stepSensor = sm?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
            if (sm == null || stepSensor == null) {
                onComplete?.invoke()
                return
            }

            var finished = false
            lateinit var listener: SensorEventListener
            val timeoutRunnable = Runnable {
                if (!finished) {
                    finished = true
                    try { sm.unregisterListener(listener) } catch (_: Throwable) {}
                    onComplete?.invoke()
                }
            }

            listener = object : SensorEventListener {
                override fun onSensorChanged(event: SensorEvent?) {
                    if (finished) return
                    finished = true
                    mainHandler.removeCallbacks(timeoutRunnable)
                    try { sm.unregisterListener(this) } catch (_: Throwable) {}
                    if (event != null && event.sensor.type == Sensor.TYPE_STEP_COUNTER) {
                        isHardwareSynced = true
                        processHardwareStepValue(appCtx, event.values[0].toInt())
                    }
                    onComplete?.invoke()
                }

                override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
            }

            try {
                val registered = sm.registerListener(listener, stepSensor, SensorManager.SENSOR_DELAY_UI, 0)
                if (!registered) {
                    onComplete?.invoke()
                    return
                }
                try { sm.flush(listener) } catch (_: Throwable) {}
                mainHandler.postDelayed(timeoutRunnable, 1500L)
            } catch (_: Throwable) {
                try { sm.unregisterListener(listener) } catch (_: Throwable) {}
                onComplete?.invoke()
            }
        }

        private fun checkBackgroundStepMilestonesStatic(context: Context, p: SharedPreferences) {
            try {
                val todayStr = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
                val goal = readPrefInt(p, KEY_DAILY_GOAL, 10000)

                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val fitnessChannel = NotificationChannel(
                        "tooler_fitness_channel",
                        "Step Counter Goals & Milestones",
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply {
                        description = "Daily step goal completions, 1,000-step milestones & 6-hour progress checks"
                        enableVibration(true)
                    }
                    nm.createNotificationChannel(fitnessChannel)
                }

                val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                    ?: Intent(context, MainActivity::class.java)
                val pi = PendingIntent.getActivity(
                    context,
                    4000,
                    launchIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )

                // 1. Goal Complete Check
                if (liveTodaySteps >= goal && liveTodaySteps > 0) {
                    val lastGoalDate = p.getString("flutter.tooler_step_goal_notif_date", null)
                    if (lastGoalDate != todayStr) {
                        p.edit().putString("flutter.tooler_step_goal_notif_date", todayStr).apply()
                        val calories = (liveTodaySteps * 0.042).toInt()
                        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Notification.Builder(context, "tooler_fitness_channel")
                        } else {
                            @Suppress("DEPRECATION")
                            Notification.Builder(context)
                        }
                        val notif = builder
                            .setSmallIcon(R.drawable.ic_step_notification)
                            .setContentTitle("Daily Step Goal Achieved!")
                            .setContentText("Incredible effort! You hit your goal of $goal steps today ($liveDistanceKm km, $calories kcal burned). Keep up the great streak!")
                            .setAutoCancel(true)
                            .setContentIntent(pi)
                            .build()
                        nm.notify(4001, notif)
                    }
                }

                // 2. 1,000 Step Milestone Check
                val lastMilestone = readPrefInt(p, "flutter.tooler_last_step_milestone_notified", 0)
                if (liveTodaySteps >= lastMilestone + 1000 && liveTodaySteps >= 1000) {
                    val currentMilestone = (liveTodaySteps / 1000) * 1000
                    if (currentMilestone > lastMilestone) {
                        p.edit().putInt("flutter.tooler_last_step_milestone_notified", currentMilestone).apply()
                        val calories = (liveTodaySteps * 0.042).toInt()
                        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Notification.Builder(context, "tooler_fitness_channel")
                        } else {
                            @Suppress("DEPRECATION")
                            Notification.Builder(context)
                        }
                        val notif = builder
                            .setSmallIcon(R.drawable.ic_step_notification)
                            .setContentTitle("Step Milestone: $currentMilestone Steps!")
                            .setContentText("You've covered $liveDistanceKm km and burned $calories kcal today.")
                            .setAutoCancel(true)
                            .setContentIntent(pi)
                            .build()
                        nm.notify(4002, notif)
                    }
                }

                // 3. Every 6 Hours Periodic Check (8:00 AM to 10:00 PM)
                val nowMs = System.currentTimeMillis()
                val last6HrMs = readPrefLong(p, "flutter.tooler_last_step_6hr_notif_time", 0L)
                val cal = java.util.Calendar.getInstance()
                val hour = cal.get(java.util.Calendar.HOUR_OF_DAY)
                if ((nowMs - last6HrMs >= 6 * 3600 * 1000L) && hour in 8..22 && liveTodaySteps > 0) {
                    p.edit().putLong("flutter.tooler_last_step_6hr_notif_time", nowMs).apply()
                    val calories = (liveTodaySteps * 0.042).toInt()
                    val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        Notification.Builder(context, "tooler_fitness_channel")
                    } else {
                        @Suppress("DEPRECATION")
                        Notification.Builder(context)
                    }
                    val notif = builder
                        .setSmallIcon(R.drawable.ic_step_notification)
                        .setContentTitle("6-Hour Step Progress")
                        .setContentText("Active progress: $liveTodaySteps steps ($liveDistanceKm km · $calories kcal). Stay energized!")
                        .setAutoCancel(true)
                        .setContentIntent(pi)
                        .build()
                    nm.notify(4003, notif)
                }
            } catch (_: Throwable) {}
        }
    }

    private var sensorManager: SensorManager? = null
    private var stepCounterSensor: Sensor? = null
    private var stepDetectorSensor: Sensor? = null
    private var accelSensor: Sensor? = null

    private var prefs: SharedPreferences? = null
    private var lastStepTimestamp: Long = 0L

    private val detectorTimestamps = ArrayList<Long>()
    private var isDetectorCadenceActive = false
    private val REQUIRED_COMMIT_STEPS = 2
    private val MIN_STEP_INTERVAL_MS = 220L
    private val MAX_STEP_INTERVAL_MS = 2500L

    private var lastAccelStepMs = 0L
    private var gravityMagEma = 9.81
    private var isAccelPeakRising = false
    private val accelStepTimes = ArrayList<Long>()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        try {
            prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager

            initInstallTimestamp()
            loadPersistedIntoMemory(this)
            checkDayRolloverStatic(this)
        } catch (_: Throwable) {}
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val action = intent?.action ?: ACTION_START_TRACKING

            when (action) {
                ACTION_START_TRACKING -> {
                    startLiveForegroundOnlyTracking()
                    ToolerStepSyncJobService.schedule(this)
                }
                ACTION_STOP_TRACKING -> {
                    stopTracking()
                    stopSelf()
                }
                ACTION_RESET_DATA -> {
                    resetAllData()
                }
            }
        } catch (_: Throwable) {}

        return START_NOT_STICKY
    }

    private fun initInstallTimestamp() {
        try {
            val p = prefs ?: return
            if (!p.contains(KEY_INSTALLED_TIME)) {
                val nowStr = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
                    timeZone = TimeZone.getTimeZone("UTC")
                }.format(Date())
                p.edit().putString(KEY_INSTALLED_TIME, nowStr).apply()
            }
        } catch (_: Throwable) {}
    }

    private fun startLiveForegroundOnlyTracking() {
        isServiceRunning = true
        try {
            registerSensors()
        } catch (_: Throwable) {}
        pushLiveTelemetry(force = true)
    }

    private fun stopTracking() {
        isServiceRunning = false
        mainHandler.removeCallbacks(inactivityResetRunnable)
        try {
            sensorManager?.unregisterListener(this)
        } catch (_: Throwable) {}
    }

    private fun registerSensors() {
        val sm = sensorManager ?: return
        try {
            sm.unregisterListener(this)
        } catch (_: Throwable) {}
        stepCounterSensor = null
        stepDetectorSensor = null
        accelSensor = null

        try {
            if (hasActivityPermission(this)) {
                // 1. Hardware Step Counter (authoritative across background/doze; flush immediately for low latency)
                val counter = sm.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
                if (counter != null && sm.registerListener(this, counter, SensorManager.SENSOR_DELAY_UI, 0)) {
                    stepCounterSensor = counter
                    try { sm.flush(this) } catch (_: Throwable) {}
                }

                // 2. Hardware Step Detector (instant per-step UI cadence between counter batch flushes)
                val detector = sm.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR)
                if (detector != null && sm.registerListener(this, detector, SensorManager.SENSOR_DELAY_UI, 0)) {
                    stepDetectorSensor = detector
                }
            }

            if (stepCounterSensor != null || stepDetectorSensor != null) {
                isHardwareSynced = true
                return
            }

            // 3. Accelerometer fallback when hardware step sensors are absent or denied on older OEMs
            val accel = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            if (accel != null && sm.registerListener(this, accel, SensorManager.SENSOR_DELAY_GAME, 0)) {
                accelSensor = accel
                isHardwareSynced = true
            } else {
                isHardwareSynced = false
            }
        } catch (_: Throwable) {
            isHardwareSynced = false
        }
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null) return
        val now = System.currentTimeMillis()

        try {
            checkDayRolloverStatic(this)

            when (event.sensor.type) {
                Sensor.TYPE_STEP_COUNTER -> {
                    val currentHwVal = event.values[0].toInt()
                    lastStepTimestamp = now
                    isHardwareSynced = true
                    processHardwareStepValue(this, currentHwVal)
                }
                Sensor.TYPE_STEP_DETECTOR -> {
                    if (event.values[0] == 1.0f) {
                        isHardwareSynced = true
                        handleStepDetectorEvent(now)
                    }
                }
                Sensor.TYPE_ACCELEROMETER -> {
                    if (stepCounterSensor == null && stepDetectorSensor == null) {
                        handleAccelerometerFallback(event.values[0], event.values[1], event.values[2], now)
                    }
                }
            }
        } catch (_: Throwable) {}
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private fun handleStepDetectorEvent(now: Long) {
        if (detectorTimestamps.isNotEmpty()) {
            val delta = now - detectorTimestamps.last()
            if (delta < MIN_STEP_INTERVAL_MS) return
            if (delta > MAX_STEP_INTERVAL_MS) {
                detectorTimestamps.clear()
                isDetectorCadenceActive = false
            }
        }

        detectorTimestamps.add(now)

        if (!isDetectorCadenceActive) {
            if (detectorTimestamps.size >= REQUIRED_COMMIT_STEPS) {
                isDetectorCadenceActive = true
                commitDetectorOrAccelSteps(REQUIRED_COMMIT_STEPS, fromDetector = true)
            }
        } else {
            commitDetectorOrAccelSteps(1, fromDetector = true)
        }
    }

    private fun handleAccelerometerFallback(x: Float, y: Float, z: Float, now: Long) {
        val mag = sqrt((x * x + y * y + z * z).toDouble())
        gravityMagEma = (0.9 * gravityMagEma) + (0.1 * mag)
        val linearImpulse = mag - gravityMagEma

        if (linearImpulse > 1.15 && !isAccelPeakRising && (now - lastAccelStepMs >= 260L)) {
            isAccelPeakRising = true
            lastAccelStepMs = now
            if (accelStepTimes.isNotEmpty() && (now - accelStepTimes.last()) > 2200L) {
                accelStepTimes.clear()
            }
            accelStepTimes.add(now)
            if (accelStepTimes.size == 2) {
                commitDetectorOrAccelSteps(2, fromDetector = false)
            } else if (accelStepTimes.size > 2) {
                commitDetectorOrAccelSteps(1, fromDetector = false)
            }
        } else if (linearImpulse < 0.35) {
            isAccelPeakRising = false
        }
    }

    private fun commitDetectorOrAccelSteps(count: Int, fromDetector: Boolean) {
        if (count <= 0) return
        synchronized(stepLock) {
            checkDayRolloverStatic(this)
            if (fromDetector) {
                pendingDetectorSteps += count
            }
            liveTodaySteps += count
            liveActiveSeconds += (count * 0.7).toInt().coerceAtLeast(1)
            liveDistanceKm = formatDistanceKm(liveTodaySteps)
            isWalkingNow = true
            recalculateSpeedStatic()
            currentActivity = activityLabelForSpeed(liveSpeedKmh)
            lastStepTimestamp = System.currentTimeMillis()
            scheduleInactivityResetStatic()

            val p = prefs ?: getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            p.edit()
                .putInt(KEY_TODAY_STEPS, liveTodaySteps)
                .putInt(KEY_ACTIVE_SECONDS, liveActiveSeconds)
                .apply()

            if (liveTodaySteps % 5 == 0 || count > 1) {
                checkBackgroundStepMilestonesStatic(this, p)
                ToolerStepWidgetProvider.updateAllWidgets(this)
                ToolerClockWidgetProvider.updateAllWidgets(this)
            }
            pushLiveTelemetry(force = true)
        }
    }

    private fun resetAllData() {
        detectorTimestamps.clear()
        isDetectorCadenceActive = false
        accelStepTimes.clear()
        resetPersistedAndMemory(this)
    }

    override fun onDestroy() {
        stopTracking()
        super.onDestroy()
    }
}
