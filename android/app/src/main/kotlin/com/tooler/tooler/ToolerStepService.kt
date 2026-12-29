package com.tooler.tooler

import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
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

/**
 * ---------------------------------------------------------------------------
 * TOOLER STEP SERVICE (24/7 Health Foreground Service + Multi-Sensor Fusion)
 * ---------------------------------------------------------------------------
 * - Runs continuously in the background using Android's `health` foreground
 *   service type (with silent IMPORTANCE_MIN notification, stopWithTask=false,
 *   and START_STICKY) so steps track even when the app is closed or swiped away.
 * - Uses Sensor.TYPE_STEP_COUNTER as the authoritative persisted step hub.
 * - Cross-validates live steps with ToolerStepFilterEngine (orientation-free
 *   linear acceleration bandpass, gyroscope shake rejection, autocorrelation
 *   periodicity, cadence CV gating, and an 8-step confirmation buffer) so
 *   shaking/tilting/tapping the phone in place never emits fake steps.
 * - Keeps ToolerStepSyncJobService (15-min JobScheduler) as a Doze-safe backup.
 * ---------------------------------------------------------------------------
 */
class ToolerStepService : Service(), SensorEventListener {

    companion object {
        const val ACTION_START_TRACKING = "com.tooler.tooler.ACTION_START_STEP_TRACKING"
        const val ACTION_STOP_TRACKING = "com.tooler.tooler.ACTION_STOP_STEP_TRACKING"
        const val ACTION_RESET_DATA = "com.tooler.tooler.ACTION_RESET_STEP_DATA"
        const val ACTION_SET_UI_MODE = "com.tooler.tooler.ACTION_SET_STEP_UI_MODE"
        const val EXTRA_UI_ACTIVE = "extra_ui_active"

        private const val TRACKER_CHANNEL_ID = "tooler_step_tracker_silent"
        private const val TRACKER_NOTIF_ID = 4100
        private const val TRACKER_NOTIF_THROTTLE_MS = 15_000L
        private const val TRACKER_NOTIF_STEP_INTERVAL = 25
        private const val BG_COUNTER_BATCH_US = 10_000_000 // 10s hardware batching when screen/UI idle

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
        const val KEY_BACKGROUND_ENABLED = "flutter.tooler_steps_bg_enabled_v2"

        // Live in-memory telemetry states
        @Volatile var isServiceRunning: Boolean = false
        @Volatile var isUiForegroundActive: Boolean = false
        @Volatile var liveTodaySteps: Int = 0
        @Volatile var liveActiveSeconds: Int = 0
        @Volatile var isHardwareSynced: Boolean = false
        @Volatile var isWalkingNow: Boolean = false
        @Volatile var isVehicleMode: Boolean = false
        @Volatile var isShakeFilteredNow: Boolean = false
        @Volatile var hasGyroscopeSensor: Boolean = false
        @Volatile var activeSensorMode: String = "hardware_hub"
        @Volatile var bufferedStepsPreview: Int = 0
        @Volatile var liveCadenceSpm: Double = 0.0
        @Volatile var liveSpeedKmh: Double = 0.0
        @Volatile var liveDistanceKm: Double = 0.0
        @Volatile var currentActivity: String = "Stationary"
        @Volatile var hasNavicFix: Boolean = false
        @Volatile var gnssSatellitesCount: Int = 0
        @Volatile var lastLatitude: Double = 0.0
        @Volatile var lastLongitude: Double = 0.0

        private val stepLock = Any()
        private val filterEngine = ToolerStepFilterEngine()
        var eventSink: EventChannel.EventSink? = null
        private val mainHandler = Handler(Looper.getMainLooper())
        private var lastPushTimestamp = 0L
        private var lastCounterEventMs = 0L
        private var lastNotifUpdateMs = 0L
        private var lastNotifSteps = -1

        @Volatile var confirmedHwSteps: Int = 0
        @Volatile var pendingDetectorSteps: Int = 0
        @Volatile var hasReceivedCounterEvent: Boolean = false

        private val inactivityResetRunnable = Runnable {
            synchronized(stepLock) {
                isWalkingNow = false
                isShakeFilteredNow = filterEngine.isShakeLikelyNow(System.currentTimeMillis())
                bufferedStepsPreview = 0
                pendingDetectorSteps = 0
                filterEngine.clearDetectorBuffer()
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
                        "isBackgroundTracking" to isServiceRunning,
                        "isWalking" to isWalkingNow,
                        "isVehicle" to isVehicleMode,
                        "isShakeFiltered" to isShakeFilteredNow,
                        "hasGyroscope" to hasGyroscopeSensor,
                        "sensorMode" to activeSensorMode,
                        "bufferedSteps" to bufferedStepsPreview,
                        "cadenceSpm" to liveCadenceSpm,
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

        fun isBackgroundTrackingEnabled(context: Context): Boolean {
            return try {
                val p = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                p.getBoolean(KEY_BACKGROUND_ENABLED, true)
            } catch (_: Throwable) {
                true
            }
        }

        /**
         * Starts continuous background tracking safely across API 24–36.
         * Falls back cleanly to JobScheduler + single snapshot sync if Android 14/15
         * disallows foreground service start from a background broadcast.
         */
        fun startBackgroundTrackingSafely(context: Context, uiActive: Boolean = false): Boolean {
            val appCtx = context.applicationContext
            if (!isBackgroundTrackingEnabled(appCtx)) return false
            if (!hasActivityPermission(appCtx) && hasHardwareStepSensors(appCtx)) return false

            ToolerStepSyncJobService.schedule(appCtx)

            val intent = Intent(appCtx, ToolerStepService::class.java).apply {
                action = ACTION_START_TRACKING
                putExtra(EXTRA_UI_ACTIVE, uiActive)
            }
            return try {
                ContextCompat.startForegroundService(appCtx, intent)
                true
            } catch (_: Throwable) {
                // On Android 14/15 background exemptions, fall back gracefully without crashing
                if (hasActivityPermission(appCtx)) {
                    syncHardwareSnapshotOnce(appCtx) {
                        pushLiveTelemetry(force = true)
                    }
                }
                false
            }
        }

        fun updateUiForegroundModeSafely(context: Context, uiActive: Boolean) {
            isUiForegroundActive = uiActive
            if (!isServiceRunning) return
            try {
                val intent = Intent(context.applicationContext, ToolerStepService::class.java).apply {
                    action = ACTION_SET_UI_MODE
                    putExtra(EXTRA_UI_ACTIVE, uiActive)
                }
                context.applicationContext.startService(intent)
            } catch (_: Throwable) {}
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
                    if (persistedSteps > confirmedHwSteps) {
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
                    bufferedStepsPreview = 0
                    liveActiveSeconds = 0
                    liveDistanceKm = 0.0
                    isWalkingNow = false
                    isShakeFilteredNow = false
                    liveCadenceSpm = 0.0
                    filterEngine.reset()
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
                    p.edit().putString(KEY_LAST_DATE, todayStr).apply()
                }
            }
        }

        fun processHardwareStepValue(context: Context, currentHwVal: Int) {
            synchronized(stepLock) {
                val now = System.currentTimeMillis()
                loadPersistedIntoMemory(context)
                checkDayRolloverStatic(context)

                val p = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val hasBaseline = p.getBoolean(KEY_HAS_BASELINE, false) || p.contains(KEY_HARDWARE_BASELINE)
                val savedBaseline = readPrefInt(p, KEY_HARDWARE_BASELINE, 0)
                val lastHwVal = readPrefInt(p, KEY_LAST_HARDWARE_VALUE, currentHwVal)
                val elapsedSinceLastMs = if (lastCounterEventMs > 0L) now - lastCounterEventMs else Long.MAX_VALUE
                lastCounterEventMs = now

                val baseSeed = maxOf(liveTodaySteps, confirmedHwSteps)
                val newBaseline: Int
                if (!hasBaseline || currentHwVal < lastHwVal) {
                    // Initial setup or post-reboot reset: preserve today's steps safely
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
                val delta = (computedHwSteps - confirmedHwSteps).coerceAtLeast(0)
                val isFirstSync = !hasReceivedCounterEvent
                hasReceivedCounterEvent = true

                val decision = filterEngine.shouldCommitCounterDelta(
                    delta = delta,
                    elapsedSinceLastCounterMs = elapsedSinceLastMs,
                    inForegroundLiveObservation = isUiForegroundActive && eventSink != null
                )

                // If active foreground shake caused a tiny 1–7 step blip, absorb into baseline
                if (decision == ToolerStepFilterEngine.CounterDeltaDecision.HOLD_AS_NOISE) {
                    val absorbedBaseline = currentHwVal - confirmedHwSteps
                    isShakeFilteredNow = true
                    bufferedStepsPreview = 0
                    pendingDetectorSteps = 0
                    p.edit()
                        .putInt(KEY_HARDWARE_BASELINE, absorbedBaseline)
                        .putBoolean(KEY_HAS_BASELINE, true)
                        .putInt(KEY_LAST_HARDWARE_VALUE, currentHwVal)
                        .apply()
                    pushLiveTelemetry(force = true)
                    return
                }

                val prevLive = liveTodaySteps
                if (computedHwSteps > confirmedHwSteps) {
                    confirmedHwSteps = computedHwSteps
                    pendingDetectorSteps = 0
                    bufferedStepsPreview = 0
                } else if (computedHwSteps == confirmedHwSteps && currentHwVal > lastHwVal) {
                    pendingDetectorSteps = 0
                }

                // Authoritative hardware counter prevents phantom foreground shake bumps from sticking
                val targetSteps = confirmedHwSteps
                val addedSteps = (targetSteps - prevLive).coerceAtLeast(0)
                if (targetSteps != prevLive || currentHwVal != lastHwVal || isFirstSync) {
                    liveTodaySteps = targetSteps
                    if (addedSteps > 0) {
                        liveActiveSeconds += (addedSteps * 0.7).toInt().coerceAtLeast(1)
                        liveDistanceKm = formatDistanceKm(liveTodaySteps)
                        isWalkingNow = true
                        isShakeFilteredNow = false
                        recalculateSpeedStatic()
                        currentActivity = activityLabelForSpeed(liveSpeedKmh)
                        scheduleInactivityResetStatic()
                    } else {
                        liveDistanceKm = formatDistanceKm(liveTodaySteps)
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
                        updateOngoingNotificationIfRunning(context, force = false)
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
                bufferedStepsPreview = 0
                liveActiveSeconds = 0
                liveDistanceKm = 0.0
                liveSpeedKmh = 0.0
                liveCadenceSpm = 0.0
                isWalkingNow = false
                isShakeFilteredNow = false
                lastCounterEventMs = 0L
                filterEngine.reset()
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
                updateOngoingNotificationIfRunning(context, force = true)
                pushLiveTelemetry(force = true)
            }
        }

        /**
         * Reads a single batched value from the device's always-on hardware step sensor
         * without requiring the app UI to be open, then immediately unregisters.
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

        private fun ensureTrackerChannel(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                if (nm.getNotificationChannel(TRACKER_CHANNEL_ID) == null) {
                    val ch = NotificationChannel(
                        TRACKER_CHANNEL_ID,
                        "24/7 Step Tracking",
                        NotificationManager.IMPORTANCE_MIN
                    ).apply {
                        description = "Silent ongoing indicator keeping hardware step tracking active in the background."
                        setShowBadge(false)
                        enableVibration(false)
                        enableLights(false)
                        setSound(null, null)
                        lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    }
                    nm.createNotificationChannel(ch)
                }
            }
        }

        private fun buildTrackerNotification(context: Context): Notification {
            ensureTrackerChannel(context)
            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            val pi = PendingIntent.getActivity(
                context,
                4099,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val calories = (liveTodaySteps * 0.042).toInt()
            val formattedSteps = String.format(Locale.US, "%,d", liveTodaySteps)
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, TRACKER_CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            builder
                .setSmallIcon(R.drawable.ic_step_notification)
                .setContentTitle("$formattedSteps steps today")
                .setContentText(
                    String.format(Locale.US, "%.2f km · %d kcal · Active tracking", liveDistanceKm, calories)
                )
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .setContentIntent(pi)
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                @Suppress("DEPRECATION")
                builder.setPriority(Notification.PRIORITY_MIN)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
            return builder.build()
        }

        private fun updateOngoingNotificationIfRunning(context: Context, force: Boolean) {
            if (!isServiceRunning) return
            val now = System.currentTimeMillis()
            val stepDiff = if (lastNotifSteps >= 0) kotlin.math.abs(liveTodaySteps - lastNotifSteps) else Int.MAX_VALUE
            if (!force && (now - lastNotifUpdateMs < TRACKER_NOTIF_THROTTLE_MS) && stepDiff < TRACKER_NOTIF_STEP_INTERVAL) {
                return
            }
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
                lastNotifUpdateMs = now
                lastNotifSteps = liveTodaySteps
                nm.notify(TRACKER_NOTIF_ID, buildTrackerNotification(context))
            } catch (_: Throwable) {}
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
    private var linearAccelSensor: Sensor? = null
    private var accelSensor: Sensor? = null
    private var gyroSensor: Sensor? = null

    private var prefs: SharedPreferences? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        try {
            prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
            hasGyroscopeSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_GYROSCOPE) != null

            initInstallTimestamp()
            loadPersistedIntoMemory(this)
            checkDayRolloverStatic(this)
        } catch (_: Throwable) {}
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val action = intent?.action ?: ACTION_START_TRACKING
            if (intent?.hasExtra(EXTRA_UI_ACTIVE) == true) {
                isUiForegroundActive = intent.getBooleanExtra(EXTRA_UI_ACTIVE, false)
            }

            when (action) {
                ACTION_START_TRACKING -> {
                    prefs?.edit()?.putBoolean(KEY_BACKGROUND_ENABLED, true)?.apply()
                    val startedFg = promoteToForegroundSafely()
                    isServiceRunning = true
                    registerSensors(highPrecisionUi = isUiForegroundActive || eventSink != null)
                    ToolerStepSyncJobService.schedule(this)
                    if (!startedFg && !hasActivityPermission(this) && hasHardwareStepSensors(this)) {
                        stopSelf()
                        return START_NOT_STICKY
                    }
                    pushLiveTelemetry(force = true)
                    return START_STICKY
                }
                ACTION_SET_UI_MODE -> {
                    if (isServiceRunning) {
                        registerSensors(highPrecisionUi = isUiForegroundActive || eventSink != null)
                        pushLiveTelemetry(force = true)
                    }
                    return START_STICKY
                }
                ACTION_STOP_TRACKING -> {
                    prefs?.edit()?.putBoolean(KEY_BACKGROUND_ENABLED, false)?.apply()
                    stopTracking()
                    stopSelf()
                    return START_NOT_STICKY
                }
                ACTION_RESET_DATA -> {
                    resetAllData()
                    return if (isServiceRunning) START_STICKY else START_NOT_STICKY
                }
            }
        } catch (_: Throwable) {}

        return START_STICKY
    }

    private fun promoteToForegroundSafely(): Boolean {
        val notification = buildTrackerNotification(this)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    TRACKER_NOTIF_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH
                )
            } else {
                startForeground(TRACKER_NOTIF_ID, notification)
            }
            lastNotifUpdateMs = System.currentTimeMillis()
            lastNotifSteps = liveTodaySteps
            true
        } catch (e: SecurityException) {
            false
        } catch (e: Throwable) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && e is ForegroundServiceStartNotAllowedException) {
                false
            } else {
                false
            }
        }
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

    private fun stopTracking() {
        isServiceRunning = false
        mainHandler.removeCallbacks(inactivityResetRunnable)
        try {
            sensorManager?.unregisterListener(this)
        } catch (_: Throwable) {}
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Throwable) {}
    }

    private fun registerSensors(highPrecisionUi: Boolean) {
        val sm = sensorManager ?: return
        try {
            sm.unregisterListener(this)
        } catch (_: Throwable) {}
        stepCounterSensor = null
        stepDetectorSensor = null
        linearAccelSensor = null
        accelSensor = null
        gyroSensor = null

        try {
            val permitted = hasActivityPermission(this)
            if (permitted) {
                // 1. Hardware Step Counter (always-on DSP hub — authoritative across background/Doze)
                val counter = sm.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
                if (counter != null) {
                    val delay = if (highPrecisionUi) SensorManager.SENSOR_DELAY_UI else SensorManager.SENSOR_DELAY_NORMAL
                    val batchUs = if (highPrecisionUi) 0 else BG_COUNTER_BATCH_US
                    if (sm.registerListener(this, counter, delay, batchUs)) {
                        stepCounterSensor = counter
                        if (highPrecisionUi) {
                            try { sm.flush(this) } catch (_: Throwable) {}
                        }
                    }
                }

                // 2. Hardware Step Detector (only while UI is active, strictly gated via 8-step buffer)
                if (highPrecisionUi) {
                    val detector = sm.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR)
                    if (detector != null && sm.registerListener(this, detector, SensorManager.SENSOR_DELAY_UI, 0)) {
                        stepDetectorSensor = detector
                    }
                }
            }

            val needImuFusion = (stepCounterSensor == null) || highPrecisionUi
            if (needImuFusion) {
                // 3. Linear Acceleration (preferred) or raw Accelerometer for bandpass + ACF + shake rejection
                val linAccel = sm.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
                if (linAccel != null && sm.registerListener(this, linAccel, SensorManager.SENSOR_DELAY_GAME, 0)) {
                    linearAccelSensor = linAccel
                } else {
                    val accel = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
                    if (accel != null && sm.registerListener(this, accel, SensorManager.SENSOR_DELAY_GAME, 0)) {
                        accelSensor = accel
                    }
                }

                // 4. Gyroscope cross-validation to reject in-place wrist shakes & flat vibration
                val gyro = sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
                hasGyroscopeSensor = gyro != null
                if (gyro != null && sm.registerListener(this, gyro, SensorManager.SENSOR_DELAY_GAME, 0)) {
                    gyroSensor = gyro
                }
            }

            activeSensorMode = when {
                stepCounterSensor != null && (linearAccelSensor != null || accelSensor != null) -> "fused_hw_imu"
                stepCounterSensor != null -> "hardware_hub"
                linearAccelSensor != null || accelSensor != null -> "imu_fusion"
                else -> "unavailable"
            }
            isHardwareSynced = stepCounterSensor != null || linearAccelSensor != null || accelSensor != null
        } catch (_: Throwable) {
            activeSensorMode = "unavailable"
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
                    isHardwareSynced = true
                    processHardwareStepValue(this, currentHwVal)
                }
                Sensor.TYPE_STEP_DETECTOR -> {
                    if (event.values[0] == 1.0f) {
                        isHardwareSynced = true
                        handleStepDetectorEvent(now)
                    }
                }
                Sensor.TYPE_GYROSCOPE -> {
                    filterEngine.onGyroscopeSample(
                        event.values[0],
                        event.values[1],
                        event.values[2],
                        now
                    )
                    if (filterEngine.isShakeLikelyNow(now) && !isShakeFilteredNow) {
                        synchronized(stepLock) {
                            isShakeFilteredNow = true
                            bufferedStepsPreview = 0
                            isWalkingNow = false
                            pushLiveTelemetry(force = true)
                        }
                    }
                }
                Sensor.TYPE_LINEAR_ACCELERATION -> {
                    handleImuAccelSample(event.values[0], event.values[1], event.values[2], now, includesGravity = false)
                }
                Sensor.TYPE_ACCELEROMETER -> {
                    if (linearAccelSensor == null) {
                        handleImuAccelSample(event.values[0], event.values[1], event.values[2], now, includesGravity = true)
                    }
                }
            }
        } catch (_: Throwable) {}
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private fun handleStepDetectorEvent(now: Long) {
        val eval = filterEngine.onHardwareStepDetectorEvent(now)
        synchronized(stepLock) {
            isShakeFilteredNow = eval.isShakeFiltered
            bufferedStepsPreview = eval.tentativeBufferedSteps
            if (eval.cadenceSpm > 0.0) {
                liveCadenceSpm = eval.cadenceSpm
            }
            if (eval.committedSteps > 0) {
                // Only advance live UI count after 8 rhythmic confirmed steps; hardware counter remains persisted truth
                if (stepCounterSensor == null) {
                    commitImuFallbackSteps(eval.committedSteps)
                } else {
                    pendingDetectorSteps += eval.committedSteps
                    isWalkingNow = true
                    recalculateSpeedStatic()
                    currentActivity = activityLabelForSpeed(liveSpeedKmh)
                    scheduleInactivityResetStatic()
                    pushLiveTelemetry(force = true)
                }
            } else if (eval.isShakeFiltered || eval.tentativeBufferedSteps > 0) {
                pushLiveTelemetry(force = false)
            }
        }
    }

    private fun handleImuAccelSample(
        x: Float,
        y: Float,
        z: Float,
        now: Long,
        includesGravity: Boolean
    ) {
        val eval = filterEngine.onAccelerometerSample(x, y, z, now, includesGravity)
        synchronized(stepLock) {
            val prevShake = isShakeFilteredNow
            isShakeFilteredNow = eval.isShakeFiltered
            if (eval.cadenceSpm > 0.0) {
                liveCadenceSpm = eval.cadenceSpm
            }
            if (stepCounterSensor == null) {
                bufferedStepsPreview = eval.tentativeBufferedSteps
                if (eval.committedSteps > 0) {
                    commitImuFallbackSteps(eval.committedSteps)
                } else if (prevShake != isShakeFilteredNow) {
                    pushLiveTelemetry(force = true)
                }
            } else if (prevShake != isShakeFilteredNow) {
                pushLiveTelemetry(force = true)
            }
        }
    }

    private fun commitImuFallbackSteps(count: Int) {
        if (count <= 0) return
        synchronized(stepLock) {
            checkDayRolloverStatic(this)
            liveTodaySteps += count
            liveActiveSeconds += (count * 0.7).toInt().coerceAtLeast(1)
            liveDistanceKm = formatDistanceKm(liveTodaySteps)
            isWalkingNow = true
            isShakeFilteredNow = false
            recalculateSpeedStatic()
            currentActivity = activityLabelForSpeed(liveSpeedKmh)
            scheduleInactivityResetStatic()

            val p = prefs ?: getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            p.edit()
                .putInt(KEY_TODAY_STEPS, liveTodaySteps)
                .putInt(KEY_ACTIVE_SECONDS, liveActiveSeconds)
                .apply()

            if (liveTodaySteps % 5 == 0 || count >= 8) {
                checkBackgroundStepMilestonesStatic(this, p)
                ToolerStepWidgetProvider.updateAllWidgets(this)
                ToolerClockWidgetProvider.updateAllWidgets(this)
                updateOngoingNotificationIfRunning(this, force = false)
            }
            pushLiveTelemetry(force = true)
        }
    }

    private fun resetAllData() {
        filterEngine.reset()
        resetPersistedAndMemory(this)
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Re-schedule Doze-safe sync job when user swipes app from Recents; keep tracking alive
        if (isBackgroundTrackingEnabled(this) && hasActivityPermission(this)) {
            ToolerStepSyncJobService.schedule(this)
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        stopTracking()
        super.onDestroy()
    }
}
