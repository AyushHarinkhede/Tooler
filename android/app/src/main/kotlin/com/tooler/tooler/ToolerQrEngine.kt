package com.tooler.tooler

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.ImageReader
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.MediaStore
import android.util.Size
import android.view.Surface
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.LuminanceSource
import com.google.zxing.MultiFormatReader
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.Result
import com.google.zxing.common.GlobalHistogramBinarizer
import com.google.zxing.common.HybridBinarizer
import io.flutter.plugin.common.EventChannel
import io.flutter.view.TextureRegistry
import java.io.File
import java.io.FileOutputStream
import java.util.EnumMap
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * TOOLER HARDWARE QR & BARCODE SCANNER / EXPORT ENGINE
 * ---------------------------------------------------------------------------
 * - Live Camera2 preview via Flutter SurfaceTexture + ImageReader YUV analyzer
 * - Offline ZXing MultiFormatReader (QR, Aztec, DataMatrix, PDF417, EAN, UPC, Code128...)
 * - Supports inverted dark-mode QRs & rotated 1D barcodes
 * - Hardware torch control, camera flip (Back/Front), and optical/digital zoom
 * - Gallery image QR decoder + custom center logo image importer
 * - High-res PNG Share (FileProvider), Save to App Storage, and MediaStore Gallery export
 */
