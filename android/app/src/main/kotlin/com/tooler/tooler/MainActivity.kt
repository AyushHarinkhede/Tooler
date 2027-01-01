package com.tooler.tooler

import android.app.ActivityManager
import android.appwidget.AppWidgetManager
import android.bluetooth.BluetoothManager
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.media.MediaScannerConnection
import android.media.RingtoneManager
import android.media.SoundPool
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.WifiManager
import android.net.wifi.WifiInfo
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.MediaStore
import android.provider.Settings
import android.telephony.TelephonyManager
import android.view.Display
import android.view.Surface
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import androidx.core.view.WindowCompat
import kotlin.math.roundToInt
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import kotlin.concurrent.thread

open class MainActivity : FlutterActivity() {
    private val LOOPBACK_CHANNEL = "com.tooler.tooler/audio_loopback"
    private val SOUND_CHANNEL = "com.tooler.tooler/native_sound"
    private val POWER_CHANNEL = "com.tooler.tooler/power_telemetry"
    private val CLOCK_BATTERY_EVENTS_CHANNEL = "com.tooler.tooler/clock_battery_events"
    private val SECURITY_CHANNEL = "com.tooler.tooler/security_scan"
    private val SECURITY_EVENTS_CHANNEL = "com.tooler.tooler/security_scan_events"
    private val BROWSER_DL_CHANNEL = "com.tooler.tooler/browser_download"
    private val BROWSER_DL_EVENTS_CHANNEL = "com.tooler.tooler/browser_download_events"
    private val BROWSER_PRIVACY_CHANNEL = "com.tooler.tooler/browser_privacy"
    private val FM_RADIO_CHANNEL = "com.tooler.tooler/fm_radio"
    private val WIDGET_CHANNEL = "com.tooler.tooler/widgets"
    private val NETWORK_SPEED_CHANNEL = "com.tooler.tooler/network_speed"
    private val NETWORK_STATUS_EVENTS_CHANNEL = "com.tooler.tooler/network_status_events"
    private val APP_UPDATER_CHANNEL = "com.tooler.tooler/app_updater"
    private val APP_UPDATER_EVENTS_CHANNEL = "com.tooler.tooler/app_updater_events"
    private val ALERTS_CHANNEL = "com.tooler.tooler/alerts"
    private val NFC_CHANNEL = "com.tooler.tooler/nfc"
    private val NFC_EVENTS_CHANNEL = "com.tooler.tooler/nfc_events"
    private val DEVICE_TEST_CHANNEL = "com.tooler.tooler/device_test"
    private val DEVICE_TEST_EVENTS_CHANNEL = "com.tooler.tooler/device_test_events"
    private val SOS_CHANNEL = "com.tooler.tooler/sos"
    private val QR_CHANNEL = "com.tooler.tooler/qr"
    private val QR_EVENTS_CHANNEL = "com.tooler.tooler/qr_events"
    private val CLONE_CHANNEL = "com.tooler.tooler/clone"
    private val POINTER_CHANNEL = "com.tooler.tooler/pointer"
    private val IR_CHANNEL = "com.tooler.tooler/ir_remote"
    private val IR_EVENTS_CHANNEL = "com.tooler.tooler/ir_remote_events"
    private val SECURE_VAULT_CHANNEL = "com.tooler.tooler/secure_vault"
    private val SECURE_VAULT_EVENTS_CHANNEL = "com.tooler.tooler/secure_vault_events"
    private val MEDIA_TOOLS_CHANNEL = "com.tooler.tooler/media_tools"
    private val COLOR_CAMERA_CHANNEL = "com.tooler.tooler/color_camera"
    private val COLOR_CAMERA_EVENTS_CHANNEL = "com.tooler.tooler/color_camera_stream"
    private val FLOATING_CALC_CHANNEL = "com.tooler.tooler/floating_calc"
    private val PAYMENTS_CHANNEL = "com.tooler.tooler/payments"

    companion object {
        @Volatile
        var isAppForeground: Boolean = false
    }

    private var fmSpeakerOverride = false

    private var securityEngine: ToolerSecurityEngine? = null
    private var browserDownloader: ToolerBrowserDownloader? = null
    private var browserPrivacyEngine: ToolerBrowserPrivacyEngine? = null
    private var appUpdater: ToolerAppUpdater? = null
    private var networkHelper: ToolerNetworkHelper? = null
    private var nfcEngine: ToolerNfcEngine? = null
    private var deviceTestEngine: ToolerDeviceTestEngine? = null
    private var sosEngine: ToolerSosEngine? = null
    private var qrEngine: ToolerQrEngine? = null
    private var irEngine: ToolerIrEngine? = null
    private var wirelessRemoteEngine: ToolerWirelessRemoteEngine? = null
    private var secureVaultEngine: ToolerSecureVaultEngine? = null
    private var mediaToolsEngine: ToolerMediaToolsEngine? = null
    private var colorCameraEngine: ToolerLiveColorCameraEngine? = null
    private var mousePointerManager: ToolerMousePointerManager? = null
    private var pendingCellPermResult: MethodChannel.Result? = null
    private var pendingBtPermResult: MethodChannel.Result? = null
    private var pendingStepPermResult: MethodChannel.Result? = null
    private var pendingNfcLaunchUri: String? = null

    // Home Screen Widget deep-link routing state
    protected var widgetMethodChannel: MethodChannel? = null
    protected var pendingWidgetToolId: String? = null

    // Audio loopback monitor state
    private var isLoopbackRunning = false
    private var audioRecord: AudioRecord? = null
    private var audioTrack: AudioTrack? = null
    private var loopbackThread: Thread? = null
    private var monitorGain: Float = 1.0f

    // Native Sound Engine (SoundPool + Alarm MediaPlayer) for physical feedback & alarms
    private var soundPool: SoundPool? = null
    private var alarmSoundPool: SoundPool? = null
    private var alarmMediaPlayer: MediaPlayer? = null
    private var alarmVibrator: Vibrator? = null
    private var alarmSoundId: Int = 0
    private val soundMap = HashMap<String, Int>()
    private var isSoundEnabled = true
    private var activeAlarmStreamId: Int = 0

    // Live GPS Trail Tracking for Route Map
    private var liveTrailLocationListener: android.location.LocationListener? = null
    private var lastTrailRecordLat: Double = 0.0
    private var lastTrailRecordLon: Double = 0.0
    private var lastTrailRecordTime: Long = 0L
    private var lastTrailRecordSteps: Int = -1

    // Pending MediaStore scoped trash deletion state (Android 11+ Recycle Bin confirmation)
    private var pendingTrashDeleteResult: MethodChannel.Result? = null
    private var pendingTrashBaseData: Map<String, Any>? = null
    private var pendingTrashPromptItems: List<Map<String, Any>> = emptyList()

    // Pending custom device audio picker result for Alarm custom ringtones
    private var pendingAudioPickResult: MethodChannel.Result? = null
    // Pending Clone DP / BG image picker result
    private var pendingCloneImageResult: MethodChannel.Result? = null
    private var pendingCloneImageKind: String = "dp"

    private val powerTelemetryExecutor = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val backgroundMaintenanceExecutor = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val uiMainHandler = Handler(Looper.getMainLooper())
    private var clockBatteryReceiver: android.content.BroadcastReceiver? = null
    private var thermalStatusListener: Any? = null
    @Volatile
    private var lastAppliedRefreshHz: Float = 0f
    @Volatile
    private var lastAppliedModeId: Int = -1

    private fun calculateTrailDistance(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        if (lat1 == 0.0 || lon1 == 0.0) return 999.0
        val results = FloatArray(1)
        android.location.Location.distanceBetween(lat1, lon1, lat2, lon2, results)
        return results[0].toDouble()
    }

    private fun appendTrailWaypoint(lat: Double, lon: Double, speedKmh: Double, isVehicle: Boolean, activity: String = "") {
        try {
            val prefs = getSharedPreferences(ToolerStepService.PREFS_NAME, Context.MODE_PRIVATE)
            val isoTime = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", java.util.Locale.US).apply {
                timeZone = java.util.TimeZone.getTimeZone("UTC")
            }.format(java.util.Date())

            val rawTrail = prefs.getString(ToolerStepService.KEY_TRAIL_POINTS, "[]") ?: "[]"
            val array = org.json.JSONArray(rawTrail)

            val resolvedActivity = if (activity.isNotEmpty()) activity else (if (isVehicle) "Drive" else (if (speedKmh > 6.0) "Run" else "Walk"))

            val pt = org.json.JSONObject().apply {
                put("lat", lat)
                put("lon", lon)
                put("speedKmh", speedKmh)
                put("distanceKm", ToolerStepService.liveDistanceKm)
                put("steps", ToolerStepService.liveTodaySteps)
                put("isVehicle", isVehicle)
                put("activity", resolvedActivity)
                put("timestamp", isoTime)
            }
            array.put(pt)

            val finalArray = if (array.length() > 500) {
                val trimmed = org.json.JSONArray()
                for (i in (array.length() - 500) until array.length()) {
                    trimmed.put(array.getJSONObject(i))
                }
                trimmed
            } else {
                array
            }

            prefs.edit().putString(ToolerStepService.KEY_TRAIL_POINTS, finalArray.toString()).apply()
        } catch (_: Throwable) {}
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        ToolerAppShield.applyToActivity(this)
        enableTrueFullScreenEdgeToEdge()
        registerThermalRefreshWatcher()
        enableHighRefreshRate()
        captureWidgetIntent(intent)
        if (savedInstanceState == null &&
            javaClass == MainActivity::class.java &&
            pendingWidgetToolId == null &&
            pendingNfcLaunchUri == null &&
            OverlayPermissionGuide.shouldAutoShowOnLaunch(this)
        ) {
            try {
                startActivity(OverlayPermissionGuideActivity.createIntent(this))
            } catch (_: Throwable) {}
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            enableHighRefreshRate()
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureWidgetIntent(intent)
    }

    private fun captureWidgetIntent(intent: Intent?) {
        val dataUri = intent?.data?.toString()
        if (!dataUri.isNullOrEmpty() && dataUri.startsWith("tooler://nfc")) {
            pendingNfcLaunchUri = dataUri
            pendingWidgetToolId = "nfc"
            widgetMethodChannel?.invokeMethod("onWidgetLaunch", "nfc")
            return
        }
        val toolId = intent?.getStringExtra(ToolerWidgetRenderer.EXTRA_WIDGET_TOOL_ID)
        if (!toolId.isNullOrEmpty()) {
            pendingWidgetToolId = toolId
            // Clear extra so configuration changes don't re-trigger
            intent.removeExtra(ToolerWidgetRenderer.EXTRA_WIDGET_TOOL_ID)
            widgetMethodChannel?.invokeMethod("onWidgetLaunch", toolId)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 9030) {
            val activityGranted = ToolerStepService.hasActivityPermission(this)
            val cb = pendingStepPermResult
            pendingStepPermResult = null
            if (activityGranted) {
                ToolerStepService.startBackgroundTrackingSafely(this, uiActive = true)
                ToolerStepService.syncHardwareSnapshotOnce(this) {
                    ToolerStepService.pushLiveTelemetry(force = true)
                }
            }
            cb?.success(activityGranted)
        } else if (requestCode == 9035) {
            val hasGranted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            if (hasGranted) {
                try {
                    val lm = getSystemService(Context.LOCATION_SERVICE) as? android.location.LocationManager
                    val loc = lm?.getLastKnownLocation(android.location.LocationManager.GPS_PROVIDER)
                        ?: lm?.getLastKnownLocation(android.location.LocationManager.NETWORK_PROVIDER)
                    if (loc != null) {
                        ToolerStepService.lastLatitude = loc.latitude
                        ToolerStepService.lastLongitude = loc.longitude
                        ToolerStepService.pushLiveTelemetry(force = true)
                    }
                } catch (_: Throwable) {}
            }
        } else if (requestCode == 9045) {
            val cb = pendingCellPermResult
            pendingCellPermResult = null
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            cb?.success(granted)
        } else if (requestCode == 9055) {
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            deviceTestEngine?.handleCameraPermissionResult(granted)
        } else if (requestCode == 9079) {
            val cb = pendingBtPermResult
            pendingBtPermResult = null
            val granted = wirelessRemoteEngine?.hasBtConnectPermission() == true ||
                grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            cb?.success(granted)
        } else if (requestCode == ToolerLiveColorCameraEngine.REQ_CAMERA_PERM) {
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            colorCameraEngine?.handlePermissionResult(requestCode, granted)
        } else {
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            qrEngine?.handlePermissionResult(requestCode, granted)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (mediaToolsEngine?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        if (secureVaultEngine?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        if (qrEngine?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        if (requestCode == 9042) {
            val resCallback = pendingTrashDeleteResult
            val base = pendingTrashBaseData ?: emptyMap()
            val promptItems = pendingTrashPromptItems
            pendingTrashDeleteResult = null
            pendingTrashBaseData = null
            pendingTrashPromptItems = emptyList()

            if (resCallback != null) {
                if (resultCode == android.app.Activity.RESULT_OK) {
                    val prevDeleted = (base["deletedCount"] as? Int) ?: 0
                    val prevFreed = (base["freedBytes"] as? Long) ?: 0L
                    val prevIds = ((base["deletedIds"] as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList()).toMutableList()
                    var addCount = 0
                    var addBytes = 0L
                    for (item in promptItems) {
                        val uriStr = item["mediaUri"]?.toString() ?: ""
                        if (uriStr.isNotBlank()) {
                            addCount++
                            addBytes += (item["sizeBytes"] as? Number)?.toLong() ?: 0L
                            item["id"]?.toString()?.let { prevIds.add(it) }
                        }
                    }
                    val merged = HashMap<String, Any>(base)
                    merged["deletedCount"] = prevDeleted + addCount
                    merged["freedBytes"] = prevFreed + addBytes
                    merged["deletedIds"] = prevIds.distinct()
                    merged["failedIds"] = emptyList<String>()
                    resCallback.success(merged)
                } else {
                    resCallback.success(base)
                }
            }
        } else if (requestCode == 9043) {
            val resCallback = pendingAudioPickResult
            pendingAudioPickResult = null
            if (resCallback == null) return
            if (resultCode == android.app.Activity.RESULT_OK && data?.data != null) {
                val uri = data.data!!
                thread(isDaemon = true) {
                    try {
                        var displayName = "Custom Audio"
                        contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                            val idx = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                            if (idx >= 0 && cursor.moveToFirst()) {
                                val raw = cursor.getString(idx)
                                if (!raw.isNullOrBlank()) displayName = raw
                            }
                        }
                        val cleanName = displayName.replace(Regex("""[^\w.\- ()]"""), "_")
                        val destDir = File(filesDir, "custom_alarm_sounds")
                        if (!destDir.exists()) destDir.mkdirs()
                        val destFile = File(destDir, "${System.currentTimeMillis()}_$cleanName")
                        contentResolver.openInputStream(uri)?.use { input ->
                            FileOutputStream(destFile).use { output ->
                                input.copyTo(output)
                            }
                        }
                        if (destFile.exists() && destFile.length() > 0L) {
                            runOnUiThread {
                                resCallback.success(
                                    mapOf(
                                        "path" to destFile.absolutePath,
                                        "name" to displayName.substringBeforeLast('.').ifEmpty { displayName },
                                        "fileName" to displayName
                                    )
                                )
                            }
                        } else {
                            runOnUiThread { resCallback.success(null) }
                        }
                    } catch (_: Exception) {
                        runOnUiThread { resCallback.success(null) }
                    }
                }
            } else {
                resCallback.success(null)
            }
        } else if (requestCode == ToolerAppUpdater.REQ_CODE_INSTALL_APK) {
            appUpdater?.handleActivityResult(requestCode, resultCode, data)
        } else if (requestCode == 9048) {
            val resCallback = pendingCloneImageResult
            val kind = pendingCloneImageKind
            pendingCloneImageResult = null
            if (resCallback == null) return
            val uri = data?.data
            if (resultCode == android.app.Activity.RESULT_OK && uri != null) {
                ToolerCloneEngine.importPickedImage(applicationContext, uri, kind) { map ->
                    runOnUiThread { resCallback.success(map) }
                }
            } else {
                resCallback.success(mapOf("ok" to false, "cancelled" to true))
            }
        }
    }

    override fun onStart() {
        super.onStart()
        try {
            mousePointerManager?.attach(this, flutterEngine)
        } catch (_: Throwable) {}
    }

    override fun onPostResume() {
        super.onPostResume()
        try {
            mousePointerManager?.attach(this, flutterEngine)
        } catch (_: Throwable) {}
    }

    override fun onResume() {
        super.onResume()
        isAppForeground = true
        ToolerAppShield.applyToActivity(this)
        enableTrueFullScreenEdgeToEdge()
        enableHighRefreshRate()
        try {
            secureVaultEngine?.onAppResumed()
        } catch (_: Throwable) {}
        try {
            appUpdater?.onActivityResumed()
        } catch (_: Throwable) {}
        uiMainHandler.postDelayed({
            if (!isAppForeground || isFinishing || isDestroyed) return@postDelayed
            backgroundMaintenanceExecutor.execute {
                try {
                    ToolerCloneEngine.dispatchDueAndReschedule(applicationContext)
                } catch (_: Throwable) {}
            }
        }, 280L)
        if (ToolerStepService.hasActivityPermission(this) || !ToolerStepService.hasHardwareStepSensors(this)) {
            if (ToolerStepService.hasActivityPermission(this)) {
                ToolerStepSyncJobService.schedule(this)
            }
            try {
                val stepIntent = Intent(this, ToolerStepService::class.java).apply {
                    action = ToolerStepService.ACTION_START_TRACKING
                }
                startService(stepIntent)
            } catch (_: Throwable) {}
        }
    }

    override fun onPause() {
        isAppForeground = false
        try {
            secureVaultEngine?.onAppPaused()
            nfcEngine?.stopSession()
            deviceTestEngine?.stopAll()
        } catch (_: Throwable) {}
        super.onPause()
    }

    override fun onStop() {
        // Release active foreground sensor listener when UI leaves screen;
        // Hardware Step Counter co-processor + JobScheduler continue passively with zero FGS.
        try {
            stopService(Intent(this, ToolerStepService::class.java))
        } catch (_: Throwable) {}
        super.onStop()
    }

    /// Forces true edge-to-edge rendering into display cutout / punch-hole areas
    /// so Android never draws a black bar across the top status bar or bottom gesture strip.
    private fun enableTrueFullScreenEdgeToEdge() {
        try {
            WindowCompat.setDecorFitsSystemWindows(window, false)
            window.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
            @Suppress("DEPRECATION")
            window.clearFlags(WindowManager.LayoutParams.FLAG_TRANSLUCENT_STATUS)
            @Suppress("DEPRECATION")
            window.clearFlags(WindowManager.LayoutParams.FLAG_TRANSLUCENT_NAVIGATION)
            @Suppress("DEPRECATION")
            window.statusBarColor = Color.TRANSPARENT
            @Suppress("DEPRECATION")
            window.navigationBarColor = Color.TRANSPARENT

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                window.isStatusBarContrastEnforced = false
                window.isNavigationBarContrastEnforced = false
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val attrs = window.attributes
                attrs.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                window.attributes = attrs
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val attrs = window.attributes
                attrs.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                window.attributes = attrs
            }
        } catch (_: Exception) {}
    }

    private fun registerThermalRefreshWatcher() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || thermalStatusListener != null) return
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            val listener = PowerManager.OnThermalStatusChangedListener { _ ->
                if (isAppForeground && !isFinishing && !isDestroyed) {
                    runOnUiThread { enableHighRefreshRate() }
                }
            }
            pm.addThermalStatusListener(listener)
            thermalStatusListener = listener
        } catch (_: Throwable) {}
    }

