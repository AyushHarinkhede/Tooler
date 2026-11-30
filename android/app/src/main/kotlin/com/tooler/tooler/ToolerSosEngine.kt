package com.tooler.tooler

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.location.Geocoder
import android.location.Location
import android.location.LocationManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaPlayer
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.MediaStore
import android.telephony.TelephonyManager
import java.io.File
import java.io.FileOutputStream
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.sin

/**
 * TOOLER SOS EMERGENCY HARDWARE ENGINE
 * ---------------------------------------------------------------------------
 * - Loud max-volume USAGE_ALARM siren looping bundled alarm_siren.wav with a
 *   synthesized dual-tone emergency AudioTrack fallback if asset file is absent.
 * - Independent torch loop supporting Continuous Blink and International Morse
 *   patterns ("SOS", "HELP", "DANGER").
 * - First-open region & last-known GPS / Geocoder country resolver.
 * - Direct MediaStore.Downloads / File exporter for automatic SOS location .txt
 *   snapshot reports visible in the device's Downloads/Tooler_SOS directory.
 */
class ToolerSosEngine(private val activity: Activity) {

    private val context: Context = activity.applicationContext

    // Siren audio + vibration state
    private val isSirenActive = AtomicBoolean(false)
    private var sirenMediaPlayer: MediaPlayer? = null
    private var sirenAudioTrack: AudioTrack? = null
    private var sirenSynthThread: Thread? = null
    private var previousAlarmVolume: Int? = null
    private var sosVibrator: Vibrator? = null

    // Hardware flashlight Morse / strobe state
    private val torchLoopRunning = AtomicBoolean(false)
    private var torchThread: Thread? = null
    private var cachedFlashCameraId: String? = null

    // =========================================================================
    // 1. LOUD SOS SIREN + VIBRATION + OPTIONAL TORCH SOS
    // =========================================================================
    fun startSiren(flashSosWithSiren: Boolean): Map<String, Any> {
        stopAllSosOutputs()
        isSirenActive.set(true)

        // 1. Boost STREAM_ALARM to maximum loudness so SOS is clearly audible
        try {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
            val curVol = am.getStreamVolume(AudioManager.STREAM_ALARM)
            previousAlarmVolume = curVol
            if (curVol < maxVol) {
                am.setStreamVolume(AudioManager.STREAM_ALARM, maxVol, 0)
            }
        } catch (_: Exception) {}

        // 2. Continuous emergency haptic pattern
        try {
            sosVibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
            val pattern = longArrayOf(0, 450, 180, 450, 180, 700)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                sosVibrator?.vibrate(VibrationEffect.createWaveform(pattern, 0))
            } else {
                @Suppress("DEPRECATION")
                sosVibrator?.vibrate(pattern, 0)
            }
        } catch (_: Exception) {}

        // 3. Play bundled alarm_siren.wav on USAGE_ALARM, or synthesize loud siren
        var startedAsset = false
        try {
            val wavFile = File(context.cacheDir, "tooler_sounds/alarm_siren.wav").let { cached ->
                if (cached.exists() && cached.length() > 0L) cached
                else File(context.filesDir, "tooler_sounds/alarm_siren.wav")
            }
            if (wavFile.exists() && wavFile.length() > 0L) {
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                val player = MediaPlayer().apply {
                    setAudioAttributes(attrs)
                    isLooping = true
                    setDataSource(wavFile.absolutePath)
                    prepare()
                    setVolume(1.0f, 1.0f)
                    start()
                }
                sirenMediaPlayer = player
                startedAsset = true
            }
        } catch (_: Exception) {
            startedAsset = false
        }

        if (!startedAsset) {
            startSynthesizedEmergencySiren()
        }

        // 4. Optional synchronized hardware flashlight SOS pattern
        val torchOk = if (flashSosWithSiren) {
            startFlashPattern("sos")["ok"] == true
        } else {
            false
        }

