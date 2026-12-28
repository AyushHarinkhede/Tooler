package com.tooler.tooler

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.net.ConnectivityManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/**
 * Shared native Android helper for:
 * - SAF image / binary file pickers (OCR, Color Picker, EXIF viewer, .tooler backup)
 * - SAF binary file export (.tooler backup, stripped EXIF photo)
 * - Camera photo capture via FileProvider
 * - On-device ML Kit Latin OCR (offline, zero cloud uploads)
 * - Live Wi-Fi / Bluetooth RSSI Signal Meter
 */
class ToolerMediaToolsEngine(private val activity: Activity) {
    companion object {
        const val REQ_PICK_IMAGE = 9091
        const val REQ_CAPTURE_IMAGE = 9092
        const val REQ_SAVE_FILE = 9093
        const val REQ_PICK_FILE = 9094
        private const val MAX_FILE_BYTES = 24 * 1024 * 1024 // 24 MB safety guard
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingResult: MethodChannel.Result? = null
    private var pendingCaptureFile: File? = null
    private var pendingSaveBytes: ByteArray? = null
    private var activeBtScanCallback: ScanCallback? = null
    private val discoveredBleRssi = LinkedHashMap<String, Map<String, Any>>()

    private fun replacePending(result: MethodChannel.Result) {
        pendingResult?.success(mapOf("ok" to false, "cancelled" to true))
        pendingResult = result
    }

    fun pickImageBytes(result: MethodChannel.Result) {
        replacePending(result)
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
            }
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQ_PICK_IMAGE)
        } catch (e: Exception) {
            try {
                val fallback = Intent(Intent.ACTION_GET_CONTENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "image/*"
                }
                @Suppress("DEPRECATION")
                activity.startActivityForResult(fallback, REQ_PICK_IMAGE)
            } catch (e2: Exception) {
                pendingResult = null
                result.success(mapOf("ok" to false, "error" to (e2.message ?: "No image picker available")))
            }
        }
    }

    fun captureImageBytes(result: MethodChannel.Result) {
        replacePending(result)
        try {
            val dir = File(activity.cacheDir, "media_capture")
            if (!dir.exists()) dir.mkdirs()
            val outFile = File(dir, "tooler_capture_${System.currentTimeMillis()}.jpg")
            pendingCaptureFile = outFile
            val uri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.fileprovider",
                outFile
            )
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQ_CAPTURE_IMAGE)
        } catch (e: Exception) {
            pendingCaptureFile = null
            pendingResult = null
            result.success(mapOf("ok" to false, "error" to (e.message ?: "Camera capture unavailable")))
        }
    }

    fun saveBinaryFile(
        suggestedName: String,
        mimeType: String,
        bytes: ByteArray,
        result: MethodChannel.Result
    ) {
        replacePending(result)
        pendingSaveBytes = bytes
        try {
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = mimeType.ifBlank { "application/octet-stream" }
                putExtra(Intent.EXTRA_TITLE, suggestedName.ifBlank { "tooler_export.bin" })
            }
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQ_SAVE_FILE)
        } catch (e: Exception) {
            pendingSaveBytes = null
            pendingResult = null
            result.success(mapOf("ok" to false, "error" to (e.message ?: "Save picker unavailable")))
        }
    }

    fun pickBinaryFile(mimeTypes: List<String>, result: MethodChannel.Result) {
        replacePending(result)
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                if (mimeTypes.isNotEmpty()) {
                    putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
                }
            }
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQ_PICK_FILE)
        } catch (e: Exception) {
            pendingResult = null
            result.success(mapOf("ok" to false, "error" to (e.message ?: "File picker unavailable")))
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode !in setOf(REQ_PICK_IMAGE, REQ_CAPTURE_IMAGE, REQ_SAVE_FILE, REQ_PICK_FILE)) {
            return false
        }
        val cb = pendingResult
        pendingResult = null
        if (cb == null) return true

        when (requestCode) {
            REQ_PICK_IMAGE, REQ_PICK_FILE -> {
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    cb.success(mapOf("ok" to false, "cancelled" to true))
                    return true
                }
                readUriIntoResult(uri, cb)
            }
            REQ_CAPTURE_IMAGE -> {
                val file = pendingCaptureFile
                pendingCaptureFile = null
                if (resultCode != Activity.RESULT_OK || file == null || !file.exists() || file.length() == 0L) {
                    file?.delete()
                    cb.success(mapOf("ok" to false, "cancelled" to true))
                    return true
                }
                thread(isDaemon = true) {
                    try {
                        val bytes = file.readBytes()
                        val name = file.name
                        file.delete()
                        mainHandler.post {
                            cb.success(
                                mapOf(
                                    "ok" to true,
                                    "name" to name,
                                    "mimeType" to "image/jpeg",
                                    "bytes" to bytes
                                )
                            )
                        }
                    } catch (e: Exception) {
                        file.delete()
                        mainHandler.post {
                            cb.success(mapOf("ok" to false, "error" to (e.message ?: "Could not read photo")))
                        }
                    }
                }
            }
            REQ_SAVE_FILE -> {
                val uri = data?.data
                val bytes = pendingSaveBytes
                pendingSaveBytes = null
                if (resultCode != Activity.RESULT_OK || uri == null || bytes == null) {
                    cb.success(mapOf("ok" to false, "cancelled" to true))
                    return true
                }
                thread(isDaemon = true) {
                    try {
                        activity.contentResolver.openOutputStream(uri)?.use { out ->
                            out.write(bytes)
                            out.flush()
                        } ?: throw IllegalStateException("Output stream unavailable")
                        val displayName = resolveDisplayName(uri) ?: "export"
                        mainHandler.post {
                            cb.success(
                                mapOf(
                                    "ok" to true,
                                    "name" to displayName,
                                    "uri" to uri.toString(),
                                    "bytesWritten" to bytes.size
                                )
                            )
                        }
                    } catch (e: Exception) {
                        mainHandler.post {
                            cb.success(mapOf("ok" to false, "error" to (e.message ?: "Write failed")))
                        }
                    }
                }
            }
        }
        return true
    }

    private fun readUriIntoResult(uri: Uri, cb: MethodChannel.Result) {
        thread(isDaemon = true) {
            try {
                val cr = activity.contentResolver
                val mime = cr.getType(uri) ?: "application/octet-stream"
                val name = resolveDisplayName(uri) ?: "file"
                val bytes = cr.openInputStream(uri)?.use { input ->
                    val out = java.io.ByteArrayOutputStream()
                    val buf = ByteArray(16 * 1024)
                    var total = 0
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        total += n
                        if (total > MAX_FILE_BYTES) {
                            throw IllegalStateException("File exceeds 24 MB limit")
                        }
                        out.write(buf, 0, n)
                    }
                    out.toByteArray()
                } ?: throw IllegalStateException("Unable to open selected file")
                mainHandler.post {
                    cb.success(
                        mapOf(
                            "ok" to true,
                            "name" to name,
                            "mimeType" to mime,
                            "uri" to uri.toString(),
                            "bytes" to bytes
                        )
                    )
                }
            } catch (e: Exception) {
                mainHandler.post {
                    cb.success(mapOf("ok" to false, "error" to (e.message ?: "Could not read file")))
                }
            }
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        return try {
            activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    fun recognizeTextFromBytes(bytes: ByteArray, result: MethodChannel.Result) {
        thread(isDaemon = true) {
            try {
                val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                if (bitmap == null) {
                    mainHandler.post {
                        result.success(mapOf("ok" to false, "error" to "Could not decode image bytes"))
                    }
                    return@thread
                }
                val image = InputImage.fromBitmap(bitmap, 0)
                val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                recognizer.process(image)
                    .addOnSuccessListener { visionText ->
                        val blocks = visionText.textBlocks.map { block ->
                            val words = block.lines.flatMap { line ->
                                line.elements.map { it.text }
                            }
                            mapOf(
                                "text" to block.text,
                                "lines" to block.lines.map { it.text },
                                "words" to words
                            )
                        }
                        bitmap.recycle()
                        recognizer.close()
                        result.success(
                            mapOf(
                                "ok" to true,
                                "text" to visionText.text,
                                "blockCount" to blocks.size,
                                "blocks" to blocks
                            )
                        )
                    }
                    .addOnFailureListener { err ->
                        bitmap.recycle()
                        recognizer.close()
                        result.success(
                            mapOf(
                                "ok" to false,
                                "error" to (err.message ?: "On-device OCR failed")
                            )
                        )
                    }
            } catch (e: Throwable) {
                mainHandler.post {
                    result.success(mapOf("ok" to false, "error" to (e.message ?: "OCR unavailable")))
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    fun getSignalTelemetry(): Map<String, Any> {
        val ctx = activity.applicationContext
        val wifiInfoMap = HashMap<String, Any>()
        try {
            val wm = ctx.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val wifiEnabled = wm?.isWifiEnabled == true
            wifiInfoMap["enabled"] = wifiEnabled

            var rssi: Int? = null
            var linkSpeedMbps: Int? = null
            var freqMhz: Int? = null
            var ssid = ""

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && cm != null) {
                val active = cm.activeNetwork
                val caps = cm.getNetworkCapabilities(active)
                val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    caps?.transportInfo as? android.net.wifi.WifiInfo
                } else null
                if (info != null) {
                    rssi = info.rssi
                    linkSpeedMbps = info.linkSpeed
                    freqMhz = info.frequency
                    ssid = info.ssid?.replace("\"", "") ?: ""
                }
            }

            if (rssi == null && wm != null && wifiEnabled) {
                @Suppress("DEPRECATION")
                val info = wm.connectionInfo
                if (info != null && info.networkId != -1) {
                    rssi = info.rssi
                    linkSpeedMbps = info.linkSpeed
                    freqMhz = info.frequency
                    ssid = info.ssid?.replace("\"", "") ?: ""
                }
            }

            val band = when {
                freqMhz == null || freqMhz <= 0 -> "Unknown"
                freqMhz < 3000 -> "2.4 GHz"
                freqMhz < 5925 -> "5 GHz"
                else -> "6 GHz"
            }

            val cleanSsid = if (ssid == "<unknown ssid>") "Connected (Location off)" else ssid
            wifiInfoMap["connected"] = rssi != null && rssi > -126
            wifiInfoMap["rssiDbm"] = rssi ?: -127
            wifiInfoMap["linkSpeedMbps"] = linkSpeedMbps ?: 0
            wifiInfoMap["frequencyMhz"] = freqMhz ?: 0
            wifiInfoMap["band"] = band
            wifiInfoMap["ssid"] = cleanSsid
            wifiInfoMap["qualityPercent"] = if (rssi != null && rssi > -126) {
                (((rssi + 100).coerceIn(0, 60) / 60.0) * 100.0).toInt()
            } else 0
        } catch (e: Exception) {
            wifiInfoMap["enabled"] = false
            wifiInfoMap["connected"] = false
            wifiInfoMap["error"] = e.message ?: "Wi-Fi read error"
        }

        val btMap = HashMap<String, Any>()
        try {
            val btm = ctx.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            val adapter = btm?.adapter
            val hasConnectPerm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                ContextCompat.checkSelfPermission(ctx, Manifest.permission.BLUETOOTH_CONNECT) ==
                    PackageManager.PERMISSION_GRANTED
            } else true
            btMap["supported"] = adapter != null
            btMap["enabled"] = try { adapter?.isEnabled == true } catch (_: Exception) { false }
            btMap["permissionGranted"] = hasConnectPerm

            val pairedDevices = ArrayList<Map<String, Any>>()
            if (adapter != null && hasConnectPerm && adapter.isEnabled) {
                for (dev in adapter.bondedDevices.orEmpty().take(12)) {
                    pairedDevices.add(
                        mapOf(
                            "name" to (dev.name?.ifBlank { dev.address } ?: dev.address),
                            "address" to dev.address,
                            "type" to when (dev.type) {
                                1 -> "Classic"
                                2 -> "BLE"
                                3 -> "Dual"
                                else -> "BT"
                            }
                        )
                    )
                }
            }
            btMap["paired"] = pairedDevices
            btMap["bleDevices"] = synchronized(discoveredBleRssi) {
                discoveredBleRssi.values.take(15).toList()
            }
        } catch (e: Exception) {
            btMap["supported"] = false
            btMap["enabled"] = false
            btMap["error"] = e.message ?: "Bluetooth read error"
        }

        return mapOf(
            "wifi" to wifiInfoMap,
            "bluetooth" to btMap,
            "timestampMs" to System.currentTimeMillis()
        )
    }

    @SuppressLint("MissingPermission")
    fun startBleScan(): Boolean {
        val ctx = activity.applicationContext
        val hasScan = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.BLUETOOTH_SCAN) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
        }
        if (!hasScan) return false

        val btm = ctx.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val scanner = btm?.adapter?.bluetoothLeScanner ?: return false
        stopBleScan()
        synchronized(discoveredBleRssi) { discoveredBleRssi.clear() }
        val cb = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                val addr = result.device?.address ?: return
                val name = try { result.scanRecord?.deviceName ?: result.device?.name } catch (_: Exception) { null }
                synchronized(discoveredBleRssi) {
                    discoveredBleRssi[addr] = mapOf(
                        "name" to (name?.ifBlank { addr } ?: addr),
                        "address" to addr,
                        "rssiDbm" to result.rssi
                    )
                }
            }
        }
        return try {
            scanner.startScan(cb)
            activeBtScanCallback = cb
            mainHandler.postDelayed({ stopBleScan() }, 12_000L)
            true
        } catch (_: Exception) {
            false
        }
    }

    @SuppressLint("MissingPermission")
    fun stopBleScan() {
        val cb = activeBtScanCallback ?: return
        activeBtScanCallback = null
        try {
            val btm = activity.applicationContext.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            btm?.adapter?.bluetoothLeScanner?.stopScan(cb)
        } catch (_: Exception) {}
    }

    fun cleanup() {
        stopBleScan()
        pendingSaveBytes = null
        pendingCaptureFile?.delete()
        pendingCaptureFile = null
    }
}
