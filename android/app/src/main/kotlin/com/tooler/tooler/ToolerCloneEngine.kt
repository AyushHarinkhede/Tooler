package com.tooler.tooler

import android.app.AlarmManager
import android.app.AppOpsManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.graphics.Typeface
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.ExifInterface
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.Process
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput
import androidx.core.content.ContextCompat
import androidx.core.graphics.drawable.IconCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileOutputStream
import kotlin.concurrent.thread
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Native Android scheduling, foreground-surface detection, persistent media store,
 * and situational Call/Message delivery engine for the Tooler Clone section.
 */
object ToolerCloneEngine {

    enum class DeviceSurface {
        LOCKED_OR_SCREEN_OFF,
        TOOLER_FOREGROUND,
        HOME_SCREEN,
        OTHER_APP_OPEN,
        UNLOCKED_UNKNOWN
    }

    private const val PREFS_NAME = "tooler_clone_data"
    private const val KEY_CALLS_JSON = "clone_calls_json"
    private const val KEY_MESSAGES_JSON = "clone_messages_json"
    private const val KEY_CALL_CODES = "clone_call_codes_json"
    private const val KEY_MSG_CODES = "clone_msg_codes_json"
    private const val KEY_STATUS_UPDATES = "clone_status_updates_json"

    const val MSG_CHANNEL_ID = "tooler_clone_messages_v2"
    const val REMOTE_INPUT_KEY = "clone_reply_text"

    private const val CALL_REQ_BASE = 60000
    private const val MSG_REQ_BASE = 70000
    private const val MSG_NOTIF_BASE = 78000

    const val EXTRA_CALL_ID = "cloneCallId"
    const val EXTRA_CALLER_NAME = "cloneCallerName"
    const val EXTRA_CALLER_NUMBER = "cloneCallerNumber"
    const val EXTRA_CALLER_SUBTITLE = "cloneCallerSubtitle"
    const val EXTRA_DP_PATH = "cloneDpPath"
    const val EXTRA_BG_PATH = "cloneBgPath"
    const val EXTRA_UI_STYLE = "cloneUiStyle" // "google" | "apple" | "samsung" | "tooler"
    const val EXTRA_RINGTONE_KEY = "cloneRingtoneKey"
    const val EXTRA_CUSTOM_RINGTONE = "cloneCustomRingtone"
    const val EXTRA_VIBRATE = "cloneVibrate"
    const val EXTRA_SOUND = "cloneSound"
    const val EXTRA_ACCENT_HEX = "cloneAccentHex"
    const val EXTRA_AUTO_ANSWER = "cloneAutoAnswer"
    const val EXTRA_IS_PREVIEW = "cloneIsPreview"
    const val EXTRA_DELIVERY_MODE = "cloneDeliveryMode" // smart | always_fullscreen | popup_tap_fullscreen | notification_only

    const val EXTRA_MSG_ID = "cloneMsgId"
    const val EXTRA_MSG_BODY = "cloneMsgBody"
    const val EXTRA_MSG_APP_LABEL = "cloneMsgAppLabel"
    const val EXTRA_MSG_TIMESTAMP = "cloneMsgTimestamp"
    const val EXTRA_THEME_MODE = "cloneThemeMode" // "auto" | "light" | "dark"
    const val EXTRA_APP_IS_DARK = "cloneAppIsDark"

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun callRequestCode(callId: String): Int = CALL_REQ_BASE + (abs(callId.hashCode()) % 9000)
    fun messageRequestCode(msgId: String): Int = MSG_REQ_BASE + (abs(msgId.hashCode()) % 7000)
    fun messageNotificationId(msgId: String): Int = MSG_NOTIF_BASE + (abs(msgId.hashCode()) % 9000)

    // =========================================================================
    // SITUATIONAL FOREGROUND DETECTION & CLONE BACKEND READINESS
    // =========================================================================

