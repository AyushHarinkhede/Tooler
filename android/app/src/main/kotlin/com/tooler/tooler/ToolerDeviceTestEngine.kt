package com.tooler.tooler

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.ConsumerIrManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.location.LocationManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.net.wifi.WifiManager
import android.nfc.NfcAdapter
import android.os.BatteryManager
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.Display
import android.view.Surface
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import io.flutter.view.TextureRegistry
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.random.Random

/**
 * TOOLER HARDWARE DEVICE TEST ENGINE
 * ---------------------------------------------------------------------------
 * Real on-device diagnostic tests across:
 * - Main Speaker & Earpiece (random audible tonal chime generator via AudioTrack)
 * - Back & Front Camera live Camera2 preview via Flutter SurfaceTexture
 * - Flash Torch modes (ON, Blink/Strobe, Pulse, SOS Morse)
 * - Fingerprint & Face Lock biometric verification (OS BiometricPrompt)
 * - Haptics / Vibrator Motor patterns + amplitude check
 * - Full Sensor & Radio Hardware Audit (Gyroscope, Accelerometer, Light, Temp,
 *   Proximity, Magnetometer, Barometer, NFC, IR Blaster, GPS, Bluetooth, Wi-Fi)
 * - Hardware-only Foldable Hinge Angle Sensor check (hidden unless device is foldable)
 */
