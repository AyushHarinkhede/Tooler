package com.tooler.tooler

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.FlutterInjector
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.util.Calendar
import kotlin.math.abs

/**
 * TOOLER ROCK-SOLID NATIVE ALARM & TIMER SCHEDULING ENGINE
 * ---------------------------------------------------------------------------
 * Uses Android AlarmManager.setAlarmClock(...) so Alarms and Countdown Timers:
 *  - Wake up and ring reliably even if the user killed Tooler from RAM
 *  - Survive Doze mode, screen sleep, device reboots & time changes
 *  - Trigger ToolerAlertService + full-screen ToolerAlertActivity over both the
 *    Lock Screen and Home Screen
 */
object ToolerAlertEngine {

    private const val PREFS_NAME = "tooler_native_alerts"
    private const val KEY_ALARMS_JSON = "alarms_json"
    private const val KEY_SCHEDULED_CODES = "scheduled_codes_json"
    private const val KEY_TIMER_ACTIVE = "timer_active"
    private const val KEY_TIMER_TARGET_MS = "timer_target_ms"
    private const val KEY_TIMER_LABEL = "timer_label"
    private const val KEY_TIMER_SOUND = "timer_sound"
    private const val KEY_TIMER_VIBRATE = "timer_vibrate"
    private const val KEY_DISMISSED_ONCE_IDS = "dismissed_once_ids_json"
    private const val KEY_SNOOZED_JSON = "snoozed_alarms_json"

    private const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"
    private const val FLUTTER_TIMER_RUNNING = "flutter.tooler_timer_running"
    private const val FLUTTER_TIMER_TARGET = "flutter.tooler_timer_target_epoch"
    private const val FLUTTER_TIMER_REM = "flutter.timer_remaining_secs"

    const val TIMER_REQ_CODE = 1001
    private const val SNOOZE_REQ_BASE = 40000
    private const val ALARM_REQ_BASE = 20000

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun requestCodeForAlarmId(alarmId: String): Int {
        val h = abs(alarmId.hashCode()) % 15000
        return ALARM_REQ_BASE + h
    }

    fun requestCodeForSnooze(alarmId: String): Int {
        val h = abs(alarmId.hashCode()) % 15000
        return SNOOZE_REQ_BASE + h
    }

    /**
     * Ensures built-in alarm WAVs exist in persistent filesDir/tooler_sounds
     * so clearing cache never removes alarm tones when Tooler is killed from RAM.
     */
    fun ensurePersistentSoundFiles(context: Context) {
        try {
            val soundsDir = File(context.applicationContext.filesDir, "tooler_sounds")
            if (!soundsDir.exists()) soundsDir.mkdirs()
            val soundNames = listOf(
                "alert",
                "success",
                "alarm",
                "alarm_chime",
                "alarm_radar",
                "alarm_zen",
                "alarm_siren"
            )
            val loader = FlutterInjector.instance().flutterLoader()
            for (name in soundNames) {
                val outFile = File(soundsDir, "$name.wav")
                if (outFile.exists() && outFile.length() > 0) continue
                try {
                    val assetKey = loader.getLookupKeyForAsset("assets/sounds/$name.wav")
                    context.applicationContext.assets.open(assetKey).use { input ->
                        FileOutputStream(outFile).use { output ->
                            input.copyTo(output)
                        }
                    }
                } catch (_: Exception) {
                }
            }
        } catch (_: Exception) {
        }
    }

    fun resolveSoundFile(context: Context, soundKey: String): File? {
        val cleanKey = soundKey.replace(Regex("""[^\w-]"""), "").ifEmpty { "alarm" }
        val persistent = File(File(context.applicationContext.filesDir, "tooler_sounds"), "$cleanKey.wav")
        if (persistent.exists() && persistent.length() > 0) return persistent
        val cached = File(File(context.applicationContext.cacheDir, "tooler_sounds"), "$cleanKey.wav")
        if (cached.exists() && cached.length() > 0) return cached
        return null
    }

