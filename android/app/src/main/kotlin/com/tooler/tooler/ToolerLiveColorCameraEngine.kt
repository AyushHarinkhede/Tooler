package com.tooler.tooler

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import android.view.Surface
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import io.flutter.view.TextureRegistry
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs

/**
 * Lightweight native Camera2 live color sampler backed by Flutter SurfaceProducer
 * and an ImageReader YUV_420_888 stream. Averages a 5x5 patch around a normalized
 * user-selected reticle point and streams RGB/HEX updates to Dart.
 */
class ToolerLiveColorCameraEngine(
    private val activity: Activity,
    private val textureRegistry: TextureRegistry
) {
    companion object {
        const val REQ_CAMERA_PERM = 9095
    }

    private val context: Context = activity.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    var eventSink: EventChannel.EventSink? = null

    private var pendingPermCb: ((Boolean) -> Unit)? = null
    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null
    private var cameraDevice: CameraDevice? = null
    private var cameraSession: CameraCaptureSession? = null
    private var previewBuilder: CaptureRequest.Builder? = null
    private var previewProducer: TextureRegistry.SurfaceProducer? = null
    private var previewSurface: Surface? = null
    private var imageReader: ImageReader? = null

    private var activeFacing: String = "back"
    private var hasFlash: Boolean = false
    private var torchEnabled: Boolean = false
    private var sensorOrientationDeg: Int = 90

    @Volatile
    private var sampleNormX: Float = 0.5f

    @Volatile
    private var sampleNormY: Float = 0.5f

    @Volatile
    private var isFrozen: Boolean = false

    @Volatile
    private var lastEmitMs: Long = 0L

    private val isClosing = AtomicBoolean(false)

    fun hasCameraPermission(): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED

    fun handlePermissionResult(requestCode: Int, granted: Boolean): Boolean {
        if (requestCode != REQ_CAMERA_PERM) return false
        val cb = pendingPermCb
        pendingPermCb = null
        cb?.invoke(granted)
        return true
    }

    fun start(
        facing: String = "back",
        enableTorch: Boolean = false,
        callback: (Map<String, Any>) -> Unit
    ) {
        if (!hasCameraPermission()) {
            pendingPermCb = { granted ->
                if (granted) {
                    startInternal(facing, enableTorch, callback)
                } else {
                    callback(mapOf("ok" to false, "error" to "Camera permission denied"))
                }
            }
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.CAMERA),
                REQ_CAMERA_PERM
            )
            return
        }
        startInternal(facing, enableTorch, callback)
    }

    @SuppressLint("MissingPermission")
    private fun startInternal(
        facing: String,
        enableTorch: Boolean,
        callback: (Map<String, Any>) -> Unit
    ) {
        stop()
        isClosing.set(false)
        isFrozen = false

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
                callback(mapOf("ok" to false, "error" to "No $facing camera available"))
                return
            }

            activeFacing = if (wantFront) "front" else "back"
            hasFlash = chosenChars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            torchEnabled = !wantFront && hasFlash && enableTorch
            sensorOrientationDeg = chosenChars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90

            val streamMap = chosenChars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            val previewSizes = streamMap?.getOutputSizes(SurfaceTexture::class.java)?.toList().orEmpty()
            val previewSize = previewSizes
                .filter { it.width in 640..1280 && it.height in 480..960 }
                .minWithOrNull(
                    compareBy<Size> { abs((it.width.toDouble() / it.height.toDouble()) - (4.0 / 3.0)) }
                        .thenByDescending { it.width * it.height }
                )
                ?: previewSizes.minByOrNull { abs(it.width * it.height - 640 * 480) }
                ?: Size(640, 480)

            val yuvSizes = streamMap?.getOutputSizes(ImageFormat.YUV_420_888)?.toList().orEmpty()
            val analysisSize = yuvSizes
                .filter { it.width in 320..960 && it.height in 240..720 }
                .minByOrNull { abs(it.width * it.height - 640 * 480) }
                ?: Size(640, 480)

            val producer = textureRegistry.createSurfaceProducer()
            producer.setSize(previewSize.width, previewSize.height)
            val pSurface = producer.getSurface()
            previewProducer = producer
            previewSurface = pSurface
            val handlesCropAndRotation = producer.handlesCropAndRotation()

            val ht = HandlerThread("ToolerColorCamera").apply { start() }
            cameraThread = ht
            val handler = Handler(ht.looper)
            cameraHandler = handler

            val reader = ImageReader.newInstance(
                analysisSize.width,
                analysisSize.height,
                ImageFormat.YUV_420_888,
                2
            )
            reader.setOnImageAvailableListener({ ir ->
                val img = try {
                    ir.acquireLatestImage()
                } catch (_: Exception) {
                    null
                } ?: return@setOnImageAvailableListener
                try {
                    if (!isFrozen && !isClosing.get()) {
                        val now = SystemClock.uptimeMillis()
                        if (now - lastEmitMs >= 75L) {
                            lastEmitMs = now
                            val rgb = sampleAverageRgb(img, sampleNormX, sampleNormY, activeFacing == "front", sensorOrientationDeg)
                            if (rgb != null) {
                                val hex = String.format(Locale.US, "#%02X%02X%02X", rgb[0], rgb[1], rgb[2])
                                mainHandler.post {
                                    if (!isClosing.get()) {
                                        eventSink?.success(
                                            mapOf(
                                                "r" to rgb[0],
                                                "g" to rgb[1],
                                                "b" to rgb[2],
                                                "hex" to hex
                                            )
                                        )
                                    }
                                }
                            }
                        }
                    }
                } catch (_: Exception) {
                } finally {
                    try {
                        img.close()
                    } catch (_: Exception) {}
                }
            }, handler)
            imageReader = reader

            cm.openCamera(
                selectedId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(camera: CameraDevice) {
                        if (isClosing.get()) {
                            camera.close()
                            return
                        }
                        cameraDevice = camera
                        try {
                            val req = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                                addTarget(pSurface)
                                addTarget(reader.surface)
                                set(
                                    CaptureRequest.CONTROL_AF_MODE,
                                    CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE
                                )
                                set(
                                    CaptureRequest.CONTROL_AE_MODE,
                                    CaptureRequest.CONTROL_AE_MODE_ON
                                )
                                if (torchEnabled && hasFlash) {
                                    set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_TORCH)
                                }
                            }
                            previewBuilder = req
                            @Suppress("DEPRECATION")
                            camera.createCaptureSession(
                                listOf(pSurface, reader.surface),
                                object : CameraCaptureSession.StateCallback() {
                                    override fun onConfigured(session: CameraCaptureSession) {
                                        if (isClosing.get()) {
                                            session.close()
                                            return
                                        }
                                        cameraSession = session
                                        try {
                                            session.setRepeatingRequest(req.build(), null, handler)
                                        } catch (_: Exception) {}
                                        mainHandler.post {
                                            callback(
                                                mapOf(
                                                    "ok" to true,
                                                    "textureId" to producer.id(),
                                                    "width" to previewSize.width,
                                                    "height" to previewSize.height,
                                                    "facing" to activeFacing,
                                                    "hasFlash" to hasFlash,
                                                    "torchEnabled" to torchEnabled,
                                                    "sensorOrientation" to sensorOrientationDeg,
                                                    "handlesCropAndRotation" to handlesCropAndRotation
                                                )
                                            )
                                        }
                                    }

                                    override fun onConfigureFailed(session: CameraCaptureSession) {
                                        mainHandler.post {
                                            callback(mapOf("ok" to false, "error" to "Camera preview configure failed"))
                                        }
                                    }
                                },
                                handler
                            )
                        } catch (e: Exception) {
                            mainHandler.post {
                                callback(mapOf("ok" to false, "error" to (e.message ?: "Camera session failed")))
                            }
                        }
                    }

                    override fun onDisconnected(camera: CameraDevice) {
                        camera.close()
                        if (cameraDevice === camera) cameraDevice = null
                    }

                    override fun onError(camera: CameraDevice, error: Int) {
                        camera.close()
                        if (cameraDevice === camera) cameraDevice = null
                        mainHandler.post {
                            callback(mapOf("ok" to false, "error" to "Camera error ($error)"))
                        }
                    }
                },
                handler
            )
        } catch (e: Exception) {
            stop()
            callback(mapOf("ok" to false, "error" to (e.message ?: "Camera unavailable")))
        }
    }

    fun setSamplePoint(nx: Double, ny: Double) {
        sampleNormX = nx.toFloat().coerceIn(0.02f, 0.98f)
        sampleNormY = ny.toFloat().coerceIn(0.02f, 0.98f)
    }

    fun setFrozen(frozen: Boolean) {
        isFrozen = frozen
    }

    fun setTorch(enabled: Boolean): Boolean {
        if (!hasFlash || activeFacing == "front") return false
        torchEnabled = enabled
        val req = previewBuilder ?: return false
        val session = cameraSession ?: return false
        val handler = cameraHandler ?: return false
        return try {
            req.set(
                CaptureRequest.FLASH_MODE,
                if (enabled) CaptureRequest.FLASH_MODE_TORCH else CaptureRequest.FLASH_MODE_OFF
            )
            session.setRepeatingRequest(req.build(), null, handler)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun flip(callback: (Map<String, Any>) -> Unit) {
        val next = if (activeFacing == "back") "front" else "back"
        start(facing = next, enableTorch = false, callback = callback)
    }

    fun stop() {
        isClosing.set(true)
        isFrozen = false
        try {
            cameraSession?.close()
        } catch (_: Exception) {}
        cameraSession = null
        previewBuilder = null
        try {
            cameraDevice?.close()
        } catch (_: Exception) {}
        cameraDevice = null
        try {
            imageReader?.close()
        } catch (_: Exception) {}
        imageReader = null
        try {
            previewSurface?.release()
        } catch (_: Exception) {}
        previewSurface = null
        try {
            previewProducer?.release()
        } catch (_: Exception) {}
        previewProducer = null
        try {
            cameraThread?.quitSafely()
        } catch (_: Exception) {}
        cameraThread = null
        cameraHandler = null
        torchEnabled = false
    }

    private fun sampleAverageRgb(
        img: Image,
        normX: Float,
        normY: Float,
        isFront: Boolean,
        sensorDeg: Int
    ): IntArray? {
        val w = img.width
        val h = img.height
        if (w <= 0 || h <= 0 || img.planes.size < 3) return null

        // Map screen-normalized (display portrait) coordinates to raw sensor buffer coordinates
        val sx: Float
        val sy: Float
        val ux = if (isFront) 1f - normX else normX
        val uy = normY
        when (((sensorDeg % 360) + 360) % 360) {
            90 -> {
                sx = uy
                sy = 1f - ux
            }
            180 -> {
                sx = 1f - ux
                sy = 1f - uy
            }
            270 -> {
                sx = 1f - uy
                sy = ux
            }
            else -> {
                sx = ux
                sy = uy
            }
        }

        val cx = (sx * w).toInt().coerceIn(2, (w - 3).coerceAtLeast(2))
        val cy = (sy * h).toInt().coerceIn(2, (h - 3).coerceAtLeast(2))

        val yPlane = img.planes[0]
        val uPlane = img.planes[1]
        val vPlane = img.planes[2]
        val yBuf = yPlane.buffer
        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer

        val yRowStride = yPlane.rowStride
        val yPixStride = yPlane.pixelStride
        val uRowStride = uPlane.rowStride
        val uPixStride = uPlane.pixelStride
        val vRowStride = vPlane.rowStride
        val vPixStride = vPlane.pixelStride

        var rSum = 0
        var gSum = 0
        var bSum = 0
        var count = 0

        for (dy in -2..2) {
            val py = (cy + dy).coerceIn(0, h - 1)
            for (dx in -2..2) {
                val px = (cx + dx).coerceIn(0, w - 1)
                val yIdx = py * yRowStride + px * yPixStride
                val uvX = px / 2
                val uvY = py / 2
                val uIdx = uvY * uRowStride + uvX * uPixStride
                val vIdx = uvY * vRowStride + uvX * vPixStride
                if (yIdx !in 0 until yBuf.limit() ||
                    uIdx !in 0 until uBuf.limit() ||
                    vIdx !in 0 until vBuf.limit()
                ) {
                    continue
                }
                val yVal = (yBuf.get(yIdx).toInt() and 0xFF)
                val uVal = (uBuf.get(uIdx).toInt() and 0xFF) - 128
                val vVal = (vBuf.get(vIdx).toInt() and 0xFF) - 128

                val r = (yVal + 1.370705f * vVal).toInt().coerceIn(0, 255)
                val g = (yVal - 0.337633f * uVal - 0.698001f * vVal).toInt().coerceIn(0, 255)
                val b = (yVal + 1.732446f * uVal).toInt().coerceIn(0, 255)

                rSum += r
                gSum += g
                bSum += b
                count++
            }
        }
        if (count == 0) return null
        return intArrayOf(rSum / count, gSum / count, bSum / count)
    }
}