    fun isDeviceDndActive(context: Context): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val nm = context.applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                val filter = nm?.currentInterruptionFilter ?: NotificationManager.INTERRUPTION_FILTER_ALL
                filter != NotificationManager.INTERRUPTION_FILTER_ALL &&
                    filter != NotificationManager.INTERRUPTION_FILTER_UNKNOWN
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    fun hasUsageAccess(context: Context): Boolean {
        return try {
            val appCtx = context.applicationContext
            val appOps = appCtx.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                appOps.unsafeCheckOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    appCtx.packageName
                )
            } else {
                @Suppress("DEPRECATION")
                appOps.checkOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    appCtx.packageName
                )
            }
            if (mode == AppOpsManager.MODE_ALLOWED) return true
            if (mode == AppOpsManager.MODE_DEFAULT) {
                return ContextCompat.checkSelfPermission(
                    appCtx,
                    android.Manifest.permission.PACKAGE_USAGE_STATS
                ) == PackageManager.PERMISSION_GRANTED
            }
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun getLauncherPackages(context: Context): Set<String> {
        val out = HashSet<String>()
        try {
            val pm = context.packageManager
            val homeIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
            val resolvedList = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.queryIntentActivities(
                    homeIntent,
                    PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                pm.queryIntentActivities(homeIntent, PackageManager.MATCH_DEFAULT_ONLY)
            }
            for (ri in resolvedList) {
                ri.activityInfo?.packageName?.let { out.add(it) }
            }
            val def = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.resolveActivity(
                    homeIntent,
                    PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                pm.resolveActivity(homeIntent, PackageManager.MATCH_DEFAULT_ONLY)
            }
            def?.activityInfo?.packageName?.let { out.add(it) }
        } catch (_: Exception) {
        }
        return out
    }

    /**
     * Classifies the live device surface state so Fake Calls & Fake Messages know whether
     * the device is Locked/Off, on the Home Screen, inside Tooler, or inside another open app.
     */
    fun classifyDeviceSurface(context: Context): DeviceSurface {
        val appCtx = context.applicationContext
        val pm = appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val km = appCtx.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager

        if (pm != null && !pm.isInteractive) return DeviceSurface.LOCKED_OR_SCREEN_OFF
        if (km != null && km.isKeyguardLocked) return DeviceSurface.LOCKED_OR_SCREEN_OFF
        if (MainActivity.isAppForeground) return DeviceSurface.TOOLER_FOREGROUND

        if (!hasUsageAccess(appCtx)) {
            return DeviceSurface.UNLOCKED_UNKNOWN
        }

        val launchers = getLauncherPackages(appCtx)
        val ignoredSystemPkgs = setOf(
            "android",
            "com.android.systemui",
            "com.google.android.permissioncontroller",
            "com.android.permissioncontroller"
        )

        var foregroundPkg: String? = null
        try {
            val usm = appCtx.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
            val now = System.currentTimeMillis()
            val events = usm?.queryEvents(now - 30L * 60_000L, now)
            if (events != null) {
                val ev = UsageEvents.Event()
                var latestTs = 0L
                while (events.hasNextEvent()) {
                    events.getNextEvent(ev)
                    val isFg = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        ev.eventType == UsageEvents.Event.ACTIVITY_RESUMED ||
                            ev.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND
                    } else {
                        @Suppress("DEPRECATION")
                        ev.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND
                    }
                    if (isFg && ev.timeStamp >= latestTs) {
                        val pkg = ev.packageName ?: continue
                        if (pkg !in ignoredSystemPkgs) {
                            latestTs = ev.timeStamp
                            foregroundPkg = pkg
                        }
                    }
                }
            }

            if (foregroundPkg == null) {
                val stats = usm?.queryUsageStats(
                    UsageStatsManager.INTERVAL_DAILY,
                    now - 6L * 3600_000L,
                    now
                )
                val latestStat = stats
                    ?.filter { it.packageName !in ignoredSystemPkgs && it.lastTimeUsed > 0L }
                    ?.maxByOrNull { it.lastTimeUsed }
                foregroundPkg = latestStat?.packageName
            }
        } catch (_: Exception) {
        }

        return when {
            foregroundPkg == null -> DeviceSurface.HOME_SCREEN
            foregroundPkg == appCtx.packageName -> DeviceSurface.TOOLER_FOREGROUND
            foregroundPkg in launchers -> DeviceSurface.HOME_SCREEN
            else -> DeviceSurface.OTHER_APP_OPEN
        }
    }

    fun getCloneReadinessStatus(context: Context): Map<String, Any> {
        val base = HashMap<String, Any>(ToolerAlertEngine.getAlertPermissionsStatus(context))
        val hasUsage = hasUsageAccess(context)
        val canDraw = base["canDrawOverlays"] as? Boolean ?: false
        val canFull = base["canUseFullScreenIntent"] as? Boolean ?: true
        val restrictedSideload = ToolerAlertEngine.isRestrictedSideloadLikely(context)
        base["hasUsageAccess"] = hasUsage
        base["isRestrictedOverlayLikely"] = restrictedSideload && (!canDraw || !hasUsage || !canFull)
        return base
    }

    fun openUsageAccessSettings(context: Context): Boolean {
        val pkgUri = Uri.parse("package:${context.packageName}")
        val candidates = ArrayList<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            candidates.add(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS, pkgUri))
        }
        candidates.add(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).apply {
            putExtra(":settings:fragment_args_key", context.packageName)
        })
        candidates.add(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
        candidates.add(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri))
        return ToolerAlertEngine.launchFirstResolvableSettings(context, candidates)
    }

    fun openBatteryOptimizationSettings(context: Context): Boolean {
        val pkgUri = Uri.parse("package:${context.packageName}")
        return ToolerAlertEngine.launchFirstResolvableSettings(
            context,
            listOf(
                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkgUri),
                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri)
            )
        )
    }

    // =========================================================================
    // PERSISTENT MEDIA IMPORT (DP / BG / RINGTONE)
    // =========================================================================

    fun importPickedImage(
        context: Context,
        uri: Uri,
        kind: String, // "dp" or "bg"
        callback: (Map<String, Any>) -> Unit
    ) {
        val appCtx = context.applicationContext
        thread(name = "ToolerCloneImgImport", isDaemon = true) {
            try {
                val rawBytes = appCtx.contentResolver.openInputStream(uri)?.use { it.readBytes() }
                if (rawBytes == null || rawBytes.isEmpty()) {
                    callback(hashMapOf("ok" to false, "error" to "Could not read selected image"))
                    return@thread
                }

                var rotationDegrees = 0f
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    try {
                        val exif = ExifInterface(ByteArrayInputStream(rawBytes))
                        rotationDegrees = when (
                            exif.getAttributeInt(
                                ExifInterface.TAG_ORIENTATION,
                                ExifInterface.ORIENTATION_NORMAL
                            )
                        ) {
                            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                            else -> 0f
                        }
                    } catch (_: Exception) {
                    }
                }

                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, bounds)
                val maxTarget = if (kind == "dp") 640 else 1600
                var sample = 1
                val largest = max(bounds.outWidth, bounds.outHeight)
                while (largest / sample > maxTarget) {
                    sample *= 2
                }

                val decoded = BitmapFactory.decodeByteArray(
                    rawBytes,
                    0,
                    rawBytes.size,
                    BitmapFactory.Options().apply { inSampleSize = sample }
                )
                if (decoded == null) {
                    callback(hashMapOf("ok" to false, "error" to "Unsupported image format"))
                    return@thread
                }

                val oriented = if (rotationDegrees != 0f) {
                    val m = Matrix().apply { postRotate(rotationDegrees) }
                    val rotated = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, m, true)
                    if (rotated !== decoded) decoded.recycle()
                    rotated
                } else {
                    decoded
                }

                val mediaDir = File(appCtx.filesDir, "clone_media").apply {
                    if (!exists()) mkdirs()
                }
                val ext = if (kind == "dp") "png" else "jpg"
                val destFile = File(mediaDir, "${kind}_${System.currentTimeMillis()}.$ext")
                FileOutputStream(destFile).use { out ->
                    if (kind == "dp") {
                        oriented.compress(Bitmap.CompressFormat.PNG, 95, out)
                    } else {
                        oriented.compress(Bitmap.CompressFormat.JPEG, 90, out)
                    }
                }
                oriented.recycle()

                callback(hashMapOf("ok" to true, "path" to destFile.absolutePath))
            } catch (e: Exception) {
                callback(hashMapOf("ok" to false, "error" to (e.message ?: "Image import failed")))
            }
        }
    }

    fun deleteLocalMedia(path: String?) {
        if (path.isNullOrBlank()) return
        try {
            val f = File(path)
            if (f.exists() && f.isFile) f.delete()
        } catch (_: Exception) {
        }
    }

    // =========================================================================
    // CALL SCHEDULING & INSTANT TRIGGER
    // =========================================================================

    fun syncScheduledCalls(context: Context, callsList: List<Map<String, Any?>>) {
        val appCtx = context.applicationContext
        ToolerAlertEngine.ensurePersistentSoundFiles(appCtx)
        val p = prefs(appCtx)

        try {
            val oldArr = JSONArray(p.getString(KEY_CALL_CODES, "[]") ?: "[]")
            for (i in 0 until oldArr.length()) {
                val code = oldArr.optInt(i, -1)
                if (code > 0) cancelPendingIntent(appCtx, code, ToolerCloneReceiver.ACTION_CLONE_CALL_TRIGGER)
            }
        } catch (_: Exception) {
        }

        val savedArr = JSONArray()
        val newCodes = JSONArray()
        val nowMs = System.currentTimeMillis()

        for (map in callsList) {
            val id = (map["id"]?.toString() ?: "").ifBlank { continue }
            val status = map["status"]?.toString() ?: "pending"
            val scheduledAtMs = (map["scheduledAtMs"] as? Number)?.toLong() ?: 0L

            val obj = JSONObject().apply {
                put("id", id)
                put("profileId", map["profileId"]?.toString() ?: "")
                put("callerName", map["callerName"]?.toString() ?: "Unknown")
                put("callerNumber", map["callerNumber"]?.toString() ?: "+91 98765 43210")
                put("callerSubtitle", map["callerSubtitle"]?.toString() ?: "Mobile")
                put("dpPath", map["dpPath"]?.toString() ?: "")
                put("bgPath", map["bgPath"]?.toString() ?: "")
                put("uiStyle", map["uiStyle"]?.toString() ?: "google")
                put("deliveryMode", map["deliveryMode"]?.toString() ?: "smart")
                put("ringtoneKey", map["ringtoneKey"]?.toString() ?: "system_ringtone")
                put("customRingtonePath", map["customRingtonePath"]?.toString() ?: "")
                put("sound", map["sound"] as? Boolean ?: true)
                put("vibrate", map["vibrate"] as? Boolean ?: true)
                put("accentHex", map["accentHex"]?.toString() ?: "#A855F7")
                put("themeMode", map["themeMode"]?.toString() ?: "auto")
                put("appIsDark", map["appIsDark"] as? Boolean ?: false)
                put("scheduledAtMs", scheduledAtMs)
                put("status", status)
            }
            savedArr.put(obj)

            if (status == "pending" && scheduledAtMs > nowMs - 3_000L) {
                val code = callRequestCode(id)
                scheduleCallIntent(appCtx, code, obj, max(scheduledAtMs, nowMs + 500L))
                newCodes.put(code)
            }
        }

        p.edit()
            .putString(KEY_CALLS_JSON, savedArr.toString())
            .putString(KEY_CALL_CODES, newCodes.toString())
            .apply()
    }

    private fun scheduleCallIntent(
        context: Context,
        requestCode: Int,
        obj: JSONObject,
        triggerMs: Long
    ) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val triggerIntent = Intent(context, ToolerCloneReceiver::class.java).apply {
            action = ToolerCloneReceiver.ACTION_CLONE_CALL_TRIGGER
            putCallExtrasFromJson(this, obj)
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            requestCode,
            triggerIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val showIntent = Intent(context, ToolerFakeCallActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putCallExtrasFromJson(this, obj)
        }
        val showPending = PendingIntent.getActivity(
            context,
            requestCode + 25000,
            showIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        try {
            val clockInfo = AlarmManager.AlarmClockInfo(triggerMs, showPending)
            am.setAlarmClock(clockInfo, pendingIntent)
        } catch (_: SecurityException) {
            scheduleFallbackExact(am, triggerMs, pendingIntent)
        } catch (_: Exception) {
            scheduleFallbackExact(am, triggerMs, pendingIntent)
        }
    }

    fun triggerFakeCallNow(context: Context, callMap: Map<String, Any?>) {
        val appCtx = context.applicationContext
        ToolerAlertEngine.ensurePersistentSoundFiles(appCtx)
        val isPreview = callMap["isPreview"] as? Boolean ?: false
        val obj = JSONObject().apply {
            put("id", callMap["id"]?.toString() ?: "instant_${System.currentTimeMillis()}")
            put("callerName", callMap["callerName"]?.toString() ?: "Unknown")
            put("callerNumber", callMap["callerNumber"]?.toString() ?: "+91 98765 43210")
            put("callerSubtitle", callMap["callerSubtitle"]?.toString() ?: "Mobile")
            put("dpPath", callMap["dpPath"]?.toString() ?: "")
            put("bgPath", callMap["bgPath"]?.toString() ?: "")
            put("uiStyle", callMap["uiStyle"]?.toString() ?: "google")
            put("deliveryMode", callMap["deliveryMode"]?.toString() ?: "smart")
            put("ringtoneKey", callMap["ringtoneKey"]?.toString() ?: "system_ringtone")
            put("customRingtonePath", callMap["customRingtonePath"]?.toString() ?: "")
            put("sound", callMap["sound"] as? Boolean ?: true)
            put("vibrate", callMap["vibrate"] as? Boolean ?: true)
            put("accentHex", callMap["accentHex"]?.toString() ?: "#A855F7")
            put("themeMode", callMap["themeMode"]?.toString() ?: "auto")
            put("appIsDark", callMap["appIsDark"] as? Boolean ?: false)
            put("isPreview", isPreview)
        }
        startIncomingCallService(appCtx, obj)
    }

    fun startIncomingCallService(context: Context, obj: JSONObject) {
        val appCtx = context.applicationContext
        val callId = obj.optString("id")
        val isPreview = obj.optBoolean("isPreview", false)
        if (!isPreview && isDeviceDndActive(appCtx)) {
            if (callId.isNotBlank()) {
                recordStatusUpdate(appCtx, "call", callId, "suppressed_dnd")
            }
            return
        }
        val svcIntent = Intent(appCtx, ToolerFakeCallService::class.java).apply {
            putCallExtrasFromJson(this, obj)
        }
        try {
            ContextCompat.startForegroundService(appCtx, svcIntent)
        } catch (_: Exception) {
            // Fallback: if foreground-service start blocked, open UI directly when permitted
            val surface = classifyDeviceSurface(appCtx)
            if (surface == DeviceSurface.TOOLER_FOREGROUND ||
                surface == DeviceSurface.LOCKED_OR_SCREEN_OFF ||
                Settings.canDrawOverlays(appCtx)
            ) {
                val uiIntent = Intent(appCtx, ToolerFakeCallActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    putCallExtrasFromJson(this, obj)
                }
                try {
                    appCtx.startActivity(uiIntent)
                } catch (_: Exception) {
                }
            }
        }
    }

    fun putCallExtrasFromJson(intent: Intent, obj: JSONObject) {
        intent.putExtra(EXTRA_CALL_ID, obj.optString("id"))
        intent.putExtra(EXTRA_CALLER_NAME, obj.optString("callerName", "Unknown"))
        intent.putExtra(EXTRA_CALLER_NUMBER, obj.optString("callerNumber", "+91 98765 43210"))
        intent.putExtra(EXTRA_CALLER_SUBTITLE, obj.optString("callerSubtitle", "Mobile"))
        intent.putExtra(EXTRA_DP_PATH, obj.optString("dpPath", ""))
        intent.putExtra(EXTRA_BG_PATH, obj.optString("bgPath", ""))
        intent.putExtra(EXTRA_UI_STYLE, obj.optString("uiStyle", "google"))
        intent.putExtra(EXTRA_DELIVERY_MODE, obj.optString("deliveryMode", "smart"))
        intent.putExtra(EXTRA_RINGTONE_KEY, obj.optString("ringtoneKey", "system_ringtone"))
        intent.putExtra(EXTRA_CUSTOM_RINGTONE, obj.optString("customRingtonePath", ""))
        intent.putExtra(EXTRA_SOUND, obj.optBoolean("sound", true))
        intent.putExtra(EXTRA_VIBRATE, obj.optBoolean("vibrate", true))
        intent.putExtra(EXTRA_ACCENT_HEX, obj.optString("accentHex", "#A855F7"))
        intent.putExtra(EXTRA_THEME_MODE, obj.optString("themeMode", "auto"))
        intent.putExtra(EXTRA_APP_IS_DARK, obj.optBoolean("appIsDark", false))
        intent.putExtra(EXTRA_IS_PREVIEW, obj.optBoolean("isPreview", false))
    }

    // =========================================================================
    // MESSAGE SCHEDULING & SITUATIONAL DELIVERY (LOCK/HOME FULLSCREEN, APP POPUP)
    // =========================================================================

    fun syncScheduledMessages(context: Context, messagesList: List<Map<String, Any?>>) {
        val appCtx = context.applicationContext
        val p = prefs(appCtx)

        try {
            val oldArr = JSONArray(p.getString(KEY_MSG_CODES, "[]") ?: "[]")
            for (i in 0 until oldArr.length()) {
                val code = oldArr.optInt(i, -1)
                if (code > 0) cancelPendingIntent(appCtx, code, ToolerCloneReceiver.ACTION_CLONE_MESSAGE_TRIGGER)
            }
        } catch (_: Exception) {
        }

        val savedArr = JSONArray()
        val newCodes = JSONArray()
        val nowMs = System.currentTimeMillis()

        for (map in messagesList) {
            val id = (map["id"]?.toString() ?: "").ifBlank { continue }
            val status = map["status"]?.toString() ?: "pending"
            val scheduledAtMs = (map["scheduledAtMs"] as? Number)?.toLong() ?: 0L

            val obj = JSONObject().apply {
                put("id", id)
                put("profileId", map["profileId"]?.toString() ?: "")
                put("senderName", map["senderName"]?.toString() ?: "Unknown")
                put("senderNumber", map["senderNumber"]?.toString() ?: "+91 98765 43210")
                put("dpPath", map["dpPath"]?.toString() ?: "")
                put("messageBody", map["messageBody"]?.toString() ?: "")
                put("appLabel", map["appLabel"]?.toString() ?: "Messages")
                put("uiStyle", map["uiStyle"]?.toString() ?: "google")
                put("deliveryMode", map["deliveryMode"]?.toString() ?: "smart")
                put("sound", map["sound"] as? Boolean ?: true)
                put("vibrate", map["vibrate"] as? Boolean ?: true)
                put("accentHex", map["accentHex"]?.toString() ?: "#3B82F6")
                put("themeMode", map["themeMode"]?.toString() ?: "auto")
                put("appIsDark", map["appIsDark"] as? Boolean ?: false)
                put("scheduledAtMs", scheduledAtMs)
                put("status", status)
                put("replyText", map["replyText"]?.toString() ?: "")
            }
            savedArr.put(obj)

            if (status == "pending" && scheduledAtMs > nowMs - 3_000L) {
                val code = messageRequestCode(id)
                scheduleMessageIntent(appCtx, code, obj, max(scheduledAtMs, nowMs + 500L))
                newCodes.put(code)
            }
        }

        p.edit()
            .putString(KEY_MESSAGES_JSON, savedArr.toString())
            .putString(KEY_MSG_CODES, newCodes.toString())
            .apply()
    }

    private fun scheduleMessageIntent(
        context: Context,
        requestCode: Int,
        obj: JSONObject,
        triggerMs: Long
    ) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val triggerIntent = Intent(context, ToolerCloneReceiver::class.java).apply {
            action = ToolerCloneReceiver.ACTION_CLONE_MESSAGE_TRIGGER
            putMessageExtrasFromJson(this, obj)
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            requestCode,
            triggerIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        scheduleFallbackExact(am, triggerMs, pendingIntent)
    }

    fun triggerFakeMessageNow(context: Context, msgMap: Map<String, Any?>) {
        val appCtx = context.applicationContext
        val id = msgMap["id"]?.toString() ?: "msg_${System.currentTimeMillis()}"
        deliverFakeMessage(
            context = appCtx,
            msgId = id,
            senderName = msgMap["senderName"]?.toString() ?: "Unknown",
            senderNumber = msgMap["senderNumber"]?.toString() ?: "",
            dpPath = msgMap["dpPath"]?.toString() ?: "",
            body = msgMap["messageBody"]?.toString() ?: "",
            appLabel = msgMap["appLabel"]?.toString() ?: "Messages",
            uiStyle = msgMap["uiStyle"]?.toString() ?: "google",
            deliveryMode = msgMap["deliveryMode"]?.toString() ?: "smart",
            sound = msgMap["sound"] as? Boolean ?: true,
            vibrate = msgMap["vibrate"] as? Boolean ?: true,
            accentHex = msgMap["accentHex"]?.toString() ?: "#3B82F6",
            timestampMs = (msgMap["scheduledAtMs"] as? Number)?.toLong() ?: System.currentTimeMillis(),
            themeMode = msgMap["themeMode"]?.toString() ?: "auto",
            appIsDark = msgMap["appIsDark"] as? Boolean ?: false,
            isPreview = msgMap["isPreview"] as? Boolean ?: false
        )
    }

    fun deliverFakeMessage(
        context: Context,
        msgId: String,
        senderName: String,
        senderNumber: String,
        dpPath: String,
        body: String,
        appLabel: String,
        uiStyle: String,
        deliveryMode: String,
        sound: Boolean,
        vibrate: Boolean,
        accentHex: String,
        timestampMs: Long,
        themeMode: String = "auto",
        appIsDark: Boolean = false,
        isPreview: Boolean = false
    ) {
        val appCtx = context.applicationContext
        if (!isPreview && isDeviceDndActive(appCtx)) {
            if (msgId.isNotBlank()) {
                recordStatusUpdate(appCtx, "message", msgId, "suppressed_dnd")
            }
            return
        }

        val mode = deliveryMode.lowercase()
        val surface = classifyDeviceSurface(appCtx)
        val canOverlay = Settings.canDrawOverlays(appCtx)
        val audioManager = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val ringerMode = audioManager?.ringerMode ?: AudioManager.RINGER_MODE_NORMAL
        val effectiveSound = sound && ringerMode == AudioManager.RINGER_MODE_NORMAL
        val effectiveVibrate = vibrate && ringerMode != AudioManager.RINGER_MODE_SILENT

        val allowTapToFullscreen = mode != "notification_only"

        if (!isPreview) {
            postFakeMessageNotification(
                context = appCtx,
                msgId = msgId,
                senderName = senderName,
                senderNumber = senderNumber,
                dpPath = dpPath,
                body = body,
                appLabel = appLabel,
                uiStyle = uiStyle,
                sound = effectiveSound,
                vibrate = effectiveVibrate,
                accentHex = accentHex,
                timestampMs = timestampMs,
                replyText = null,
                tapOpensFullScreen = allowTapToFullscreen,
                useFullScreenIntentOnLock = (mode == "smart"),
                themeMode = themeMode,
                appIsDark = appIsDark
            )
        } else {
            triggerMessageSoundAndVibrate(appCtx, effectiveSound, effectiveVibrate)
        }

        // Smart situational auto-display OR live preview from Edit sheet
        val shouldAutoOpenFullScreen = isPreview || when (mode) {
            "smart" -> when (surface) {
                DeviceSurface.LOCKED_OR_SCREEN_OFF -> true
                DeviceSurface.TOOLER_FOREGROUND -> true
                DeviceSurface.HOME_SCREEN -> canOverlay
                DeviceSurface.UNLOCKED_UNKNOWN -> canOverlay
                DeviceSurface.OTHER_APP_OPEN -> false
            }
            else -> false
        }

        if (shouldAutoOpenFullScreen) {
            if (surface == DeviceSurface.LOCKED_OR_SCREEN_OFF) {
                wakeScreenBriefly(appCtx, "Tooler:CloneMsgWake", 15_000L)
            }
            val uiIntent = buildFullScreenMessageIntent(
                context = appCtx,
                msgId = msgId,
                senderName = senderName,
                senderNumber = senderNumber,
                dpPath = dpPath,
                body = body,
                appLabel = appLabel,
                uiStyle = uiStyle,
                accentHex = accentHex,
                timestampMs = timestampMs,
                themeMode = themeMode,
                appIsDark = appIsDark,
                isPreview = isPreview
            )
            try {
                appCtx.startActivity(uiIntent)
            } catch (_: Exception) {
            }
        }

        if (!isPreview) {
            recordStatusUpdate(appCtx, "message", msgId, "delivered")
        }
    }

    private fun triggerMessageSoundAndVibrate(context: Context, playSound: Boolean, doVibrate: Boolean) {
        if (doVibrate) {
            try {
                val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
                val pat = longArrayOf(0, 140, 100, 140)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vib?.vibrate(VibrationEffect.createWaveform(pat, -1))
                } else {
                    @Suppress("DEPRECATION")
                    vib?.vibrate(pat, -1)
                }
            } catch (_: Exception) {
            }
        }
        if (playSound) {
            try {
                val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                if (uri != null) {
                    RingtoneManager.getRingtone(context.applicationContext, uri)?.play()
                }
            } catch (_: Exception) {
            }
        }
    }

    private fun buildFullScreenMessageIntent(
        context: Context,
        msgId: String,
        senderName: String,
        senderNumber: String,
        dpPath: String,
        body: String,
        appLabel: String,
        uiStyle: String,
        accentHex: String,
        timestampMs: Long,
        themeMode: String = "auto",
        appIsDark: Boolean = false,
        isPreview: Boolean = false
    ): Intent {
        return Intent(context, ToolerFakeMessageActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
            putExtra(EXTRA_MSG_ID, msgId)
            putExtra(EXTRA_CALLER_NAME, senderName)
            putExtra(EXTRA_CALLER_NUMBER, senderNumber)
            putExtra(EXTRA_DP_PATH, dpPath)
            putExtra(EXTRA_MSG_BODY, body)
            putExtra(EXTRA_MSG_APP_LABEL, appLabel)
            putExtra(EXTRA_UI_STYLE, uiStyle)
            putExtra(EXTRA_ACCENT_HEX, accentHex)
            putExtra(EXTRA_MSG_TIMESTAMP, timestampMs)
            putExtra(EXTRA_THEME_MODE, themeMode)
            putExtra(EXTRA_APP_IS_DARK, appIsDark)
            putExtra(EXTRA_IS_PREVIEW, isPreview)
        }
    }

    private fun putMessageExtrasFromJson(intent: Intent, obj: JSONObject) {
        intent.putExtra(EXTRA_MSG_ID, obj.optString("id"))
        intent.putExtra(EXTRA_CALLER_NAME, obj.optString("senderName", "Unknown"))
        intent.putExtra(EXTRA_CALLER_NUMBER, obj.optString("senderNumber", ""))
        intent.putExtra(EXTRA_DP_PATH, obj.optString("dpPath", ""))
        intent.putExtra(EXTRA_MSG_BODY, obj.optString("messageBody", ""))
        intent.putExtra(EXTRA_MSG_APP_LABEL, obj.optString("appLabel", "Messages"))
        intent.putExtra(EXTRA_UI_STYLE, obj.optString("uiStyle", "google"))
        intent.putExtra(EXTRA_DELIVERY_MODE, obj.optString("deliveryMode", "smart"))
        intent.putExtra(EXTRA_SOUND, obj.optBoolean("sound", true))
        intent.putExtra(EXTRA_VIBRATE, obj.optBoolean("vibrate", true))
        intent.putExtra(EXTRA_ACCENT_HEX, obj.optString("accentHex", "#3B82F6"))
        intent.putExtra(EXTRA_THEME_MODE, obj.optString("themeMode", "auto"))
        intent.putExtra(EXTRA_APP_IS_DARK, obj.optBoolean("appIsDark", false))
        intent.putExtra(EXTRA_MSG_TIMESTAMP, obj.optLong("scheduledAtMs", System.currentTimeMillis()))
    }

    fun postFakeMessageNotification(
        context: Context,
        msgId: String,
        senderName: String,
        senderNumber: String,
        dpPath: String,
        body: String,
        appLabel: String,
        uiStyle: String = "google",
        sound: Boolean,
        vibrate: Boolean,
        accentHex: String,
        timestampMs: Long,
        replyText: String? = null,
        tapOpensFullScreen: Boolean = true,
        useFullScreenIntentOnLock: Boolean = false,
        themeMode: String = "auto",
        appIsDark: Boolean = false
    ) {
        val appCtx = context.applicationContext
        ensureMessageChannel(appCtx)

        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val notifId = messageNotificationId(msgId)
        val avatarBmp = loadCircularAvatarBitmap(dpPath, senderName, accentHex, 192)

        val senderPerson = Person.Builder()
            .setName(senderName.ifBlank { "Unknown" })
            .setIcon(IconCompat.createWithBitmap(avatarBmp))
            .build()

        val mePerson = Person.Builder()
            .setName("You")
            .build()

        val style = NotificationCompat.MessagingStyle(mePerson)
            .addMessage(body.ifBlank { "New message" }, timestampMs, senderPerson)

        if (!replyText.isNullOrBlank()) {
            style.addMessage(replyText, System.currentTimeMillis(), mePerson)
        }

        // Action 1: Mark as read (BroadcastReceiver, clears notification & never opens Tooler)
        val markReadIntent = Intent(appCtx, ToolerCloneReceiver::class.java).apply {
            action = ToolerCloneReceiver.ACTION_CLONE_MSG_MARK_READ
            putExtra(EXTRA_MSG_ID, msgId)
        }
        val markReadPi = PendingIntent.getBroadcast(
            appCtx,
            notifId + 10000,
            markReadIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        // Action 2: Inline Direct Reply via RemoteInput (BroadcastReceiver, never opens Tooler)
        val remoteInput = RemoteInput.Builder(REMOTE_INPUT_KEY)
            .setLabel("Reply to ${senderName.ifBlank { "message" }}")
            .build()
        val replyIntent = Intent(appCtx, ToolerCloneReceiver::class.java).apply {
            action = ToolerCloneReceiver.ACTION_CLONE_MSG_REPLY
            putExtra(EXTRA_MSG_ID, msgId)
            putExtra(EXTRA_CALLER_NAME, senderName)
            putExtra(EXTRA_CALLER_NUMBER, senderNumber)
            putExtra(EXTRA_DP_PATH, dpPath)
            putExtra(EXTRA_MSG_BODY, body)
            putExtra(EXTRA_MSG_APP_LABEL, appLabel)
            putExtra(EXTRA_UI_STYLE, uiStyle)
            putExtra(EXTRA_ACCENT_HEX, accentHex)
            putExtra(EXTRA_MSG_TIMESTAMP, timestampMs)
            putExtra(EXTRA_DELIVERY_MODE, if (tapOpensFullScreen) "popup_tap_fullscreen" else "notification_only")
        }
        val replyFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val replyPi = PendingIntent.getBroadcast(
            appCtx,
            notifId + 20000,
            replyIntent,
            replyFlags
        )

        val replyAction = NotificationCompat.Action.Builder(
            R.drawable.ic_clone_message,
            "Reply",
            replyPi
        )
            .addRemoteInput(remoteInput)
            .setAllowGeneratedReplies(true)
            .build()

        val markReadAction = NotificationCompat.Action.Builder(
            0,
            "Mark as read",
            markReadPi
        ).build()

        val accentColor = parseColorSafe(accentHex, Color.parseColor("#3B82F6"))

        val builder = NotificationCompat.Builder(appCtx, MSG_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_clone_message)
            .setLargeIcon(avatarBmp)
            .setColor(accentColor)
            .setContentTitle(senderName.ifBlank { "Unknown" })
            .setContentText(if (!replyText.isNullOrBlank()) "You: $replyText" else body)
            .setStyle(style)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setWhen(timestampMs)
            .setShowWhen(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(!replyText.isNullOrBlank())
            .addAction(replyAction)
            .addAction(markReadAction)

        if (tapOpensFullScreen) {
            val fullMsgIntent = buildFullScreenMessageIntent(
                context = appCtx,
                msgId = msgId,
                senderName = senderName,
                senderNumber = senderNumber,
                dpPath = dpPath,
                body = body,
                appLabel = appLabel,
                uiStyle = uiStyle,
                accentHex = accentHex,
                timestampMs = timestampMs,
                themeMode = themeMode,
                appIsDark = appIsDark,
                isPreview = false
            )
            val tapPi = PendingIntent.getActivity(
                appCtx,
                notifId + 30000,
                fullMsgIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            builder.setContentIntent(tapPi)
            if (useFullScreenIntentOnLock && replyText.isNullOrBlank()) {
                val pm = appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager
                val km = appCtx.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                if (pm?.isInteractive == false || km?.isKeyguardLocked == true) {
                    builder.setFullScreenIntent(tapPi, true)
                }
            }
        }

        if (appLabel.isNotBlank() && appLabel != "Messages") {
            builder.setSubText(appLabel)
        } else if (senderNumber.isNotBlank()) {
            builder.setSubText(senderNumber)
        }

        if (!replyText.isNullOrBlank()) {
            builder.setSilent(true)
        } else {
            builder.setSilent(true)
            if (vibrate && !sound) {
                builder.setVibrate(longArrayOf(0, 140, 100, 140))
            }
        }

        try {
            nm.notify(notifId, builder.build())
        } catch (_: SecurityException) {
        }
    }

    fun handleMarkMessageRead(context: Context, msgId: String) {
        val appCtx = context.applicationContext
        val nm = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(messageNotificationId(msgId))
        recordStatusUpdate(appCtx, "message", msgId, "read")
        appCtx.sendBroadcast(
            Intent(ToolerCloneReceiver.ACTION_CLOSE_MSG_UI)
                .setPackage(appCtx.packageName)
                .putExtra(EXTRA_MSG_ID, msgId)
        )
    }

    fun handleInlineMessageReply(context: Context, intent: Intent) {
        val appCtx = context.applicationContext
        val msgId = intent.getStringExtra(EXTRA_MSG_ID) ?: return
        val results = RemoteInput.getResultsFromIntent(intent)
        val replyText = results?.getCharSequence(REMOTE_INPUT_KEY)?.toString()?.trim() ?: ""
        if (replyText.isBlank()) return

        val senderName = intent.getStringExtra(EXTRA_CALLER_NAME) ?: "Unknown"
        val senderNumber = intent.getStringExtra(EXTRA_CALLER_NUMBER) ?: ""
        val dpPath = intent.getStringExtra(EXTRA_DP_PATH) ?: ""
        val body = intent.getStringExtra(EXTRA_MSG_BODY) ?: ""
        val appLabel = intent.getStringExtra(EXTRA_MSG_APP_LABEL) ?: "Messages"
        val uiStyle = intent.getStringExtra(EXTRA_UI_STYLE) ?: "google"
        val deliveryMode = intent.getStringExtra(EXTRA_DELIVERY_MODE) ?: "smart"
        val accentHex = intent.getStringExtra(EXTRA_ACCENT_HEX) ?: "#3B82F6"
        val ts = intent.getLongExtra(EXTRA_MSG_TIMESTAMP, System.currentTimeMillis())

        postFakeMessageNotification(
            context = appCtx,
            msgId = msgId,
            senderName = senderName,
            senderNumber = senderNumber,
            dpPath = dpPath,
            body = body,
            appLabel = appLabel,
            uiStyle = uiStyle,
            sound = false,
            vibrate = false,
            accentHex = accentHex,
            timestampMs = ts,
            replyText = replyText,
            tapOpensFullScreen = deliveryMode != "notification_only"
        )
        recordStatusUpdate(appCtx, "message", msgId, "replied", replyText)
    }

    fun applyDirectReplyFromUi(
        context: Context,
        msgId: String,
        senderName: String,
        senderNumber: String,
        dpPath: String,
        body: String,
        appLabel: String,
        accentHex: String,
        timestampMs: Long,
        replyText: String
    ) {
        val appCtx = context.applicationContext
        postFakeMessageNotification(
            context = appCtx,
            msgId = msgId,
            senderName = senderName,
            senderNumber = senderNumber,
            dpPath = dpPath,
            body = body,
            appLabel = appLabel,
            sound = false,
            vibrate = false,
            accentHex = accentHex,
            timestampMs = timestampMs,
            replyText = replyText,
            tapOpensFullScreen = true
        )
        recordStatusUpdate(appCtx, "message", msgId, "replied", replyText)
    }

    fun getStoredMessageReply(context: Context, msgId: String): String? {
        if (msgId.isBlank()) return null
        return try {
            val raw = prefs(context).getString(KEY_MESSAGES_JSON, "[]") ?: "[]"
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                if (obj.optString("id") == msgId) {
                    val r = obj.optString("replyText", "")
                    return r.ifBlank { null }
                }
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun ensureMessageChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(MSG_CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    MSG_CHANNEL_ID,
                    "Clone Messages",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Simulated message notifications with inline Reply, Mark Read & Full-Screen view"
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    setSound(null, null)
                    enableVibration(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    // =========================================================================
    // RESILIENT RECOVERY: DUE DISPATCH + BOOT/TIME RESCHEDULE
    // =========================================================================

    fun dispatchDueAndReschedule(context: Context) {
        val appCtx = context.applicationContext
        ToolerAlertEngine.ensurePersistentSoundFiles(appCtx)
        val p = prefs(appCtx)
        val nowMs = System.currentTimeMillis()

        // 1. Calls: recover briefly delayed calls (< 90s overdue) or reschedule upcoming
        try {
            val arr = JSONArray(p.getString(KEY_CALLS_JSON, "[]") ?: "[]")
            val newCodes = JSONArray()
            var dirty = false
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                if (obj.optString("status") != "pending") continue
                val id = obj.optString("id")
                val triggerMs = obj.optLong("scheduledAtMs", 0L)
                if (id.isBlank()) continue

                val overdueMs = nowMs - triggerMs
                when {
                    overdueMs in 0L..90_000L -> {
                        obj.put("status", "triggered")
                        dirty = true
                        recordStatusUpdate(appCtx, "call", id, "triggered")
                        startIncomingCallService(appCtx, obj)
                    }
                    overdueMs > 90_000L -> {
                        obj.put("status", "missed")
                        dirty = true
                        recordStatusUpdate(appCtx, "call", id, "missed")
                    }
                    else -> {
                        val code = callRequestCode(id)
                        scheduleCallIntent(appCtx, code, obj, triggerMs)
                        newCodes.put(code)
                    }
                }
            }
            p.edit()
                .putString(KEY_CALL_CODES, newCodes.toString())
                .apply { if (dirty) putString(KEY_CALLS_JSON, arr.toString()) }
                .apply()
        } catch (_: Exception) {
        }

        // 2. Messages: recover delayed messages (< 5m overdue) or reschedule upcoming
        try {
            val arr = JSONArray(p.getString(KEY_MESSAGES_JSON, "[]") ?: "[]")
            val newCodes = JSONArray()
            var dirty = false
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                if (obj.optString("status") != "pending") continue
                val id = obj.optString("id")
                val triggerMs = obj.optLong("scheduledAtMs", 0L)
                if (id.isBlank()) continue

                val overdueMs = nowMs - triggerMs
                when {
                    overdueMs in 0L..300_000L -> {
                        obj.put("status", "delivered")
                        dirty = true
                        deliverFakeMessage(
                            context = appCtx,
                            msgId = id,
                            senderName = obj.optString("senderName", "Unknown"),
                            senderNumber = obj.optString("senderNumber", ""),
                            dpPath = obj.optString("dpPath", ""),
                            body = obj.optString("messageBody", ""),
                            appLabel = obj.optString("appLabel", "Messages"),
                            uiStyle = obj.optString("uiStyle", "google"),
                            deliveryMode = obj.optString("deliveryMode", "smart"),
                            sound = obj.optBoolean("sound", true),
                            vibrate = obj.optBoolean("vibrate", true),
                            accentHex = obj.optString("accentHex", "#3B82F6"),
                            timestampMs = triggerMs
                        )
                    }
                    overdueMs > 300_000L -> {
                        obj.put("status", "delivered")
                        dirty = true
                        recordStatusUpdate(appCtx, "message", id, "delivered")
                    }
                    else -> {
                        val code = messageRequestCode(id)
                        scheduleMessageIntent(appCtx, code, obj, triggerMs)
                        newCodes.put(code)
                    }
                }
            }
            p.edit()
                .putString(KEY_MSG_CODES, newCodes.toString())
                .apply { if (dirty) putString(KEY_MESSAGES_JSON, arr.toString()) }
                .apply()
        } catch (_: Exception) {
        }
    }

    fun recordStatusUpdate(
        context: Context,
        kind: String, // "call" | "message"
        id: String,
        status: String,
        extraText: String = ""
    ) {
        if (id.isBlank()) return
        val appCtx = context.applicationContext
        val p = prefs(appCtx)
        try {
            val arr = JSONArray(p.getString(KEY_STATUS_UPDATES, "[]") ?: "[]")
            val item = JSONObject().apply {
                put("kind", kind)
                put("id", id)
                put("status", status)
                put("extraText", extraText)
                put("updatedAtMs", System.currentTimeMillis())
            }
            arr.put(item)
            p.edit().putString(KEY_STATUS_UPDATES, arr.toString()).apply()

            val key = if (kind == "call") KEY_CALLS_JSON else KEY_MESSAGES_JSON
            val listArr = JSONArray(p.getString(key, "[]") ?: "[]")
            for (i in 0 until listArr.length()) {
                val obj = listArr.getJSONObject(i)
                if (obj.optString("id") == id) {
                    obj.put("status", status)
                    if (extraText.isNotBlank()) obj.put("replyText", extraText)
                }
            }
            p.edit().putString(key, listArr.toString()).apply()
        } catch (_: Exception) {
        }
    }

    fun consumePendingUpdates(context: Context): List<Map<String, Any>> {
        val appCtx = context.applicationContext
        val p = prefs(appCtx)
        val out = ArrayList<Map<String, Any>>()
        try {
            val arr = JSONArray(p.getString(KEY_STATUS_UPDATES, "[]") ?: "[]")
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                out.add(
                    mapOf(
                        "kind" to obj.optString("kind"),
                        "id" to obj.optString("id"),
                        "status" to obj.optString("status"),
                        "extraText" to obj.optString("extraText"),
                        "updatedAtMs" to obj.optLong("updatedAtMs")
                    )
                )
            }
        } catch (_: Exception) {
        }
        p.edit().putString(KEY_STATUS_UPDATES, "[]").apply()
        return out
    }

    // =========================================================================
    // HELPERS
    // =========================================================================

    private fun wakeScreenBriefly(context: Context, tag: String, durationMs: Long) {
        try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            @Suppress("DEPRECATION")
            val wl = pm.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                    PowerManager.ACQUIRE_CAUSES_WAKEUP or
                    PowerManager.ON_AFTER_RELEASE,
                tag
            )
            wl.acquire(durationMs)
        } catch (_: Exception) {
        }
    }

    private fun scheduleFallbackExact(
        am: AlarmManager,
        triggerMs: Long,
        pendingIntent: PendingIntent
    ) {
        try {
            val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                am.canScheduleExactAlarms()
            } else true
            if (canExact) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMs, pendingIntent)
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, triggerMs, pendingIntent)
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMs, pendingIntent)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, triggerMs, pendingIntent)
            }
        } catch (_: Exception) {
        }
    }

    private fun cancelPendingIntent(context: Context, requestCode: Int, action: String) {
        try {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, ToolerCloneReceiver::class.java).apply {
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

    fun loadCircularAvatarBitmap(
        dpPath: String?,
        name: String,
        accentHex: String,
        sizePx: Int
    ): Bitmap {
        if (!dpPath.isNullOrBlank()) {
            try {
                val f = File(dpPath)
                if (f.exists() && f.length() > 0L) {
                    val optsBounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeFile(dpPath, optsBounds)
                    var sample = 1
                    val minSide = min(optsBounds.outWidth, optsBounds.outHeight)
                    while (minSide / sample > sizePx * 2) {
                        sample *= 2
                    }
                    val src = BitmapFactory.decodeFile(
                        dpPath,
                        BitmapFactory.Options().apply { inSampleSize = sample }
                    )
                    if (src != null) {
                        val out = cropToCircle(src, sizePx)
                        if (out !== src) src.recycle()
                        return out
                    }
                }
            } catch (_: Exception) {
            }
        }

        val out = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val bgColor = parseColorSafe(accentHex, Color.parseColor("#6366F1"))
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = bgColor
            style = Paint.Style.FILL
        }
        val r = sizePx / 2f
        canvas.drawCircle(r, r, r, bgPaint)

        val initials = buildInitials(name)
        val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = sizePx * 0.42f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
        }
        val fm = textPaint.fontMetrics
        val baseline = r - (fm.ascent + fm.descent) / 2f
        canvas.drawText(initials, r, baseline, textPaint)
        return out
    }

    private fun cropToCircle(src: Bitmap, sizePx: Int): Bitmap {
        val sqSide = min(src.width, src.height)
        val left = (src.width - sqSide) / 2
        val top = (src.height - sqSide) / 2
        val cropped = Bitmap.createBitmap(src, left, top, sqSide, sqSide)
        val scaled = Bitmap.createScaledBitmap(cropped, sizePx, sizePx, true)
        if (cropped !== src && cropped !== scaled) cropped.recycle()

        val output = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val rect = Rect(0, 0, sizePx, sizePx)
        canvas.drawARGB(0, 0, 0, 0)
        canvas.drawCircle(sizePx / 2f, sizePx / 2f, sizePx / 2f, paint)
        paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        canvas.drawBitmap(scaled, rect, rect, paint)
        if (scaled !== src) scaled.recycle()
        return output
    }

    fun buildInitials(name: String): String {
        val parts = name.trim().split(Regex("""\s+""")).filter { it.isNotEmpty() }
        return when {
            parts.isEmpty() -> "?"
            parts.size == 1 -> parts[0].take(2).uppercase()
            else -> "${parts[0].first()}${parts[1].first()}".uppercase()
        }
    }

    fun loadGoogleExpressiveScallopedBitmap(
        dpPath: String?,
        name: String,
        accentHex: String,
        sizePx: Int,
        fillTintColor: Int
    ): Bitmap {
        val baseSquare = if (!dpPath.isNullOrBlank()) {
            try {
                val f = File(dpPath)
                if (f.exists() && f.length() > 0L) {
                    val optsBounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeFile(dpPath, optsBounds)
                    var sample = 1
                    val minSide = min(optsBounds.outWidth, optsBounds.outHeight)
                    while (minSide / sample > sizePx * 2) {
                        sample *= 2
                    }
                    val src = BitmapFactory.decodeFile(
                        dpPath,
                        BitmapFactory.Options().apply { inSampleSize = sample }
                    )
                    if (src != null) {
                        val sqSide = min(src.width, src.height)
                        val left = (src.width - sqSide) / 2
                        val top = (src.height - sqSide) / 2
                        val crop = Bitmap.createBitmap(src, left, top, sqSide, sqSide)
                        val scaled = Bitmap.createScaledBitmap(crop, sizePx, sizePx, true)
                        if (crop !== src && crop !== scaled) crop.recycle()
                        if (src !== scaled) src.recycle()
                        scaled
                    } else null
                } else null
            } catch (_: Exception) {
                null
            }
        } else null

        val sourceBmp = baseSquare ?: run {
            val out = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
            val c = Canvas(out)
            val bg = parseColorSafe(accentHex, fillTintColor)
            c.drawColor(bg)
            val tp = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = sizePx * 0.38f
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
            }
            val fm = tp.fontMetrics
            c.drawText(buildInitials(name), sizePx / 2f, sizePx / 2f - (fm.ascent + fm.descent) / 2f, tp)
            out
        }

        // Material 3 Expressive 10-lobe scalloped avatar path matching Google Phone screenshots
        val output = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val c = sizePx / 2f
        val baseR = sizePx * 0.44f
        val lobeAmp = sizePx * 0.048f
        val lobes = 10
        val scallopPath = Path()
        val steps = 180
        for (s in 0..steps) {
            val theta = (s.toDouble() / steps.toDouble()) * (2.0 * Math.PI)
            val r = baseR + lobeAmp * cos(lobes * theta).toFloat()
            val x = c + r * cos(theta).toFloat()
            val y = c + r * sin(theta).toFloat()
            if (s == 0) scallopPath.moveTo(x, y) else scallopPath.lineTo(x, y)
        }
        scallopPath.close()

        val maskPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            style = Paint.Style.FILL
        }
        canvas.drawPath(scallopPath, maskPaint)
        maskPaint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        val rect = Rect(0, 0, sizePx, sizePx)
        canvas.drawBitmap(sourceBmp, rect, rect, maskPaint)
        sourceBmp.recycle()
        return output
    }

    fun parseColorSafe(hex: String?, fallback: Int): Int {
        if (hex.isNullOrBlank()) return fallback
        return try {
            Color.parseColor(hex)
        } catch (_: Exception) {
            fallback
        }
    }
}