    fun syncAlarmsFromFlutter(context: Context, alarmsList: List<Map<String, Any?>>) {
        val appCtx = context.applicationContext
        ensurePersistentSoundFiles(appCtx)
        val p = prefs(appCtx)

        // Cancel any previously scheduled alarm request codes
        val oldCodesRaw = p.getString(KEY_SCHEDULED_CODES, "[]") ?: "[]"
        try {
            val oldArr = JSONArray(oldCodesRaw)
            for (i in 0 until oldArr.length()) {
                val code = oldArr.optInt(i, -1)
                if (code > 0) cancelPendingAlarmIntent(appCtx, code)
            }
        } catch (_: Exception) {
        }

        val savedArr = JSONArray()
        val newCodes = JSONArray()
        val nowMs = System.currentTimeMillis()

        for (map in alarmsList) {
            val obj = JSONObject()
            val id = (map["id"]?.toString() ?: "").ifBlank { continue }
            val hour = (map["hour"] as? Number)?.toInt() ?: 7
            val minute = (map["minute"] as? Number)?.toInt() ?: 0
            val label = map["label"]?.toString() ?: "Alarm"
            val isEnabled = map["isEnabled"] as? Boolean ?: true
            val sound = map["sound"] as? Boolean ?: true
            val vibrate = map["vibrate"] as? Boolean ?: true
            val snoozeMinutes = (map["snoozeMinutes"] as? Number)?.toInt() ?: 5
            val soundKey = map["soundKey"]?.toString() ?: "alarm"
            val customSoundPath = map["customSoundPath"]?.toString() ?: ""
            val mission = map["mission"]?.toString() ?: "math"
            val mathDifficulty = (map["mathDifficulty"] as? Number)?.toInt() ?: 1
            val shakeTarget = (map["shakeTarget"] as? Number)?.toInt() ?: 20
            val targetEpochMs = (map["targetEpochMs"] as? Number)?.toLong() ?: 0L

            val repeatList = ArrayList<Int>()
            val rawRepeat = map["repeatDays"] as? List<*>
            val repeatJson = JSONArray()
            rawRepeat?.forEach { d ->
                val dayInt = (d as? Number)?.toInt()
                if (dayInt != null && dayInt in 1..7) {
                    repeatList.add(dayInt)
                    repeatJson.put(dayInt)
                }
            }

            obj.put("id", id)
            obj.put("hour", hour)
            obj.put("minute", minute)
            obj.put("label", label)
            obj.put("isEnabled", isEnabled)
            obj.put("repeatDays", repeatJson)
            obj.put("sound", sound)
            obj.put("vibrate", vibrate)
            obj.put("snoozeMinutes", snoozeMinutes)
            obj.put("soundKey", soundKey)
            obj.put("customSoundPath", customSoundPath)
            obj.put("mission", mission)
            obj.put("mathDifficulty", mathDifficulty)
            obj.put("shakeTarget", shakeTarget)
            obj.put("targetEpochMs", targetEpochMs)
            savedArr.put(obj)

            if (isEnabled) {
                val triggerMs = computeNextTriggerMs(hour, minute, repeatList, nowMs)
                val reqCode = requestCodeForAlarmId(id)
                scheduleExactClockIntent(
                    context = appCtx,
                    requestCode = reqCode,
                    triggerMs = triggerMs,
                    alertType = "alarm",
                    alertId = id,
                    label = label,
                    sound = sound,
                    vibrate = vibrate,
                    soundKey = soundKey,
                    customSoundPath = customSoundPath,
                    snoozeMinutes = snoozeMinutes,
                    mission = mission,
                    mathDifficulty = mathDifficulty,
                    shakeTarget = shakeTarget,
                    isRepeat = repeatList.isNotEmpty()
                )
                newCodes.put(reqCode)
            }
        }

        p.edit()
            .putString(KEY_ALARMS_JSON, savedArr.toString())
            .putString(KEY_SCHEDULED_CODES, newCodes.toString())
            .apply()
    }