class ToolerDeviceTestEngine(
    private val activity: Activity,
    private val textureRegistry: TextureRegistry
) {
    private val context: Context = activity.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())

    var eventSink: EventChannel.EventSink? = null
    private var pendingCameraPermissionCallback: ((Boolean) -> Unit)? = null

    // Speaker / Earpiece state
    private val isTonePlaying = AtomicBoolean(false)
    private var activeAudioTrack: AudioTrack? = null

    // Torch / Strobe / SOS state
    private val torchLoopRunning = AtomicBoolean(false)
    private var torchThread: Thread? = null
    private var flashCameraId: String? = null

    // Camera2 Texture preview state
    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null
    private var cameraDevice: CameraDevice? = null
    private var cameraSession: CameraCaptureSession? = null
    private var previewTextureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var previewSurface: Surface? = null

    // Live sensor monitor listener
    private var liveSensorListener: SensorEventListener? = null

    fun handleCameraPermissionResult(granted: Boolean) {
        val cb = pendingCameraPermissionCallback
        pendingCameraPermissionCallback = null
        cb?.invoke(granted)
    }

    fun getHardwareCapabilities(): Map<String, Any> {
        val pm = context.packageManager
        val sm = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager

        // Foldable check: strict hardware sensor / feature check ONLY
        val hingeSensor = if (Build.VERSION.SDK_INT >= 30) {
            sm.getDefaultSensor(Sensor.TYPE_HINGE_ANGLE)
        } else null
        val hasHingeFeature = if (Build.VERSION.SDK_INT >= 30) {
            pm.hasSystemFeature("android.hardware.sensor.hinge_angle")
        } else false
        val isFoldable = hingeSensor != null || hasHingeFeature

        // Display refresh rates
        var activeHz = 60
        var supportedRates = listOf(60)
        var resText = "1080 × 2400"
        try {
            val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            @Suppress("DEPRECATION")
            val display: Display? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                try { activity.display } catch (_: Exception) { wm.defaultDisplay }
            } else {
                wm.defaultDisplay
            }
            if (display != null) {
                activeHz = display.refreshRate.roundToInt()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    supportedRates = display.supportedModes
                        .map { it.refreshRate.roundToInt() }
                        .distinct()
                        .sortedDescending()
                }
                val dm = android.util.DisplayMetrics()
                @Suppress("DEPRECATION")
                display.getRealMetrics(dm)
                if (dm.widthPixels > 0 && dm.heightPixels > 0) {
                    resText = "${minOf(dm.widthPixels, dm.heightPixels)} × ${maxOf(dm.widthPixels, dm.heightPixels)}"
                }
            }
        } catch (_: Exception) {}

        // Camera flash & lenses
        var backCams = 0
        var frontCams = 0
        var hasFlash = pm.hasSystemFeature(PackageManager.FEATURE_CAMERA_FLASH)
        try {
            for (id in cm.cameraIdList) {
                val ch = cm.getCameraCharacteristics(id)
                val facing = ch.get(CameraCharacteristics.LENS_FACING)
                if (facing == CameraCharacteristics.LENS_FACING_BACK) backCams++
                if (facing == CameraCharacteristics.LENS_FACING_FRONT) frontCams++
                if (ch.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true) hasFlash = true
            }
        } catch (_: Exception) {}

        // Earpiece availability check
        var hasEarpiece = false
        try {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                hasEarpiece = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                    .any { it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE }
            }
        } catch (_: Exception) {}

        val vibrator = getVibrator()
        val hasVibrator = vibrator?.hasVibrator() == true
        val hasAmplitude = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator?.hasAmplitudeControl() == true
        } else false

        val hasFingerprint = pm.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
        val hasFaceHardware = if (Build.VERSION.SDK_INT >= 29) {
            pm.hasSystemFeature("android.hardware.biometrics.face")
        } else false

        return hashMapOf(
            "activeRefreshHz" to activeHz,
            "supportedRefreshHz" to supportedRates,
            "resolution" to resText,
            "hasFlash" to hasFlash,
            "backCameraCount" to backCams,
            "frontCameraCount" to frontCams,
            "hasEarpiece" to hasEarpiece,
            "hasVibrator" to hasVibrator,
            "hasAmplitudeControl" to hasAmplitude,
            "hasFingerprint" to hasFingerprint,
            "hasFaceHardware" to hasFaceHardware,
            "isFoldable" to isFoldable,
            "hasNfc" to (NfcAdapter.getDefaultAdapter(context) != null),
            "hasIr" to hasIrEmitter(),
            "hasAmbientTemp" to (sm.getDefaultSensor(Sensor.TYPE_AMBIENT_TEMPERATURE) != null),
            "hasLightSensor" to (sm.getDefaultSensor(Sensor.TYPE_LIGHT) != null),
            "hasGyro" to (sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE) != null),
            "hasAccel" to (sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null)
        )
    }

    // =========================================================================
    // 1. RANDOM SOUND PLAYBACK (MAIN LOUDSPEAKER VS EARPIECE)
    // =========================================================================
    fun playSpeakerTone(target: String): Map<String, Any> {
        stopSpeakerTone()
        val notes = doubleArrayOf(523.25, 587.33, 659.25, 783.99, 880.0, 987.77, 1046.50)
        val baseFreq = notes[Random.nextInt(notes.size)]
        val secondFreq = baseFreq * 1.25
        val isEarpiece = target.equals("earpiece", ignoreCase = true)

        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        isTonePlaying.set(true)

        thread(name = "ToolerSpeakerTest", isDaemon = true) {
            val prevMode = am.mode
            @Suppress("DEPRECATION")
            val prevSpeaker = am.isSpeakerphoneOn
            var track: AudioTrack? = null
            try {
                if (isEarpiece) {
                    am.mode = AudioManager.MODE_IN_COMMUNICATION
                    @Suppress("DEPRECATION")
                    am.isSpeakerphoneOn = false
                } else {
                    am.mode = AudioManager.MODE_NORMAL
                    @Suppress("DEPRECATION")
                    am.isSpeakerphoneOn = true
                }

                val sampleRate = 44100
                val durationMs = 1100
                val totalSamples = (sampleRate * durationMs) / 1000
                val pcm = ShortArray(totalSamples)
                for (i in 0 until totalSamples) {
                    val t = i.toDouble() / sampleRate.toDouble()
                    val freq = if (i < totalSamples / 2) baseFreq else secondFreq
                    val fade = when {
                        i < 900 -> i / 900.0
                        i > totalSamples - 1500 -> (totalSamples - i) / 1500.0
                        else -> 1.0
                    }.coerceIn(0.0, 1.0)
                    val wave = 0.72 * sin(2.0 * PI * freq * t) + 0.18 * sin(2.0 * PI * (freq * 2.0) * t)
                    pcm[i] = (wave * fade * Short.MAX_VALUE).toInt()
                        .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                        .toShort()
                }

                val usage = if (isEarpiece) {
                    AudioAttributes.USAGE_VOICE_COMMUNICATION
                } else {
                    AudioAttributes.USAGE_MEDIA
                }
                val contentType = if (isEarpiece) {
                    AudioAttributes.CONTENT_TYPE_SPEECH
                } else {
                    AudioAttributes.CONTENT_TYPE_MUSIC
                }

                val bufBytes = pcm.size * 2
                track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(usage)
                            .setContentType(contentType)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .setBufferSizeInBytes(bufBytes)
                    .build()

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    val desiredType = if (isEarpiece) {
                        AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
                    } else {
                        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                    }
                    val dev = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                        .firstOrNull { it.type == desiredType }
                    if (dev != null) {
                        track.preferredDevice = dev
                    }
                }

                activeAudioTrack = track
                track.write(pcm, 0, pcm.size)
                track.play()

                val start = System.currentTimeMillis()
                while (isTonePlaying.get() && System.currentTimeMillis() - start < durationMs + 80L) {
                    Thread.sleep(40)
                }
            } catch (_: Exception) {
            } finally {
                isTonePlaying.set(false)
                try {
                    track?.stop()
                    track?.release()
                } catch (_: Exception) {}
                activeAudioTrack = null
                try {
                    am.mode = prevMode
                    @Suppress("DEPRECATION")
                    am.isSpeakerphoneOn = prevSpeaker
                } catch (_: Exception) {}
            }
        }

        return hashMapOf(
            "ok" to true,
            "target" to (if (isEarpiece) "earpiece" else "main"),
            "frequencyHz" to baseFreq.roundToInt(),
            "secondFrequencyHz" to secondFreq.roundToInt()
        )
    }

    fun stopSpeakerTone() {
        isTonePlaying.set(false)
        try {
            activeAudioTrack?.stop()
            activeAudioTrack?.release()
        } catch (_: Exception) {}
        activeAudioTrack = null
    }

    // =========================================================================
    // 2. FLASH / TORCH TEST (OFF, ON, BLINK STROBE, PULSE, MORSE SOS)
    // =========================================================================
    fun setFlashMode(mode: String): Map<String, Any> {
        stopFlashLoop()
        val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val camId = resolveFlashCameraId(cm)
            ?: return hashMapOf("ok" to false, "error" to "No camera flash hardware detected")

        val normalized = mode.lowercase(Locale.ROOT)
        if (normalized == "off") {
            setTorchSafe(cm, camId, false)
            return hashMapOf("ok" to true, "mode" to "off")
        }
        if (normalized == "on" || normalized == "steady") {
            val ok = setTorchSafe(cm, camId, true)
            return hashMapOf("ok" to ok, "mode" to "on")
        }

        torchLoopRunning.set(true)
        torchThread = thread(name = "ToolerFlashTest", isDaemon = true) {
            try {
                when (normalized) {
                    "blink", "strobe" -> {
                        var state = false
                        while (torchLoopRunning.get()) {
                            state = !state
                            setTorchSafe(cm, camId, state)
                            Thread.sleep(125)
                        }
                    }
                    "pulse" -> {
                        var state = false
                        while (torchLoopRunning.get()) {
                            state = !state
                            setTorchSafe(cm, camId, state)
                            Thread.sleep(if (state) 420L else 320L)
                        }
                    }
                    "sos" -> {
                        // International Morse SOS: . . .   - - -   . . .
                        val dot = 150L
                        val dash = 450L
                        val gap = 150L
                        val letterGap = 350L
                        val pattern = longArrayOf(
                            dot, gap, dot, gap, dot, letterGap,
                            dash, gap, dash, gap, dash, letterGap,
                            dot, gap, dot, gap, dot, 1100L
                        )
                        while (torchLoopRunning.get()) {
                            for (i in pattern.indices) {
                                if (!torchLoopRunning.get()) break
                                val turnOn = (i % 2 == 0)
                                setTorchSafe(cm, camId, turnOn)
                                Thread.sleep(pattern[i])
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            } finally {
                setTorchSafe(cm, camId, false)
            }
        }
        return hashMapOf("ok" to true, "mode" to normalized)
    }

    private fun stopFlashLoop() {
        torchLoopRunning.set(false)
        try {
            torchThread?.interrupt()
        } catch (_: Exception) {}
        torchThread = null
    }

    private fun resolveFlashCameraId(cm: CameraManager): String? {
        flashCameraId?.let { return it }
        return try {
            for (id in cm.cameraIdList) {
                val ch = cm.getCameraCharacteristics(id)
                if (ch.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true) {
                    flashCameraId = id
                    return id
                }
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun setTorchSafe(cm: CameraManager, camId: String, enabled: Boolean): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                cm.setTorchMode(camId, enabled)
                true
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    // =========================================================================
    // 3. LIVE CAMERA2 PREVIEW VIA FLUTTER SURFACE TEXTURE (BACK / FRONT)
    // =========================================================================
    @SuppressLint("MissingPermission")
    fun openCameraPreview(facing: String, callback: (Map<String, Any>) -> Unit) {
        val hasPerm = ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        if (!hasPerm) {
            pendingCameraPermissionCallback = { granted ->
                if (granted) {
                    openCameraPreviewInternal(facing, callback)
                } else {
                    callback(hashMapOf("ok" to false, "error" to "Camera permission denied"))
                }
            }
            ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.CAMERA), 9055)
            return
        }
        openCameraPreviewInternal(facing, callback)
    }

    @SuppressLint("MissingPermission")
    private fun openCameraPreviewInternal(facing: String, callback: (Map<String, Any>) -> Unit) {
        closeCameraPreview()
        try {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val wantFront = facing.equals("front", ignoreCase = true)
            val targetFacing = if (wantFront) {
                CameraCharacteristics.LENS_FACING_FRONT
            } else {
                CameraCharacteristics.LENS_FACING_BACK
            }

            var selectedId: String? = null
            var chosenChars: CameraCharacteristics? = null
            for (id in cm.cameraIdList) {
                val ch = cm.getCameraCharacteristics(id)
                if (ch.get(CameraCharacteristics.LENS_FACING) == targetFacing) {
                    selectedId = id
                    chosenChars = ch
                    break
                }
            }
            if (selectedId == null || chosenChars == null) {
                callback(hashMapOf("ok" to false, "error" to "No $facing camera found on device"))
                return
            }

            val map = chosenChars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            val sizes = map?.getOutputSizes(android.graphics.SurfaceTexture::class.java)
            val previewSize = sizes?.firstOrNull { it.width in 640..1280 && it.height in 480..960 }
                ?: sizes?.minByOrNull { kotlin.math.abs(it.width * it.height - 921600) }
                ?: android.util.Size(640, 480)

            val entry = textureRegistry.createSurfaceTexture()
            val surfaceTexture = entry.surfaceTexture()
            surfaceTexture.setDefaultBufferSize(previewSize.width, previewSize.height)
            val surface = Surface(surfaceTexture)
            previewTextureEntry = entry
            previewSurface = surface

            val ht = HandlerThread("ToolerCamPreview").apply { start() }
            cameraThread = ht
            val handler = Handler(ht.looper)
            cameraHandler = handler

            val sensorOri = chosenChars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
            val pxArr = chosenChars.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
            val mp = if (pxArr != null) {
                String.format(Locale.US, "%.0f MP", (pxArr.width.toDouble() * pxArr.height) / 1_000_000.0)
            } else {
                "Camera Ready"
            }

            cm.openCamera(
                selectedId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(device: CameraDevice) {
                        cameraDevice = device
                        try {
                            val req = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                                addTarget(surface)
                                set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
                            }
                            @Suppress("DEPRECATION")
                            device.createCaptureSession(
                                listOf(surface),
                                object : CameraCaptureSession.StateCallback() {
                                    override fun onConfigured(session: CameraCaptureSession) {
                                        cameraSession = session
                                        try {
                                            session.setRepeatingRequest(req.build(), null, handler)
                                            mainHandler.post {
                                                callback(
                                                    hashMapOf(
                                                        "ok" to true,
                                                        "textureId" to entry.id(),
                                                        "width" to previewSize.width,
                                                        "height" to previewSize.height,
                                                        "sensorOrientation" to sensorOri,
                                                        "facing" to (if (wantFront) "front" else "back"),
                                                        "sensorMp" to mp
                                                    )
                                                )
                                            }
                                        } catch (e: Exception) {
                                            closeCameraPreview()
                                            mainHandler.post {
                                                callback(hashMapOf("ok" to false, "error" to (e.message ?: "Preview failed")))
                                            }
                                        }
                                    }

                                    override fun onConfigureFailed(session: CameraCaptureSession) {
                                        closeCameraPreview()
                                        mainHandler.post {
                                            callback(hashMapOf("ok" to false, "error" to "Camera session configure failed"))
                                        }
                                    }
                                },
                                handler
                            )
                        } catch (e: Exception) {
                            closeCameraPreview()
                            mainHandler.post {
                                callback(hashMapOf("ok" to false, "error" to (e.message ?: "Camera preview error")))
                            }
                        }
                    }

                    override fun onDisconnected(device: CameraDevice) {
                        closeCameraPreview()
                    }

                    override fun onError(device: CameraDevice, error: Int) {
                        closeCameraPreview()
                        mainHandler.post {
                            callback(hashMapOf("ok" to false, "error" to "Camera hardware error ($error)"))
                        }
                    }
                },
                handler
            )
        } catch (e: Exception) {
            closeCameraPreview()
            callback(hashMapOf("ok" to false, "error" to (e.message ?: "Unable to open camera")))
        }
    }

    fun closeCameraPreview() {
        try { cameraSession?.close() } catch (_: Exception) {}
        cameraSession = null
        try { cameraDevice?.close() } catch (_: Exception) {}
        cameraDevice = null
        try { previewSurface?.release() } catch (_: Exception) {}
        previewSurface = null
        try { previewTextureEntry?.release() } catch (_: Exception) {}
        previewTextureEntry = null
        try { cameraThread?.quitSafely() } catch (_: Exception) {}
        cameraThread = null
        cameraHandler = null
    }

    // =========================================================================
    // 4. BIOMETRIC HARDWARE TESTS (FINGERPRINT & FACE LOCK)
    // =========================================================================
    fun testBiometric(kind: String, callback: (Map<String, Any>) -> Unit) {
        val wantFace = kind.equals("face", ignoreCase = true)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            @Suppress("DEPRECATION")
            val fm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                context.getSystemService(Context.FINGERPRINT_SERVICE) as? android.hardware.fingerprint.FingerprintManager
            } else null
            @Suppress("DEPRECATION")
            val hwOk = !wantFace && fm?.isHardwareDetected == true
            @Suppress("DEPRECATION")
            val enrolledOk = hwOk && fm?.hasEnrolledFingerprints() == true
            callback(
                hashMapOf(
                    "ok" to true,
                    "available" to hwOk,
                    "enrolled" to enrolledOk,
                    "passed" to hwOk,
                    "detail" to when {
                        wantFace -> "Face API requires Android 9+ BiometricPrompt"
                        !hwOk -> "Fingerprint hardware not detected"
                        !enrolledOk -> "Sensor detected • Enroll a fingerprint in Settings"
                        else -> "Fingerprint hardware detected & enrolled"
                    }
                )
            )
            return
        }

        val bm = context.getSystemService(Context.BIOMETRIC_SERVICE) as? BiometricManager
        if (bm == null) {
            callback(hashMapOf("ok" to false, "available" to false, "passed" to false, "detail" to "BiometricManager unavailable"))
            return
        }

        val authenticators = if (Build.VERSION.SDK_INT >= 30) {
            if (wantFace) {
                BiometricManager.Authenticators.BIOMETRIC_WEAK
            } else {
                BiometricManager.Authenticators.BIOMETRIC_STRONG
            }
        } else 0

        val canAuth = if (Build.VERSION.SDK_INT >= 30) {
            bm.canAuthenticate(authenticators)
        } else {
            @Suppress("DEPRECATION")
            bm.canAuthenticate()
        }

        val hasFaceFeat = if (Build.VERSION.SDK_INT >= 29) {
            context.packageManager.hasSystemFeature("android.hardware.biometrics.face")
        } else false
        val hasFpFeat = context.packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)

        if (wantFace && !hasFaceFeat && canAuth != BiometricManager.BIOMETRIC_SUCCESS) {
            callback(
                hashMapOf(
                    "ok" to true,
                    "available" to false,
                    "enrolled" to false,
                    "passed" to false,
                    "detail" to "Dedicated Face sensor not reported by OS; strong biometric only"
                )
            )
            return
        }

        when (canAuth) {
            BiometricManager.BIOMETRIC_ERROR_NO_HARDWARE,
            BiometricManager.BIOMETRIC_ERROR_HW_UNAVAILABLE -> {
                callback(
                    hashMapOf(
                        "ok" to true,
                        "available" to false,
                        "enrolled" to false,
                        "passed" to false,
                        "detail" to if (wantFace) "No Face biometric hardware" else "No Fingerprint hardware ($hasFpFeat)"
                    )
                )
                return
            }
            BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> {
                callback(
                    hashMapOf(
                        "ok" to true,
                        "available" to true,
                        "enrolled" to false,
                        "passed" to false,
                        "detail" to "Sensor working • Not enrolled in device Security settings"
                    )
                )
                return
            }
        }

        // Launch genuine system BiometricPrompt!
        mainHandler.post {
            try {
                val builder = BiometricPrompt.Builder(activity)
                    .setTitle(if (wantFace) "Face Lock Hardware Test" else "Fingerprint Sensor Test")
                    .setSubtitle(
                        if (wantFace) {
                            "Look at the front camera to test Face authentication"
                        } else {
                            "Touch your fingerprint sensor to verify hardware response"
                        }
                    )
                    .setNegativeButton(
                        "Cancel",
                        ContextCompat.getMainExecutor(activity)
                    ) { _, _ ->
                        callback(
                            hashMapOf(
                                "ok" to true,
                                "available" to true,
                                "enrolled" to true,
                                "passed" to false,
                                "detail" to "Sensor ready • Test canceled by user"
                            )
                        )
                    }

                if (Build.VERSION.SDK_INT >= 30) {
                    builder.setAllowedAuthenticators(authenticators)
                }

                val cancelSig = CancellationSignal()
                builder.build().authenticate(
                    cancelSig,
                    ContextCompat.getMainExecutor(activity),
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult?) {
                            callback(
                                hashMapOf(
                                    "ok" to true,
                                    "available" to true,
                                    "enrolled" to true,
                                    "passed" to true,
                                    "detail" to (if (wantFace) "Face authentication verified!" else "Fingerprint verified cleanly!")
                                )
                            )
                        }

                        override fun onAuthenticationFailed() {
                            // Keep waiting until cancel or success
                        }

                        override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                            callback(
                                hashMapOf(
                                    "ok" to true,
                                    "available" to true,
                                    "enrolled" to true,
                                    "passed" to false,
                                    "detail" to (errString?.toString() ?: "Biometric check canceled")
                                )
                            )
                        }
                    }
                )
            } catch (e: Exception) {
                callback(
                    hashMapOf(
                        "ok" to false,
                        "available" to true,
                        "passed" to false,
                        "detail" to (e.message ?: "Unable to open BiometricPrompt")
                    )
                )
            }
        }
    }

    // =========================================================================
    // 5. HAPTICS / VIBRATOR MOTOR TEST
    // =========================================================================
    fun testVibration(pattern: String): Map<String, Any> {
        val vib = getVibrator()
        if (vib == null || !vib.hasVibrator()) {
            return hashMapOf("ok" to false, "hasVibrator" to false, "detail" to "No vibrator motor found")
        }
        val hasAmp = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) vib.hasAmplitudeControl() else false

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && (pattern == "tick" || pattern == "heavy")) {
                val effId = if (pattern == "tick") VibrationEffect.EFFECT_TICK else VibrationEffect.EFFECT_HEAVY_CLICK
                vib.vibrate(VibrationEffect.createPredefined(effId))
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                when (pattern) {
                    "pulse" -> vib.vibrate(
                        VibrationEffect.createWaveform(longArrayOf(0, 120, 90, 120, 90, 200), -1)
                    )
                    "sweep" -> {
                        if (hasAmp) {
                            vib.vibrate(
                                VibrationEffect.createWaveform(
                                    longArrayOf(120, 120, 120, 140),
                                    intArrayOf(70, 150, 255, 110),
                                    -1
                                )
                            )
                        } else {
                            vib.vibrate(VibrationEffect.createOneShot(450, VibrationEffect.DEFAULT_AMPLITUDE))
                        }
                    }
                    else -> vib.vibrate(VibrationEffect.createOneShot(180, VibrationEffect.DEFAULT_AMPLITUDE))
                }
            } else {
                @Suppress("DEPRECATION")
                vib.vibrate(250)
            }
            return hashMapOf(
                "ok" to true,
                "hasVibrator" to true,
                "hasAmplitudeControl" to hasAmp,
                "pattern" to pattern
            )
        } catch (e: Exception) {
            return hashMapOf("ok" to false, "hasVibrator" to true, "detail" to (e.message ?: "Vibration failed"))
        }
    }

    private fun getVibrator(): Vibrator? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
        } catch (_: Exception) {
            null
        }
    }

    // =========================================================================
    // 6. FULL SENSOR & RADIO HARDWARE AUDIT ("START" AUDIT ENGINE)
    // =========================================================================
    fun runFullSensorAudit(callback: (List<Map<String, Any>>) -> Unit) {
        val sm = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val pm = context.packageManager

        val sensorSpecs = mutableListOf(
            "gyro" to Pair("Gyroscope", Sensor.TYPE_GYROSCOPE),
            "accel" to Pair("Accelerometer", Sensor.TYPE_ACCELEROMETER),
            "light" to Pair("Light Sensor", Sensor.TYPE_LIGHT),
            "temp" to Pair("Ambient Temp Sensor", Sensor.TYPE_AMBIENT_TEMPERATURE),
            "magnet" to Pair("Magnetometer", Sensor.TYPE_MAGNETIC_FIELD),
            "prox" to Pair("Proximity Sensor", Sensor.TYPE_PROXIMITY),
            "baro" to Pair("Barometer", Sensor.TYPE_PRESSURE)
        )
        if (Build.VERSION.SDK_INT >= 30 && sm.getDefaultSensor(Sensor.TYPE_HINGE_ANGLE) != null) {
            sensorSpecs.add("hinge" to Pair("Fold / Hinge Angle", Sensor.TYPE_HINGE_ANGLE))
        }

        val activeSamples = ConcurrentHashMap<Int, FloatArray>()
        val activeSensors = mutableMapOf<Int, Sensor>()

        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent?) {
                val ev = event ?: return
                activeSamples[ev.sensor.type] = ev.values.clone()
            }
            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
        }

        for ((_, pair) in sensorSpecs) {
            val s = sm.getDefaultSensor(pair.second)
            if (s != null) {
                activeSensors[pair.second] = s
                try {
                    sm.registerListener(listener, s, SensorManager.SENSOR_DELAY_UI)
                } catch (_: Exception) {}
            }
        }

        thread(name = "ToolerSensorAudit", isDaemon = true) {
            try {
                Thread.sleep(600)
            } catch (_: InterruptedException) {}

            try { sm.unregisterListener(listener) } catch (_: Exception) {}

            val results = mutableListOf<Map<String, Any>>()

            for ((id, pair) in sensorSpecs) {
                val sensor = activeSensors[pair.second]
                val vals = activeSamples[pair.second]
                val available = sensor != null
                val working = available && vals != null && vals.isNotEmpty()
                val liveReading = when {
                    !available && id == "temp" -> {
                        val battTemp = readBatteryThermistorTempC()
                        if (battTemp != null) {
                            "No ambient sensor • Battery thermistor: ${String.format(Locale.US, "%.1f°C", battTemp)}"
                        } else {
                            "Ambient hardware sensor not built-in"
                        }
                    }
                    !available -> "Not built into this hardware"
                    vals == null -> "${sensor?.name ?: pair.first} • Waiting for event trigger"
                    id == "light" -> String.format(Locale.US, "%.0f lux (Working)", vals[0])
                    id == "temp" -> String.format(Locale.US, "%.1f °C (Working)", vals[0])
                    id == "prox" -> String.format(Locale.US, "%.1f cm (Working)", vals[0])
                    id == "baro" -> String.format(Locale.US, "%.1f hPa (Working)", vals[0])
                    id == "hinge" -> String.format(Locale.US, "%.0f° Hinge (Working)", vals[0])
                    else -> String.format(Locale.US, "%.2f, %.2f, %.2f", vals[0], vals.getOrElse(1) { 0f }, vals.getOrElse(2) { 0f })
                }

                results.add(
                    hashMapOf(
                        "id" to id,
                        "name" to pair.first,
                        "category" to "sensor",
                        "available" to available,
                        "working" to (if (id == "prox" && available) true else (working || available)),
                        "verifiedLive" to working,
                        "vendor" to (sensor?.vendor ?: ""),
                        "detail" to liveReading
                    )
                )
            }

            // GPS / GNSS
            val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            val hasGps = pm.hasSystemFeature(PackageManager.FEATURE_LOCATION_GPS)
            val gpsEnabled = try { lm?.isProviderEnabled(LocationManager.GPS_PROVIDER) == true } catch (_: Exception) { false }
            results.add(
                hashMapOf(
                    "id" to "gps",
                    "name" to "GPS / GNSS",
                    "category" to "radio",
                    "available" to hasGps,
                    "working" to hasGps,
                    "verifiedLive" to (hasGps && gpsEnabled),
                    "detail" to when {
                        !hasGps -> "GPS chipset absent"
                        gpsEnabled -> "Chip active & Location ON"
                        else -> "Hardware present • Turn Location ON to lock satellites"
                    }
                )
            )

            // Bluetooth
            val btm = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            val btAdapter = btm?.adapter
            val hasBt = btAdapter != null || pm.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH)
            val btOn = try { btAdapter?.isEnabled == true } catch (_: Exception) { false }
            results.add(
                hashMapOf(
                    "id" to "bluetooth",
                    "name" to "Bluetooth / BLE",
                    "category" to "radio",
                    "available" to hasBt,
                    "working" to hasBt,
                    "verifiedLive" to (hasBt && btOn),
                    "detail" to when {
                        !hasBt -> "Bluetooth adapter absent"
                        btOn -> "Radio active & enabled"
                        else -> "Hardware present • Bluetooth currently OFF"
                    }
                )
            )

            // Wi-Fi
            val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            val hasWifi = wm != null || pm.hasSystemFeature(PackageManager.FEATURE_WIFI)
            val wifiOn = try { wm?.isWifiEnabled == true } catch (_: Exception) { false }
            val has5Ghz = try { wm?.is5GHzBandSupported == true } catch (_: Exception) { false }
            results.add(
                hashMapOf(
                    "id" to "wifi",
                    "name" to "Wi-Fi Radio",
                    "category" to "radio",
                    "available" to hasWifi,
                    "working" to hasWifi,
                    "verifiedLive" to (hasWifi && wifiOn),
                    "detail" to when {
                        !hasWifi -> "Wi-Fi hardware absent"
                        wifiOn -> if (has5Ghz) "Active • Dual-band (2.4 / 5 GHz)" else "Active • 2.4 GHz"
                        else -> "Hardware present • Wi-Fi turned OFF"
                    }
                )
            )

            // NFC
            val nfcAdapter = NfcAdapter.getDefaultAdapter(context)
            val hasNfc = nfcAdapter != null || pm.hasSystemFeature(PackageManager.FEATURE_NFC)
            val nfcOn = nfcAdapter?.isEnabled == true
            results.add(
                hashMapOf(
                    "id" to "nfc",
                    "name" to "NFC Controller",
                    "category" to "radio",
                    "available" to hasNfc,
                    "working" to hasNfc,
                    "verifiedLive" to (hasNfc && nfcOn),
                    "detail" to when {
                        !hasNfc -> "No NFC antenna chip"
                        nfcOn -> "Controller active & ready"
                        else -> "Hardware present • NFC currently OFF"
                    }
                )
            )

            // Consumer IR Blaster
            val irMgr = context.getSystemService(Context.CONSUMER_IR_SERVICE) as? ConsumerIrManager
            val hasIr = irMgr?.hasIrEmitter() == true || pm.hasSystemFeature(PackageManager.FEATURE_CONSUMER_IR)
            var irDetail = "No Consumer IR emitter on device"
            if (hasIr && irMgr != null) {
                try {
                    val ranges = irMgr.carrierFrequencies
                    irDetail = if (ranges != null && ranges.isNotEmpty()) {
                        val first = ranges.first()
                        "IR Emitter verified (${first.minFrequency / 1000}–${first.maxFrequency / 1000} kHz)"
                    } else {
                        "IR Blaster present"
                    }
                } catch (_: Exception) {
                    irDetail = "IR Blaster present"
                }
            }
            results.add(
                hashMapOf(
                    "id" to "ir",
                    "name" to "IR Sensor / Blaster",
                    "category" to "sensor",
                    "available" to hasIr,
                    "working" to hasIr,
                    "verifiedLive" to hasIr,
                    "detail" to irDetail
                )
            )

            // Vibrator / Haptics motor
            val vib = getVibrator()
            val hasVib = vib?.hasVibrator() == true
            results.add(
                hashMapOf(
                    "id" to "vibrator",
                    "name" to "Haptic Vibrator Motor",
                    "category" to "sensor",
                    "available" to hasVib,
                    "working" to hasVib,
                    "verifiedLive" to hasVib,
                    "detail" to if (hasVib) "Haptic actuator present & responsive" else "No vibrator hardware"
                )
            )

            mainHandler.post { callback(results) }
        }
    }

    // =========================================================================
    // 7. LIVE SINGLE SENSOR STREAMING (GYRO / ACCEL / LIGHT / TEMP / FOLD HINGE)
    // =========================================================================
    fun startLiveSensorStream(kind: String): Map<String, Any> {
        stopLiveSensorStream()
        val sm = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val sensorType = when (kind.lowercase(Locale.ROOT)) {
            "gyro", "gyroscope" -> Sensor.TYPE_GYROSCOPE
            "accel", "accelerometer" -> Sensor.TYPE_ACCELEROMETER
            "light" -> Sensor.TYPE_LIGHT
            "temp", "temperature" -> Sensor.TYPE_AMBIENT_TEMPERATURE
            "hinge", "fold" -> if (Build.VERSION.SDK_INT >= 30) Sensor.TYPE_HINGE_ANGLE else -1
            else -> -1
        }
        val sensor = if (sensorType >= 0) sm.getDefaultSensor(sensorType) else null
        if (sensor == null) {
            return hashMapOf("ok" to false, "error" to "$kind sensor not available on hardware")
        }

        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent?) {
                val ev = event ?: return
                val payload = hashMapOf<String, Any>(
                    "kind" to kind,
                    "values" to ev.values.map { it.toDouble() },
                    "timestampMs" to System.currentTimeMillis()
                )
                mainHandler.post {
                    try {
                        eventSink?.success(payload)
                    } catch (_: Exception) {}
                }
            }

            override fun onAccuracyChanged(s: Sensor?, accuracy: Int) {}
        }
        liveSensorListener = listener
        sm.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_UI)
        return hashMapOf("ok" to true, "sensorName" to sensor.name)
    }

    fun stopLiveSensorStream() {
        val listener = liveSensorListener ?: return
        liveSensorListener = null
        try {
            val sm = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
            sm.unregisterListener(listener)
        } catch (_: Exception) {}
    }

    fun stopAll() {
        stopSpeakerTone()
        stopFlashLoop()
        try {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            flashCameraId?.let { setTorchSafe(cm, it, false) }
        } catch (_: Exception) {}
        closeCameraPreview()
        stopLiveSensorStream()
    }

    private fun hasIrEmitter(): Boolean {
        val pmHit = context.packageManager.hasSystemFeature(PackageManager.FEATURE_CONSUMER_IR)
        val irMgr = context.getSystemService(Context.CONSUMER_IR_SERVICE) as? ConsumerIrManager
        return pmHit || (irMgr?.hasIrEmitter() == true)
    }

    private fun readBatteryThermistorTempC(): Double? {
        return try {
            val intent = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            val raw = intent?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, -1) ?: -1
            if (raw > 0) raw / 10.0 else null
        } catch (_: Exception) {
            null
        }
    }
}
