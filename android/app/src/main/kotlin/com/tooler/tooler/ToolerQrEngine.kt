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
import android.hardware.camera2.params.MeteringRectangle
import android.media.ExifInterface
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
import android.view.WindowManager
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
import java.io.ByteArrayInputStream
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
    @Volatile
    private var pendingSingleFrameCallback: ((Map<String, Any>) -> Unit)? = null

    // Camera2 preview & YUV analysis pipeline
    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null
    private var cameraDevice: CameraDevice? = null
    private var cameraSession: CameraCaptureSession? = null
    private var previewBuilder: CaptureRequest.Builder? = null
    private var previewProducer: TextureRegistry.SurfaceProducer? = null
    private var previewSurface: Surface? = null
    private var imageReader: ImageReader? = null

    private var activeCameraId: String? = null
    private var activeFacing: String = "back"
    private var torchEnabled: Boolean = false
    private var hasFlash: Boolean = false
    private var currentZoom: Float = 1.0f
    private var maxZoom: Float = 4.0f
    private var sensorActiveRect: Rect? = null
    private var sensorOrientationDeg: Int = 90
    private var maxAfRegions: Int = 0
    private var maxAeRegions: Int = 0
    private var currentCropRect: Rect? = null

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
            put(DecodeHintType.CHARACTER_SET, "UTF-8")
            put(DecodeHintType.ALSO_INVERTED, true)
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
            currentCropRect = sensorActiveRect
            sensorOrientationDeg = chosenChars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
            maxAfRegions = chosenChars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0
            maxAeRegions = chosenChars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0
            maxZoom = (chosenChars.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 4.0f)
                .coerceIn(1.0f, 8.0f)
            currentZoom = 1.0f

            val streamMap = chosenChars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            val previewSizes = streamMap?.getOutputSizes(SurfaceTexture::class.java)?.toList().orEmpty()
            val previewSize = previewSizes
                .filter { it.width in 640..1440 && it.height in 480..1080 }
                .minWithOrNull(
                    compareBy<Size> { abs((it.width.toDouble() / it.height.toDouble()) - (4.0 / 3.0)) }
                        .thenByDescending { it.width * it.height }
                )
                ?: previewSizes.minByOrNull { abs(it.width * it.height - 921600) }
                ?: Size(1280, 960)

            val yuvSizes = streamMap?.getOutputSizes(ImageFormat.YUV_420_888)?.toList().orEmpty()
            val targetAspect = previewSize.width.toDouble() / previewSize.height.toDouble()
            val analysisSize = yuvSizes
                .filter { it.width in 800..1440 && it.height in 600..1080 }
                .minWithOrNull(
                    compareBy<Size> { abs((it.width.toDouble() / it.height.toDouble()) - targetAspect) }
                        .thenBy { abs(it.width * it.height - 1228800) }
                )
                ?: yuvSizes.filter { it.width in 640..1280 && it.height in 480..960 }
                    .maxByOrNull { it.width * it.height }
                ?: Size(1280, 720)

            val producer = textureRegistry.createSurfaceProducer()
            producer.setSize(previewSize.width, previewSize.height)
            val pSurface = producer.getSurface()
            previewProducer = producer
            previewSurface = pSurface
            val handlesCropAndRotation = producer.handlesCropAndRotation()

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
                    val singleCb = pendingSingleFrameCallback
                    if (singleCb != null) {
                        pendingSingleFrameCallback = null
                        val plane = img.planes[0]
                        val w = img.width
                        val h = img.height
                        val yBytes = extractLuminanceBytes(plane.buffer, w, h, plane.rowStride, plane.pixelStride)
                        handleSingleFrameCapture(yBytes, w, h, singleCb)
                        return@setOnImageAvailableListener
                    }

                    if (isScannerPaused.get()) return@setOnImageAvailableListener
                    val nowMs = SystemClock.elapsedRealtime()
                    if (nowMs - lastAnalyzeMs < 75L) return@setOnImageAvailableListener
                    if (!isDecodingFrame.compareAndSet(false, true)) return@setOnImageAvailableListener
                    lastAnalyzeMs = nowMs

                    val plane = img.planes[0]
                    val w = img.width
                    val h = img.height
                    val yBytes = extractLuminanceBytes(plane.buffer, w, h, plane.rowStride, plane.pixelStride)

                    val step = frameCounter++
                    val decoded = decodeYuvLuminance(
                        yBytes = yBytes,
                        width = w,
                        height = h,
                        tryRotated = (step % 2 == 1),
                        tryInverted = (step % 3 == 2),
                        tryEnhanced = (step % 4 == 3)
                    )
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

            val sensorOri = sensorOrientationDeg
            val displayRotationDeg = getDisplayRotationDegrees()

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
                                                        "textureId" to producer.id(),
                                                        "width" to previewSize.width,
                                                        "height" to previewSize.height,
                                                        "sensorOrientation" to sensorOri,
                                                        "displayRotation" to displayRotationDeg,
                                                        "handlesCropAndRotation" to handlesCropAndRotation,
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

    fun getDisplayRotationDegrees(): Int {
        return try {
            val rot = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                activity.display?.rotation ?: Surface.ROTATION_0
            } else {
                @Suppress("DEPRECATION")
                (activity.getSystemService(Context.WINDOW_SERVICE) as? WindowManager)?.defaultDisplay?.rotation
                    ?: Surface.ROTATION_0
            }
            when (rot) {
                Surface.ROTATION_90 -> 90
                Surface.ROTATION_180 -> 180
                Surface.ROTATION_270 -> 270
                else -> 0
            }
        } catch (_: Exception) {
            0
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
            currentCropRect = crop
            builder.set(CaptureRequest.SCALER_CROP_REGION, crop)
            session.setRepeatingRequest(builder.build(), null, handler)
            currentZoom = clamped
            clamped
        } catch (_: Exception) {
            currentZoom
        }
    }

    fun focusAtPoint(normX: Float, normY: Float): Boolean {
        val builder = previewBuilder ?: return false
        val session = cameraSession ?: return false
        val handler = cameraHandler ?: return false
        val rect = currentCropRect ?: sensorActiveRect ?: return false
        return try {
            val nx = (if (activeFacing == "front") 1f - normX else normX).coerceIn(0.05f, 0.95f)
            val ny = normY.coerceIn(0.05f, 0.95f)
            val dispRot = getDisplayRotationDegrees()
            val compAngle = if (activeFacing == "front") {
                (sensorOrientationDeg + dispRot) % 360
            } else {
                (sensorOrientationDeg - dispRot + 360) % 360
            }
            val (sx, sy) = when (compAngle) {
                90 -> ny to (1f - nx)
                180 -> (1f - nx) to (1f - ny)
                270 -> (1f - ny) to nx
                else -> nx to ny
            }
            val cx = rect.left + (sx * rect.width()).roundToInt()
            val cy = rect.top + (sy * rect.height()).roundToInt()
            val halfW = max(80, rect.width() / 10)
            val halfH = max(80, rect.height() / 10)
            val focusRect = Rect(
                (cx - halfW).coerceIn(rect.left, rect.right - 2),
                (cy - halfH).coerceIn(rect.top, rect.bottom - 2),
                (cx + halfW).coerceIn(rect.left + 2, rect.right),
                (cy + halfH).coerceIn(rect.top + 2, rect.bottom)
            )
            val region = arrayOf(MeteringRectangle(focusRect, MeteringRectangle.METERING_WEIGHT_MAX - 1))
            if (maxAfRegions > 0) {
                builder.set(CaptureRequest.CONTROL_AF_REGIONS, region)
            }
            if (maxAeRegions > 0) {
                builder.set(CaptureRequest.CONTROL_AE_REGIONS, region)
            }
            builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_AUTO)
            builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CaptureRequest.CONTROL_AF_TRIGGER_START)
            session.capture(builder.build(), null, handler)
            builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CaptureRequest.CONTROL_AF_TRIGGER_IDLE)
            builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
            session.setRepeatingRequest(builder.build(), null, handler)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun captureSingleFrame(callback: (Map<String, Any>) -> Unit) {
        if (cameraDevice == null || imageReader == null) {
            callback(hashMapOf("ok" to false, "error" to "Camera not running"))
            return
        }
        pendingSingleFrameCallback?.invoke(hashMapOf("ok" to false, "cancelled" to true))
        pendingSingleFrameCallback = callback
    }

    private fun handleSingleFrameCapture(
        yBytes: ByteArray,
        width: Int,
        height: Int,
        callback: (Map<String, Any>) -> Unit
    ) {
        thread(name = "ToolerQrSingleShot", isDaemon = true) {
            var tempPath = ""
            try {
                val qrCacheDir = File(context.cacheDir, "shared_qr").apply { if (!exists()) mkdirs() }
                val tmpFile = File(qrCacheDir, "frame_capture_${System.currentTimeMillis()}.png")
                val argb = IntArray(width * height)
                for (i in yBytes.indices) {
                    val v = yBytes[i].toInt() and 0xFF
                    argb[i] = (0xFF shl 24) or (v shl 16) or (v shl 8) or v
                }
                val rawBmp = Bitmap.createBitmap(argb, width, height, Bitmap.Config.ARGB_8888)
                val rotDeg = (sensorOrientationDeg - getDisplayRotationDegrees() + 360) % 360
                val outBmp = if (rotDeg != 0) {
                    val m = Matrix().apply { postRotate(rotDeg.toFloat()) }
                    Bitmap.createBitmap(rawBmp, 0, 0, rawBmp.width, rawBmp.height, m, true).also {
                        rawBmp.recycle()
                    }
                } else {
                    rawBmp
                }
                FileOutputStream(tmpFile).use { out ->
                    outBmp.compress(Bitmap.CompressFormat.PNG, 92, out)
                }
                tempPath = tmpFile.absolutePath

                val decoded = decodeYuvLuminance(
                    yBytes = yBytes,
                    width = width,
                    height = height,
                    tryRotated = true,
                    tryInverted = true,
                    tryEnhanced = true
                ) ?: decodeBitmapMultiPass(outBmp)
                outBmp.recycle()

                if (decoded != null && !decoded.text.isNullOrEmpty()) {
                    vibrateScanTick()
                    mainHandler.post {
                        callback(
                            hashMapOf(
                                "ok" to true,
                                "rawValue" to decoded.text,
                                "format" to decoded.barcodeFormat.name,
                                "tempImagePath" to tempPath
                            )
                        )
                    }
                } else {
                    mainHandler.post {
                        callback(
                            hashMapOf(
                                "ok" to false,
                                "error" to "No local decode match",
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
                            "error" to (e.message ?: "Frame capture failed"),
                            "tempImagePath" to tempPath
                        )
                    )
                }
            }
        }
    }

    fun stopScanner() {
        pendingSingleFrameCallback?.invoke(hashMapOf("ok" to false, "cancelled" to true))
        pendingSingleFrameCallback = null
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
        previewSurface = null
        try { previewProducer?.release() } catch (_: Exception) {}
        previewProducer = null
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
                val rawBmp = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, decodeOpts)
                if (rawBmp == null) {
                    mainHandler.post {
                        callback(hashMapOf("ok" to false, "error" to "Invalid image format"))
                    }
                    return@thread
                }

                // Honor EXIF rotation so photos & rotated screenshots decode upright
                val exifRot = readExifRotationDegrees(rawBytes)
                val bmp = if (exifRot != 0f) {
                    val m = Matrix().apply { postRotate(exifRot) }
                    Bitmap.createBitmap(rawBmp, 0, 0, rawBmp.width, rawBmp.height, m, true).also {
                        rawBmp.recycle()
                    }
                } else {
                    rawBmp
                }

                val qrCacheDir = File(context.cacheDir, "shared_qr").apply { if (!exists()) mkdirs() }
                val tmpFile = File(qrCacheDir, "scan_upload_${System.currentTimeMillis()}.png")
                FileOutputStream(tmpFile).use { out ->
                    bmp.compress(Bitmap.CompressFormat.PNG, 92, out)
                }
                tempPath = tmpFile.absolutePath

                val res = decodeBitmapMultiPass(bmp)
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

    private fun readExifRotationDegrees(rawBytes: ByteArray): Float {
        return try {
            val exif = ExifInterface(ByteArrayInputStream(rawBytes))
            when (exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
        } catch (_: Exception) {
            0f
        }
    }

    private fun decodeBitmapMultiPass(bmp: Bitmap): Result? {
        // 1. Direct full image
        decodeBitmapWithZxing(bmp)?.let { return it }

        // 2. Center 65% crop (handles payment/chat/webpage screenshots where QR sits in middle)
        val w = bmp.width
        val h = bmp.height
        if (w >= 200 && h >= 200) {
            val cw = (w * 0.68f).roundToInt().coerceAtLeast(100)
            val ch = (h * 0.68f).roundToInt().coerceAtLeast(100)
            val cx = ((w - cw) / 2).coerceAtLeast(0)
            val cy = ((h - ch) / 2).coerceAtLeast(0)
            val centerCrop = Bitmap.createBitmap(bmp, cx, cy, cw, ch)
            val centerRes = decodeBitmapWithZxing(centerCrop)
            centerCrop.recycle()
            if (centerRes != null) return centerRes
        }

        // 3. Upper & lower halves (common for QR posters & UPI payment cards)
        if (h >= 300) {
            val halfH = (h * 0.56f).roundToInt()
            val topCrop = Bitmap.createBitmap(bmp, 0, 0, w, halfH)
            val topRes = decodeBitmapWithZxing(topCrop)
            topCrop.recycle()
            if (topRes != null) return topRes

            val botCrop = Bitmap.createBitmap(bmp, 0, h - halfH, w, halfH)
            val botRes = decodeBitmapWithZxing(botCrop)
            botCrop.recycle()
            if (botRes != null) return botRes
        }

        // 4. Rotations (90, 180, 270) for rotated barcodes / sideways images
        for (angle in floatArrayOf(90f, 180f, 270f)) {
            val m = Matrix().apply { postRotate(angle) }
            val rot = Bitmap.createBitmap(bmp, 0, 0, w, h, m, true)
            val rotRes = decodeBitmapWithZxing(rot)
            rot.recycle()
            if (rotRes != null) return rotRes
        }
        return null
    }

    private fun decodeBitmapWithZxing(bmp: Bitmap): Result? {
        val w = bmp.width
        val h = bmp.height
        val pixels = IntArray(w * h)
        bmp.getPixels(pixels, 0, w, 0, 0, w, h)
        val source = RGBLuminanceSource(w, h, pixels)
        return tryDecodeLuminance(source, allowInverted = true, tryHistogram = true)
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
        tryInverted: Boolean,
        tryEnhanced: Boolean = false
    ): Result? {
        // Pass 1: Fast center reticle ROI crop (eliminates noisy background around QR/barcode)
        val roiW = ((min(width, height) * 0.72f).roundToInt()).coerceIn(120, width)
        val roiH = ((min(width, height) * 0.72f).roundToInt()).coerceIn(120, height)
        val roiLeft = ((width - roiW) / 2).coerceAtLeast(0)
        val roiTop = ((height - roiH) / 2).coerceAtLeast(0)

        val roiSource = PlanarYUVLuminanceSource(
            yBytes,
            width,
            height,
            roiLeft,
            roiTop,
            roiW,
            roiH,
            false
        )
        tryDecodeLuminance(
            roiSource,
            allowInverted = tryInverted,
            tryHistogram = tryRotated || tryEnhanced
        )?.let { return it }

        // Pass 2: Full-frame luminance (handles off-center codes or wide 1D barcodes)
        val fullSource = PlanarYUVLuminanceSource(yBytes, width, height, 0, 0, width, height, false)
        tryDecodeLuminance(
            fullSource,
            allowInverted = false,
            tryHistogram = tryEnhanced
        )?.let { return it }

        // Pass 3: Contrast-stretched center ROI for faded prints / glare / dim lighting
        if (tryEnhanced) {
            val stretched = stretchLuminanceRoi(yBytes, width, roiLeft, roiTop, roiW, roiH)
            val stretchedSrc = PlanarYUVLuminanceSource(stretched, roiW, roiH, 0, 0, roiW, roiH, false)
            tryDecodeLuminance(
                stretchedSrc,
                allowInverted = tryInverted,
                tryHistogram = true
            )?.let { return it }
        }

        // Pass 4: 90-degree rotated ROI for vertical 1D barcodes (EAN/UPC/Code128)
        if (tryRotated) {
            val rot = ByteArray(roiW * roiH)
            for (y in 0 until roiH) {
                val srcRow = (roiTop + y) * width + roiLeft
                for (x in 0 until roiW) {
                    rot[x * roiH + (roiH - y - 1)] = yBytes[srcRow + x]
                }
            }
            val rotSrc = PlanarYUVLuminanceSource(rot, roiH, roiW, 0, 0, roiH, roiW, false)
            return tryDecodeLuminance(rotSrc, allowInverted = false, tryHistogram = true)
        }
        return null
    }

    private fun stretchLuminanceRoi(
        yBytes: ByteArray,
        stride: Int,
        left: Int,
        top: Int,
        roiW: Int,
        roiH: Int
    ): ByteArray {
        val out = ByteArray(roiW * roiH)
        var minV = 255
        var maxV = 0
        for (y in 0 until roiH) {
            val rowStart = (top + y) * stride + left
            for (x in 0 until roiW) {
                val v = yBytes[rowStart + x].toInt() and 0xFF
                if (v < minV) minV = v
                if (v > maxV) maxV = v
            }
        }
        val span = (maxV - minV).coerceAtLeast(1)
        if (span >= 180) {
            for (y in 0 until roiH) {
                System.arraycopy(yBytes, (top + y) * stride + left, out, y * roiW, roiW)
            }
            return out
        }
        for (y in 0 until roiH) {
            val rowStart = (top + y) * stride + left
            val outOff = y * roiW
            for (x in 0 until roiW) {
                val v = yBytes[rowStart + x].toInt() and 0xFF
                out[outOff + x] = (((v - minV) * 255) / span).coerceIn(0, 255).toByte()
            }
        }
        return out
    }

    private fun tryDecodeLuminance(
        source: LuminanceSource,
        allowInverted: Boolean,
        tryHistogram: Boolean = true
    ): Result? {
        val candidates = ArrayList<LuminanceSource>(2).apply {
            add(source)
            if (allowInverted) {
                add(source.invert())
            }
        }
        for (src in candidates) {
            try {
                reader.reset()
                return reader.decodeWithState(BinaryBitmap(HybridBinarizer(src)))
            } catch (_: Exception) {}
            if (tryHistogram) {
                try {
                    reader.reset()
                    return reader.decodeWithState(BinaryBitmap(GlobalHistogramBinarizer(src)))
                } catch (_: Exception) {}
            }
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