    fun computeNextTriggerMs(
        hour: Int,
        minute: Int,
        repeatDays: List<Int>,
        nowMs: Long = System.currentTimeMillis()
    ): Long {
        val cal = Calendar.getInstance().apply {
            timeInMillis = nowMs
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
        }

        if (repeatDays.isEmpty()) {
            if (cal.timeInMillis <= nowMs) {
                cal.add(Calendar.DAY_OF_YEAR, 1)
            }
            return cal.timeInMillis
        }

        for (offset in 0..7) {
            val candidate = (cal.clone() as Calendar).apply {
                add(Calendar.DAY_OF_YEAR, offset)
            }
            if (candidate.timeInMillis > nowMs) {
                val calDay = candidate.get(Calendar.DAY_OF_WEEK) // Sun=1, Mon=2..Sat=7
                val isoDay = if (calDay == Calendar.SUNDAY) 7 else calDay - 1 // Mon=1..Sun=7
                if (isoDay in repeatDays) {
                    return candidate.timeInMillis
                }
            }
        }
        cal.add(Calendar.DAY_OF_YEAR, 1)
        return cal.timeInMillis
    }

    fun scheduleTimerAlert(
        context: Context,
        targetEpochMs: Long,
        label: String,
        sound: Boolean = true,
        vibrate: Boolean = true
    ) {
        val appCtx = context.applicationContext
        ensurePersistentSoundFiles(appCtx)
        val nowMs = System.currentTimeMillis()
        if (targetEpochMs <= nowMs) return

        prefs(appCtx).edit()
            .putBoolean(KEY_TIMER_ACTIVE, true)
            .putLong(KEY_TIMER_TARGET_MS, targetEpochMs)
            .putString(KEY_TIMER_LABEL, label)
            .putBoolean(KEY_TIMER_SOUND, sound)
            .putBoolean(KEY_TIMER_VIBRATE, vibrate)
            .apply()

        scheduleExactClockIntent(
            context = appCtx,
            requestCode = TIMER_REQ_CODE,
            triggerMs = targetEpochMs,
            alertType = "timer",
            alertId = "timer_main",
            label = label,
            sound = sound,
            vibrate = vibrate,
            soundKey = "alarm",
            customSoundPath = "",
            snoozeMinutes = 1,
            mission = "slide",
            mathDifficulty = 1,
            shakeTarget = 15,
            isRepeat = false
        )
    }

    fun cancelTimerAlert(context: Context, stopService: Boolean = true) {
        val appCtx = context.applicationContext
        prefs(appCtx).edit()
            .putBoolean(KEY_TIMER_ACTIVE, false)
            .putLong(KEY_TIMER_TARGET_MS, 0L)
            .apply()
        cancelPendingAlarmIntent(appCtx, TIMER_REQ_CODE)
        if (stopService && ToolerAlertService.activeAlertType == "timer") {
            ToolerAlertService.stopIfRunning(appCtx)
        }
    }

    private fun scheduleExactClockIntent(
        context: Context,
        requestCode: Int,
        triggerMs: Long,
        alertType: String,
        alertId: String,
        label: String,
        sound: Boolean,
        vibrate: Boolean,
        soundKey: String,
        customSoundPath: String,
        snoozeMinutes: Int,
        mission: String,
        mathDifficulty: Int,
        shakeTarget: Int,
        isRepeat: Boolean
    ) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        val triggerIntent = Intent(context, ToolerAlertReceiver::class.java).apply {
            action = if (alertType == "timer") {
                ToolerAlertReceiver.ACTION_TIMER_TRIGGER
            } else {
                ToolerAlertReceiver.ACTION_ALARM_TRIGGER
            }
            putExtra(ToolerAlertService.EXTRA_ALERT_TYPE, alertType)
            putExtra(ToolerAlertService.EXTRA_ALERT_ID, alertId)
            putExtra(ToolerAlertService.EXTRA_LABEL, label)
            putExtra(ToolerAlertService.EXTRA_SOUND, sound)
            putExtra(ToolerAlertService.EXTRA_VIBRATE, vibrate)
            putExtra(ToolerAlertService.EXTRA_SOUND_KEY, soundKey)
            putExtra(ToolerAlertService.EXTRA_CUSTOM_PATH, customSoundPath)
            putExtra(ToolerAlertService.EXTRA_SNOOZE_MINS, snoozeMinutes)
            putExtra(ToolerAlertService.EXTRA_MISSION, mission)
            putExtra(ToolerAlertService.EXTRA_MATH_DIFF, mathDifficulty)
            putExtra(ToolerAlertService.EXTRA_SHAKE_TARGET, shakeTarget)
            putExtra(ToolerAlertService.EXTRA_IS_REPEAT, isRepeat)
            putExtra(ToolerAlertService.EXTRA_TRIGGER_MS, triggerMs)
        }

