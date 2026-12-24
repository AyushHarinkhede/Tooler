package com.tooler.tooler

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

private fun launchToolFromTile(service: TileService, toolId: String, requestCode: Int) {
    val intent = Intent(service, WidgetPopupActivity::class.java).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        putExtra(ToolerWidgetRenderer.EXTRA_WIDGET_TOOL_ID, toolId)
    }
    if (Build.VERSION.SDK_INT >= 34) {
        val pi = PendingIntent.getActivity(
            service,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        service.startActivityAndCollapse(pi)
    } else {
        @Suppress("DEPRECATION")
        service.startActivityAndCollapse(intent)
    }
}

class ToolerCalculatorTileService : TileService() {
    override fun onStartListening() {
        qsTile?.apply {
            state = Tile.STATE_INACTIVE
            label = "Calculator"
            updateTile()
        }
    }

    override fun onClick() {
        super.onClick()
        launchToolFromTile(this, "calc", 7101)
    }
}

class ToolerQrScanTileService : TileService() {
    override fun onStartListening() {
        qsTile?.apply {
            state = Tile.STATE_INACTIVE
            label = "QR Scan"
            updateTile()
        }
    }

    override fun onClick() {
        super.onClick()
        launchToolFromTile(this, "qr_scan", 7102)
    }
}

class ToolerTorchTileService : TileService() {
    private var torchEnabled = false
    private var cameraId: String? = null
    private var callbackRegistered = false

    private val torchCallback = object : CameraManager.TorchCallback() {
        override fun onTorchModeChanged(id: String, enabled: Boolean) {
            if (cameraId == null || id == cameraId) {
                torchEnabled = enabled
                updateTileUi(available = true)
            }
        }

        override fun onTorchModeUnavailable(id: String) {
            if (cameraId == null || id == cameraId) {
                torchEnabled = false
                updateTileUi(available = false)
            }
        }
    }

    private fun resolveFlashCameraId(): String? {
        return try {
            val mgr = getSystemService(Context.CAMERA_SERVICE) as? CameraManager ?: return null
            mgr.cameraIdList.firstOrNull { id ->
                val chars = mgr.getCameraCharacteristics(id)
                val hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                val isBack = chars.get(CameraCharacteristics.LENS_FACING) ==
                    CameraCharacteristics.LENS_FACING_BACK
                hasFlash && isBack
            } ?: mgr.cameraIdList.firstOrNull { id ->
                mgr.getCameraCharacteristics(id)
                    .get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun updateTileUi(available: Boolean) {
        qsTile?.apply {
            label = "Torch"
            state = when {
                !available -> Tile.STATE_UNAVAILABLE
                torchEnabled -> Tile.STATE_ACTIVE
                else -> Tile.STATE_INACTIVE
            }
            updateTile()
        }
    }

    override fun onStartListening() {
        super.onStartListening()
        cameraId = resolveFlashCameraId()
        val mgr = getSystemService(Context.CAMERA_SERVICE) as? CameraManager
        if (cameraId != null && mgr != null && !callbackRegistered) {
            try {
                mgr.registerTorchCallback(torchCallback, null)
                callbackRegistered = true
            } catch (_: Throwable) {}
        }
        updateTileUi(available = cameraId != null)
    }

    override fun onStopListening() {
        super.onStopListening()
        if (callbackRegistered) {
            try {
                val mgr = getSystemService(Context.CAMERA_SERVICE) as? CameraManager
                mgr?.unregisterTorchCallback(torchCallback)
            } catch (_: Throwable) {}
            callbackRegistered = false
        }
    }

    override fun onClick() {
        super.onClick()
        val id = cameraId ?: resolveFlashCameraId()
        if (id == null) {
            updateTileUi(available = false)
            return
        }
        try {
            val mgr = getSystemService(Context.CAMERA_SERVICE) as? CameraManager ?: return
            val next = !torchEnabled
            mgr.setTorchMode(id, next)
            torchEnabled = next
            updateTileUi(available = true)
        } catch (_: Throwable) {
            launchToolFromTile(this, "power", 7103)
        }
    }
}