class ToolerQrEngine(
    private val activity: Activity,
    private val textureRegistry: TextureRegistry
) {
    companion object {
        const val REQ_CAMERA_PERM = 9060
        const val REQ_SCAN_GALLERY = 9061
        const val REQ_PICK_LOGO = 9062
    }

    private val context: Context = activity.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())

    var eventSink: EventChannel.EventSink? = null

    private var pendingPermissionCallback: ((Boolean) -> Unit)? = null
    private var pendingGalleryScanCallback: ((Map<String, Any>) -> Unit)? = null
    private var pendingLogoPickCallback: ((Map<String, Any>) -> Unit)? = null

    // Camera2 preview & YUV analysis pipeline
    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null
    private var cameraDevice: CameraDevice? = null
    private var cameraSession: CameraCaptureSession? = null
    private var previewBuilder: CaptureRequest.Builder? = null
    private var previewTextureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var previewSurface: Surface? = null
    private var imageReader: ImageReader? = null

    private var activeCameraId: String? = null
    private var activeFacing: String = "back"
    private var torchEnabled: Boolean = false
    private var hasFlash: Boolean = false
    private var currentZoom: Float = 1.0f
    private var maxZoom: Float = 4.0f
    private var sensorActiveRect: Rect? = null

    private val isDecodingFrame = AtomicBoolean(false)
    private val isScannerPaused = AtomicBoolean(false)
    @Volatile
    private var lastAnalyzeMs: Long = 0L
    @Volatile
    private var lastDecodedText: String = ""
    @Volatile
    private var lastDecodedMs: Long = 0L
    private var frameCounter: Int = 0

    private val zxingHints: Map<DecodeHintType, Any> by lazy {
        EnumMap<DecodeHintType, Any>(DecodeHintType::class.java).apply {
            put(DecodeHintType.TRY_HARDER, true)
            put(
                DecodeHintType.POSSIBLE_FORMATS,
                listOf(
                    BarcodeFormat.QR_CODE,
                    BarcodeFormat.AZTEC,
                    BarcodeFormat.DATA_MATRIX,
                    BarcodeFormat.PDF_417,
                    BarcodeFormat.EAN_13,
                    BarcodeFormat.EAN_8,
                    BarcodeFormat.UPC_A,
                    BarcodeFormat.UPC_E,
                    BarcodeFormat.CODE_128,
                    BarcodeFormat.CODE_39,
                    BarcodeFormat.CODE_93,
                    BarcodeFormat.ITF,
                    BarcodeFormat.CODABAR
                )
            )
        }
    }

    private val reader = MultiFormatReader().apply {
        setHints(zxingHints)
    }

    fun handlePermissionResult(requestCode: Int, granted: Boolean): Boolean {
        if (requestCode != REQ_CAMERA_PERM) return false
        val cb = pendingPermissionCallback
        pendingPermissionCallback = null
        cb?.invoke(granted)
        return true
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQ_SCAN_GALLERY) {
            val cb = pendingGalleryScanCallback
            pendingGalleryScanCallback = null
            if (cb == null) return true
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                cb(hashMapOf("ok" to false, "cancelled" to true))
                return true
            }
            val uri = data.data!!
            decodeUriWithZxing(uri, cb)
            return true
        }
        if (requestCode == REQ_PICK_LOGO) {
            val cb = pendingLogoPickCallback
            pendingLogoPickCallback = null
            if (cb == null) return true
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                cb(hashMapOf("ok" to false, "cancelled" to true))
                return true
            }
            val uri = data.data!!
            importLogoImage(uri, cb)
            return true
        }
        return false
    }

    @SuppressLint("MissingPermission")
    fun startScanner(
        facing: String,
        enableTorch: Boolean,
        callback: (Map<String, Any>) -> Unit
    ) {
        val hasPerm = ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        if (!hasPerm) {
            pendingPermissionCallback = { granted ->
                if (granted) {
                    startScannerInternal(facing, enableTorch, callback)
                } else {
                    callback(hashMapOf("ok" to false, "error" to "Camera permission denied"))
                }
            }
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.CAMERA),
                REQ_CAMERA_PERM
            )
            return
        }
        startScannerInternal(facing, enableTorch, callback)
    }

    @SuppressLint("MissingPermission")
    private fun startScannerInternal(
        facing: String,
        enableTorch: Boolean,
        callback: (Map<String, Any>) -> Unit
    ) {
        stopScanner()
        isScannerPaused.set(false)
        lastDecodedText = ""
        lastDecodedMs = 0L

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
                callback(hashMapOf("ok" to false, "error" to "No $facing camera available"))
                return
            }

            activeCameraId = selectedId
            activeFacing = if (wantFront) "front" else "back"
            hasFlash = chosenChars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            torchEnabled = !wantFront && hasFlash && enableTorch
            sensorActiveRect = chosenChars.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
            maxZoom = (chosenChars.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 4.0f)
                .coerceIn(1.0f, 8.0f)
            currentZoom = 1.0f

            val streamMap = chosenChars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            val previewSizes = streamMap?.getOutputSizes(SurfaceTexture::class.java)
            val previewSize = previewSizes
                ?.filter { it.width in 640..1280 && it.height in 480..960 }
                ?.maxByOrNull { it.width * it.height }
                ?: previewSizes?.minByOrNull { abs(it.width * it.height - 921600) }
                ?: Size(1280, 720)

            val yuvSizes = streamMap?.getOutputSizes(ImageFormat.YUV_420_888)
            val analysisSize = yuvSizes
                ?.filter { it.width in 640..1280 && it.height in 480..960 }
                ?.minByOrNull { abs(it.width * it.height - 614400) }
                ?: Size(640, 480)

            val entry = textureRegistry.createSurfaceTexture()
            val surfaceTexture = entry.surfaceTexture()
            surfaceTexture.setDefaultBufferSize(previewSize.width, previewSize.height)
            val pSurface = Surface(surfaceTexture)
            previewTextureEntry = entry
            previewSurface = pSurface

            val ht = HandlerThread("ToolerQrScanner").apply { start() }
            cameraThread = ht
            val handler = Handler(ht.looper)
            cameraHandler = handler

            val readerInstance = ImageReader.newInstance(
                analysisSize.width,
                analysisSize.height,
                ImageFormat.YUV_420_888,
                2
            )
            readerInstance.setOnImageAvailableListener({ ir ->
                val img = try { ir.acquireLatestImage() } catch (_: Exception) { null } ?: return@setOnImageAvailableListener
                try {
                    if (isScannerPaused.get()) return@setOnImageAvailableListener
                    val nowMs = SystemClock.elapsedRealtime()
                    if (nowMs - lastAnalyzeMs < 110L) return@setOnImageAvailableListener
                    if (!isDecodingFrame.compareAndSet(false, true)) return@setOnImageAvailableListener
                    lastAnalyzeMs = nowMs

                    val plane = img.planes[0]
                    val w = img.width
                    val h = img.height
                    val yBytes = extractLuminanceBytes(plane.buffer, w, h, plane.rowStride, plane.pixelStride)
                    isDecodingFrame.set(true)

                    val step = frameCounter++
                    val decoded = decodeYuvLuminance(yBytes, w, h, tryRotated = (step % 2 == 1), tryInverted = (step % 3 == 2))
                    if (decoded != null) {
                        val rawText = decoded.text ?: ""
                        if (rawText.isNotEmpty() &&
                            (rawText != lastDecodedText || nowMs - lastDecodedMs > 2200L)
                        ) {
                            lastDecodedText = rawText
                            lastDecodedMs = nowMs
                            vibrateScanTick()
                            mainHandler.post {
                                eventSink?.success(
                                    hashMapOf(
                                        "event" to "qr_detected",
                                        "rawValue" to rawText,
                                        "format" to decoded.barcodeFormat.name,
                                        "timestamp" to System.currentTimeMillis()
                                    )
                                )
                            }
                        }
                    }
                } catch (_: Exception) {
                } finally {
                    try { img.close() } catch (_: Exception) {}
                    isDecodingFrame.set(false)
                }
            }, handler)
            imageReader = readerInstance

            val sensorOri = chosenChars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90

            cm.openCamera(
                selectedId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(device: CameraDevice) {
                        cameraDevice = device
                        try {
                            val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                                addTarget(pSurface)
                                addTarget(readerInstance.surface)
                                set(
                                    CaptureRequest.CONTROL_AF_MODE,
                                    CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE
                                )
                                set(
                                    CaptureRequest.CONTROL_AE_MODE,
                                    CaptureRequest.CONTROL_AE_MODE_ON
                                )
                                set(
                                    CaptureRequest.FLASH_MODE,
                                    if (torchEnabled) CaptureRequest.FLASH_MODE_TORCH else CaptureRequest.FLASH_MODE_OFF
                                )
                            }
                            previewBuilder = builder
                            @Suppress("DEPRECATION")
                            device.createCaptureSession(
                                listOf(pSurface, readerInstance.surface),
                                object : CameraCaptureSession.StateCallback() {
                                    override fun onConfigured(session: CameraCaptureSession) {
                                        cameraSession = session
                                        try {
                                            session.setRepeatingRequest(builder.build(), null, handler)
                                            mainHandler.post {
                                                callback(
                                                    hashMapOf(
                                                        "ok" to true,
                                                        "textureId" to entry.id(),
                                                        "width" to previewSize.width,
                                                        "height" to previewSize.height,
                                                        "sensorOrientation" to sensorOri,
                                                        "facing" to activeFacing,
                                                        "hasFlash" to hasFlash,
                                                        "torch" to torchEnabled,
                                                        "maxZoom" to maxZoom.toDouble()
                                                    )
                                                )
                                            }
                                        } catch (e: Exception) {
                                            stopScanner()
                                            mainHandler.post {
                                                callback(hashMapOf("ok" to false, "error" to (e.message ?: "Preview failed")))
                                            }
                                        }
                                    }

                                    override fun onConfigureFailed(session: CameraCaptureSession) {
                                        stopScanner()
                                        mainHandler.post {
                                            callback(hashMapOf("ok" to false, "error" to "Camera session configure failed"))
                                        }
                                    }
                                },
                                handler
                            )
                        } catch (e: Exception) {
                            stopScanner()
                            mainHandler.post {
                                callback(hashMapOf("ok" to false, "error" to (e.message ?: "Scanner start error")))
                            }
                        }
                    }

                    override fun onDisconnected(device: CameraDevice) {
                        stopScanner()
                    }

                    override fun onError(device: CameraDevice, error: Int) {
                        stopScanner()
                        mainHandler.post {
                            callback(hashMapOf("ok" to false, "error" to "Camera error ($error)"))
                        }
                    }
                },
                handler
            )
        } catch (e: Exception) {
            stopScanner()
            callback(hashMapOf("ok" to false, "error" to (e.message ?: "Unable to start scanner")))
        }
    }

    fun setScannerPaused(paused: Boolean) {
        isScannerPaused.set(paused)
        if (!paused) {
            lastDecodedText = ""
            lastDecodedMs = 0L
        }
    }

    fun resetDedupeCooldown() {
        lastDecodedText = ""
        lastDecodedMs = 0L
    }

    fun setTorch(enabled: Boolean): Boolean {
        val builder = previewBuilder ?: return false
        val session = cameraSession ?: return false
        val handler = cameraHandler
        if (!hasFlash || activeFacing == "front") return false
        return try {
            torchEnabled = enabled
            builder.set(
                CaptureRequest.FLASH_MODE,
                if (enabled) CaptureRequest.FLASH_MODE_TORCH else CaptureRequest.FLASH_MODE_OFF
            )
            session.setRepeatingRequest(builder.build(), null, handler)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun setZoom(zoom: Float): Float {
        val builder = previewBuilder ?: return currentZoom
        val session = cameraSession ?: return currentZoom
        val handler = cameraHandler
        val active = sensorActiveRect ?: return currentZoom
        val clamped = zoom.coerceIn(1.0f, maxZoom)
        return try {
            val cropW = (active.width() / clamped).roundToInt()
            val cropH = (active.height() / clamped).roundToInt()
            val left = active.left + (active.width() - cropW) / 2
            val top = active.top + (active.height() - cropH) / 2
            val crop = Rect(left, top, left + cropW, top + cropH)
            builder.set(CaptureRequest.SCALER_CROP_REGION, crop)
            session.setRepeatingRequest(builder.build(), null, handler)
            currentZoom = clamped
            clamped
        } catch (_: Exception) {
            currentZoom
        }
    }

    fun stopScanner() {
        try {
            if (torchEnabled && previewBuilder != null && cameraSession != null) {
                previewBuilder?.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_OFF)
                cameraSession?.setRepeatingRequest(previewBuilder!!.build(), null, cameraHandler)
            }
        } catch (_: Exception) {}
        torchEnabled = false
        previewBuilder = null
        try { cameraSession?.close() } catch (_: Exception) {}
        cameraSession = null
        try { cameraDevice?.close() } catch (_: Exception) {}
        cameraDevice = null
        try { imageReader?.close() } catch (_: Exception) {}
        imageReader = null
        try { previewSurface?.release() } catch (_: Exception) {}
        previewSurface = null
        try { previewTextureEntry?.release() } catch (_: Exception) {}
        previewTextureEntry = null
        try { cameraThread?.quitSafely() } catch (_: Exception) {}
        cameraThread = null
        cameraHandler = null
        isDecodingFrame.set(false)
    }

    fun launchGalleryScanPicker(callback: (Map<String, Any>) -> Unit) {
        pendingGalleryScanCallback?.invoke(hashMapOf("ok" to false, "cancelled" to true))
        pendingGalleryScanCallback = callback
        launchImagePicker(REQ_SCAN_GALLERY) {
            pendingGalleryScanCallback = null
            callback(hashMapOf("ok" to false, "error" to "Unable to open gallery"))
        }
    }

    fun launchLogoPicker(callback: (Map<String, Any>) -> Unit) {
        pendingLogoPickCallback?.invoke(hashMapOf("ok" to false, "cancelled" to true))
        pendingLogoPickCallback = callback
        launchImagePicker(REQ_PICK_LOGO) {
            pendingLogoPickCallback = null
            callback(hashMapOf("ok" to false, "error" to "Unable to pick image"))
        }
    }

    private fun launchImagePicker(requestCode: Int, onFail: () -> Unit) {
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
            }
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, requestCode)
        } catch (_: Exception) {
            try {
                val fallback = Intent(Intent.ACTION_GET_CONTENT).apply {
                    type = "image/*"
                    addCategory(Intent.CATEGORY_OPENABLE)
                }
                @Suppress("DEPRECATION")
                activity.startActivityForResult(fallback, requestCode)
            } catch (_: Exception) {
                onFail()
            }
        }
    }

    private fun decodeUriWithZxing(uri: Uri, callback: (Map<String, Any>) -> Unit) {
        thread(name = "ToolerQrGalleryDecode", isDaemon = true) {
            var tempPath = ""
            try {
                // Save resized temp file in cache for optional cloud API fallback
                val rawBytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
                if (rawBytes == null || rawBytes.isEmpty()) {
                    mainHandler.post {
                        callback(hashMapOf("ok" to false, "error" to "Could not read selected image"))
                    }
                    return@thread
                }

                val optsBounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, optsBounds)
                var sample = 1
                val maxEdge = max(optsBounds.outWidth, optsBounds.outHeight)
                while (maxEdge / sample > 1600) {
                    sample *= 2
                }
                val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sample }
                val bmp = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, decodeOpts)
                if (bmp == null) {
                    mainHandler.post {
                        callback(hashMapOf("ok" to false, "error" to "Invalid image format"))
                    }
                    return@thread
                }

                val qrCacheDir = File(context.cacheDir, "shared_qr").apply { if (!exists()) mkdirs() }
                val tmpFile = File(qrCacheDir, "scan_upload_${System.currentTimeMillis()}.png")
                FileOutputStream(tmpFile).use { out ->
                    bmp.compress(Bitmap.CompressFormat.PNG, 92, out)
                }
                tempPath = tmpFile.absolutePath

                var res = decodeBitmapWithZxing(bmp)
                if (res == null) {
                    // Try 90-degree rotated bitmap as fallback for 1D/angled codes
                    val m = Matrix().apply { postRotate(90f) }
                    val rot = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
                    res = decodeBitmapWithZxing(rot)
                    rot.recycle()
                }
                bmp.recycle()

                if (res != null) {
                    vibrateScanTick()
                    mainHandler.post {
                        callback(
                            hashMapOf(
                                "ok" to true,
                                "rawValue" to (res.text ?: ""),
                                "format" to res.barcodeFormat.name,
                                "tempImagePath" to tempPath
                            )
                        )
                    }
                } else {
                    mainHandler.post {
                        callback(
                            hashMapOf(
                                "ok" to false,
                                "error" to "No readable QR/barcode detected offline",
                                "tempImagePath" to tempPath
                            )
                        )
                    }
                }
            } catch (e: Exception) {
                mainHandler.post {
                    callback(
                        hashMapOf(
                            "ok" to false,
                            "error" to (e.message ?: "Image scan failed"),
                            "tempImagePath" to tempPath
                        )
                    )
                }
            }
        }
    }

    private fun decodeBitmapWithZxing(bmp: Bitmap): Result? {
        val w = bmp.width
        val h = bmp.height
        val pixels = IntArray(w * h)
        bmp.getPixels(pixels, 0, w, 0, 0, w, h)
        val source = RGBLuminanceSource(w, h, pixels)
        return tryDecodeLuminance(source, allowInverted = true)
    }

    private fun importLogoImage(uri: Uri, callback: (Map<String, Any>) -> Unit) {
        thread(name = "ToolerQrLogoImport", isDaemon = true) {
            try {
                val rawBytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
                if (rawBytes == null || rawBytes.isEmpty()) {
                    mainHandler.post { callback(hashMapOf("ok" to false, "error" to "Empty image")) }
                    return@thread
                }
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, bounds)
                var sample = 1
                while (max(bounds.outWidth, bounds.outHeight) / sample > 512) {
                    sample *= 2
                }
                val decoded = BitmapFactory.decodeByteArray(
                    rawBytes,
                    0,
                    rawBytes.size,
                    BitmapFactory.Options().apply { inSampleSize = sample }
                )
                if (decoded == null) {
                    mainHandler.post { callback(hashMapOf("ok" to false, "error" to "Unsupported image")) }
                    return@thread
                }
                val logoDir = File(context.filesDir, "qr_logos").apply { if (!exists()) mkdirs() }
                val dest = File(logoDir, "logo_${System.currentTimeMillis()}.png")
                FileOutputStream(dest).use { out ->
                    decoded.compress(Bitmap.CompressFormat.PNG, 95, out)
                }
                decoded.recycle()
                mainHandler.post {
                    callback(hashMapOf("ok" to true, "path" to dest.absolutePath))
                }
            } catch (e: Exception) {
                mainHandler.post {
                    callback(hashMapOf("ok" to false, "error" to (e.message ?: "Logo import failed")))
                }
            }
        }
    }

    fun shareQrPng(pngBytes: ByteArray, fileName: String): Map<String, Any> {
        return try {
            val cleanName = sanitizePngName(fileName)
            val dir = File(context.cacheDir, "shared_qr").apply { if (!exists()) mkdirs() }
            val outFile = File(dir, cleanName)
            FileOutputStream(outFile).use { it.write(pngBytes) }

            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                outFile
            )
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(sendIntent, "Share QR Code").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(chooser)
            hashMapOf("ok" to true, "path" to outFile.absolutePath)
        } catch (e: Exception) {
            hashMapOf("ok" to false, "error" to (e.message ?: "Share failed"))
        }
    }

    fun saveQrToAppStorage(pngBytes: ByteArray, fileName: String): Map<String, Any> {
        return try {
            val cleanName = sanitizePngName(fileName)
            val dir = File(context.filesDir, "saved_qr").apply { if (!exists()) mkdirs() }
            val outFile = File(dir, cleanName)
            FileOutputStream(outFile).use { it.write(pngBytes) }
            hashMapOf("ok" to true, "path" to outFile.absolutePath, "fileName" to cleanName)
        } catch (e: Exception) {
            hashMapOf("ok" to false, "error" to (e.message ?: "Save failed"))
        }
    }

    fun saveQrToGallery(pngBytes: ByteArray, fileName: String): Map<String, Any> {
        val cleanName = sanitizePngName(fileName)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, cleanName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    put(
                        MediaStore.Images.Media.RELATIVE_PATH,
                        "${Environment.DIRECTORY_PICTURES}/Tooler QR"
                    )
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val resolver = context.contentResolver
                val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: return hashMapOf("ok" to false, "error" to "MediaStore insert failed")
                resolver.openOutputStream(uri)?.use { out ->
                    out.write(pngBytes)
                } ?: return hashMapOf("ok" to false, "error" to "Unable to write gallery image")
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                val resolvedPath = try {
                    resolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA), null, null, null)?.use { c ->
                        val idx = c.getColumnIndex(MediaStore.MediaColumns.DATA)
                        if (idx >= 0 && c.moveToFirst()) c.getString(idx) else null
                    }
                } catch (_: Exception) { null }
                if (!resolvedPath.isNullOrBlank()) {
                    MediaScannerConnection.scanFile(
                        context,
                        arrayOf(resolvedPath),
                        arrayOf("image/png"),
                        null
                    )
                }
                hashMapOf(
                    "ok" to true,
                    "location" to "Pictures/Tooler QR/$cleanName",
                    "uri" to uri.toString()
                )
            } else {
                @Suppress("DEPRECATION")
                val picsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
                val qrDir = File(picsDir, "Tooler QR")
                if (!qrDir.exists()) qrDir.mkdirs()
                val outFile = File(qrDir, cleanName)
                FileOutputStream(outFile).use { it.write(pngBytes) }
                MediaScannerConnection.scanFile(
                    context,
                    arrayOf(outFile.absolutePath),
                    arrayOf("image/png"),
                    null
                )
                hashMapOf("ok" to true, "location" to outFile.absolutePath)
            }
        } catch (e: Exception) {
            hashMapOf("ok" to false, "error" to (e.message ?: "Gallery export failed"))
        }
    }

    private fun extractLuminanceBytes(
        buffer: java.nio.ByteBuffer,
        width: Int,
        height: Int,
        rowStride: Int,
        pixelStride: Int
    ): ByteArray {
        val out = ByteArray(width * height)
        buffer.rewind()
        if (pixelStride == 1 && rowStride == width) {
            buffer.get(out, 0, min(out.size, buffer.remaining()))
            return out
        }
        val row = ByteArray(rowStride)
        for (y in 0 until height) {
            val len = min(rowStride, buffer.remaining())
            if (len <= 0) break
            buffer.get(row, 0, len)
            if (pixelStride == 1) {
                System.arraycopy(row, 0, out, y * width, min(width, len))
            } else {
                val outOff = y * width
                for (x in 0 until width) {
                    val idx = x * pixelStride
                    if (idx < len) out[outOff + x] = row[idx]
                }
            }
        }
        return out
    }

    private fun decodeYuvLuminance(
        yBytes: ByteArray,
        width: Int,
        height: Int,
        tryRotated: Boolean,
        tryInverted: Boolean
    ): Result? {
        val source = PlanarYUVLuminanceSource(yBytes, width, height, 0, 0, width, height, false)
        val direct = tryDecodeLuminance(source, allowInverted = tryInverted)
        if (direct != null) return direct

        if (tryRotated) {
            val rot = ByteArray(width * height)
            for (y in 0 until height) {
                for (x in 0 until width) {
                    rot[x * height + (height - y - 1)] = yBytes[y * width + x]
                }
            }
            val rotSrc = PlanarYUVLuminanceSource(rot, height, width, 0, 0, height, width, false)
            return tryDecodeLuminance(rotSrc, allowInverted = false)
        }
        return null
    }

    private fun tryDecodeLuminance(source: LuminanceSource, allowInverted: Boolean): Result? {
        val candidates = ArrayList<LuminanceSource>(2).apply {
            add(source)
            if (allowInverted && source.isCropSupported) {
                add(source.invert())
            } else if (allowInverted) {
                add(source.invert())
            }
        }
        for (src in candidates) {
            try {
                reader.reset()
                return reader.decodeWithState(BinaryBitmap(HybridBinarizer(src)))
            } catch (_: Exception) {}
            try {
                reader.reset()
                return reader.decodeWithState(BinaryBitmap(GlobalHistogramBinarizer(src)))
            } catch (_: Exception) {}
        }
        return null
    }

    private fun sanitizePngName(raw: String): String {
        val cleaned = raw.trim().replace(Regex("""[^\w.\-]"""), "_")
        val base = if (cleaned.isEmpty()) "Tooler_QR_${System.currentTimeMillis()}" else cleaned
        return if (base.lowercase(Locale.US).endsWith(".png")) base else "$base.png"
    }

    private fun vibrateScanTick() {
        try {
            val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            if (!vib.hasVibrator()) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vib.vibrate(VibrationEffect.createOneShot(45, VibrationEffect.DEFAULT_AMPLITUDE))
            } else {
                @Suppress("DEPRECATION")
                vib.vibrate(45)
            }
        } catch (_: Exception) {}
    }
}