        val pendingIntent = PendingIntent.getBroadcast(
            context,
            requestCode,
            triggerIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val showIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val showPending = PendingIntent.getActivity(
            context,
            requestCode + 50000,
            showIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        try {
            // setAlarmClock wakes CPU out of Doze, works when killed from RAM, and bypasses BG FGS restrictions
            val clockInfo = AlarmManager.AlarmClockInfo(triggerMs, showPending)
            am.setAlarmClock(clockInfo, pendingIntent)
        } catch (_: SecurityException) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMs, pendingIntent)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerMs, pendingIntent)
                }
            } catch (_: Exception) {
            }
        } catch (_: Exception) {
        }
    }

    private fun cancelPendingAlarmIntent(context: Context, requestCode: Int) {
        try {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val action = if (requestCode == TIMER_REQ_CODE) {
                ToolerAlertReceiver.ACTION_TIMER_TRIGGER
            } else {
                ToolerAlertReceiver.ACTION_ALARM_TRIGGER
            }
            val intent = Intent(context, ToolerAlertReceiver::class.java).apply {
                this.action = action
            }
            val pi = PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
            )
            if (pi != null) {
                am.cancel(pi)
                pi.cancel()
            }
        } catch (_: Exception) {
        }
    }

    /**
     * Called when an alarm triggers in ToolerAlertReceiver so repeating alarms automatically
     * schedule their next weekday/daily trigger even while Tooler is killed from RAM.
     */
    fun rescheduleNextOccurrenceIfRepeat(context: Context, alarmId: String) {
        val appCtx = context.applicationContext
        val p = prefs(appCtx)
        val raw = p.getString(KEY_ALARMS_JSON, "[]") ?: "[]"
        try {
            val arr = JSONArray(raw)
            val nowPlus = System.currentTimeMillis() + 65_000L
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                if (obj.optString("id") != alarmId) continue
                if (!obj.optBoolean("isEnabled", false)) return
                val repJson = obj.optJSONArray("repeatDays") ?: JSONArray()
                if (repJson.length() == 0) return

                val repeatList = ArrayList<Int>()
                for (j in 0 until repJson.length()) {
                    repeatList.add(repJson.getInt(j))
                }
                val nextMs = computeNextTriggerMs(
                    obj.optInt("hour", 7),
                    obj.optInt("minute", 0),
                    repeatList,
                    nowPlus
                )
                scheduleExactClockIntent(
                    context = appCtx,
                    requestCode = requestCodeForAlarmId(alarmId),
                    triggerMs = nextMs,
                    alertType = "alarm",
                    alertId = alarmId,
                    label = obj.optString("label", "Alarm"),
                    sound = obj.optBoolean("sound", true),
                    vibrate = obj.optBoolean("vibrate", true),
                    soundKey = obj.optString("soundKey", "alarm"),
                    customSoundPath = obj.optString("customSoundPath", ""),
                    snoozeMinutes = obj.optInt("snoozeMinutes", 5),
                    mission = obj.optString("mission", "math"),
                    mathDifficulty = obj.optInt("mathDifficulty", 1),
                    shakeTarget = obj.optInt("shakeTarget", 20),
                    isRepeat = true
                )
                return
            }
        } catch (_: Exception) {
        }
    }

    fun handleNativeDismiss(context: Context, alertType: String, alertId: String, isRepeat: Boolean) {
        val appCtx = context.applicationContext
        val p = prefs(appCtx)

        if (alertType == "timer") {
            p.edit()
                .putBoolean(KEY_TIMER_ACTIVE, false)
                .putLong(KEY_TIMER_TARGET_MS, 0L)
                .apply()
            cancelPendingAlarmIntent(appCtx, TIMER_REQ_CODE)
            try {
                appCtx.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .remove(FLUTTER_TIMER_RUNNING)
                    .remove(FLUTTER_TIMER_TARGET)
                    .remove(FLUTTER_TIMER_REM)
                    .apply()
            } catch (_: Exception) {
            }
        } else if (!isRepeat && alertId.isNotBlank()) {
            // Remove one-time alarm from native list and record dismissed id for Flutter sync
            try {
                val dismissed = JSONArray(p.getString(KEY_DISMISSED_ONCE_IDS, "[]") ?: "[]")
                var exists = false
                for (i in 0 until dismissed.length()) {
                    if (dismissed.optString(i) == alertId) {
                        exists = true
                        break
                    }
                }
                if (!exists) dismissed.put(alertId)

                val oldArr = JSONArray(p.getString(KEY_ALARMS_JSON, "[]") ?: "[]")
                val kept = JSONArray()
                for (i in 0 until oldArr.length()) {
                    val obj = oldArr.getJSONObject(i)
                    if (obj.optString("id") != alertId) kept.put(obj)
                }

                p.edit()
                    .putString(KEY_DISMISSED_ONCE_IDS, dismissed.toString())
                    .putString(KEY_ALARMS_JSON, kept.toString())
                    .apply()
            } catch (_: Exception) {
            }
        }
    }

    fun handleNativeSnooze(
        context: Context,
        alertId: String,
        label: String,
        snoozeMinutes: Int,
        sound: Boolean,
        vibrate: Boolean,
        soundKey: String,
        customSoundPath: String,
        mission: String,
        mathDifficulty: Int,
        shakeTarget: Int,
        isRepeat: Boolean
    ) {
        val appCtx = context.applicationContext
        val mins = snoozeMinutes.coerceIn(1, 60)
        val triggerMs = System.currentTimeMillis() + (mins * 60_000L)

        scheduleExactClockIntent(
            context = appCtx,
            requestCode = requestCodeForSnooze(alertId),
            triggerMs = triggerMs,
            alertType = "alarm",
            alertId = alertId,
            label = "$label (Snoozed)",
            sound = sound,
            vibrate = vibrate,
            soundKey = soundKey,
            customSoundPath = customSoundPath,
            snoozeMinutes = mins,
            mission = mission,
            mathDifficulty = mathDifficulty,
            shakeTarget = shakeTarget,
            isRepeat = isRepeat
        )
    }

    fun handleNativeTimerPlusOneMinute(
        context: Context,
        label: String,
        sound: Boolean,
        vibrate: Boolean
    ): Long {
        val appCtx = context.applicationContext
        val targetMs = System.currentTimeMillis() + 60_000L
        scheduleTimerAlert(
            context = appCtx,
            targetEpochMs = targetMs,
            label = label.ifBlank { "01:00" },
            sound = sound,
            vibrate = vibrate
        )
        return targetMs
    }

    /**
     * Re-schedules all persisted enabled alarms & active timer after device boot,
     * app update, or system time/timezone change.
     */
    fun rescheduleAllFromDisk(context: Context) {
        val appCtx = context.applicationContext
        ensurePersistentSoundFiles(appCtx)
        val p = prefs(appCtx)
        val nowMs = System.currentTimeMillis()

        // 1. Alarms
        try {
            val raw = p.getString(KEY_ALARMS_JSON, "[]") ?: "[]"
            val arr = JSONArray(raw)
            val newCodes = JSONArray()
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                if (!obj.optBoolean("isEnabled", false)) continue
                val id = obj.optString("id")
                if (id.isBlank()) continue
                val repJson = obj.optJSONArray("repeatDays") ?: JSONArray()
                val repeatList = ArrayList<Int>()
                for (j in 0 until repJson.length()) {
                    repeatList.add(repJson.getInt(j))
                }
                val triggerMs = computeNextTriggerMs(
                    obj.optInt("hour", 7),
                    obj.optInt("minute", 0),
                    repeatList,
                    nowMs
                )
                val code = requestCodeForAlarmId(id)
                scheduleExactClockIntent(
                    context = appCtx,
                    requestCode = code,
                    triggerMs = triggerMs,
                    alertType = "alarm",
                    alertId = id,
                    label = obj.optString("label", "Alarm"),
                    sound = obj.optBoolean("sound", true),
                    vibrate = obj.optBoolean("vibrate", true),
                    soundKey = obj.optString("soundKey", "alarm"),
                    customSoundPath = obj.optString("customSoundPath", ""),
                    snoozeMinutes = obj.optInt("snoozeMinutes", 5),
                    mission = obj.optString("mission", "math"),
                    mathDifficulty = obj.optInt("mathDifficulty", 1),
                    shakeTarget = obj.optInt("shakeTarget", 20),
                    isRepeat = repeatList.isNotEmpty()
                )
                newCodes.put(code)
            }
            p.edit().putString(KEY_SCHEDULED_CODES, newCodes.toString()).apply()
        } catch (_: Exception) {
        }

        // 2. Active Timer
        val timerActive = p.getBoolean(KEY_TIMER_ACTIVE, false)
        val timerTarget = p.getLong(KEY_TIMER_TARGET_MS, 0L)
        if (timerActive && timerTarget > nowMs) {
            scheduleTimerAlert(
                context = appCtx,
                targetEpochMs = timerTarget,
                label = p.getString(KEY_TIMER_LABEL, "Timer") ?: "Timer",
                sound = p.getBoolean(KEY_TIMER_SOUND, true),
                vibrate = p.getBoolean(KEY_TIMER_VIBRATE, true)
            )
        }
    }

    fun consumePendingSyncState(context: Context): Map<String, Any> {
        val appCtx = context.applicationContext
        val p = prefs(appCtx)
        val dismissedIds = ArrayList<String>()
        try {
            val arr = JSONArray(p.getString(KEY_DISMISSED_ONCE_IDS, "[]") ?: "[]")
            for (i in 0 until arr.length()) {
                val id = arr.optString(i)
                if (id.isNotBlank()) dismissedIds.add(id)
            }
        } catch (_: Exception) {
        }
        p.edit().putString(KEY_DISMISSED_ONCE_IDS, "[]").apply()

        val timerActive = p.getBoolean(KEY_TIMER_ACTIVE, false)
        val timerTarget = p.getLong(KEY_TIMER_TARGET_MS, 0L)
        val timerLabel = p.getString(KEY_TIMER_LABEL, "") ?: ""

        return mapOf(
            "dismissedOnceIds" to dismissedIds,
            "timerActive" to timerActive,
            "timerTargetMs" to timerTarget,
            "timerLabel" to timerLabel
        )
    }

    fun getAlertPermissionsStatus(context: Context): Map<String, Any> {
        val appCtx = context.applicationContext
        val am = appCtx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val pm = appCtx.getSystemService(Context.POWER_SERVICE) as PowerManager

        val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            am.canScheduleExactAlarms()
        } else true

        val canFullScreen = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            nm.canUseFullScreenIntent()
        } else true

        val canOverlay = canDrawOverlaysCompat(appCtx)

        val notifEnabled = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            nm.areNotificationsEnabled()
        } else true

        val batteryIgnored = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            pm.isIgnoringBatteryOptimizations(appCtx.packageName)
        } else true

        val isRestrictedOverlayLikely = isRestrictedOverlayLikely(appCtx)

        return mapOf(
            "canScheduleExactAlarms" to canExact,
            "canUseFullScreenIntent" to canFullScreen,
            "canDrawOverlays" to canOverlay,
            "notificationsEnabled" to notifEnabled,
            "batteryOptimizationIgnored" to batteryIgnored,
            "isRestrictedOverlayLikely" to isRestrictedOverlayLikely,
            "sdkInt" to Build.VERSION.SDK_INT
        )
    }

    /**
     * Checks Display over other apps permission reliably across API levels,
     * including an AppOps fallback on Android 8-10 where Settings.canDrawOverlays
     * can briefly return a stale false right after returning from Settings.
     */
    fun canDrawOverlaysCompat(context: Context): Boolean {
        val appCtx = context.applicationContext
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        if (Settings.canDrawOverlays(appCtx)) return true
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.Q) {
            return try {
                val appOps = appCtx.getSystemService(Context.APP_OPS_SERVICE) as? android.app.AppOpsManager
                    ?: return false
                val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    appOps.unsafeCheckOpNoThrow(
                        android.app.AppOpsManager.OPSTR_SYSTEM_ALERT_WINDOW,
                        android.os.Process.myUid(),
                        appCtx.packageName
                    )
                } else {
                    @Suppress("DEPRECATION")
                    appOps.checkOpNoThrow(
                        android.app.AppOpsManager.OPSTR_SYSTEM_ALERT_WINDOW,
                        android.os.Process.myUid(),
                        appCtx.packageName
                    )
                }
                mode == android.app.AppOpsManager.MODE_ALLOWED
            } catch (_: Exception) {
                false
            }
        }
        return false
    }

    /**
     * Android 13+ Enhanced Confirmation Mode restricts Accessibility & Notification Listener
     * on non-store APK installs; Android 15 (API 35+) extended this to SYSTEM_ALERT_WINDOW.
     */
    fun isRestrictedSideloadLikely(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return false
        return try {
            val installer = context.packageManager.getInstallSourceInfo(context.packageName)
                .installingPackageName
            val trustedStores = setOf(
                "com.android.vending",
                "com.amazon.venezia",
                "com.sec.android.app.samsungapps"
            )
            installer == null || installer !in trustedStores
        } catch (_: Exception) {
            true
        }
    }

    /**
     * Only Android 15+ (API 35+) places Display over other apps behind
     * App Info -> Allow restricted settings for sideloaded APKs.
     * On Android 13-14, the standard overlay permission screen works directly.
     */
    fun isRestrictedOverlayLikely(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 35) return false
        val appCtx = context.applicationContext
        return isRestrictedSideloadLikely(appCtx) && !canDrawOverlaysCompat(appCtx)
    }

    internal fun launchFirstResolvableSettings(context: Context, intents: List<Intent>): Boolean {
        val fromActivity = context is android.app.Activity
        val pm = context.packageManager
        for (rawIntent in intents) {
            try {
                val intent = Intent(rawIntent)
                if (!fromActivity) {
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                if (intent.resolveActivity(pm) != null) {
                    context.startActivity(intent)
                    return true
                }
            } catch (_: Exception) {
            }
        }
        for (rawIntent in intents) {
            try {
                val intent = Intent(rawIntent)
                if (!fromActivity) {
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    fun openOverlayPermissionSettings(context: Context): Boolean {
        val pkgUri = Uri.parse("package:${context.packageName}")
        return launchFirstResolvableSettings(
            context,
            listOf(
                Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, pkgUri),
                Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION),
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri)
            )
        )
    }

    fun openAppInfoSettings(context: Context): Boolean {
        val pkgUri = Uri.parse("package:${context.packageName}")
        return launchFirstResolvableSettings(
            context,
            listOf(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri),
                Intent(Settings.ACTION_MANAGE_APPLICATIONS_SETTINGS)
            )
        )
    }

    fun openFullScreenIntentSettings(context: Context): Boolean {
        val pkgUri = Uri.parse("package:${context.packageName}")
        val candidates = ArrayList<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            candidates.add(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, pkgUri))
            candidates.add(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT))
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            candidates.add(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                }
            )
        }
        candidates.add(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri))
        return launchFirstResolvableSettings(context, candidates)
    }

    fun openExactAlarmSettings(context: Context): Boolean {
        val pkgUri = Uri.parse("package:${context.packageName}")
        val candidates = ArrayList<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            candidates.add(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, pkgUri))
        }
        candidates.add(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri))
        return launchFirstResolvableSettings(context, candidates)
    }
}