        return hashMapOf(
            "ok" to true,
            "flashActive" to torchOk,
            "sirenSource" to (if (startedAsset) "alarm_siren.wav" else "synthesized_alarm")
        )
    }

    private fun startSynthesizedEmergencySiren() {
        val sampleRate = 44100
        val minBuf = AudioTrack.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_OUT_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(4096)

        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(sampleRate)
            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
            .build()

        val track = AudioTrack.Builder()
            .setAudioAttributes(attrs)
            .setAudioFormat(format)
            .setBufferSizeInBytes(minBuf * 2)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        sirenAudioTrack = track
        track.play()

        sirenSynthThread = thread(name = "ToolerSosSiren", isDaemon = true) {
            val chunk = ShortArray(2048)
            var phase = 0.0
            var sweepPos = 0.0
            try {
                while (isSirenActive.get()) {
                    for (i in chunk.indices) {
                        // Fast wailing emergency frequency sweep between 780 Hz and 1560 Hz
                        val lfo = 0.5 - 0.5 * kotlin.math.cos(2.0 * PI * sweepPos)
                        val freq = 780.0 + (780.0 * lfo)
                        phase += (2.0 * PI * freq) / sampleRate
                        sweepPos = (sweepPos + 1.4 / sampleRate) % 1.0
                        val s = sin(phase)
                        // Slight harmonic saturation for high perceived warning volume
                        val clipped = (s * 1.25).coerceIn(-1.0, 1.0)
                        chunk[i] = (clipped * 32000.0).toInt().toShort()
                    }
                    if (!isSirenActive.get()) break
                    track.write(chunk, 0, chunk.size)
                }
            } catch (_: Exception) {
            }
        }
    }

    fun stopAllSosOutputs(): Boolean {
        isSirenActive.set(false)
        stopFlashLoopOnly()
        turnOffTorchSafe()

        try {
            sirenMediaPlayer?.stop()
            sirenMediaPlayer?.release()
        } catch (_: Exception) {}
        sirenMediaPlayer = null

        try {
            sirenSynthThread?.interrupt()
        } catch (_: Exception) {}
        sirenSynthThread = null

        try {
            sirenAudioTrack?.stop()
            sirenAudioTrack?.release()
        } catch (_: Exception) {}
        sirenAudioTrack = null

        try {
            sosVibrator?.cancel()
        } catch (_: Exception) {}
        sosVibrator = null

        previousAlarmVolume?.let { prev ->
            try {
                val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                am.setStreamVolume(AudioManager.STREAM_ALARM, prev, 0)
            } catch (_: Exception) {}
        }
        previousAlarmVolume = null
        return true
    }

    // =========================================================================
    // 2. HARDWARE FLASH / MORSE SIGNAL PATTERNS (CONTINUOUS, SOS, HELP, DANGER)
    // =========================================================================
    fun startFlashPattern(patternKey: String): Map<String, Any> {
        stopFlashLoopOnly()
        val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val camId = resolveFlashCameraId(cm)
            ?: return hashMapOf("ok" to false, "error" to "No camera flash hardware detected")

        val normalized = patternKey.trim().lowercase(Locale.ROOT)
        if (normalized == "off") {
            setTorchSafe(cm, camId, false)
            return hashMapOf("ok" to true, "pattern" to "off")
        }

        val intervals = buildTorchIntervals(normalized)
        torchLoopRunning.set(true)
        torchThread = thread(name = "ToolerSosFlash", isDaemon = true) {
            try {
                while (torchLoopRunning.get()) {
                    for ((on, durationMs) in intervals) {
                        if (!torchLoopRunning.get()) break
                        setTorchSafe(cm, camId, on)
                        Thread.sleep(durationMs)
                    }
                }
            } catch (_: Exception) {
            } finally {
                setTorchSafe(cm, camId, false)
            }
        }
        return hashMapOf("ok" to true, "pattern" to normalized)
    }

    fun stopFlashPattern(): Boolean {
        stopFlashLoopOnly()
        turnOffTorchSafe()
        return true
    }

    private fun stopFlashLoopOnly() {
        torchLoopRunning.set(false)
        try {
            torchThread?.interrupt()
        } catch (_: Exception) {}
        torchThread = null
    }

    private fun buildTorchIntervals(patternKey: String): List<Pair<Boolean, Long>> {
        if (patternKey == "continuous" || patternKey == "blink") {
            return listOf(true to 160L, false to 160L)
        }
        val word = when (patternKey) {
            "help" -> "HELP"
            "danger" -> "DANGER"
            else -> "SOS"
        }
        val dot = 170L
        val dash = 510L
        val intraGap = 170L
        val charGap = 480L
        val wordPause = 1100L

        val segments = mutableListOf<Pair<Boolean, Long>>()
        for (idx in word.indices) {
            val code = MORSE_MAP[word[idx]] ?: continue
            for (j in code.indices) {
                segments.add(true to if (code[j] == '-') dash else dot)
                if (j < code.length - 1) {
                    segments.add(false to intraGap)
                }
            }
            if (idx < word.length - 1) {
                segments.add(false to charGap)
            }
        }
        segments.add(false to wordPause)
        return segments
    }

    private fun resolveFlashCameraId(cm: CameraManager): String? {
        cachedFlashCameraId?.let { return it }
        return try {
            for (id in cm.cameraIdList) {
                val ch = cm.getCameraCharacteristics(id)
                if (ch.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true) {
                    cachedFlashCameraId = id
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
            cm.setTorchMode(camId, enabled)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun turnOffTorchSafe() {
        try {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            resolveFlashCameraId(cm)?.let { setTorchSafe(cm, it, false) }
        } catch (_: Exception) {}
    }

    // =========================================================================
    // 3. COUNTRY & LAST KNOWN LOCATION SNAPSHOT (ONE-TIME SYNC + SOS TXT EXPORT)
    // =========================================================================
    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    fun resolveCountryAndLocation(): Map<String, Any?> {
        var countryCode = ""
        var countryName = ""
        var city = ""
        var addressLine = ""
        var lat = 0.0
        var lon = 0.0
        var accuracyM = 0.0
        var source = "locale"

        // 1. Check GPS / Network / Passive last known fix if permission is granted
        val hasFine = context.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = context.checkSelfPermission(android.Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

        var bestLoc: Location? = null
        if (hasFine || hasCoarse) {
            try {
                val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
                if (lm != null) {
                    val providers = listOf(
                        LocationManager.GPS_PROVIDER,
                        LocationManager.NETWORK_PROVIDER,
                        LocationManager.PASSIVE_PROVIDER
                    )
                    for (provider in providers) {
                        val loc = try { lm.getLastKnownLocation(provider) } catch (_: Exception) { null }
                        if (loc != null && (bestLoc == null || loc.time > bestLoc!!.time)) {
                            bestLoc = loc
                        }
                    }
                }
            } catch (_: Exception) {}
        }

        if (bestLoc != null && bestLoc.latitude != 0.0 && bestLoc.longitude != 0.0) {
            lat = bestLoc.latitude
            lon = bestLoc.longitude
            accuracyM = bestLoc.accuracy.toDouble()
            source = "gps"
            try {
                val geocoder = Geocoder(context, Locale.ENGLISH)
                val list = geocoder.getFromLocation(lat, lon, 1)
                val addr = list?.firstOrNull()
                if (addr != null) {
                    countryCode = addr.countryCode?.uppercase(Locale.US) ?: ""
                    countryName = addr.countryName ?: ""
                    city = addr.locality ?: addr.subAdminArea ?: addr.adminArea ?: ""
                    addressLine = addr.getAddressLine(0) ?: ""
                    if (countryCode.isNotEmpty()) source = "gps_geocoder"
                }
            } catch (_: Exception) {}
        }

        // 2. Fallback to Telephony network/SIM ISO country (no extra runtime prompt needed)
        if (countryCode.isEmpty()) {
            try {
                val tm = context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                val netIso = tm?.networkCountryIso?.trim()?.uppercase(Locale.US) ?: ""
                val simIso = tm?.simCountryIso?.trim()?.uppercase(Locale.US) ?: ""
                if (netIso.length == 2) {
                    countryCode = netIso
                    source = "telephony_network"
                } else if (simIso.length == 2) {
                    countryCode = simIso
                    source = "telephony_sim"
                }
            } catch (_: Exception) {}
        }

        // 3. Final fallback to device system Locale
        if (countryCode.isEmpty()) {
            val sysIso = Locale.getDefault().country.trim().uppercase(Locale.US)
            countryCode = if (sysIso.length == 2) sysIso else "IN"
            source = "locale"
        }

        if (countryName.isEmpty()) {
            countryName = Locale("", countryCode).getDisplayCountry(Locale.ENGLISH)
                .ifEmpty { countryCode }
        }

        return hashMapOf(
            "countryCode" to countryCode,
            "countryName" to countryName,
            "city" to city,
            "address" to addressLine,
            "latitude" to lat,
            "longitude" to lon,
            "accuracyMeters" to accuracyM,
            "source" to source
        )
    }

    /**
     * Automatically saves a plain-text emergency location snapshot to Downloads/Tooler_SOS.
     */
    @Suppress("DEPRECATION")
    fun saveLocationReportTxt(fileName: String, content: String): Map<String, Any> {
        val safeName = fileName.replace(Regex("""[^\w.-]"""), "_").ifEmpty { "SOS_Location.txt" }
        val bytes = content.toByteArray(Charsets.UTF_8)

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val relPath = "${Environment.DIRECTORY_DOWNLOADS}/Tooler_SOS"
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, safeName)
                    put(MediaStore.MediaColumns.MIME_TYPE, "text/plain")
                    put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
                }
                val uri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    context.contentResolver.openOutputStream(uri)?.use { out ->
                        out.write(bytes)
                        out.flush()
                    }
                    return hashMapOf(
                        "ok" to true,
                        "savedPath" to "$relPath/$safeName",
                        "fileName" to safeName
                    )
                }
            }

            val downloads = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val sosDir = File(downloads, "Tooler_SOS")
            if (!sosDir.exists()) sosDir.mkdirs()
            val outFile = File(sosDir, safeName)
            FileOutputStream(outFile).use { it.write(bytes) }
            MediaScannerConnection.scanFile(
                context,
                arrayOf(outFile.absolutePath),
                arrayOf("text/plain"),
                null
            )
            hashMapOf(
                "ok" to true,
                "savedPath" to outFile.absolutePath,
                "fileName" to safeName
            )
        } catch (_: Exception) {
            // Internal app documents fallback if external storage write is blocked
            try {
                val dir = File(context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: context.filesDir, "Tooler_SOS")
                if (!dir.exists()) dir.mkdirs()
                val outFile = File(dir, safeName)
                FileOutputStream(outFile).use { it.write(bytes) }
                hashMapOf(
                    "ok" to true,
                    "savedPath" to outFile.absolutePath,
                    "fileName" to safeName
                )
            } catch (err: Exception) {
                hashMapOf(
                    "ok" to false,
                    "error" to (err.message ?: "Unable to write SOS location report")
                )
            }
        }
    }

    companion object {
        private val MORSE_MAP = mapOf(
            'S' to "...",
            'O' to "---",
            'H' to "....",
            'E' to ".",
            'L' to ".-..",
            'P' to ".--.",
            'D' to "-..",
            'A' to ".-",
            'N' to "-.",
            'G' to "--.",
            'R' to ".-."
        )
    }
}