    private fun unregisterThermalRefreshWatcher() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val listener = thermalStatusListener as? PowerManager.OnThermalStatusChangedListener ?: return
        thermalStatusListener = null
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.removeThermalStatusListener(listener)
        } catch (_: Throwable) {}
    }

    private fun findActiveSurfaceViews(root: View?, out: MutableList<SurfaceView>) {
        if (root == null) return
        if (root is SurfaceView) {
            out.add(root)
            return
        }
        if (root is ViewGroup) {
            for (i in 0 until root.childCount) {
                findActiveSurfaceViews(root.getChildAt(i), out)
            }
        }
    }

    private fun applySurfaceFrameRate(targetHz: Float) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || targetHz <= 0f) return
        try {
            val surfaceViews = ArrayList<SurfaceView>(2)
            findActiveSurfaceViews(window?.decorView, surfaceViews)
            for (sv in surfaceViews) {
                val surface = sv.holder?.surface ?: continue
                if (!surface.isValid) continue
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    surface.setFrameRate(
                        targetHz,
                        Surface.FRAME_RATE_COMPATIBILITY_DEFAULT,
                        Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS
                    )
                } else {
                    surface.setFrameRate(targetHz, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
                }
            }
        } catch (_: Throwable) {}
    }

    /// Selects a resolution-matched high-refresh-rate display mode cleanly with Android thermal
    /// & Battery Saver awareness, and synchronizes SurfaceFlinger / LTPO VRR frame pacing.
    private fun enableHighRefreshRate() {
        try {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
            val activeDisplay: Display? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            }
            val currentMode = activeDisplay?.mode
            val allModes = activeDisplay?.supportedModes ?: return

            // Keep native resolution identical so multi-resolution displays never glitch or reject modeId.
            val sameResModes = if (currentMode != null) {
                allModes.filter {
                    it.physicalWidth == currentMode.physicalWidth &&
                        it.physicalHeight == currentMode.physicalHeight
                }.ifEmpty { allModes.toList() }
            } else {
                allModes.toList()
            }

            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            val isPowerSave = pm?.isPowerSaveMode == true ||
                ToolerPowerTelemetryEngine.isDevicePowerSaveMode(applicationContext)
            val thermalStatus = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                try { pm?.currentThermalStatus ?: PowerManager.THERMAL_STATUS_NONE } catch (_: Exception) { PowerManager.THERMAL_STATUS_NONE }
            } else {
                PowerManager.THERMAL_STATUS_NONE
            }

            val maxAllowedHz = when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                    thermalStatus >= PowerManager.THERMAL_STATUS_SEVERE -> 60f
                isPowerSave -> 60f
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                    thermalStatus >= PowerManager.THERMAL_STATUS_MODERATE -> 90f
                else -> Float.MAX_VALUE
            }

            val candidateModes = sameResModes.filter { it.refreshRate <= maxAllowedHz + 0.5f }
            val chosenMode = (if (candidateModes.isNotEmpty()) candidateModes else sameResModes)
                .maxByOrNull { it.refreshRate }
                ?: return

            val targetHz = chosenMode.refreshRate
            if (chosenMode.modeId != lastAppliedModeId || targetHz != lastAppliedRefreshHz) {
                val params = window.attributes
                params.preferredDisplayModeId = chosenMode.modeId
                params.preferredRefreshRate = targetHz
                window.attributes = params
                lastAppliedModeId = chosenMode.modeId
                lastAppliedRefreshHz = targetHz
            }
            applySurfaceFrameRate(targetHz)
        } catch (_: Exception) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        initNativeSoundPool(flutterEngine)

        // Native Sound Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SOUND_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> {
                    val name = call.argument<String>("name") ?: "click"
                    val volume = (call.argument<Double>("volume") ?: 1.0).toFloat()
                    playNativeSound(name, volume)
                    result.success(true)
                }
                "playAlarm" -> {
                    val sound = call.argument<Boolean>("sound") ?: true
                    val vibrate = call.argument<Boolean>("vibrate") ?: true
                    val soundKey = call.argument<String>("soundKey") ?: "alarm"
                    val customPath = call.argument<String>("customPath")
                    playNativeAlarm(sound, vibrate, soundKey, customPath)
                    result.success(true)
                }
                "previewAlarmSound" -> {
                    val soundKey = call.argument<String>("soundKey") ?: "alarm"
                    val customPath = call.argument<String>("customPath")
                    playNativeAlarm(sound = true, vibrate = false, soundKey = soundKey, customPath = customPath)
                    result.success(true)
                }
                "stopAlarm" -> {
                    stopNativeAlarm()
                    result.success(true)
                }
                "stopAlarmPreview" -> {
                    stopNativeAlarm()
                    result.success(true)
                }
                "pickDeviceAudio" -> {
                    if (pendingAudioPickResult != null) {
                        pendingAudioPickResult?.success(null)
                        pendingAudioPickResult = null
                    }
                    pendingAudioPickResult = result
                    try {
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "audio/*"
                            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "application/ogg"))
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, 9043)
                    } catch (_: Exception) {
                        try {
                            val fallback = Intent(Intent.ACTION_GET_CONTENT).apply {
                                type = "audio/*"
                                addCategory(Intent.CATEGORY_OPENABLE)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(fallback, 9043)
                        } catch (_: Exception) {
                            pendingAudioPickResult = null
                            result.success(null)
                        }
                    }
                }
                "deleteCustomAlarmSound" -> {
                    val path = call.argument<String>("path") ?: ""
                    if (path.isNotBlank()) {
                        try {
                            val f = File(path)
                            if (f.exists() && f.isFile) f.delete()
                        } catch (_: Exception) {}
                    }
                    result.success(true)
                }
                "setSoundEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    isSoundEnabled = enabled
                    if (!enabled) stopNativeAlarm()
                    result.success(true)
                }
                "ping" -> {
                    result.success("pong")
                }
                else -> result.notImplemented()
            }
        }

        // Loopback & Persistent Foreground Audio Service Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOOPBACK_CHANNEL).setMethodCallHandler { call, result ->
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            when (call.method) {
                "isBluetoothConnected" -> {
                    val isConnected = checkBluetoothConnected(audioManager)
                    result.success(isConnected)
                }
                "getBluetoothAudioState" -> {
                    result.success(getBluetoothAudioState(audioManager))
                }
                "startLoopback" -> {
                    val route = call.argument<String>("route") ?: "phone_to_earphone"
                    val captureSource = call.argument<String>("captureSource")
                        ?: if (route == "earphone_to_phone") "earphone" else "phone"
                    val listenOutput = call.argument<String>("listenOutput")
                        ?: if (route == "earphone_to_phone") "phone" else "earphone"
                    val gain = (call.argument<Double>("gain") ?: 1.0).toFloat()
                    monitorGain = gain
                    ToolerAudioService.monitorGain = gain
                    dispatchAudioService(
                        ToolerAudioService.ACTION_START_LOOPBACK,
                        captureSource = captureSource,
                        listenOutput = listenOutput,
                        gain = gain
                    )
                    result.success(true)
                }
                "stopLoopback" -> {
                    dispatchAudioService(ToolerAudioService.ACTION_STOP_LOOPBACK)
                    result.success(true)
                }
                "setGain" -> {
                    val gain = (call.argument<Double>("gain") ?: 1.0).toFloat()
                    monitorGain = gain
                    ToolerAudioService.monitorGain = gain
                    result.success(true)
                }
                "startRecordingService" -> {
                    dispatchAudioService(ToolerAudioService.ACTION_START_RECORDING_KEEPALIVE)
                    result.success(true)
                }
                "stopRecordingService" -> {
                    dispatchAudioService(ToolerAudioService.ACTION_STOP_RECORDING_KEEPALIVE)
                    result.success(true)
                }
                "getMonitorStatus" -> {
                    result.success(
                        mapOf(
                            "isLoopbackRunning" to ToolerAudioService.isLoopbackRunning,
                            "isRecordingKeepAlive" to ToolerAudioService.isRecordingKeepAlive,
                            "captureSource" to ToolerAudioService.currentCaptureSource,
                            "listenOutput" to ToolerAudioService.currentListenOutput,
                            "gain" to ToolerAudioService.monitorGain.toDouble(),
                            "liveDb" to ToolerAudioService.liveDb,
                            "liveAmp" to ToolerAudioService.liveAmp
                        )
                    )
                }
                "isCallActive" -> {
                    val status = getActiveCallStatus(audioManager)
                    result.success(status["isCallActive"] == true)
                }
                "getCallStatus" -> {
                    result.success(getActiveCallStatus(audioManager))
                }
                "saveToPublicDirectory" -> {
                    val sourcePath = call.argument<String>("sourcePath") ?: ""
                    val fileName = call.argument<String>("fileName") ?: "recording.m4a"
                    val savedPath = saveAudioToPublicStorage(sourcePath, fileName)
                    result.success(savedPath)
                }
                else -> result.notImplemented()
            }
        }

        // Power Telemetry Channel (runs hardware sysfs/HAL queries off UI thread)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, POWER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getPowerTelemetry" -> {
                    powerTelemetryExecutor.execute {
                        try {
                            val data = ToolerPowerTelemetryEngine.collectPowerTelemetry(applicationContext)
                            runOnUiThread { result.success(data) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "getClockBatteryState" -> {
                    try {
                        result.success(getClockBatteryStateData())
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "getDeviceHardwareSpecs" -> {
                    powerTelemetryExecutor.execute {
                        try {
                            val rawMfr = Build.MANUFACTURER ?: "Android"
                            val rawBr = Build.BRAND ?: ""
                            val rawMdl = Build.MODEL ?: "Device"
                            val marketName = ToolerPowerTelemetryEngine.readReadOnlySystemMarketName()
                            val brand = ToolerPowerTelemetryEngine.resolveBrand(rawMfr, rawBr, "$rawMdl $marketName")
                            val spec = ToolerPowerTelemetryEngine.resolveKnownHardwareSpec(
                                brand, rawMdl, Build.DEVICE ?: "", Build.PRODUCT ?: "", marketName
                            )
                            val model = ToolerPowerTelemetryEngine.resolveModelName(brand, rawMdl, marketName, spec?.friendlyModel)
                            val specs = ToolerHardwareSpecsHelper.getDetailedDeviceHardwareSpecs(
                                applicationContext,
                                brand,
                                model
                            )
                            runOnUiThread { result.success(specs) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, CLOCK_BATTERY_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    unregisterClockBatteryReceiver()
                    if (events == null) return
                    runOnUiThread {
                        try {
                            events.success(getClockBatteryStateData())
                        } catch (_: Exception) {}
                    }
                    val receiver = object : android.content.BroadcastReceiver() {
                        override fun onReceive(ctx: Context?, intent: Intent?) {
                            runOnUiThread {
                                try {
                                    events.success(getClockBatteryStateData())
                                } catch (_: Exception) {}
                            }
                        }
                    }
                    val filter = IntentFilter().apply {
                        addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
                        addAction(Intent.ACTION_BATTERY_CHANGED)
                        addAction(Intent.ACTION_POWER_CONNECTED)
                        addAction(Intent.ACTION_POWER_DISCONNECTED)
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
                        } else {
                            registerReceiver(receiver, filter)
                        }
                        clockBatteryReceiver = receiver
                    } catch (_: Exception) {}
                }

                override fun onCancel(arguments: Any?) {
                    unregisterClockBatteryReceiver()
                }
            }
        )

        // Real Native Security Scan & Storage Audit Engine
        val secEngine = ToolerSecurityEngine(applicationContext)
        securityEngine = secEngine

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, SECURITY_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    secEngine.eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    secEngine.eventSink = null
                    secEngine.cancelScan()
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURITY_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getSecurityInfo" -> {
                    thread(isDaemon = true) {
                        try {
                            val data = secEngine.getSecurityInfo()
                            runOnUiThread { result.success(data) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "startDeepScan" -> {
                    try {
                        val started = secEngine.startDeepScan()
                        result.success(started)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "cancelScan" -> {
                    secEngine.cancelScan()
                    result.success(true)
                }
                "deleteFiles" -> {
                    val paths = call.argument<List<String>>("paths") ?: emptyList()
                    thread(isDaemon = true) {
                        try {
                            val data = secEngine.deleteSelectedFiles(paths)
                            runOnUiThread { result.success(data) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "inspectFile" -> {
                    val path = call.argument<String>("path") ?: ""
                    thread(isDaemon = true) {
                        try {
                            val data = secEngine.inspectFileDetails(path)
                            runOnUiThread { result.success(data) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "cleanMasterSweep" -> {
                    val junkPaths = call.argument<List<String>>("junkPaths") ?: emptyList()
                    val adTrackerPaths = call.argument<List<String>>("adTrackerPaths") ?: emptyList()
                    val fishyPaths = call.argument<List<String>>("fishyPaths") ?: emptyList()
                    val bgPackages = call.argument<List<String>>("bgPackages") ?: emptyList()
                    val clearNotifications = call.argument<Boolean>("clearNotifications") ?: true
                    val resolvedFingerprints = call.argument<List<String>>("resolvedFingerprints") ?: emptyList()
                    thread(isDaemon = true) {
                        try {
                            val data = secEngine.cleanMasterSweep(
                                junkPaths = junkPaths,
                                adTrackerPaths = adTrackerPaths,
                                fishyPaths = fishyPaths,
                                bgPackages = bgPackages,
                                clearNotifications = clearNotifications,
                                resolvedFingerprints = resolvedFingerprints
                            )
                            runOnUiThread {
                                enableHighRefreshRate()
                                window.decorView.invalidate()
                                result.success(data)
                            }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "scanRamApps" -> {
                    thread(isDaemon = true) {
                        try {
                            val data = secEngine.scanRamAppsOnly()
                            runOnUiThread { result.success(data) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "killBackgroundApps" -> {
                    val packages = call.argument<List<String>>("packages") ?: emptyList()
                    thread(isDaemon = true) {
                        try {
                            val data = secEngine.killBackgroundApps(packages)
                            runOnUiThread { result.success(data) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "clearAllNotifications" -> {
                    thread(isDaemon = true) {
                        try {
                            val data = ToolerNotificationListenerService.clearAllClearableNotifications(applicationContext)
                            runOnUiThread { result.success(data) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "cleanRecycleBin" -> {
                    @Suppress("UNCHECKED_CAST")
                    val rawItems = (call.argument<List<Map<String, Any>>>("items")) ?: emptyList()
                    thread(isDaemon = true) {
                        try {
                            val data = secEngine.cleanRecycleBin(rawItems)
                            @Suppress("UNCHECKED_CAST")
                            val promptUris = (data["pendingPromptUris"] as? List<String>) ?: emptyList()
                            if (promptUris.isNotEmpty() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                                runOnUiThread {
                                    try {
                                        val uris = promptUris.map { Uri.parse(it) }
                                        val pendingIntent = MediaStore.createDeleteRequest(contentResolver, uris)
                                        pendingTrashDeleteResult = result
                                        pendingTrashBaseData = data
                                        pendingTrashPromptItems = rawItems.filter {
                                            (it["mediaUri"]?.toString() ?: "") in promptUris
                                        }
                                        startIntentSenderForResult(
                                            pendingIntent.intentSender,
                                            9042,
                                            null,
                                            0,
                                            0,
                                            0
                                        )
                                    } catch (_: Exception) {
                                        pendingTrashDeleteResult = null
                                        result.success(data)
                                    }
                                }
                            } else {
                                runOnUiThread { result.success(data) }
                            }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "markResolvedFingerprints" -> {
                    val fps = call.argument<List<String>>("fingerprints") ?: emptyList()
                    secEngine.markFingerprintsResolved(fps)
                    result.success(true)
                }
                "setAppShieldEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    ToolerAppShield.setEnabled(this, enabled)
                    result.success(ToolerAppShield.getRuntimeHardeningStatus(applicationContext))
                }
                "getAppShieldStatus" -> {
                    result.success(ToolerAppShield.getRuntimeHardeningStatus(applicationContext))
                }
                "copySensitiveText" -> {
                    val label = call.argument<String>("label") ?: "Tooler"
                    val text = call.argument<String>("text") ?: ""
                    result.success(ToolerAppShield.copySensitiveText(applicationContext, label, text))
                }
                "refreshScreenDisplay" -> {
                    enableHighRefreshRate()
                    window.decorView.invalidate()
                    val hz = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        display?.mode?.refreshRate ?: 60f
                    } else {
                        60f
                    }
                    result.success(mapOf("refreshed" to true, "refreshRateHz" to hz.toDouble()))
                }
                "requestUsageAccess" -> {
                    try {
                        val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).apply {
                            data = Uri.parse("package:$packageName")
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        try {
                            startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            })
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }
                "requestNotificationAccess" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            val detailIntent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).apply {
                                putExtra(
                                    Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                                    ComponentName(this@MainActivity, ToolerNotificationListenerService::class.java).flattenToString()
                                )
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(detailIntent)
                        } else {
                            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            })
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        try {
                            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            })
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }
                "requestAllFilesAccess" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION).apply {
                                data = Uri.parse("package:$packageName")
                            }
                            startActivity(intent)
                            result.success(true)
                        } else {
                            requestPermissions(
                                arrayOf(
                                    android.Manifest.permission.READ_EXTERNAL_STORAGE,
                                    android.Manifest.permission.WRITE_EXTERNAL_STORAGE
                                ),
                                9021
                            )
                            result.success(true)
                        }
                    } catch (_: Exception) {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
                                result.success(true)
                            } else {
                                result.success(false)
                            }
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }
                "openAppSettings" -> {
                    val requestedPkg = call.argument<String>("packageName")
                    val pkg = if (requestedPkg.isNullOrBlank()) packageName else requestedPkg
                    try {
                        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                            data = Uri.parse("package:$pkg")
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "uninstallApp" -> {
                    val pkg = call.argument<String>("packageName") ?: ""
                    try {
                        val intent = Intent(Intent.ACTION_DELETE).apply {
                            data = Uri.parse("package:$pkg")
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "openSystemSetting" -> {
                    val type = call.argument<String>("type") ?: "security"
                    try {
                        val action = when (type) {
                            "open_dev_settings" -> Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS
                            "open_wifi_settings" -> Settings.ACTION_WIFI_SETTINGS
                            else -> Settings.ACTION_SECURITY_SETTINGS
                        }
                        startActivity(Intent(action).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK })
                        result.success(true)
                    } catch (_: Exception) {
                        try {
                            startActivity(Intent(Settings.ACTION_SETTINGS).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK })
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Rock-Solid Native AlarmManager + Lock/Home Screen Alert Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ALERTS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "syncAlarms" -> {
                    @Suppress("UNCHECKED_CAST")
                    val alarms = (call.argument<List<Map<String, Any?>>>("alarms")) ?: emptyList()
                    thread(isDaemon = true) {
                        try {
                            ToolerAlertEngine.syncAlarmsFromFlutter(applicationContext, alarms)
                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "scheduleTimer" -> {
                    val targetMs = (call.argument<Number>("targetEpochMs"))?.toLong() ?: 0L
                    val label = call.argument<String>("label") ?: "Timer"
                    val sound = call.argument<Boolean>("sound") ?: true
                    val vibrate = call.argument<Boolean>("vibrate") ?: true
                    ToolerAlertEngine.scheduleTimerAlert(
                        context = applicationContext,
                        targetEpochMs = targetMs,
                        label = label,
                        sound = sound,
                        vibrate = vibrate
                    )
                    result.success(true)
                }
                "cancelTimer" -> {
                    ToolerAlertEngine.cancelTimerAlert(applicationContext)
                    result.success(true)
                }
                "scheduleSnooze" -> {
                    ToolerAlertEngine.handleNativeSnooze(
                        context = applicationContext,
                        alertId = call.argument<String>("id") ?: "snooze",
                        label = call.argument<String>("label") ?: "Alarm",
                        snoozeMinutes = (call.argument<Number>("snoozeMinutes"))?.toInt() ?: 5,
                        sound = call.argument<Boolean>("sound") ?: true,
                        vibrate = call.argument<Boolean>("vibrate") ?: true,
                        soundKey = call.argument<String>("soundKey") ?: "alarm",
                        customSoundPath = call.argument<String>("customSoundPath") ?: "",
                        mission = call.argument<String>("mission") ?: "math",
                        mathDifficulty = (call.argument<Number>("mathDifficulty"))?.toInt() ?: 1,
                        shakeTarget = (call.argument<Number>("shakeTarget"))?.toInt() ?: 20,
                        isRepeat = call.argument<Boolean>("isRepeat") ?: false
                    )
                    result.success(true)
                }
                "stopRinging" -> {
                    stopNativeAlarm()
                    ToolerAlertService.stopIfRunning(applicationContext)
                    sendBroadcast(Intent(ToolerAlertReceiver.ACTION_CLOSE_ALERT_UI).setPackage(packageName))
                    result.success(true)
                }
                "consumePendingMutations" -> {
                    result.success(ToolerAlertEngine.consumePendingSyncState(applicationContext))
                }
                "getAlertPermissionsStatus" -> {
                    result.success(ToolerAlertEngine.getAlertPermissionsStatus(applicationContext))
                }
                "requestOverlayPermission" -> {
                    result.success(ToolerAlertEngine.openOverlayPermissionSettings(this@MainActivity))
                }
                "openAppInfoSettings" -> {
                    result.success(ToolerAlertEngine.openAppInfoSettings(this@MainActivity))
                }
                "requestFullScreenIntentPermission" -> {
                    result.success(ToolerAlertEngine.openFullScreenIntentSettings(this@MainActivity))
                }
                "requestExactAlarmPermission" -> {
                    result.success(ToolerAlertEngine.openExactAlarmSettings(this@MainActivity))
                }
                else -> result.notImplemented()
            }
        }

        // Clone (Fake Call & Direct Message Notification) Engine Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CLONE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickImage" -> {
                    val kind = call.argument<String>("kind") ?: "dp"
                    pendingCloneImageResult?.success(mapOf("ok" to false, "cancelled" to true))
                    pendingCloneImageResult = result
                    pendingCloneImageKind = kind
                    try {
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "image/*"
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, 9048)
                    } catch (_: Exception) {
                        try {
                            val fallback = Intent(Intent.ACTION_GET_CONTENT).apply {
                                type = "image/*"
                                addCategory(Intent.CATEGORY_OPENABLE)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(fallback, 9048)
                        } catch (_: Exception) {
                            pendingCloneImageResult = null
                            result.success(mapOf("ok" to false, "error" to "Unable to open image picker"))
                        }
                    }
                }
                "deleteMedia" -> {
                    ToolerCloneEngine.deleteLocalMedia(call.argument<String>("path"))
                    result.success(true)
                }
                "syncCalls" -> {
                    @Suppress("UNCHECKED_CAST")
                    val calls = call.argument<List<Map<String, Any?>>>("calls") ?: emptyList()
                    thread(isDaemon = true) {
                        try {
                            ToolerCloneEngine.syncScheduledCalls(applicationContext, calls)
                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "triggerCallNow" -> {
                    @Suppress("UNCHECKED_CAST")
                    val callMap = call.argument<Map<String, Any?>>("call") ?: emptyMap()
                    ToolerCloneEngine.triggerFakeCallNow(applicationContext, callMap)
                    result.success(true)
                }
                "syncMessages" -> {
                    @Suppress("UNCHECKED_CAST")
                    val messages = call.argument<List<Map<String, Any?>>>("messages") ?: emptyList()
                    thread(isDaemon = true) {
                        try {
                            ToolerCloneEngine.syncScheduledMessages(applicationContext, messages)
                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("ERROR", e.message, null) }
                        }
                    }
                }
                "triggerMessageNow" -> {
                    @Suppress("UNCHECKED_CAST")
                    val msgMap = call.argument<Map<String, Any?>>("message") ?: emptyMap()
                    ToolerCloneEngine.triggerFakeMessageNow(applicationContext, msgMap)
                    result.success(true)
                }
                "stopFakeCall" -> {
                    ToolerFakeCallService.stopIfRunning(applicationContext)
                    sendBroadcast(Intent(ToolerCloneReceiver.ACTION_CLOSE_CALL_UI).setPackage(packageName))
                    result.success(true)
                }
                "consumeUpdates" -> {
                    result.success(ToolerCloneEngine.consumePendingUpdates(applicationContext))
                }
                "getCloneReadiness" -> {
                    result.success(ToolerCloneEngine.getCloneReadinessStatus(this@MainActivity))
                }
                "requestUsageAccess" -> {
                    result.success(ToolerCloneEngine.openUsageAccessSettings(this@MainActivity))
                }
                "requestBatteryOptimization" -> {
                    result.success(ToolerCloneEngine.openBatteryOptimizationSettings(this@MainActivity))
                }
                else -> result.notImplemented()
            }
        }

        // Universal Web Browser Media Download Engine (MediaStore + Cookies + HLS)
        val dlEngine = ToolerBrowserDownloader(applicationContext)
        browserDownloader = dlEngine

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, BROWSER_DL_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    dlEngine.progressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    dlEngine.progressSink = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BROWSER_DL_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "downloadMedia" -> {
                    val url = call.argument<String>("url") ?: ""
                    val name = call.argument<String>("name") ?: "download"
                    val type = call.argument<String>("type") ?: "file"
                    val referer = call.argument<String>("referer")
                    val userAgent = call.argument<String>("userAgent")
                    val cookie = call.argument<String>("cookie")
                    if (url.isBlank()) {
                        result.error("INVALID_URL", "URL is empty", null)
                    } else {
                        dlEngine.startDownload(url, name, type, referer, userAgent, cookie)
                        result.success(true)
                    }
                }
                "probeMeta" -> {
                    val url = call.argument<String>("url") ?: ""
                    val referer = call.argument<String>("referer")
                    val userAgent = call.argument<String>("userAgent")
                    val cookie = call.argument<String>("cookie")
                    thread(isDaemon = true) {
                        val meta = dlEngine.probeUrlMeta(url, referer, userAgent, cookie)
                        runOnUiThread { result.success(meta) }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Real Browser Privacy Engine: WebView ProxyController VPN Tunnel + Native Incognito Hardening
        val privacyEngine = ToolerBrowserPrivacyEngine(applicationContext)
        browserPrivacyEngine = privacyEngine

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BROWSER_PRIVACY_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getDirectIp" -> {
                    thread(isDaemon = true) {
                        val info = privacyEngine.fetchDirectIpInfo()
                        runOnUiThread { result.success(info) }
                    }
                }
                "connectVpnProxy" -> {
                    val custom = call.argument<String>("customProxy")
                    privacyEngine.connectLiveVpnProxy(custom) { resMap ->
                        result.success(resMap)
                    }
                }
                "disconnectVpnProxy" -> {
                    privacyEngine.disconnectVpnProxy { ok ->
                        result.success(ok)
                    }
                }
                "getPrivacyStatus" -> {
                    result.success(privacyEngine.getStatus())
                }
                "setIncognitoHardening" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    privacyEngine.setIncognitoHardening(enabled) { ok ->
                        result.success(ok)
                    }
                }
                "wipeAllTraces" -> {
                    privacyEngine.wipeAllTracesNow { ok ->
                        result.success(ok)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // FM Radio Hardware Antenna, Receiver Detection, Output Routing & Recording Export Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FM_RADIO_CHANNEL).setMethodCallHandler { call, result ->
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            when (call.method) {
                "getRadioHardwareStatus" -> {
                    val btState = getBluetoothAudioState(audioManager)
                    val hasWired = btState["isWiredConnected"] == true
                    val hasBt = btState["isBluetoothConnected"] == true
                    val devName = (btState["deviceName"] as? String) ?: ""

                    // Deep hardware FM receiver probe across kernel nodes, Android AudioDeviceInfo, features & OEM packages
                    var receiverDetail = "No Hardware FM Receiver Chip"
                    var hasKernelFm = false
                    var hasTunerInput = false
                    var oemFmPkg = ""

                    try {
                        val fmNodes = listOf("/dev/radio0", "/dev/fm", "/dev/fm_radio", "/dev/iris_radio")
                        val foundNode = fmNodes.firstOrNull { File(it).exists() }
                        if (foundNode != null) {
                            hasKernelFm = true
                            receiverDetail = "FM Receiver Chip ($foundNode)"
                        } else if (
                            packageManager.hasSystemFeature("android.hardware.fm") ||
                            packageManager.hasSystemFeature("android.hardware.fm.receiver") ||
                            packageManager.hasSystemFeature("com.motorola.hardware.fm")
                        ) {
                            hasKernelFm = true
                            receiverDetail = "Built-in Android FM Receiver"
                        }
                    } catch (_: Exception) {}

                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        try {
                            val inputs = audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS)
                            if (inputs.any { it.type == AudioDeviceInfo.TYPE_FM_TUNER }) {
                                hasTunerInput = true
                                if (!hasKernelFm) receiverDetail = "Hardware FM Tuner Audio Input"
                            }
                        } catch (_: Exception) {}
                    }

                    val oemPackages = listOf(
                        "com.android.fmradio",
                        "com.miui.fm",
                        "com.caf.fmradio",
                        "com.sec.android.app.fm",
                        "com.mediatek.fmradio",
                        "com.transsion.fmradio",
                        "com.oplus.fmradio",
                        "com.oneplus.fmradio",
                        "com.motorola.fmplayer",
                        "com.asus.fmradio",
                        "com.sonyericsson.fmradio",
                        "com.lenovo.fm",
                        "com.huawei.android.FMRadio"
                    )
                    for (pkg in oemPackages) {
                        try {
                            val launch = packageManager.getLaunchIntentForPackage(pkg)
                            if (launch != null) {
                                oemFmPkg = pkg
                                if (!hasKernelFm && !hasTunerInput) {
                                    receiverDetail = "Device Hardware FM Receiver"
                                }
                                break
                            }
                        } catch (_: Exception) {}
                    }

                    val hasFmReceiver = hasKernelFm || hasTunerInput || oemFmPkg.isNotEmpty()

                    // Detect exact wired device label (3.5mm vs USB-C)
                    var wiredLabel = "Wired Earphone (FM Antenna)"
                    if (hasWired && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        try {
                            val outs = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                            if (outs.any { it.type == AudioDeviceInfo.TYPE_USB_HEADSET }) {
                                wiredLabel = "USB-C Headset"
                            } else if (outs.any {
                                    it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                                        it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES
                                }
                            ) {
                                wiredLabel = "Wired 3.5mm (Antenna)"
                            }
                        } catch (_: Exception) {}
                    }

                    val activeOutput = when {
                        fmSpeakerOverride -> "Phone Speaker"
                        hasWired -> wiredLabel
                        hasBt -> if (devName.isNotEmpty()) devName else "Bluetooth Audio"
                        else -> "Phone Speaker"
                    }
                    result.success(
                        mapOf(
                            "hasWiredAntenna" to hasWired,
                            "hasBluetoothAudio" to hasBt,
                            "hasFmChip" to hasFmReceiver,
                            "hasFmReceiver" to hasFmReceiver,
                            "fmReceiverDetail" to receiverDetail,
                            "oemFmPackage" to oemFmPkg,
                            "bluetoothEnabled" to (btState["bluetoothEnabled"] == true),
                            "deviceName" to devName,
                            "activeOutputName" to activeOutput,
                            "outputRoute" to if (fmSpeakerOverride) "speaker" else "headset"
                        )
                    )
                }
                "launchHardwareFm" -> {
                    val pkg = call.argument<String>("packageName") ?: ""
                    try {
                        if (pkg.isNotEmpty()) {
                            val intent = packageManager.getLaunchIntentForPackage(pkg)
                            if (intent != null) {
                                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "setAudioOutputRoute" -> {
                    val route = call.argument<String>("route") ?: "headset"
                    try {
                        if (route == "speaker") {
                            fmSpeakerOverride = true
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                val spk = audioManager.availableCommunicationDevices.firstOrNull {
                                    it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                                }
                                if (spk != null) {
                                    audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                                    audioManager.setCommunicationDevice(spk)
                                }
                            } else {
                                @Suppress("DEPRECATION")
                                audioManager.isSpeakerphoneOn = true
                            }
                        } else {
                            fmSpeakerOverride = false
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                audioManager.clearCommunicationDevice()
                            } else {
                                @Suppress("DEPRECATION")
                                audioManager.isSpeakerphoneOn = false
                            }
                            audioManager.mode = AudioManager.MODE_NORMAL
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "resetAudioRoute" -> {
                    try {
                        fmSpeakerOverride = false
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            audioManager.clearCommunicationDevice()
                        } else {
                            @Suppress("DEPRECATION")
                            audioManager.isSpeakerphoneOn = false
                        }
                        if (!ToolerAudioService.isLoopbackRunning) {
                            audioManager.mode = AudioManager.MODE_NORMAL
                        }
                    } catch (_: Exception) {}
                    result.success(true)
                }
                "saveRadioRecording" -> {
                    val sourcePath = call.argument<String>("sourcePath") ?: ""
                    val fileName = call.argument<String>("fileName") ?: "radio_clip.mp3"
                    val savedPath = saveAudioToPublicStorage(sourcePath, fileName)
                    result.success(savedPath)
                }
                else -> result.notImplemented()
            }
        }

        // Home Screen Widgets Channel (4x1 Quick Bar & 1x1 Favorite Shortcut)
        val wChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIDGET_CHANNEL)
        widgetMethodChannel = wChannel
        wChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialWidgetTool" -> {
                    val tool = pendingWidgetToolId
                    pendingWidgetToolId = null
                    result.success(tool)
                }
                "saveAndRefreshWidgets" -> {
                    try {
                        val prefs = getSharedPreferences(ToolerWidgetRenderer.PREFS_NAME, Context.MODE_PRIVATE)
                        val editor = prefs.edit()
                        call.argument<String>("colorMode")?.let {
                            editor.putString(ToolerWidgetRenderer.KEY_COLOR_MODE, it)
                        }
                        call.argument<String>("favToolId")?.let {
                            editor.putString(ToolerWidgetRenderer.KEY_FAV_TOOL_ID, it)
                        }
                        call.argument<Number>("counterId")?.let {
                            editor.putInt(ToolerWidgetRenderer.KEY_COUNTER_ID, it.toInt())
                        }
                        call.argument<String>("counterName")?.let {
                            editor.putString(ToolerWidgetRenderer.KEY_COUNTER_NAME, it)
                        }
                        call.argument<Number>("counterValue")?.let {
                            editor.putInt(ToolerWidgetRenderer.KEY_COUNTER_VALUE, it.toInt())
                        }
                        call.argument<Number>("counterStep")?.let {
                            editor.putInt(ToolerWidgetRenderer.KEY_COUNTER_STEP, it.toInt())
                        }
                        call.argument<String>("clockStyle")?.let {
                            editor.putString(ToolerWidgetRenderer.KEY_CLOCK_STYLE, it)
                        }
                        call.argument<Boolean>("clockShowDate")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_CLOCK_SHOW_DATE, it)
                        }
                        call.argument<Boolean>("clockShowWeather")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_CLOCK_SHOW_WEATHER, it)
                        }
                        call.argument<Boolean>("clockShowSteps")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_CLOCK_SHOW_STEPS, it)
                        }
                        call.argument<Boolean>("clockShowCurrency")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_CLOCK_SHOW_CURRENCY, it)
                        }
                        call.argument<String>("clockDialMarkers")?.let {
                            editor.putString(ToolerWidgetRenderer.KEY_CLOCK_DIAL_MARKERS, it)
                        }
                        call.argument<Boolean>("clockShowDayWindow")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_CLOCK_SHOW_DAY_WINDOW, it)
                        }
                        call.argument<Boolean>("clockShowDateWindow")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_CLOCK_SHOW_DATE_WINDOW, it)
                        }
                        call.argument<String>("clockWindowPosition")?.let {
                            editor.putString(ToolerWidgetRenderer.KEY_CLOCK_WINDOW_POSITION, it)
                        }
                        call.argument<Boolean>("clockShowDayNightPhase")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_CLOCK_SHOW_DAY_NIGHT_PHASE, it)
                        }
                        call.argument<Boolean>("powerShowTemp")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_POWER_SHOW_TEMP, it)
                        }
                        call.argument<Boolean>("powerShowVoltage")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_POWER_SHOW_VOLTAGE, it)
                        }
                        call.argument<Boolean>("powerShowStatus")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_POWER_SHOW_STATUS, it)
                        }
                        call.argument<Map<*, *>>("widgetColorModes")?.forEach { (k, v) ->
                            val ratioKey = k?.toString()?.trim().orEmpty()
                            val modeVal = v?.toString()?.trim().orEmpty()
                            if (ratioKey.isNotEmpty() && (modeVal == "app" || modeVal == "system")) {
                                editor.putString(ToolerWidgetRenderer.colorModeKeyFor(ratioKey), modeVal)
                            }
                        }
                        call.argument<Number>("appCardBg")?.let {
                            editor.putInt(ToolerWidgetRenderer.KEY_APP_CARD_BG, it.toInt())
                        }
                        call.argument<Number>("appBubble")?.let {
                            editor.putInt(ToolerWidgetRenderer.KEY_APP_BUBBLE, it.toInt())
                        }
                        call.argument<Number>("appPrimary")?.let {
                            editor.putInt(ToolerWidgetRenderer.KEY_APP_PRIMARY, it.toInt())
                        }
                        call.argument<Number>("appText")?.let {
                            editor.putInt(ToolerWidgetRenderer.KEY_APP_TEXT, it.toInt())
                        }
                        call.argument<Number>("appBorder")?.let {
                            editor.putInt(ToolerWidgetRenderer.KEY_APP_BORDER, it.toInt())
                        }
                        call.argument<Boolean>("appIsDark")?.let {
                            editor.putBoolean(ToolerWidgetRenderer.KEY_APP_IS_DARK, it)
                        }
                        editor.putLong("last_sync_ms", System.currentTimeMillis())
                        editor.apply()

                        ToolerQuickBarWidgetProvider.updateAllWidgets(applicationContext)
                        ToolerFavWidgetProvider.updateAllWidgets(applicationContext)
                        ToolerCounterWidgetProvider.updateAllWidgets(applicationContext)
                        ToolerStepWidgetProvider.updateAllWidgets(applicationContext)
                        ToolerClockWidgetProvider.updateAllWidgets(applicationContext)
                        ToolerTasksWidgetProvider.updateAllWidgets(applicationContext)
                        ToolerWeatherWidgetProvider.updateAllWidgets(applicationContext)
                        ToolerPowerWidgetProvider.updateAllWidgets(applicationContext)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WIDGET_SAVE_ERROR", e.message, null)
                    }
                }
                "getWidgetPlacementStatus" -> {
                    try {
                        val awm = AppWidgetManager.getInstance(this)
                        val prefs = getSharedPreferences(ToolerWidgetRenderer.PREFS_NAME, Context.MODE_PRIVATE)
                        val lastSyncMs = prefs.getLong("last_sync_ms", 0L)
                        val counts = mapOf(
                            "4x1" to awm.getAppWidgetIds(ComponentName(this, ToolerQuickBarWidgetProvider::class.java)).size,
                            "1x1" to awm.getAppWidgetIds(ComponentName(this, ToolerFavWidgetProvider::class.java)).size,
                            "2x2" to awm.getAppWidgetIds(ComponentName(this, ToolerCounterWidgetProvider::class.java)).size,
                            "steps" to awm.getAppWidgetIds(ComponentName(this, ToolerStepWidgetProvider::class.java)).size,
                            "clock" to awm.getAppWidgetIds(ComponentName(this, ToolerClockWidgetProvider::class.java)).size,
                            "tasks" to awm.getAppWidgetIds(ComponentName(this, ToolerTasksWidgetProvider::class.java)).size,
                            "weather" to awm.getAppWidgetIds(ComponentName(this, ToolerWeatherWidgetProvider::class.java)).size,
                            "power" to awm.getAppWidgetIds(ComponentName(this, ToolerPowerWidgetProvider::class.java)).size
                        )
                        result.success(
                            mapOf(
                                "counts" to counts,
                                "lastSyncMs" to lastSyncMs
                            )
                        )
                    } catch (e: Exception) {
                        result.success(
                            mapOf(
                                "counts" to emptyMap<String, Int>(),
                                "lastSyncMs" to 0L
                            )
                        )
                    }
                }
                "pinWidget" -> {
                    val ratio = call.argument<String>("ratio") ?: "4x1"
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            val appWidgetManager = AppWidgetManager.getInstance(this)
                            if (appWidgetManager.isRequestPinAppWidgetSupported) {
                                val provider = when (ratio) {
                                    "1x1" -> ComponentName(this, ToolerFavWidgetProvider::class.java)
                                    "2x2" -> ComponentName(this, ToolerCounterWidgetProvider::class.java)
                                    "clock" -> ComponentName(this, ToolerClockWidgetProvider::class.java)
                                    "steps", "step", "3x2" -> ComponentName(this, ToolerStepWidgetProvider::class.java)
                                    "tasks", "task", "notes" -> ComponentName(this, ToolerTasksWidgetProvider::class.java)
                                    "weather" -> ComponentName(this, ToolerWeatherWidgetProvider::class.java)
                                    "power", "battery" -> ComponentName(this, ToolerPowerWidgetProvider::class.java)
                                    else -> ComponentName(this, ToolerQuickBarWidgetProvider::class.java)
                                }
                                val pinned = appWidgetManager.requestPinAppWidget(provider, null, null)
                                result.success(pinned)
                            } else {
                                result.success(false)
                            }
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                "refreshStepWidget" -> {
                    ToolerStepWidgetProvider.updateAllWidgets(applicationContext)
                    ToolerClockWidgetProvider.updateAllWidgets(applicationContext)
                    result.success(true)
                }
                "refreshClockWidget" -> {
                    ToolerClockWidgetProvider.updateAllWidgets(applicationContext)
                    result.success(true)
                }
                "refreshWeatherWidget" -> {
                    ToolerWeatherWidgetProvider.updateAllWidgets(applicationContext)
                    result.success(true)
                }
                "refreshTasksWidget" -> {
                    ToolerTasksWidgetProvider.updateAllWidgets(applicationContext)
                    result.success(true)
                }
                "refreshCounterWidget" -> {
                    ToolerCounterWidgetProvider.updateAllWidgets(applicationContext)
                    result.success(true)
                }
                "refreshPowerWidget" -> {
                    ToolerPowerWidgetProvider.updateAllWidgets(applicationContext)
                    result.success(true)
                }
                "getSystemWidgetColors" -> {
                    val pal = ToolerWidgetRenderer.getSystemPalette(this)
                    result.success(
                        mapOf(
                            "cardBg" to pal.cardBg,
                            "bubbleBg" to pal.bubbleBg,
                            "primary" to pal.primary,
                            "ink" to pal.ink,
                            "border" to pal.border,
                            "isDark" to pal.isDark
                        )
                    )
                }
                "getMaterialYouTheme" -> {
                    val isDark = call.argument<Boolean>("isDark") ?: false
                    result.success(ToolerWidgetRenderer.getMaterialYouAppPalette(this, isDark))
                }
                "closePopup" -> {
                    result.success(true)
                    finish()
                    @Suppress("DEPRECATION")
                    overridePendingTransition(0, android.R.anim.fade_out)
                }
                "openMainApp" -> {
                    val launch = Intent(this, MainActivity::class.java).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    }
                    startActivity(launch)
                    result.success(true)
                    finish()
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tooler.tooler/step_counter").setMethodCallHandler { call, result ->
            val sm = getSystemService(Context.SENSOR_SERVICE) as? android.hardware.SensorManager
            when (call.method) {
                "getHardwareStepStatus" -> {
                    try {
                        val hasCounter = sm?.getDefaultSensor(android.hardware.Sensor.TYPE_STEP_COUNTER) != null
                        val hasDetector = sm?.getDefaultSensor(android.hardware.Sensor.TYPE_STEP_DETECTOR) != null
                        val hasAccel = sm?.getDefaultSensor(android.hardware.Sensor.TYPE_ACCELEROMETER) != null
                        val hasGyro = sm?.getDefaultSensor(android.hardware.Sensor.TYPE_GYROSCOPE) != null
                        val hasPerm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            checkSelfPermission(android.Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED
                        } else true
                        result.success(
                            mapOf(
                                "hasStepSensor" to (hasCounter || hasDetector || hasAccel),
                                "hasStepCounter" to hasCounter,
                                "hasStepDetector" to hasDetector,
                                "hasGyroscope" to hasGyro,
                                "hasPermission" to hasPerm,
                                "isServiceRunning" to ToolerStepService.isServiceRunning,
                                "sensorMode" to ToolerStepService.activeSensorMode,
                                "hasNavicFix" to false,
                                "satellites" to 0
                            )
                        )
                    } catch (t: Throwable) {
                        result.success(
                            mapOf(
                                "hasStepSensor" to true,
                                "hasStepCounter" to true,
                                "hasStepDetector" to false,
                                "hasPermission" to true,
                                "isServiceRunning" to false,
                                "hasNavicFix" to false,
                                "satellites" to 0
                            )
                        )
                    }
                }
                "requestStepPermissions" -> {
                    try {
                        val permsToRequest = mutableListOf<String>()
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            if (checkSelfPermission(android.Manifest.permission.ACTIVITY_RECOGNITION) != PackageManager.PERMISSION_GRANTED) {
                                permsToRequest.add(android.Manifest.permission.ACTIVITY_RECOGNITION)
                            }
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            if (checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                permsToRequest.add(android.Manifest.permission.POST_NOTIFICATIONS)
                            }
                        }
                        if (permsToRequest.isNotEmpty()) {
                            pendingStepPermResult?.success(false)
                            pendingStepPermResult = result
                            requestPermissions(permsToRequest.toTypedArray(), 9030)
                        } else {
                            ToolerStepService.startBackgroundTrackingSafely(this, uiActive = true)
                            ToolerStepService.syncHardwareSnapshotOnce(this) {
                                ToolerStepService.pushLiveTelemetry(force = true)
                            }
                            result.success(true)
                        }
                    } catch (t: Throwable) {
                        result.success(false)
                    }
                }
                "startTracking" -> {
                    try {
                        val started = ToolerStepService.startBackgroundTrackingSafely(this, uiActive = true)
                        if (ToolerStepService.hasActivityPermission(this)) {
                            ToolerStepService.syncHardwareSnapshotOnce(this) {
                                ToolerStepService.pushLiveTelemetry(force = true)
                            }
                        }
                        result.success(started)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "stopTracking" -> {
                    try {
                        val intent = Intent(this, ToolerStepService::class.java).apply {
                            action = ToolerStepService.ACTION_STOP_TRACKING
                        }
                        startService(intent)
                        result.success(true)
                    } catch (t: Throwable) {
                        result.error("SERVICE_ERROR", t.message, null)
                    }
                }
                "getLiveStepData" -> {
                    try {
                        ToolerStepService.loadPersistedIntoMemory(this)
                        ToolerStepService.checkDayRolloverStatic(this)
                        val prefs = getSharedPreferences(ToolerStepService.PREFS_NAME, Context.MODE_PRIVATE)
                        val persistedSteps = ToolerStepService.readPrefInt(
                            prefs,
                            ToolerStepService.KEY_TODAY_STEPS,
                            ToolerStepService.liveTodaySteps
                        )
                        val steps = maxOf(ToolerStepService.liveTodaySteps, persistedSteps)
                        val persistedSecs = ToolerStepService.readPrefInt(
                            prefs,
                            ToolerStepService.KEY_ACTIVE_SECONDS,
                            ToolerStepService.liveActiveSeconds
                        )
                        val secs = maxOf(ToolerStepService.liveActiveSeconds, persistedSecs)
                        val distKm = ToolerStepService.formatDistanceKm(steps)
                        if (ToolerStepService.hasActivityPermission(this)) {
                            ToolerStepService.syncHardwareSnapshotOnce(this) {
                                ToolerStepService.pushLiveTelemetry(force = true)
                            }
                        }

                        result.success(
                            mapOf(
                                "todaySteps" to steps,
                                "activeSeconds" to secs,
                                "distanceKm" to distKm,
                                "avgSpeedKmh" to ToolerStepService.liveSpeedKmh,
                                "isHardwareSynced" to (ToolerStepService.isHardwareSynced || ToolerStepService.hasActivityPermission(this)),
                                "isBackgroundTracking" to ToolerStepService.isServiceRunning,
                                "isWalking" to ToolerStepService.isWalkingNow,
                                "isVehicle" to ToolerStepService.isVehicleMode,
                                "isShakeFiltered" to ToolerStepService.isShakeFilteredNow,
                                "hasGyroscope" to ToolerStepService.hasGyroscopeSensor,
                                "sensorMode" to ToolerStepService.activeSensorMode,
                                "bufferedSteps" to ToolerStepService.bufferedStepsPreview,
                                "cadenceSpm" to ToolerStepService.liveCadenceSpm,
                                "activity" to ToolerStepService.currentActivity,
                                "hasNavicFix" to false,
                                "satellites" to 0,
                                "latitude" to ToolerStepService.lastLatitude,
                                "longitude" to ToolerStepService.lastLongitude
                            )
                        )
                    } catch (t: Throwable) {
                        result.success(
                            mapOf(
                                "todaySteps" to 0,
                                "activeSeconds" to 0,
                                "distanceKm" to 0.0,
                                "avgSpeedKmh" to 0.0,
                                "isHardwareSynced" to false,
                                "isWalking" to false,
                                "isVehicle" to false,
                                "activity" to "Stationary",
                                "hasNavicFix" to false,
                                "satellites" to 0,
                                "latitude" to 0.0,
                                "longitude" to 0.0
                            )
                        )
                    }
                }
                "clearAllFakeData" -> {
                    try {
                        ToolerStepService.resetPersistedAndMemory(this)
                        val intent = Intent(this, ToolerStepService::class.java).apply {
                            action = ToolerStepService.ACTION_RESET_DATA
                        }
                        startService(intent)
                        result.success(true)
                    } catch (t: Throwable) {
                        result.error("RESET_ERROR", t.message, null)
                    }
                }
                "getCurrentLocation" -> {
                    try {
                        val hasFine = checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
                        val hasCoarse = checkSelfPermission(android.Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
                        if (!hasFine && !hasCoarse) {
                            result.success(null)
                        } else {
                            val lm = getSystemService(Context.LOCATION_SERVICE) as? android.location.LocationManager
                            var bestLoc: android.location.Location? = null
                            val providers = listOf(
                                android.location.LocationManager.GPS_PROVIDER,
                                android.location.LocationManager.NETWORK_PROVIDER,
                                android.location.LocationManager.PASSIVE_PROVIDER
                            )
                            for (provider in providers) {
                                try {
                                    if (lm?.isProviderEnabled(provider) == true) {
                                        val loc = lm.getLastKnownLocation(provider)
                                        if (loc != null) {
                                            if (bestLoc == null || loc.time > bestLoc.time || loc.accuracy < bestLoc.accuracy) {
                                                bestLoc = loc
                                            }
                                        }
                                    }
                                } catch (_: Throwable) {}
                            }

                            // Trigger single fresh fix in background
                            try {
                                val singleListener = object : android.location.LocationListener {
                                    override fun onLocationChanged(loc: android.location.Location) {
                                        try {
                                            ToolerStepService.lastLatitude = loc.latitude
                                            ToolerStepService.lastLongitude = loc.longitude
                                            ToolerStepService.pushLiveTelemetry(force = true)
                                            lm?.removeUpdates(this)
                                        } catch (_: Throwable) {}
                                    }
                                    override fun onProviderEnabled(provider: String) {}
                                    override fun onProviderDisabled(provider: String) {}
                                    @Deprecated("Deprecated in Java")
                                    override fun onStatusChanged(provider: String?, status: Int, extras: android.os.Bundle?) {}
                                }
                                if (lm?.isProviderEnabled(android.location.LocationManager.GPS_PROVIDER) == true) {
                                    lm.requestLocationUpdates(android.location.LocationManager.GPS_PROVIDER, 0L, 0f, singleListener, android.os.Looper.getMainLooper())
                                } else if (lm?.isProviderEnabled(android.location.LocationManager.NETWORK_PROVIDER) == true) {
                                    lm.requestLocationUpdates(android.location.LocationManager.NETWORK_PROVIDER, 0L, 0f, singleListener, android.os.Looper.getMainLooper())
                                }
                            } catch (_: Throwable) {}

                            if (bestLoc == null && (ToolerStepService.lastLatitude != 0.0 || ToolerStepService.lastLongitude != 0.0)) {
                                bestLoc = android.location.Location("step_service").apply {
                                    latitude = ToolerStepService.lastLatitude
                                    longitude = ToolerStepService.lastLongitude
                                    accuracy = 25f
                                    time = System.currentTimeMillis()
                                }
                            }

                            if (bestLoc != null) {
                                ToolerStepService.lastLatitude = bestLoc.latitude
                                ToolerStepService.lastLongitude = bestLoc.longitude

                                var resolvedCity = ""
                                var resolvedCountry = ""
                                try {
                                    if (android.location.Geocoder.isPresent()) {
                                        val geocoder = android.location.Geocoder(this@MainActivity, java.util.Locale.ENGLISH)
                                        @Suppress("DEPRECATION")
                                        val list = geocoder.getFromLocation(bestLoc.latitude, bestLoc.longitude, 1)
                                        if (!list.isNullOrEmpty()) {
                                            val a = list[0]
                                            resolvedCity = a.locality ?: a.subAdminArea ?: a.subLocality ?: a.adminArea ?: ""
                                            resolvedCountry = a.countryCode ?: ""
                                        }
                                    }
                                } catch (_: Throwable) {}

                                result.success(
                                    mapOf(
                                        "latitude" to bestLoc.latitude,
                                        "longitude" to bestLoc.longitude,
                                        "accuracy" to bestLoc.accuracy.toDouble(),
                                        "speed" to (bestLoc.speed * 3.6).toDouble(),
                                        "time" to bestLoc.time,
                                        "city" to resolvedCity,
                                        "country" to resolvedCountry
                                    )
                                )
                            } else {
                                result.success(null)
                            }
                        }
                    } catch (_: Throwable) {
                        result.success(null)
                    }
                }
                "requestLocationPermission" -> {
                    try {
                        val perms = mutableListOf<String>()
                        if (checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                            perms.add(android.Manifest.permission.ACCESS_FINE_LOCATION)
                        }
                        if (checkSelfPermission(android.Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                            perms.add(android.Manifest.permission.ACCESS_COARSE_LOCATION)
                        }
                        if (perms.isNotEmpty()) {
                            requestPermissions(perms.toTypedArray(), 9035)
                            result.success(false)
                        } else {
                            result.success(true)
                        }
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "startLiveTrailTracking" -> {
                    try {
                        val hasFine = checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
                        val hasCoarse = checkSelfPermission(android.Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
                        if (!hasFine && !hasCoarse) {
                            result.success(false)
                        } else {
                            val lm = getSystemService(Context.LOCATION_SERVICE) as? android.location.LocationManager
                            if (lm == null) {
                                result.success(false)
                            } else {
                                liveTrailLocationListener?.let { lm.removeUpdates(it) }
                                liveTrailLocationListener = object : android.location.LocationListener {
                                    override fun onLocationChanged(loc: android.location.Location) {
                                        try {
                                            if (loc.accuracy > 25.0f) return
                                            val lat = loc.latitude
                                            val lon = loc.longitude
                                            val now = System.currentTimeMillis()

                                            ToolerStepService.lastLatitude = lat
                                            ToolerStepService.lastLongitude = lon
                                            val speedKmh = if (loc.hasSpeed() && loc.speed >= 0f) (loc.speed * 3.6).toDouble() else 0.0
                                            val clampedSpeed = String.format(java.util.Locale.US, "%.1f", speedKmh.coerceIn(0.0, 150.0)).toDoubleOrNull() ?: 0.0
                                            ToolerStepService.liveSpeedKmh = clampedSpeed
                                            val isDrive = clampedSpeed > 18.0
                                            ToolerStepService.isVehicleMode = isDrive
                                            ToolerStepService.pushLiveTelemetry(force = true)

                                            val distMeters = calculateTrailDistance(lastTrailRecordLat, lastTrailRecordLon, lat, lon)
                                            val currentSteps = ToolerStepService.liveTodaySteps
                                            val stepDelta = if (lastTrailRecordSteps >= 0) (currentSteps - lastTrailRecordSteps) else 0

                                            // Anti-Jitter Movement Gate:
                                            // 1. Initial fix
                                            val isInitialFix = lastTrailRecordTime == 0L || lastTrailRecordLat == 0.0
                                            // 2. Drive mode (> 18 km/h and > 30m distance)
                                            val isDriveMove = isDrive && distMeters >= 30.0
                                            // 3. Walk / Run: user must take steps and move beyond GPS noise threshold
                                            val isWalkMove = !isDrive && (stepDelta >= 4 || ToolerStepService.isWalkingNow) && distMeters >= 12.0 && distMeters >= (loc.accuracy * 0.65f)

                                            if (isInitialFix || isDriveMove || isWalkMove) {
                                                lastTrailRecordLat = lat
                                                lastTrailRecordLon = lon
                                                lastTrailRecordTime = now
                                                lastTrailRecordSteps = currentSteps
                                                val activityStr = if (isDrive) "Drive" else (if (clampedSpeed > 6.0) "Run" else "Walk")
                                                appendTrailWaypoint(lat, lon, clampedSpeed, isDrive, activityStr)
                                            }
                                        } catch (_: Throwable) {}
                                    }
                                    override fun onProviderEnabled(provider: String) {}
                                    override fun onProviderDisabled(provider: String) {}
                                    @Deprecated("Deprecated in Java")
                                    override fun onStatusChanged(provider: String?, status: Int, extras: android.os.Bundle?) {}
                                }

                                if (lm.isProviderEnabled(android.location.LocationManager.GPS_PROVIDER)) {
                                    lm.requestLocationUpdates(android.location.LocationManager.GPS_PROVIDER, 3000L, 3.0f, liveTrailLocationListener!!, android.os.Looper.getMainLooper())
                                }
                                if (lm.isProviderEnabled(android.location.LocationManager.NETWORK_PROVIDER)) {
                                    lm.requestLocationUpdates(android.location.LocationManager.NETWORK_PROVIDER, 5000L, 5.0f, liveTrailLocationListener!!, android.os.Looper.getMainLooper())
                                }
                                result.success(true)
                            }
                        }
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "stopLiveTrailTracking" -> {
                    try {
                        val lm = getSystemService(Context.LOCATION_SERVICE) as? android.location.LocationManager
                        liveTrailLocationListener?.let { lm?.removeUpdates(it) }
                        liveTrailLocationListener = null
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Live Step Telemetry EventChannel
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tooler.tooler/step_counter_events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    ToolerStepService.eventSink = events
                    ToolerStepService.loadPersistedIntoMemory(this@MainActivity)
                    ToolerStepService.checkDayRolloverStatic(this@MainActivity)
                    ToolerStepService.pushLiveTelemetry(force = true)
                    if (ToolerStepService.hasActivityPermission(this@MainActivity) ||
                        !ToolerStepService.hasHardwareStepSensors(this@MainActivity)
                    ) {
                        ToolerStepService.startBackgroundTrackingSafely(this@MainActivity, uiActive = true)
                        if (ToolerStepService.hasActivityPermission(this@MainActivity)) {
                            ToolerStepService.syncHardwareSnapshotOnce(this@MainActivity) {
                                ToolerStepService.pushLiveTelemetry(force = true)
                            }
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    ToolerStepService.eventSink = null
                    ToolerStepService.updateUiForegroundModeSafely(this@MainActivity, false)
                }
            }
        )

        // Network Speed & Radio Telemetry Channel
        val netHelper = ToolerNetworkHelper(this)
        networkHelper = netHelper
        netHelper.registerDisplayInfoListener()

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, NETWORK_STATUS_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    netHelper.registerOnlineStatusListener { online ->
                        try {
                            events?.success(online)
                        } catch (_: Exception) {}
                    }
                }

                override fun onCancel(arguments: Any?) {
                    netHelper.unregisterOnlineStatusListener()
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NETWORK_SPEED_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isDeviceOnline" -> {
                    result.success(netHelper.isDeviceOnline())
                }
                "getNetworkTelemetry" -> {
                    result.success(netHelper.getNetworkTelemetryData())
                }
                "launchRadioInfoMenu" -> {
                    result.success(netHelper.launchRadioInfoMenu())
                }
                "refreshNetwork" -> {
                    result.success(netHelper.refreshNetworkConnection())
                }
                "setPreferredNetworkMode" -> {
                    val mode = call.argument<String>("mode") ?: "AUTO"
                    result.success(netHelper.setPreferredNetworkMode(mode))
                }
                "requestCellularPermissions" -> {
                    val needFineLoc = checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED
                    val needPhone = checkSelfPermission(android.Manifest.permission.READ_PHONE_STATE) != PackageManager.PERMISSION_GRANTED
                    val toReq = mutableListOf<String>()
                    if (needFineLoc) toReq.add(android.Manifest.permission.ACCESS_FINE_LOCATION)
                    if (needPhone) toReq.add(android.Manifest.permission.READ_PHONE_STATE)
                    if (toReq.isEmpty()) {
                        result.success(true)
                    } else {
                        pendingCellPermResult?.success(false)
                        pendingCellPermResult = result
                        requestPermissions(toReq.toTypedArray(), 9045)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // In-App GitHub APK Self-Updater Channel
        val updater = ToolerAppUpdater(applicationContext, this)
        appUpdater = updater

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, APP_UPDATER_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    updater.progressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    updater.progressSink = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_UPDATER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getCurrentVersionInfo" -> {
                    result.success(updater.getCurrentVersionInfo())
                }
                "checkForUpdate" -> {
                    updater.checkForUpdate { meta ->
                        result.success(meta)
                    }
                }
                "canInstallUnknownPackages" -> {
                    result.success(updater.canInstallUnknownPackages())
                }
                "isOnUnmeteredWifi" -> {
                    result.success(updater.isOnUnmeteredWifi())
                }
                "openInstallPermissionSettings" -> {
                    result.success(updater.openInstallPermissionSettings())
                }
                "startUpdate" -> {
                    updater.startUpdateFromGithub()
                    result.success(true)
                }
                "cancelUpdate" -> {
                    result.success(updater.cancelUpdate())
                }
                "launchPendingInstall" -> {
                    result.success(updater.launchPendingInstall())
                }
                "saveApkToFiles" -> {
                    updater.saveCurrentApkToFiles { res ->
                        result.success(res)
                    }
                }
                "syncAndInstallFromFiles" -> {
                    result.success(updater.syncAndInstallFromFiles())
                }
                else -> result.notImplemented()
            }
        }

        // Native NFC Hardware Reader/Writer Engine
        val nfc = ToolerNfcEngine(this)
        nfcEngine = nfc

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, NFC_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    nfc.eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    nfc.eventSink = null
                    nfc.stopSession()
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NFC_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getNfcStatus" -> result.success(nfc.getNfcStatus())
                "openNfcSettings" -> result.success(nfc.openNfcSettings())
                "consumePendingNfcLaunch" -> {
                    val uri = pendingNfcLaunchUri
                    pendingNfcLaunchUri = null
                    result.success(uri)
                }
                "estimateNdefBytes" -> {
                    @Suppress("UNCHECKED_CAST")
                    val records = call.argument<List<Map<String, Any?>>>("records") ?: emptyList()
                    result.success(nfc.estimatePayloadBytes(records))
                }
                "startSession" -> {
                    val mode = call.argument<String>("mode") ?: "read"
                    @Suppress("UNCHECKED_CAST")
                    val records = call.argument<List<Map<String, Any?>>>("records") ?: emptyList()
                    val password = call.argument<String>("password") ?: ""
                    val oldPassword = call.argument<String>("oldPassword") ?: ""
                    val commandHex = call.argument<String>("commandHex") ?: ""
                    val dumpHex = call.argument<String>("dumpHex") ?: ""
                    result.success(nfc.startSession(mode, records, password, oldPassword, commandHex, dumpHex))
                }
                "stopSession" -> result.success(nfc.stopSession())
                else -> result.notImplemented()
            }
        }

        // Native Hardware Device Diagnostic Engine (Audio, Camera2, Torch, Biometrics, Sensors, Fold)
        val devTest = ToolerDeviceTestEngine(this, flutterEngine.renderer)
        deviceTestEngine = devTest

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_TEST_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    devTest.eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    devTest.eventSink = null
                    devTest.stopLiveSensorStream()
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_TEST_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getHardwareCapabilities" -> result.success(devTest.getHardwareCapabilities())
                "playSpeakerTone" -> {
                    val target = call.argument<String>("target") ?: "main"
                    result.success(devTest.playSpeakerTone(target))
                }
                "stopSpeakerTone" -> {
                    devTest.stopSpeakerTone()
                    result.success(true)
                }
                "setFlashMode" -> {
                    val mode = call.argument<String>("mode") ?: "off"
                    result.success(devTest.setFlashMode(mode))
                }
                "openCameraPreview" -> {
                    val facing = call.argument<String>("facing") ?: "back"
                    devTest.openCameraPreview(facing) { info ->
                        result.success(info)
                    }
                }
                "closeCameraPreview" -> {
                    devTest.closeCameraPreview()
                    result.success(true)
                }
                "testBiometric" -> {
                    val kind = call.argument<String>("kind") ?: "fingerprint"
                    devTest.testBiometric(kind) { res ->
                        result.success(res)
                    }
                }
                "testVibration" -> {
                    val pattern = call.argument<String>("pattern") ?: "tick"
                    result.success(devTest.testVibration(pattern))
                }
                "runFullSensorAudit" -> {
                    devTest.runFullSensorAudit { items ->
                        result.success(items)
                    }
                }
                "startLiveSensorStream" -> {
                    val kind = call.argument<String>("kind") ?: "gyro"
                    result.success(devTest.startLiveSensorStream(kind))
                }
                "stopLiveSensorStream" -> {
                    devTest.stopLiveSensorStream()
                    result.success(true)
                }
                "stopAll" -> {
                    devTest.stopAll()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Native SOS Emergency Siren, Morse Torch, Region Resolver & TXT Exporter
        val sos = ToolerSosEngine(this)
        sosEngine = sos
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SOS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startSiren" -> {
                    val flashSos = call.argument<Boolean>("flashSos") ?: false
                    result.success(sos.startSiren(flashSos))
                }
                "stopAllSosOutputs" -> {
                    result.success(sos.stopAllSosOutputs())
                }
                "startFlashPattern" -> {
                    val pattern = call.argument<String>("pattern") ?: "continuous"
                    result.success(sos.startFlashPattern(pattern))
                }
                "stopFlashPattern" -> {
                    result.success(sos.stopFlashPattern())
                }
                "resolveCountryAndLocation" -> {
                    thread(name = "ToolerSosGeo", isDaemon = true) {
                        val info = sos.resolveCountryAndLocation()
                        runOnUiThread { result.success(info) }
                    }
                }
                "saveLocationReportTxt" -> {
                    val fileName = call.argument<String>("fileName") ?: "SOS_Location.txt"
                    val content = call.argument<String>("content") ?: ""
                    thread(name = "ToolerSosTxtSave", isDaemon = true) {
                        val saved = sos.saveLocationReportTxt(fileName, content)
                        runOnUiThread { result.success(saved) }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Native Camera2 + ZXing QR Scanner, Gallery Decoder & High-Res PNG Export
        val qr = ToolerQrEngine(this, flutterEngine.renderer)
        qrEngine = qr

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, QR_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    qr.eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    qr.eventSink = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, QR_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startScanner" -> {
                    val facing = call.argument<String>("facing") ?: "back"
                    val torch = call.argument<Boolean>("torch") ?: false
                    qr.startScanner(facing, torch) { info ->
                        result.success(info)
                    }
                }
                "stopScanner" -> {
                    qr.stopScanner()
                    result.success(true)
                }
                "setScannerPaused" -> {
                    val paused = call.argument<Boolean>("paused") ?: false
                    qr.setScannerPaused(paused)
                    result.success(true)
                }
                "resetDedupeCooldown" -> {
                    qr.resetDedupeCooldown()
                    result.success(true)
                }
                "setTorch" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    result.success(qr.setTorch(enabled))
                }
                "setZoom" -> {
                    val zoom = (call.argument<Number>("zoom")?.toFloat() ?: 1.0f)
                    result.success(qr.setZoom(zoom).toDouble())
                }
                "focusAtPoint" -> {
                    val x = call.argument<Number>("x")?.toFloat() ?: 0.5f
                    val y = call.argument<Number>("y")?.toFloat() ?: 0.5f
                    result.success(qr.focusAtPoint(x, y))
                }
                "captureSingleFrame" -> {
                    qr.captureSingleFrame { info ->
                        result.success(info)
                    }
                }
                "getDisplayRotation" -> {
                    result.success(qr.getDisplayRotationDegrees())
                }
                "scanGalleryImage" -> {
                    qr.launchGalleryScanPicker { info ->
                        result.success(info)
                    }
                }
                "pickLogoImage" -> {
                    qr.launchLogoPicker { info ->
                        result.success(info)
                    }
                }
                "shareQrPng" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val fileName = call.argument<String>("fileName") ?: "Tooler_QR.png"
                    if (bytes == null) {
                        result.success(mapOf("ok" to false, "error" to "Empty PNG bytes"))
                    } else {
                        result.success(qr.shareQrPng(bytes, fileName))
                    }
                }
                "saveQrToAppStorage" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val fileName = call.argument<String>("fileName") ?: "Tooler_QR.png"
                    if (bytes == null) {
                        result.success(mapOf("ok" to false, "error" to "Empty PNG bytes"))
                    } else {
                        result.success(qr.saveQrToAppStorage(bytes, fileName))
                    }
                }
                "saveQrToGallery" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val fileName = call.argument<String>("fileName") ?: "Tooler_QR.png"
                    if (bytes == null) {
                        result.success(mapOf("ok" to false, "error" to "Empty PNG bytes"))
                    } else {
                        thread(name = "ToolerQrGallerySave", isDaemon = true) {
                            val saved = qr.saveQrToGallery(bytes, fileName)
                            runOnUiThread { result.success(saved) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Built-in UI-Matched Hardware Mouse Pointer Channel (Arrow / Hand / Block / Type)
        val ptrManager = ToolerMousePointerManager(applicationContext).also {
            it.attach(this, flutterEngine)
        }
        mousePointerManager = ptrManager

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, POINTER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "updateThemePalette" -> {
                    val args = call.arguments as? Map<*, *>
                    ptrManager.updateThemePalette(args)
                    result.success(true)
                }
                "setCursor" -> {
                    val kind = call.argument<String>("kind")
                    ptrManager.applyCursor(kind)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Native ConsumerIrManager Hardware Sync & Multi-Protocol IR + Wi-Fi + Bluetooth Engine
        val ir = ToolerIrEngine(applicationContext)
        irEngine = ir
        val wireless = ToolerWirelessRemoteEngine(applicationContext)
        wirelessRemoteEngine = wireless

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, IR_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    ir.eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    ir.eventSink = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, IR_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "syncIrHardware" -> result.success(ir.syncIrHardware())
                "scanOtgDevices" -> result.success(ir.scanOtgDevices())
                "selectOtgDevice" -> {
                    val devName = call.argument<String>("deviceName")
                    result.success(ir.selectOtgDevice(devName))
                }
                "requestOtgPermission" -> {
                    val devName = call.argument<String>("deviceName") ?: ""
                    ir.requestOtgPermission(devName) { res ->
                        result.success(res)
                    }
                }
                "runHardwareSelfTest" -> {
                    ir.runHardwareSelfTest { res ->
                        result.success(res)
                    }
                }
                "transmitSignal" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                    ir.transmitSignal(args) { res ->
                        result.success(res)
                    }
                }
                "getWifiStatus" -> result.success(wireless.getWifiStatus())
                "openWifiSettings" -> result.success(wireless.openWifiSettings())
                "discoverWifiDevices" -> {
                    wireless.discoverWifiDevices { list ->
                        result.success(list)
                    }
                }
                "sendWifiCommand" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                    wireless.sendWifiCommand(args) { res ->
                        result.success(res)
                    }
                }
                "getBluetoothStatus" -> result.success(wireless.getBluetoothStatus())
                "openBluetoothSettings" -> result.success(wireless.openBluetoothSettings())
                "requestBluetoothPermissions" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        if (wireless.hasBtConnectPermission() && wireless.hasBtScanPermission()) {
                            result.success(true)
                        } else {
                            pendingBtPermResult?.success(false)
                            pendingBtPermResult = result
                            androidx.core.app.ActivityCompat.requestPermissions(
                                this@MainActivity,
                                arrayOf(
                                    android.Manifest.permission.BLUETOOTH_CONNECT,
                                    android.Manifest.permission.BLUETOOTH_SCAN
                                ),
                                9079
                            )
                        }
                    } else {
                        result.success(true)
                    }
                }
                "scanBluetoothDevices" -> {
                    wireless.scanBluetoothDevices { list ->
                        result.success(list)
                    }
                }
                "connectBluetoothDevice" -> {
                    val address = call.argument<String>("address") ?: ""
                    val mode = call.argument<String>("mode") ?: "hid"
                    wireless.connectBluetoothDevice(address, mode) { res ->
                        result.success(res)
                    }
                }
                "disconnectBluetoothDevice" -> result.success(wireless.disconnectBluetoothDevice())
                "sendBluetoothCommand" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                    wireless.sendBluetoothCommand(args) { res ->
                        result.success(res)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Native Encrypted Secure Folder Vault Engine (AES-256-GCM + Android Keystore + BiometricPrompt)
        val vault = ToolerSecureVaultEngine(this, flutterEngine.renderer)
        secureVaultEngine = vault

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, SECURE_VAULT_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    vault.eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    vault.eventSink = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURE_VAULT_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setScreenOpen" -> {
                    val open = call.argument<Boolean>("open") ?: false
                    vault.setScreenOpen(open)
                    result.success(true)
                }
                "setWindowSecure" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    vault.setWindowSecure(enabled)
                    result.success(true)
                }
                "getStatus" -> result.success(vault.getStatus())
                "setupVault" -> {
                    val pin = call.argument<String>("pin") ?: ""
                    val pinLength = call.argument<Int>("pinLength") ?: 4
                    val scrambleEnabled = call.argument<Boolean>("scrambleEnabled") ?: true
                    val scrambleEveryTap = call.argument<Boolean>("scrambleEveryTap") ?: false
                    val biometricEnabled = call.argument<Boolean>("biometricEnabled") ?: false
                    val autoPromptBiometric = call.argument<Boolean>("autoPromptBiometric") ?: true
                    thread(isDaemon = true) {
                        val res = vault.setupVault(
                            pin = pin,
                            pinLength = pinLength,
                            scrambleEnabled = scrambleEnabled,
                            scrambleEveryTap = scrambleEveryTap,
                            biometricEnabled = biometricEnabled,
                            autoPromptBiometric = autoPromptBiometric
                        )
                        runOnUiThread { result.success(res) }
                    }
                }
                "unlockWithPin" -> {
                    val pin = call.argument<String>("pin") ?: ""
                    thread(isDaemon = true) {
                        val res = vault.unlockWithPin(pin)
                        runOnUiThread { result.success(res) }
                    }
                }
                "authenticateBiometric" -> {
                    vault.authenticateWithBiometrics { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "lockNow" -> {
                    val reason = call.argument<String>("reason") ?: "manual"
                    vault.lockNow(reason)
                    result.success(true)
                }
                "changePin" -> {
                    val currentPin = call.argument<String>("currentPin") ?: ""
                    val newPin = call.argument<String>("newPin") ?: ""
                    val newPinLength = call.argument<Int>("newPinLength") ?: newPin.length
                    thread(isDaemon = true) {
                        val res = vault.changePin(currentPin, newPin, newPinLength)
                        runOnUiThread { result.success(res) }
                    }
                }
                "updateSettings" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                    thread(isDaemon = true) {
                        val res = vault.updateSettings(args)
                        runOnUiThread { result.success(res) }
                    }
                }
                "destroyVault" -> {
                    thread(isDaemon = true) {
                        val res = vault.destroyVault()
                        runOnUiThread { result.success(res) }
                    }
                }
                "listItems" -> {
                    thread(isDaemon = true) {
                        val res = vault.listItems()
                        runOnUiThread { result.success(res) }
                    }
                }
                "toggleStar" -> {
                    val id = call.argument<String>("itemId") ?: ""
                    result.success(vault.toggleStarItem(id))
                }
                "renameItem" -> {
                    val id = call.argument<String>("itemId") ?: ""
                    val newName = call.argument<String>("newName") ?: ""
                    result.success(vault.renameItem(id, newName))
                }
                "pickFiles" -> {
                    val cat = call.argument<String>("category") ?: "auto"
                    vault.launchFilePicker(cat) { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "importUris" -> {
                    @Suppress("UNCHECKED_CAST")
                    val uris = (call.argument<List<String>>("uris")) ?: emptyList()
                    val cat = call.argument<String>("category") ?: "auto"
                    val moveOrig = call.argument<Boolean>("moveOriginal") ?: false
                    vault.importPickedUris(uris, cat, moveOrig) { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "createEncryptedNote" -> {
                    val title = call.argument<String>("title") ?: ""
                    val body = call.argument<String>("body") ?: ""
                    val ext = call.argument<String>("extension") ?: "txt"
                    thread(isDaemon = true) {
                        val res = vault.createEncryptedNote(title, body, ext)
                        runOnUiThread { result.success(res) }
                    }
                }
                "getInstalledApps" -> {
                    vault.getInstalledApps { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "importInstalledApps" -> {
                    @Suppress("UNCHECKED_CAST")
                    val pkgs = (call.argument<List<String>>("packages")) ?: emptyList()
                    vault.importInstalledApps(pkgs) { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "launchVaultedApp" -> {
                    val pkg = call.argument<String>("packageName") ?: ""
                    result.success(vault.launchVaultedApp(pkg))
                }
                "promptUninstallPublicApp" -> {
                    val pkg = call.argument<String>("packageName") ?: ""
                    result.success(vault.promptUninstallPublicApp(pkg))
                }
                "installVaultedApk" -> {
                    val id = call.argument<String>("itemId") ?: ""
                    vault.installVaultedApk(id) { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "getThumbnailBytes" -> {
                    val id = call.argument<String>("itemId") ?: ""
                    vault.getThumbnailBytes(id) { bytes ->
                        runOnUiThread { result.success(bytes) }
                    }
                }
                "getDecryptedBytes" -> {
                    val id = call.argument<String>("itemId") ?: ""
                    val maxBytes = call.argument<Int>("maxBytes") ?: (48 * 1024 * 1024)
                    vault.getDecryptedBytes(id, maxBytes) { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "renderPdfPage" -> {
                    val id = call.argument<String>("itemId") ?: ""
                    val pageIdx = call.argument<Int>("pageIndex") ?: 0
                    val widthPx = call.argument<Int>("widthPx") ?: 1080
                    vault.renderPdfPage(id, pageIdx, widthPx) { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "openMediaPlayer" -> {
                    val id = call.argument<String>("itemId") ?: ""
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    vault.openMediaPlayer(id, isVideo) { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "toggleMediaPlayPause" -> result.success(vault.toggleMediaPlayPause())
                "seekMedia" -> {
                    val posMs = call.argument<Int>("positionMs") ?: 0
                    result.success(vault.seekMedia(posMs))
                }
                "setMediaSpeed" -> {
                    val speed = (call.argument<Double>("speed") ?: 1.0).toFloat()
                    result.success(vault.setMediaSpeed(speed))
                }
                "setMediaMuted" -> {
                    val muted = call.argument<Boolean>("muted") ?: false
                    result.success(vault.setMediaMuted(muted))
                }
                "stopMediaPlayback" -> {
                    vault.stopMediaPlayback()
                    result.success(true)
                }
                "restoreItems" -> {
                    @Suppress("UNCHECKED_CAST")
                    val ids = (call.argument<List<String>>("itemIds")) ?: emptyList()
                    val remove = call.argument<Boolean>("removeFromVault") ?: true
                    vault.restoreItems(ids, remove) { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "deleteItems" -> {
                    @Suppress("UNCHECKED_CAST")
                    val ids = (call.argument<List<String>>("itemIds")) ?: emptyList()
                    thread(isDaemon = true) {
                        val res = vault.deleteItems(ids)
                        runOnUiThread { result.success(res) }
                    }
                }
                "shareItem" -> {
                    val id = call.argument<String>("itemId") ?: ""
                    vault.shareItem(id) { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Shared Media, OCR, SAF File & Connectivity Signal Meter Channel
        val mediaEngine = ToolerMediaToolsEngine(this)
        mediaToolsEngine = mediaEngine
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_TOOLS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickImageBytes" -> mediaEngine.pickImageBytes(result)
                "captureImageBytes" -> mediaEngine.captureImageBytes(result)
                "pickBinaryFile" -> {
                    val mimes = call.argument<List<String>>("mimeTypes") ?: emptyList()
                    mediaEngine.pickBinaryFile(mimes, result)
                }
                "saveBinaryFile" -> {
                    val name = call.argument<String>("name") ?: "tooler_export.bin"
                    val mime = call.argument<String>("mimeType") ?: "application/octet-stream"
                    val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                    mediaEngine.saveBinaryFile(name, mime, bytes, result)
                }
                "recognizeText" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null || bytes.isEmpty()) {
                        result.success(mapOf("ok" to false, "error" to "Empty image payload"))
                    } else {
                        mediaEngine.recognizeTextFromBytes(bytes, result)
                    }
                }
                "getSignalTelemetry" -> {
                    powerTelemetryExecutor.execute {
                        val snap = mediaEngine.getSignalTelemetry()
                        runOnUiThread { result.success(snap) }
                    }
                }
                "startBleScan" -> result.success(mediaEngine.startBleScan())
                "stopBleScan" -> {
                    mediaEngine.stopBleScan()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Live Camera2 Color Picker Channel (SurfaceProducer + YUV 5x5 sampler)
        val colorCam = ToolerLiveColorCameraEngine(this, flutterEngine.renderer)
        colorCameraEngine = colorCam
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, COLOR_CAMERA_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    colorCam.eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    colorCam.eventSink = null
                }
            }
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, COLOR_CAMERA_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startCamera" -> {
                    val facing = call.argument<String>("facing") ?: "back"
                    val enableTorch = call.argument<Boolean>("enableTorch") == true
                    colorCam.start(facing, enableTorch) { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "flipCamera" -> {
                    colorCam.flip { res ->
                        runOnUiThread { result.success(res) }
                    }
                }
                "setSamplePoint" -> {
                    val nx = call.argument<Number>("x")?.toDouble() ?: 0.5
                    val ny = call.argument<Number>("y")?.toDouble() ?: 0.5
                    colorCam.setSamplePoint(nx, ny)
                    result.success(true)
                }
                "setFrozen" -> {
                    colorCam.setFrozen(call.argument<Boolean>("frozen") == true)
                    result.success(true)
                }
                "setTorch" -> {
                    result.success(colorCam.setTorch(call.argument<Boolean>("enabled") == true))
                }
                "stopCamera" -> {
                    colorCam.stop()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Interactive Floating PiP Basic Calculator Overlay Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FLOATING_CALC_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "canDrawOverlays" -> {
                    result.success(ToolerAlertEngine.canDrawOverlaysCompat(this))
                }
                "isRestrictedOverlayLikely" -> {
                    result.success(ToolerAlertEngine.isRestrictedOverlayLikely(this))
                }
                "openOverlayPermissionSettings" -> {
                    result.success(ToolerAlertEngine.openOverlayPermissionSettings(this))
                }
                "openAppInfoSettings" -> {
                    result.success(ToolerAlertEngine.openAppInfoSettings(this))
                }
                "openOverlayPermissionGuide" -> {
                    try {
                        startActivity(OverlayPermissionGuideActivity.createIntent(this))
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "startFloatingCalculator" -> {
                    if (!ToolerAlertEngine.canDrawOverlaysCompat(this)) {
                        result.success(false)
                    } else {
                        try {
                            val svcIntent = Intent(this, ToolerFloatingCalcService::class.java).apply {
                                action = ToolerFloatingCalcService.ACTION_START
                                putExtra(ToolerFloatingCalcService.EXTRA_EXPRESSION, call.argument<String>("expression") ?: "0")
                                putExtra(ToolerFloatingCalcService.EXTRA_LAST_EQUATION, call.argument<String>("lastEquation") ?: "")
                                putExtra(ToolerFloatingCalcService.EXTRA_PREVIEW_RESULT, call.argument<String>("previewResult") ?: "")
                                putExtra(ToolerFloatingCalcService.EXTRA_IS_SHOWING_ANSWER, call.argument<Boolean>("isShowingAnswer") == true)
                                putExtra(ToolerFloatingCalcService.EXTRA_IS_DARK, call.argument<Boolean>("isDark") != false)
                                call.argument<Number>("bgColor")?.toInt()?.let {
                                    putExtra(ToolerFloatingCalcService.EXTRA_BG, it)
                                }
                                call.argument<Number>("cardBgColor")?.toInt()?.let {
                                    putExtra(ToolerFloatingCalcService.EXTRA_CARD_BG, it)
                                }
                                call.argument<Number>("primaryColor")?.toInt()?.let {
                                    putExtra(ToolerFloatingCalcService.EXTRA_PRIMARY, it)
                                }
                                call.argument<Number>("textColor")?.toInt()?.let {
                                    putExtra(ToolerFloatingCalcService.EXTRA_TEXT, it)
                                }
                                call.argument<Number>("textSecondaryColor")?.toInt()?.let {
                                    putExtra(ToolerFloatingCalcService.EXTRA_TEXT_SECONDARY, it)
                                }
                                call.argument<Number>("borderColor")?.toInt()?.let {
                                    putExtra(ToolerFloatingCalcService.EXTRA_BORDER, it)
                                }
                                putExtra(ToolerFloatingCalcService.EXTRA_HAPTICS_ENABLED, call.argument<Boolean>("hapticsEnabled") != false)
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(svcIntent)
                            } else {
                                startService(svcIntent)
                            }
                            if (call.argument<Boolean>("moveToBack") == true) {
                                moveTaskToBack(true)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }
                "stopFloatingCalculator" -> {
                    try {
                        stopService(Intent(this, ToolerFloatingCalcService::class.java))
                    } catch (_: Exception) {}
                    result.success(true)
                }
                "isRunning" -> {
                    result.success(ToolerFloatingCalcService.isRunning)
                }
                "consumePendingState" -> {
                    result.success(ToolerFloatingCalcService.consumePendingState(this))
                }
                else -> result.notImplemented()
            }
        }

        // Location-synced Donate QR & Installed Banking/UPI App Discovery Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PAYMENTS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInstalledUpiApps" -> {
                    thread {
                        val apps = mutableListOf<Map<String, String>>()
                        try {
                            val pm = packageManager
                            val probe = Intent(Intent.ACTION_VIEW, Uri.parse("upi://pay?pa=tooler@upi&pn=Tooler"))
                            val resolved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                pm.queryIntentActivities(probe, PackageManager.ResolveInfoFlags.of(0))
                            } else {
                                @Suppress("DEPRECATION")
                                pm.queryIntentActivities(probe, 0)
                            }
                            val seen = HashSet<String>()
                            for (info in resolved) {
                                val pkg = info.activityInfo?.packageName ?: continue
                                if (pkg == packageName || !seen.add(pkg)) continue
                                val label = try {
                                    info.loadLabel(pm)?.toString()?.trim().orEmpty()
                                } catch (_: Exception) {
                                    pkg
                                }
                                if (label.isEmpty()) continue
                                val iconBase64 = try {
                                    val drawable = info.activityInfo.loadIcon(pm)
                                    val size = 96
                                    val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
                                    val canvas = Canvas(bmp)
                                    drawable.setBounds(0, 0, size, size)
                                    drawable.draw(canvas)
                                    val out = ByteArrayOutputStream()
                                    bmp.compress(Bitmap.CompressFormat.PNG, 90, out)
                                    bmp.recycle()
                                    Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
                                } catch (_: Exception) {
                                    ""
                                }
                                apps.add(
                                    mapOf(
                                        "name" to label,
                                        "packageName" to pkg,
                                        "iconBase64" to iconBase64
                                    )
                                )
                            }
                            apps.sortBy { it["name"]?.lowercase() ?: "" }
                        } catch (_: Exception) {}
                        runOnUiThread { result.success(apps) }
                    }
                }
                "launchUpiIntent" -> {
                    val uriStr = call.argument<String>("uri")
                    val pkg = call.argument<String>("packageName")
                    if (uriStr.isNullOrBlank()) {
                        result.success(false)
                    } else {
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uriStr)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                if (!pkg.isNullOrBlank()) {
                                    `package` = pkg
                                }
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }
                "openUrlInApp" -> {
                    val urlStr = call.argument<String>("url")
                    val pkg = call.argument<String>("packageName")
                    if (urlStr.isNullOrBlank()) {
                        result.success("failed")
                    } else {
                        val uri = Uri.parse(urlStr)
                        var openedMode = "failed"
                        if (!pkg.isNullOrBlank()) {
                            try {
                                val appIntent = Intent(Intent.ACTION_VIEW, uri).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    `package` = pkg
                                }
                                if (appIntent.resolveActivity(packageManager) != null) {
                                    startActivity(appIntent)
                                    openedMode = "app"
                                }
                            } catch (_: Exception) {}
                        }
                        if (openedMode == "failed") {
                            try {
                                val browserIntent = Intent(Intent.ACTION_VIEW, uri).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(browserIntent)
                                openedMode = "browser"
                            } catch (_: Exception) {}
                        }
                        result.success(openedMode)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun unregisterClockBatteryReceiver() {
        val receiver = clockBatteryReceiver ?: return
        clockBatteryReceiver = null
        try {
            unregisterReceiver(receiver)
        } catch (_: Exception) {}
    }

    /** Fast lightweight telemetry for analog clock Sweep vs Quartz movement. */
    private fun getClockBatteryStateData(): Map<String, Any> {
        val batteryStatus = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = batteryStatus?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = batteryStatus?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        var rawPct = if (level >= 0 && scale > 0) ((level.toFloat() / scale.toFloat()) * 100f).toInt() else -1
        if (rawPct < 0) {
            try {
                val bm = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
                val cap = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
                if (cap in 0..100) rawPct = cap
            } catch (_: Exception) {}
        }
        val pct = if (rawPct >= 0) Math.max(0, Math.min(100, rawPct)) else 100
        val status = batteryStatus?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val isCharging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL
        return hashMapOf(
            "percentage" to pct,
            "isPowerSaveMode" to ToolerPowerTelemetryEngine.isDevicePowerSaveMode(applicationContext),
            "isCharging" to isCharging
        )
    }

    private fun initNativeSoundPool(flutterEngine: FlutterEngine) {
        try {
            val audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()

            soundPool = SoundPool.Builder()
                .setMaxStreams(10)
                .setAudioAttributes(audioAttributes)
                .build()

            val alarmAudioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()

            alarmSoundPool = SoundPool.Builder()
                .setMaxStreams(2)
                .setAudioAttributes(alarmAudioAttributes)
                .build()

            val soundNames = listOf(
                "click",
                "key",
                "tap",
                "success",
                "alert",
                "alarm",
                "alarm_chime",
                "alarm_radar",
                "alarm_zen",
                "alarm_siren"
            )
            val soundsDir = File(cacheDir, "tooler_sounds")
            if (!soundsDir.exists()) {
                soundsDir.mkdirs()
            }
            val persistentDir = File(filesDir, "tooler_sounds")
            if (!persistentDir.exists()) {
                persistentDir.mkdirs()
            }

            val loader = FlutterInjector.instance().flutterLoader()
            backgroundMaintenanceExecutor.execute {
                val loadedPairs = ArrayList<Pair<String, File>>(soundNames.size)
                for (soundName in soundNames) {
                    try {
                        val cacheFile = File(soundsDir, "$soundName.wav")
                        if (!cacheFile.exists() || cacheFile.length() == 0L) {
                            val assetKey = loader.getLookupKeyForAsset("assets/sounds/$soundName.wav")
                            applicationContext.assets.open(assetKey).use { input ->
                                FileOutputStream(cacheFile).use { output ->
                                    input.copyTo(output)
                                }
                            }
                        }
                        val persistentFile = File(persistentDir, "$soundName.wav")
                        if (!persistentFile.exists() || persistentFile.length() == 0L) {
                            cacheFile.copyTo(persistentFile, overwrite = true)
                        }
                        if (cacheFile.exists() && cacheFile.length() > 0L) {
                            loadedPairs.add(soundName to cacheFile)
                        }
                    } catch (_: Exception) {
                    }
                }
                if (isDestroyed || isFinishing) return@execute
                for ((soundName, cacheFile) in loadedPairs) {
                    try {
                        val sp = soundPool ?: break
                        val soundId = sp.load(cacheFile.absolutePath, 1)
                        if (soundId != 0) {
                            synchronized(soundMap) {
                                soundMap[soundName] = soundId
                            }
                        }
                        if (soundName == "alarm") {
                            val asp = alarmSoundPool
                            if (asp != null) {
                                alarmSoundId = asp.load(cacheFile.absolutePath, 1)
                            }
                        }
                    } catch (_: Exception) {
                    }
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun playNativeSound(name: String, volume: Float = 1.0f) {
        if (!isSoundEnabled) return
        val soundId = synchronized(soundMap) { soundMap[name] }
        if (soundId != null && soundId != 0) {
            soundPool?.play(soundId, volume, volume, 1, 0, 1.0f)
        }
    }

    private fun playNativeAlarm(
        sound: Boolean = true,
        vibrate: Boolean = true,
        soundKey: String = "alarm",
        customPath: String? = null
    ) {
        stopNativeAlarm()

        // 1. HARDWARE VIBRATION (Continuous repeating alarm pulse)
        if (vibrate) {
            try {
                alarmVibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vm?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
                val pattern = longArrayOf(0, 600, 250, 600, 250, 800)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    alarmVibrator?.vibrate(VibrationEffect.createWaveform(pattern, 0))
                } else {
                    @Suppress("DEPRECATION")
                    alarmVibrator?.vibrate(pattern, 0)
                }
            } catch (_: Exception) {}
        }

        // 2. LOUD ALARM AUDIO (Dedicated USAGE_ALARM stream, unmuted by silent/vibrate mode)
        if (sound) {
            try {
                val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                val curVol = audioManager.getStreamVolume(AudioManager.STREAM_ALARM)
                if (curVol < (maxVol * 0.75).toInt()) {
                    try {
                        audioManager.setStreamVolume(AudioManager.STREAM_ALARM, (maxVol * 0.85).toInt(), 0)
                    } catch (_: Exception) {}
                }

                val audioAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()

                val soundNames = listOf(
                "click",
                "key",
                "tap",
                "success",
                "alert",
                "alarm",
                "alarm_chime",
                "alarm_radar",
                "alarm_zen",
                "alarm_siren"
            )
            val soundsDir = File(cacheDir, "tooler_sounds")
                val cleanKey = soundKey.replace(Regex("""[^\w-]"""), "").ifEmpty { "alarm" }
                val builtInWav = File(soundsDir, "$cleanKey.wav")
                val customFile = if (!customPath.isNullOrBlank()) File(customPath) else null

                val player = MediaPlayer()
                player.setAudioAttributes(audioAttributes)
                player.isLooping = true

                if (customFile != null && customFile.exists() && customFile.length() > 0) {
                    player.setDataSource(customFile.absolutePath)
                    player.prepare()
                    player.start()
                    alarmMediaPlayer = player
                } else if (soundKey != "system_alarm" && builtInWav.exists() && builtInWav.length() > 0) {
                    player.setDataSource(builtInWav.absolutePath)
                    player.prepare()
                    player.start()
                    alarmMediaPlayer = player
                } else {
                    var uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    if (uri == null) {
                        uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                    }
                    if (uri != null) {
                        player.setDataSource(applicationContext, uri)
                        player.prepare()
                        player.start()
                        alarmMediaPlayer = player
                    }
                }
            } catch (e: Exception) {
                // High-priority SoundPool fallback on USAGE_ALARM stream
                try {
                    val idToPlay = soundMap[soundKey]
                        ?: if (alarmSoundId != 0) alarmSoundId else (soundMap["alarm"] ?: soundMap["alert"] ?: 0)
                    if (idToPlay != 0) {
                        activeAlarmStreamId = alarmSoundPool?.play(idToPlay, 1.0f, 1.0f, 2, -1, 1.0f)
                            ?: (soundPool?.play(idToPlay, 1.0f, 1.0f, 2, -1, 1.0f) ?: 0)
                    }
                } catch (_: Exception) {}
            }
        }
    }

    private fun stopNativeAlarm() {
        try {
            alarmMediaPlayer?.stop()
            alarmMediaPlayer?.release()
        } catch (_: Exception) {}
        alarmMediaPlayer = null

        if (activeAlarmStreamId != 0) {
            try {
                alarmSoundPool?.stop(activeAlarmStreamId)
            } catch (_: Exception) {}
            try {
                soundPool?.stop(activeAlarmStreamId)
            } catch (_: Exception) {}
            activeAlarmStreamId = 0
        }

        try {
            alarmVibrator?.cancel()
        } catch (_: Exception) {}
        alarmVibrator = null
        ToolerAlertService.stopIfRunning(applicationContext)
    }

    private fun checkBluetoothConnected(audioManager: AudioManager): Boolean {
        val state = getBluetoothAudioState(audioManager)
        return state["isEarphoneConnected"] == true
    }

    private fun getBluetoothAudioState(audioManager: AudioManager): Map<String, Any> {
        var bluetoothEnabled = false
        try {
            val bm = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            bluetoothEnabled = bm?.adapter?.isEnabled == true
        } catch (_: Exception) {}

        var isBtConnected = false
        var isWiredConnected = false
        var deviceName = ""

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val outputs = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                for (dev in outputs) {
                    val t = dev.type
                    val isBt = t == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                        t == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                        (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && (
                            t == AudioDeviceInfo.TYPE_BLE_HEADSET || t == AudioDeviceInfo.TYPE_BLE_SPEAKER
                        ))
                    val isWired = t == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                        t == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                        t == AudioDeviceInfo.TYPE_USB_HEADSET

                    if (isBt) {
                        isBtConnected = true
                        val prod = dev.productName?.toString()?.trim() ?: ""
                        if (prod.isNotEmpty() && deviceName.isEmpty()) deviceName = prod
                    } else if (isWired) {
                        isWiredConnected = true
                        if (deviceName.isEmpty()) deviceName = "Wired Earphone"
                    }
                }
            } else {
                @Suppress("DEPRECATION")
                isBtConnected = audioManager.isBluetoothA2dpOn || audioManager.isBluetoothScoOn
                @Suppress("DEPRECATION")
                isWiredConnected = audioManager.isWiredHeadsetOn
            }
        } catch (_: Exception) {}

        return mapOf(
            "bluetoothEnabled" to bluetoothEnabled,
            "isBluetoothConnected" to isBtConnected,
            "isWiredConnected" to isWiredConnected,
            "isEarphoneConnected" to (isBtConnected || isWiredConnected),
            "deviceName" to deviceName
        )
    }

    /**
     * Multi-layer real call detector:
     * Detects Phone Dialer calls AND VoIP app calls (WhatsApp, Instagram, Snapchat,
     * Telegram, Discord, Zoom, Google Meet, Messenger) via AudioManager mode,
     * activePlaybackConfigurations (USAGE_VOICE_COMMUNICATION), activeRecordingConfigurations,
     * and TelephonyManager call state.
     */
    private fun getActiveCallStatus(audioManager: AudioManager): Map<String, Any> {
        var isCallActive = false
        var callType = "None"

        try {
            // 1. Direct AudioManager Mode check (Dialer & VoIP apps)
            when (audioManager.mode) {
                AudioManager.MODE_IN_CALL -> {
                    isCallActive = true
                    callType = "Phone Dialer Call"
                }
                AudioManager.MODE_IN_COMMUNICATION -> {
                    // Ignore if Tooler's own BT SCO loopback is the sole reason mode == IN_COMMUNICATION
                    if (!ToolerAudioService.isLoopbackRunning) {
                        isCallActive = true
                        callType = "VoIP / App Call"
                    }
                }
                AudioManager.MODE_RINGTONE -> {
                    isCallActive = true
                    callType = "Incoming Call"
                }
                else -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                        audioManager.mode == AudioManager.MODE_CALL_SCREENING
                    ) {
                        isCallActive = true
                        callType = "Phone Call"
                    }
                }
            }

            // 2. Active Playback Configurations (API 26+) — detects WhatsApp/Instagram/Snapchat VoIP audio even when OEM mode lags
            if (!isCallActive && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                try {
                    val playConfigs = audioManager.activePlaybackConfigurations
                    for (cfg in playConfigs) {
                        val usage = cfg.audioAttributes.usage
                        if (usage == AudioAttributes.USAGE_VOICE_COMMUNICATION ||
                            usage == AudioAttributes.USAGE_VOICE_COMMUNICATION_SIGNALLING
                        ) {
                            isCallActive = true
                            callType = "App Call (WhatsApp · Insta · Snap)"
                            break
                        } else if (usage == AudioAttributes.USAGE_NOTIFICATION_RINGTONE) {
                            isCallActive = true
                            callType = "Incoming Call"
                            break
                        }
                    }
                } catch (_: Exception) {}
            }

            // 3. Active Recording Configurations (API 24+) — detects another app capturing VOICE_COMMUNICATION / VOICE_CALL
            if (!isCallActive && !ToolerAudioService.isLoopbackRunning && !ToolerAudioService.isRecordingKeepAlive &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
            ) {
                try {
                    val recConfigs = audioManager.activeRecordingConfigurations
                    for (cfg in recConfigs) {
                        val src = cfg.clientAudioSource
                        if (src == MediaRecorder.AudioSource.VOICE_COMMUNICATION ||
                            src == MediaRecorder.AudioSource.VOICE_CALL
                        ) {
                            isCallActive = true
                            callType = "App Call (VoIP Active)"
                            break
                        }
                    }
                } catch (_: Exception) {}
            }

            // 4. TelephonyManager cellular call state check
            if (!isCallActive) {
                try {
                    val tm = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                    @Suppress("DEPRECATION")
                    val cState = tm?.callState ?: TelephonyManager.CALL_STATE_IDLE
                    if (cState == TelephonyManager.CALL_STATE_OFFHOOK) {
                        isCallActive = true
                        callType = "Phone Dialer Call"
                    } else if (cState == TelephonyManager.CALL_STATE_RINGING) {
                        isCallActive = true
                        callType = "Incoming Call"
                    }
                } catch (_: Exception) {}
            }
        } catch (_: Exception) {}

        return mapOf(
            "isCallActive" to isCallActive,
            "callType" to callType
        )
    }

    private fun startAudioLoopback(audioManager: AudioManager, route: String) {
        if (isLoopbackRunning) {
            stopAudioLoopback()
        }

        try {
            val sampleRate = 44100
            val channelConfigIn = AudioFormat.CHANNEL_IN_MONO
            val channelConfigOut = AudioFormat.CHANNEL_OUT_MONO
            val audioFormat = AudioFormat.ENCODING_PCM_16BIT

            val minBufSizeIn = AudioRecord.getMinBufferSize(sampleRate, channelConfigIn, audioFormat)
            val minBufSizeOut = AudioTrack.getMinBufferSize(sampleRate, channelConfigOut, audioFormat)
            val bufferSize = Math.max(minBufSizeIn, minBufSizeOut) * 2

            val audioSource = if (route == "earphone_to_phone") {
                try {
                    @Suppress("DEPRECATION")
                    audioManager.startBluetoothSco()
                    @Suppress("DEPRECATION")
                    audioManager.isBluetoothScoOn = true
                } catch (_: Exception) {}
                MediaRecorder.AudioSource.DEFAULT
            } else {
                try {
                    @Suppress("DEPRECATION")
                    audioManager.stopBluetoothSco()
                    @Suppress("DEPRECATION")
                    audioManager.isBluetoothScoOn = false
                } catch (_: Exception) {}
                MediaRecorder.AudioSource.MIC
            }

            val streamType = AudioManager.STREAM_MUSIC

            audioRecord = AudioRecord(audioSource, sampleRate, channelConfigIn, audioFormat, bufferSize)
            audioTrack = AudioTrack(streamType, sampleRate, channelConfigOut, audioFormat, bufferSize, AudioTrack.MODE_STREAM)

            audioTrack?.play()
            audioRecord?.startRecording()
            isLoopbackRunning = true

            loopbackThread = thread(start = true, priority = Thread.MAX_PRIORITY) {
                val audioBuffer = ShortArray(bufferSize / 2)
                while (isLoopbackRunning && audioRecord != null && audioTrack != null) {
                    val readCount = audioRecord?.read(audioBuffer, 0, audioBuffer.size) ?: 0
                    if (readCount > 0) {
                        if (monitorGain != 1.0f) {
                            for (i in 0 until readCount) {
                                val amplified = (audioBuffer[i] * monitorGain).toInt()
                                audioBuffer[i] = Math.max(-32768, Math.min(32767, amplified)).toShort()
                            }
                        }
                        audioTrack?.write(audioBuffer, 0, readCount)
                    }
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
            stopAudioLoopback()
        }
    }

    private fun stopAudioLoopback() {
        isLoopbackRunning = false
        try {
            audioRecord?.stop()
            audioRecord?.release()
        } catch (_: Exception) {}
        audioRecord = null

        try {
            audioTrack?.stop()
            audioTrack?.release()
        } catch (_: Exception) {}
        audioTrack = null

        loopbackThread = null

        try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            @Suppress("DEPRECATION")
            audioManager.stopBluetoothSco()
            @Suppress("DEPRECATION")
            audioManager.isBluetoothScoOn = false
        } catch (_: Exception) {}
    }

    private fun saveAudioToPublicStorage(sourcePath: String, fileName: String): String? {
        return try {
            val src = File(sourcePath)
            if (!src.exists()) return null

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val relPath = "${Environment.DIRECTORY_DOWNLOADS}/Tooler_Recordings"
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                    put(MediaStore.MediaColumns.MIME_TYPE, "audio/mp4")
                    put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
                }
                val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: return null
                contentResolver.openOutputStream(uri)?.use { out ->
                    src.inputStream().use { input -> input.copyTo(out) }
                    out.flush()
                }
                return "$relPath/$fileName"
            }

            val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val toolerDir = File(downloadsDir, "Tooler_Recordings")
            if (!toolerDir.exists()) {
                toolerDir.mkdirs()
            }
            val destFile = File(toolerDir, fileName)
            src.copyTo(destFile, overwrite = true)

            MediaScannerConnection.scanFile(
                applicationContext,
                arrayOf(destFile.absolutePath),
                arrayOf("audio/mp4", "audio/m4a", "audio/*"),
                null
            )
            destFile.absolutePath
        } catch (e: Exception) {
            e.printStackTrace()
            null
        }
    }

    private fun dispatchAudioService(
        action: String,
        captureSource: String? = null,
        listenOutput: String? = null,
        gain: Float? = null
    ) {
        try {
            val intent = Intent(this, ToolerAudioService::class.java).apply {
                this.action = action
                if (captureSource != null) putExtra(ToolerAudioService.EXTRA_CAPTURE_SOURCE, captureSource)
                if (listenOutput != null) putExtra(ToolerAudioService.EXTRA_LISTEN_OUTPUT, listenOutput)
                if (gain != null) putExtra(ToolerAudioService.EXTRA_GAIN, gain)
            }
            val isStartAction = action == ToolerAudioService.ACTION_START_LOOPBACK ||
                action == ToolerAudioService.ACTION_UPDATE_LOOPBACK ||
                action == ToolerAudioService.ACTION_START_RECORDING_KEEPALIVE
            if (isStartAction && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    override fun onDestroy() {
        // Keep ToolerAudioService running in background RAM if recording or audio monitor is active
        uiMainHandler.removeCallbacksAndMessages(null)
        unregisterThermalRefreshWatcher()
        unregisterClockBatteryReceiver()
        stopNativeAlarm()
        try {
            sosEngine?.stopAllSosOutputs()
        } catch (_: Exception) {}
        try {
            qrEngine?.stopScanner()
        } catch (_: Exception) {}
        try {
            colorCameraEngine?.stop()
            colorCameraEngine = null
        } catch (_: Exception) {}
        try {
            irEngine?.shutdown()
            irEngine = null
        } catch (_: Exception) {}
        try {
            wirelessRemoteEngine?.shutdown()
            wirelessRemoteEngine = null
        } catch (_: Exception) {}
        try {
            secureVaultEngine?.onDestroy()
            secureVaultEngine = null
        } catch (_: Exception) {}
        try {
            mediaToolsEngine?.cleanup()
            mediaToolsEngine = null
        } catch (_: Exception) {}
        try {
            networkHelper?.unregisterOnlineStatusListener()
        } catch (_: Exception) {}
        try {
            appUpdater?.dispose()
        } catch (_: Exception) {}
        mousePointerManager = null
        try {
            alarmSoundPool?.release()
            alarmSoundPool = null
            soundPool?.release()
            soundPool = null
        } catch (_: Exception) {}
        try {
            powerTelemetryExecutor.shutdownNow()
            backgroundMaintenanceExecutor.shutdownNow()
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
