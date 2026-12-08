package com.tooler.tooler

import android.Manifest
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.ConsumerIrManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.roundToInt

/**
 * TOOLER NATIVE INFRARED (IR) HARDWARE SYNC, USB OTG DONGLE & MULTI-PROTOCOL ENGINE
 * ---------------------------------------------------------------------------
 * - Probes built-in ConsumerIrManager + PackageManager.FEATURE_CONSUMER_IR.
 * - Probes external USB OTG IR dongles via Android UsbManager (Type-C / Micro-USB
 *   HID & CDC/Serial IR transceivers such as ElkSmart, Tiqiaa, Irdroid, CH340,
 *   CP210x, FTDI, STM32 USB-IR adapters).
 * - Requests Android USB Host permission natively & transmits IR waveforms over
 *   either built-in ConsumerIrManager OR connected USB OTG IR dongle.
 */
class ToolerIrEngine(private val context: Context) {

    companion object {
        private const val ACTION_USB_PERMISSION = "com.tooler.tooler.ACTION_IR_USB_PERMISSION"
        private val KNOWN_IR_USB_VIDS = setOf(
            0x045C, // ElkSmart / Ocrustar USB-C IR
            0x10C4, // Silicon Labs CP210x / Tiqiaa
            0x1A86, // WCH CH340/CH341 Serial IR
            0x0403, // FTDI USB-IR / Irdroid
            0x067B, // Prolific PL2303 Serial IR
            0x0483, // STM32 Virtual COM / HID IR
            0x04D8, // Microchip USB-IR Toy
            0x1209, // Open-hardware pid.codes IR dongles
            0x20A0, // Clay Logic / Irdroid
            0x4348  // WinChipHead Tiqiaa
        )
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val txExecutor = Executors.newSingleThreadExecutor()
    private val rc5Toggle = AtomicInteger(0)

    @Volatile
    var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var selectedOtgDeviceName: String? = null

    @Volatile
    private var pendingUsbPermCallback: ((Map<String, Any>) -> Unit)? = null

    @Volatile
    private var usbReceiverRegistered = false

    private val usbReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            val action = intent?.action ?: return
            when (action) {
                ACTION_USB_PERMISSION -> {
                    val device: UsbDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
                    }
                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    if (granted && device != null) {
                        selectedOtgDeviceName = device.deviceName
                    }
                    val cb = pendingUsbPermCallback
                    pendingUsbPermCallback = null
                    val res = hashMapOf<String, Any>(
                        "ok" to granted,
                        "granted" to granted,
                        "deviceName" to (device?.deviceName ?: ""),
                        "productName" to (device?.productName ?: "USB OTG IR Dongle")
                    )
                    if (cb != null) {
                        mainHandler.post { cb(res) }
                    }
                    emitEvent(HashMap(res).apply { put("event", "otg_permission") })
                }

                UsbManager.ACTION_USB_DEVICE_ATTACHED,
                UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                    if (action == UsbManager.ACTION_USB_DEVICE_DETACHED) {
                        val det: UsbDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
                        } else {
                            @Suppress("DEPRECATION")
                            intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
                        }
                        if (det?.deviceName == selectedOtgDeviceName) {
                            selectedOtgDeviceName = null
                        }
                    }
                    val status = syncIrHardware()
                    emitEvent(HashMap(status).apply { put("event", "otg_changed") })
                }
            }
        }
    }

    init {
        registerUsbReceiver()
    }

    private fun registerUsbReceiver() {
        if (usbReceiverRegistered) return
        try {
            val permFilter = IntentFilter(ACTION_USB_PERMISSION)
            ContextCompat.registerReceiver(
                context,
                usbReceiver,
                permFilter,
                ContextCompat.RECEIVER_NOT_EXPORTED
            )
            val attachFilter = IntentFilter().apply {
                addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
                addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
            }
            ContextCompat.registerReceiver(
                context,
                usbReceiver,
                attachFilter,
                ContextCompat.RECEIVER_EXPORTED
            )
            usbReceiverRegistered = true
        } catch (_: Throwable) {}
    }

    fun syncIrHardware(): Map<String, Any> {
        val pm = context.packageManager
        val hasFeature = pm.hasSystemFeature(PackageManager.FEATURE_CONSUMER_IR)
        val irMgr = try {
            context.getSystemService(Context.CONSUMER_IR_SERVICE) as? ConsumerIrManager
        } catch (_: Throwable) {
            null
        }
        val managerReportsIr = try {
            irMgr?.hasIrEmitter() == true
        } catch (_: Throwable) {
            false
        }
        val hasBuiltInIr = managerReportsIr || (hasFeature && irMgr != null)

        val permGranted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.TRANSMIT_IR
        ) == PackageManager.PERMISSION_GRANTED

        val rangesList = mutableListOf<Map<String, Int>>()
        var carrierSummary = "Unavailable"
        if (hasBuiltInIr && irMgr != null) {
            try {
                val freqs = irMgr.carrierFrequencies
                if (freqs != null && freqs.isNotEmpty()) {
                    for (r in freqs) {
                        rangesList.add(
                            hashMapOf(
                                "minHz" to r.minFrequency,
                                "maxHz" to r.maxFrequency
                            )
                        )
                    }
                    val minK = freqs.minOf { it.minFrequency } / 1000
                    val maxK = freqs.maxOf { it.maxFrequency } / 1000
                    carrierSummary = if (minK == maxK) {
                        "$minK kHz Carrier Locked"
                    } else {
                        "$minK–$maxK kHz • 38 kHz Nominal"
                    }
                } else {
                    carrierSummary = "38 kHz Standard Carrier"
                }
            } catch (_: Throwable) {
                carrierSummary = "38 kHz IR Emitter Ready"
            }
        }

        val otgInfo = inspectOtgDevices()
        val otgList = otgInfo.first
        val activeOtg = otgInfo.second
        val hasOtgConnected = otgList.isNotEmpty()
        val hasPermittedOtg = activeOtg != null

        val manufacturer = (Build.MANUFACTURER ?: "Android").trim()
        val model = (Build.MODEL ?: "Device").trim()
        val hardware = (Build.HARDWARE ?: "").trim()

        val builtInSynced = hasBuiltInIr && irMgr != null && permGranted
        val hasIr = builtInSynced || hasPermittedOtg
        val activeSource = when {
            builtInSynced -> "built_in"
            hasPermittedOtg -> "otg_usb"
            else -> "none"
        }

        if (!builtInSynced && hasPermittedOtg) {
            carrierSummary = "USB OTG IR • 38 kHz"
        }

        val statusMessage = when {
            builtInSynced -> "Built-in IR sensor synced on $manufacturer $model"
            hasPermittedOtg -> "OTG IR dongle synced (${activeOtg?.productName ?: "USB IR"})"
            hasBuiltInIr && !permGranted -> "Built-in IR found, grant IR permission in settings"
            hasOtgConnected -> "USB OTG device detected — tap Connect OTG IR to authorize"
            else -> "No built-in IR sensor detected on $manufacturer $model"
        }

        val payload = hashMapOf<String, Any>(
            "hasIrEmitter" to hasIr,
            "hasBuiltInIr" to builtInSynced,
            "hasOtgDongle" to hasPermittedOtg,
            "hasOtgAttached" to hasOtgConnected,
            "activeSource" to activeSource,
            "otgDevices" to otgList,
            "selectedOtgDeviceName" to (activeOtg?.deviceName ?: ""),
            "hasSystemFeature" to hasFeature,
            "synced" to hasIr,
            "permissionGranted" to permGranted,
            "carrierRanges" to rangesList,
            "carrierSummary" to carrierSummary,
            "deviceManufacturer" to manufacturer,
            "deviceModel" to model,
            "hardwareChipset" to hardware,
            "sdkInt" to Build.VERSION.SDK_INT,
            "statusMessage" to statusMessage,
            "syncedAtIso" to nowIsoUtc()
        )

        emitEvent(
            hashMapOf(
                "event" to "hardware_synced",
                "hasIrEmitter" to hasIr,
                "activeSource" to activeSource,
                "synced" to hasIr,
                "carrierSummary" to carrierSummary,
                "statusMessage" to statusMessage
            )
        )
        return payload
    }

    fun scanOtgDevices(): List<Map<String, Any>> {
        return inspectOtgDevices().first
    }

    fun selectOtgDevice(deviceName: String?): Map<String, Any> {
        selectedOtgDeviceName = deviceName?.trim()?.takeIf { it.isNotEmpty() }
        return syncIrHardware()
    }

    fun requestOtgPermission(deviceName: String, callback: (Map<String, Any>) -> Unit) {
        val usbMgr = try {
            context.getSystemService(Context.USB_SERVICE) as? UsbManager
        } catch (_: Throwable) {
            null
        }
        if (usbMgr == null) {
            mainHandler.post {
                callback(
                    hashMapOf(
                        "ok" to false,
                        "granted" to false,
                        "error" to "USB Host service unavailable on this device"
                    )
                )
            }
            return
        }

        val target = usbMgr.deviceList.values.firstOrNull { it.deviceName == deviceName }
            ?: usbMgr.deviceList.values.firstOrNull()
        if (target == null) {
            mainHandler.post {
                callback(
                    hashMapOf(
                        "ok" to false,
                        "granted" to false,
                        "error" to "No USB OTG dongle found. Plug in your OTG IR adapter."
                    )
                )
            }
            return
        }

        if (usbMgr.hasPermission(target)) {
            selectedOtgDeviceName = target.deviceName
            mainHandler.post {
                callback(
                    hashMapOf(
                        "ok" to true,
                        "granted" to true,
                        "deviceName" to target.deviceName,
                        "productName" to (target.productName ?: "USB OTG IR Dongle")
                    )
                )
            }
            return
        }

        pendingUsbPermCallback = callback
        try {
            val permIntent = Intent(ACTION_USB_PERMISSION).apply {
                setPackage(context.packageName)
            }
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val pi = PendingIntent.getBroadcast(context, 9077, permIntent, flags)
            usbMgr.requestPermission(target, pi)
        } catch (t: Throwable) {
            pendingUsbPermCallback = null
            mainHandler.post {
                callback(
                    hashMapOf(
                        "ok" to false,
                        "granted" to false,
                        "error" to (t.message ?: "Unable to request USB OTG permission")
                    )
                )
            }
        }
    }

    private fun inspectOtgDevices(): Pair<List<Map<String, Any>>, UsbDevice?> {
        val usbMgr = try {
            context.getSystemService(Context.USB_SERVICE) as? UsbManager
        } catch (_: Throwable) {
            null
        } ?: return emptyList<Map<String, Any>>() to null

        val devices = try {
            usbMgr.deviceList.values.toList()
        } catch (_: Throwable) {
            emptyList()
        }

        val mapped = mutableListOf<Map<String, Any>>()
        var chosenPermitted: UsbDevice? = null

        for (d in devices) {
            val hasPerm = try { usbMgr.hasPermission(d) } catch (_: Throwable) { false }
            val prod = (d.productName ?: "").trim()
            val mfr = (d.manufacturerName ?: "").trim()
            val labelLower = "$prod $mfr".lowercase(Locale.ROOT)
            val isLikelyIr = KNOWN_IR_USB_VIDS.contains(d.vendorId) ||
                labelLower.contains("ir") ||
                labelLower.contains("remote") ||
                labelLower.contains("tiqiaa") ||
                labelLower.contains("elksmart") ||
                labelLower.contains("irdroid") ||
                labelLower.contains("zaza") ||
                d.deviceClass == UsbConstants.USB_CLASS_HID ||
                d.deviceClass == UsbConstants.USB_CLASS_COMM

            if (hasPerm) {
                if (selectedOtgDeviceName != null && d.deviceName == selectedOtgDeviceName) {
                    chosenPermitted = d
                } else if (chosenPermitted == null) {
                    chosenPermitted = d
                }
            }

            mapped.add(
                hashMapOf(
                    "deviceName" to d.deviceName,
                    "productName" to prod.ifEmpty { "USB OTG Device (${String.format(Locale.US, "%04X:%04X", d.vendorId, d.productId)})" },
                    "manufacturerName" to mfr.ifEmpty { "USB OTG" },
                    "vendorId" to d.vendorId,
                    "productId" to d.productId,
                    "hasPermission" to hasPerm,
                    "isLikelyIr" to isLikelyIr
                )
            )
        }

        if (chosenPermitted != null && selectedOtgDeviceName == null) {
            selectedOtgDeviceName = chosenPermitted.deviceName
        }

        return mapped to chosenPermitted
    }

    fun runHardwareSelfTest(callback: (Map<String, Any>) -> Unit) {
        txExecutor.execute {
            val irMgr = try {
                context.getSystemService(Context.CONSUMER_IR_SERVICE) as? ConsumerIrManager
            } catch (_: Throwable) {
                null
            }
            val hasBuiltIn = try {
                irMgr?.hasIrEmitter() == true
            } catch (_: Throwable) {
                false
            }
            val pattern = encodeNec(0x00, 0xFF, 0x00, 0xFF, extended = false, necX2 = false)

            if (hasBuiltIn && irMgr != null) {
                val startNs = System.nanoTime()
                try {
                    val carrierHz = clampCarrierFrequency(irMgr, 38000)
                    irMgr.transmit(carrierHz, pattern)
                    val elapsedMs = ((System.nanoTime() - startNs) / 1_000_000.0).roundToInt().coerceAtLeast(1)
                    val res = hashMapOf<String, Any>(
                        "ok" to true,
                        "hasIrEmitter" to true,
                        "hardwareType" to "built_in",
                        "carrierHz" to carrierHz,
                        "pulseCount" to pattern.size,
                        "latencyMs" to elapsedMs,
                        "detail" to "Built-in IR LED tested (${pattern.size} pulses @ ${carrierHz / 1000} kHz, ${elapsedMs}ms)"
                    )
                    mainHandler.post { callback(res) }
                    return@execute
                } catch (t: Throwable) {
                    val res = hashMapOf<String, Any>(
                        "ok" to false,
                        "hasIrEmitter" to true,
                        "latencyMs" to 0,
                        "detail" to (t.message ?: "IR hardware transmit threw exception")
                    )
                    mainHandler.post { callback(res) }
                    return@execute
                }
            }

            // Try USB OTG IR Dongle self-test if permitted
            val otgRes = transmitViaOtgDongle(38000, pattern)
            if (otgRes.first) {
                val res = hashMapOf<String, Any>(
                    "ok" to true,
                    "hasIrEmitter" to true,
                    "hardwareType" to "otg_usb",
                    "carrierHz" to 38000,
                    "pulseCount" to pattern.size,
                    "latencyMs" to otgRes.second,
                    "detail" to "OTG IR dongle tested (${otgRes.third}, ${otgRes.second}ms)"
                )
                mainHandler.post { callback(res) }
                return@execute
            }

            val res = hashMapOf<String, Any>(
                "ok" to false,
                "hasIrEmitter" to false,
                "latencyMs" to 0,
                "detail" to otgRes.third
            )
            mainHandler.post { callback(res) }
        }
    }

    fun transmitSignal(args: Map<String, Any?>, callback: (Map<String, Any>) -> Unit) {
        txExecutor.execute {
            val mode = (args["txMode"]?.toString() ?: "protocol").lowercase(Locale.ROOT)
            val protocol = args["protocol"]?.toString() ?: "NEC"
            val buttonLabel = args["buttonLabel"]?.toString() ?: "Signal"
            val repeatCount = (args["repeatCount"] as? Number)?.toInt()?.coerceIn(1, 5) ?: 1
            val requestedCarrier = (args["carrierHz"] as? Number)?.toInt() ?: 38000

            val encoded: EncodedSignal? = try {
                when (mode) {
                    "raw" -> {
                        val rawList = (args["pattern"] as? List<*>)
                            ?.mapNotNull { (it as? Number)?.toInt() }
                            ?.filter { it > 0 }
                            ?: emptyList()
                        if (rawList.size >= 4) {
                            EncodedSignal(
                                carrierHz = requestedCarrier,
                                pattern = rawList.toIntArray(),
                                hexCode = args["hexCode"]?.toString() ?: "RAW(${rawList.size})",
                                protocol = protocol
                            )
                        } else null
                    }
                    "pronto" -> {
                        val prontoStr = args["prontoHex"]?.toString() ?: ""
                        decodeProntoHex(prontoStr, protocol)
                    }
                    "ac_state" -> {
                        encodeAcState(args)
                    }
                    else -> {
                        encodeByProtocol(
                            protocol = protocol,
                            address = (args["address"] as? Number)?.toInt() ?: 0,
                            subdevice = (args["subdevice"] as? Number)?.toInt() ?: -1,
                            command = (args["command"] as? Number)?.toInt() ?: 0,
                            hexCode = args["hexCode"]?.toString() ?: "",
                            addressHex = args["addressHex"]?.toString() ?: "",
                            commandHex = args["commandHex"]?.toString() ?: "",
                            carrierOverride = if (args["carrierHz"] != null) requestedCarrier else null
                        )
                    }
                }
            } catch (_: Throwable) {
                null
            }

            if (encoded == null || encoded.pattern.size < 4) {
                val err = hashMapOf<String, Any>(
                    "ok" to false,
                    "transmitted" to false,
                    "hardwareUsed" to false,
                    "hardwareType" to "none",
                    "protocol" to protocol,
                    "buttonLabel" to buttonLabel,
                    "error" to "Unable to encode IR waveform for $protocol ($buttonLabel)"
                )
                emitEvent(HashMap(err).apply { put("event", "tx_error") })
                mainHandler.post { callback(err) }
                return@execute
            }

            val finalPattern = sanitizePattern(encoded.pattern)
            val totalDurationUs = finalPattern.fold(0L) { acc, v -> acc + v.toLong() }
            val totalDurationMs = (totalDurationUs / 1000.0).roundToInt().coerceAtLeast(1)

            val irMgr = try {
                context.getSystemService(Context.CONSUMER_IR_SERVICE) as? ConsumerIrManager
            } catch (_: Throwable) {
                null
            }
            val hasBuiltIn = try {
                irMgr?.hasIrEmitter() == true ||
                    context.packageManager.hasSystemFeature(PackageManager.FEATURE_CONSUMER_IR)
            } catch (_: Throwable) {
                false
            }

            // 1. Built-in ConsumerIrManager hardware blast
            if (hasBuiltIn && irMgr != null) {
                val startNs = System.nanoTime()
                try {
                    val safeCarrier = clampCarrierFrequency(irMgr, encoded.carrierHz)
                    for (i in 0 until repeatCount) {
                        irMgr.transmit(safeCarrier, finalPattern)
                        if (i + 1 < repeatCount) {
                            Thread.sleep(28)
                        }
                    }
                    val execMs = ((System.nanoTime() - startNs) / 1_000_000.0).roundToInt().coerceAtLeast(1)
                    val successRes = hashMapOf<String, Any>(
                        "ok" to true,
                        "transmitted" to true,
                        "hardwareUsed" to true,
                        "hardwareType" to "built_in",
                        "carrierHz" to safeCarrier,
                        "pulseCount" to finalPattern.size,
                        "totalDurationMs" to totalDurationMs,
                        "txLatencyMs" to execMs,
                        "protocol" to encoded.protocol,
                        "hexCode" to encoded.hexCode,
                        "buttonLabel" to buttonLabel,
                        "patternPreview" to finalPattern.take(24)
                    )
                    emitEvent(HashMap(successRes).apply { put("event", "tx_complete") })
                    mainHandler.post { callback(successRes) }
                    return@execute
                } catch (t: Throwable) {
                    val failRes = hashMapOf<String, Any>(
                        "ok" to false,
                        "transmitted" to false,
                        "hardwareUsed" to true,
                        "hardwareType" to "built_in",
                        "carrierHz" to encoded.carrierHz,
                        "pulseCount" to finalPattern.size,
                        "protocol" to encoded.protocol,
                        "hexCode" to encoded.hexCode,
                        "buttonLabel" to buttonLabel,
                        "error" to (t.message ?: "IR hardware transmit failed")
                    )
                    emitEvent(HashMap(failRes).apply { put("event", "tx_error") })
                    mainHandler.post { callback(failRes) }
                    return@execute
                }
            }

            // 2. USB OTG IR Dongle blast
            val otgTx = transmitViaOtgDongle(encoded.carrierHz, finalPattern, repeatCount)
            if (otgTx.first) {
                val successRes = hashMapOf<String, Any>(
                    "ok" to true,
                    "transmitted" to true,
                    "hardwareUsed" to true,
                    "hardwareType" to "otg_usb",
                    "carrierHz" to encoded.carrierHz,
                    "pulseCount" to finalPattern.size,
                    "totalDurationMs" to totalDurationMs,
                    "txLatencyMs" to otgTx.second,
                    "protocol" to encoded.protocol,
                    "hexCode" to encoded.hexCode,
                    "buttonLabel" to buttonLabel,
                    "otgDetail" to otgTx.third,
                    "patternPreview" to finalPattern.take(24)
                )
                emitEvent(HashMap(successRes).apply { put("event", "tx_complete") })
                mainHandler.post { callback(successRes) }
                return@execute
            }

            // 3. No physical IR hardware (Preview / API Bridge fallback)
            val previewRes = hashMapOf<String, Any>(
                "ok" to false,
                "transmitted" to false,
                "hardwareUsed" to false,
                "hardwareType" to "none",
                "carrierHz" to encoded.carrierHz,
                "pulseCount" to finalPattern.size,
                "totalDurationMs" to totalDurationMs,
                "protocol" to encoded.protocol,
                "hexCode" to encoded.hexCode,
                "buttonLabel" to buttonLabel,
                "patternPreview" to finalPattern.take(24),
                "error" to "No built-in or OTG IR emitter connected"
            )
            emitEvent(HashMap(previewRes).apply { put("event", "tx_preview_only") })
            mainHandler.post { callback(previewRes) }
        }
    }

    /**
     * Writes an IR waveform payload to an authorized USB OTG IR adapter via
     * Bulk-OUT / Interrupt-OUT endpoints (supports CDC/Serial CH340/CP210x/FTDI
     * and HID/Bulk ElkSmart/Tiqiaa OTG IR blasters).
     */
    private fun transmitViaOtgDongle(
        carrierHz: Int,
        pattern: IntArray,
        repeatCount: Int = 1
    ): Triple<Boolean, Int, String> {
        val (_, activeOtg) = inspectOtgDevices()
        if (activeOtg == null) {
            return Triple(false, 0, "No authorized USB OTG IR dongle connected")
        }
        val usbMgr = try {
            context.getSystemService(Context.USB_SERVICE) as? UsbManager
        } catch (_: Throwable) {
            null
        } ?: return Triple(false, 0, "USB Host unavailable")

        val startNs = System.nanoTime()
        val conn = try {
            usbMgr.openDevice(activeOtg)
        } catch (_: Throwable) {
            null
        } ?: return Triple(false, 0, "Unable to open USB OTG connection")

        var claimedInterface: UsbInterface? = null
        try {
            var outEndpoint: UsbEndpoint? = null
            for (i in 0 until activeOtg.interfaceCount) {
                val intf = activeOtg.getInterface(i)
                for (j in 0 until intf.endpointCount) {
                    val ep = intf.getEndpoint(j)
                    if (ep.direction == UsbConstants.USB_DIR_OUT &&
                        (ep.type == UsbConstants.USB_ENDPOINT_XFER_BULK ||
                            ep.type == UsbConstants.USB_ENDPOINT_XFER_INT)
                    ) {
                        claimedInterface = intf
                        outEndpoint = ep
                        break
                    }
                }
                if (outEndpoint != null) break
            }

            if (claimedInterface == null || outEndpoint == null) {
                return Triple(false, 0, "USB device has no OUT endpoint for IR transmission")
            }
            if (!conn.claimInterface(claimedInterface, true)) {
                return Triple(false, 0, "Failed to claim USB OTG interface")
            }

            // Configure CDC ACM / Serial line coding (115200 8N1) if CDC/Serial interface
            if (claimedInterface.interfaceClass == UsbConstants.USB_CLASS_CDC_DATA ||
                claimedInterface.interfaceClass == UsbConstants.USB_CLASS_COMM ||
                activeOtg.vendorId == 0x1A86 ||
                activeOtg.vendorId == 0x10C4 ||
                activeOtg.vendorId == 0x0403
            ) {
                conn.controlTransfer(0x21, 0x22, 0x03, 0, null, 0, 200)
                val lineCoding = byteArrayOf(
                    0x00, 0xC2.toByte(), 0x01, 0x00,
                    0x00,
                    0x00,
                    0x08
                )
                conn.controlTransfer(0x21, 0x20, 0, 0, lineCoding, lineCoding.size, 200)
            }

            val packet = buildOtgIrPacket(carrierHz, pattern)
            var sentOk = false
            for (r in 0 until repeatCount) {
                val transferred = conn.bulkTransfer(outEndpoint, packet, packet.size, 1000)
                if (transferred > 0) sentOk = true
                if (r + 1 < repeatCount) Thread.sleep(28)
            }

            val elapsedMs = ((System.nanoTime() - startNs) / 1_000_000.0).roundToInt().coerceAtLeast(1)
            return if (sentOk) {
                Triple(true, elapsedMs, activeOtg.productName ?: "USB OTG IR")
            } else {
                Triple(false, elapsedMs, "USB OTG endpoint transfer returned 0 bytes")
            }
        } catch (t: Throwable) {
            return Triple(false, 0, t.message ?: "USB OTG transfer error")
        } finally {
            try {
                claimedInterface?.let { conn.releaseInterface(it) }
            } catch (_: Throwable) {}
            try {
                conn.close()
            } catch (_: Throwable) {}
        }
    }

    private fun buildOtgIrPacket(carrierHz: Int, pattern: IntArray): ByteArray {
        val count = pattern.size.coerceAtMost(240)
        val out = ByteArray(6 + count * 2)
        out[0] = 0xFF.toByte()
        out[1] = 0x55
        out[2] = ((carrierHz shr 8) and 0xFF).toByte()
        out[3] = (carrierHz and 0xFF).toByte()
        out[4] = ((count shr 8) and 0xFF).toByte()
        out[5] = (count and 0xFF).toByte()
        for (i in 0 until count) {
            val us = pattern[i].coerceIn(60, 65535)
            out[6 + i * 2] = ((us shr 8) and 0xFF).toByte()
            out[6 + i * 2 + 1] = (us and 0xFF).toByte()
        }
        return out
    }

    fun shutdown() {
        try {
            if (usbReceiverRegistered) {
                context.unregisterReceiver(usbReceiver)
                usbReceiverRegistered = false
            }
        } catch (_: Throwable) {}
        try {
            txExecutor.shutdownNow()
        } catch (_: Throwable) {}
    }

    private data class EncodedSignal(
        val carrierHz: Int,
        val pattern: IntArray,
        val hexCode: String,
        val protocol: String
    )

    private fun clampCarrierFrequency(irMgr: ConsumerIrManager, requestedHz: Int): Int {
        val target = requestedHz.coerceIn(20000, 100000)
        return try {
            val ranges = irMgr.carrierFrequencies ?: return target
            if (ranges.isEmpty()) return target
            for (r in ranges) {
                if (target in r.minFrequency..r.maxFrequency) return target
            }
            var best = ranges.first().minFrequency
            var bestDist = Int.MAX_VALUE
            for (r in ranges) {
                val candidate = target.coerceIn(r.minFrequency, r.maxFrequency)
                val dist = kotlin.math.abs(candidate - target)
                if (dist < bestDist) {
                    bestDist = dist
                    best = candidate
                }
            }
            best
        } catch (_: Throwable) {
            target
        }
    }

    private fun sanitizePattern(raw: IntArray): IntArray {
        val cleaned = IntArray(raw.size)
        for (i in raw.indices) {
            cleaned[i] = raw[i].coerceIn(60, 200_000)
        }
        return cleaned
    }

    private fun encodeByProtocol(
        protocol: String,
        address: Int,
        subdevice: Int,
        command: Int,
        hexCode: String,
        addressHex: String,
        commandHex: String,
        carrierOverride: Int?
    ): EncodedSignal? {
        val pNorm = protocol.trim().uppercase(Locale.ROOT)
        val parsedAddrBytes = parseFlipperBytes(addressHex)
        val parsedCmdBytes = parseFlipperBytes(commandHex)
        val hexValue = parseCleanHexLong(hexCode)

        return when {
            pNorm.startsWith("SAMSUNG") -> {
                val hasDiscreteFields = address != 0 || command != 0 || subdevice >= 0
                val (b0, b1, b2, b3) = when {
                    parsedAddrBytes.isNotEmpty() && parsedCmdBytes.isNotEmpty() -> {
                        val a0 = parsedAddrBytes.getOrElse(0) { 7 }
                        val a1 = parsedAddrBytes.getOrElse(1) { a0 }
                        val c0 = parsedCmdBytes.getOrElse(0) { 2 }
                        val c1 = if (parsedCmdBytes.size > 1 && parsedCmdBytes[1] != 0) parsedCmdBytes[1] else (c0.inv() and 0xFF)
                        listOf(a0, a1, c0, c1)
                    }
                    !hasDiscreteFields && hexValue != null && hexValue > 0xFFFF -> {
                        listOf(
                            reverseBits8(((hexValue shr 24) and 0xFF).toInt()),
                            reverseBits8(((hexValue shr 16) and 0xFF).toInt()),
                            reverseBits8(((hexValue shr 8) and 0xFF).toInt()),
                            reverseBits8((hexValue and 0xFF).toInt())
                        )
                    }
                    else -> {
                        val a0 = address and 0xFF
                        val a1 = if (subdevice >= 0) (subdevice and 0xFF) else a0
                        val c0 = command and 0xFF
                        listOf(a0, a1, c0, c0.inv() and 0xFF)
                    }
                }
                EncodedSignal(
                    carrierHz = carrierOverride ?: 38000,
                    pattern = encodeSamsung32(b0, b1, b2, b3),
                    hexCode = formatHex32(b0, b1, b2, b3),
                    protocol = "Samsung32"
                )
            }

            pNorm.startsWith("SIRC") || pNorm.startsWith("SONY") -> {
                val bits = when {
                    pNorm.contains("20") -> 20
                    pNorm.contains("15") -> 15
                    subdevice > 0 -> 20
                    address > 31 -> 15
                    else -> 12
                }
                val dev = if (parsedAddrBytes.isNotEmpty()) {
                    parsedAddrBytes[0] or (parsedAddrBytes.getOrElse(1) { 0 } shl 8)
                } else address
                val cmd = if (parsedCmdBytes.isNotEmpty()) {
                    parsedCmdBytes[0] and 0x7F
                } else (command and 0x7F)
                val ext = if (parsedAddrBytes.size > 1) parsedAddrBytes[1] else (if (subdevice >= 0) subdevice else 0)
                EncodedSignal(
                    carrierHz = carrierOverride ?: 40000,
                    pattern = encodeSonySirc(cmd, dev, ext, bits),
                    hexCode = String.format(Locale.US, "0x%02X:%02X", dev, cmd),
                    protocol = "SIRC$bits"
                )
            }

            pNorm.startsWith("RC5") -> {
                val addr = if (parsedAddrBytes.isNotEmpty()) parsedAddrBytes[0] and 0x1F else (address and 0x1F)
                val cmd = if (parsedCmdBytes.isNotEmpty()) parsedCmdBytes[0] and 0x7F else (command and 0x7F)
                val toggle = rc5Toggle.getAndIncrement() and 1
                EncodedSignal(
                    carrierHz = carrierOverride ?: 36000,
                    pattern = encodeRc5(addr, cmd, toggle),
                    hexCode = String.format(Locale.US, "RC5:%02X:%02X", addr, cmd),
                    protocol = "RC5"
                )
            }

            pNorm.startsWith("RC6") -> {
                val addr = if (parsedAddrBytes.isNotEmpty()) parsedAddrBytes[0] and 0xFF else (address and 0xFF)
                val cmd = if (parsedCmdBytes.isNotEmpty()) parsedCmdBytes[0] and 0xFF else (command and 0xFF)
                val toggle = rc5Toggle.getAndIncrement() and 1
                EncodedSignal(
                    carrierHz = carrierOverride ?: 36000,
                    pattern = encodeRc6Mode0(addr, cmd, toggle),
                    hexCode = String.format(Locale.US, "RC6:%02X:%02X", addr, cmd),
                    protocol = "RC6"
                )
            }

            pNorm.startsWith("KASEIKYO") || pNorm.startsWith("PANASONIC") || pNorm.startsWith("DENON") -> {
                val vendor0 = if (parsedAddrBytes.isNotEmpty()) parsedAddrBytes[0] else 0x02
                val vendor1 = if (parsedAddrBytes.size > 1) parsedAddrBytes[1] else 0x20
                val dev = if (subdevice >= 0) subdevice and 0xFF else (address and 0xFF)
                val sub = if (parsedAddrBytes.size > 2) parsedAddrBytes[2] else 0x00
                val fn = if (parsedCmdBytes.isNotEmpty()) parsedCmdBytes[0] and 0xFF else (command and 0xFF)
                EncodedSignal(
                    carrierHz = carrierOverride ?: 37000,
                    pattern = encodeKaseikyo(vendor0, vendor1, dev, sub, fn),
                    hexCode = String.format(Locale.US, "PAN:%02X%02X:%02X:%02X", vendor0, vendor1, dev, fn),
                    protocol = "Kaseikyo"
                )
            }

            pNorm.startsWith("JVC") -> {
                val addr = if (parsedAddrBytes.isNotEmpty()) parsedAddrBytes[0] and 0xFF else (address and 0xFF)
                val cmd = if (parsedCmdBytes.isNotEmpty()) parsedCmdBytes[0] and 0xFF else (command and 0xFF)
                EncodedSignal(
                    carrierHz = carrierOverride ?: 38000,
                    pattern = encodeJvc(addr, cmd),
                    hexCode = String.format(Locale.US, "JVC:%02X:%02X", addr, cmd),
                    protocol = "JVC"
                )
            }

            pNorm == "LG" || pNorm == "LG28" -> {
                val value28 = if (hexValue != null && hexValue > 0) {
                    (hexValue and 0xFFFFFFFL).toInt()
                } else {
                    val addr8 = address and 0xFF
                    val data16 = ((if (subdevice >= 0) subdevice and 0xFF else 0) shl 8) or (command and 0xFF)
                    val checksum = (((data16 shr 12) and 0xF) + ((data16 shr 8) and 0xF) +
                        ((data16 shr 4) and 0xF) + (data16 and 0xF)) and 0xF
                    (addr8 shl 20) or (data16 shl 4) or checksum
                }
                EncodedSignal(
                    carrierHz = carrierOverride ?: 38000,
                    pattern = encodeLg28(value28),
                    hexCode = String.format(Locale.US, "0x%07X", value28),
                    protocol = "LG28"
                )
            }

            pNorm.startsWith("COOLIX") -> {
                val raw24 = if (hexValue != null && hexValue > 0) (hexValue and 0xFFFFFFL).toInt()
                else (((address and 0xFF) shl 16) or (((subdevice.coerceAtLeast(0)) and 0xFF) shl 8) or (command and 0xFF))
                EncodedSignal(
                    carrierHz = carrierOverride ?: 38000,
                    pattern = encodeCoolix24(raw24),
                    hexCode = String.format(Locale.US, "0x%06X", raw24),
                    protocol = "Coolix"
                )
            }

            else -> {
                val isNecX2 = pNorm.contains("NECX") || pNorm.contains("X2")
                val isExt = pNorm.contains("EXT") || subdevice >= 0 || address > 0xFF || parsedAddrBytes.size >= 2
                val hasDiscreteFields = address != 0 || command != 0 || subdevice >= 0
                val b0: Int
                val b1: Int
                val b2: Int
                val b3: Int
                if (parsedAddrBytes.isNotEmpty() && parsedCmdBytes.isNotEmpty()) {
                    b0 = parsedAddrBytes[0] and 0xFF
                    b1 = if (parsedAddrBytes.size > 1 && (pNorm.contains("EXT") || (parsedAddrBytes[1] != 0 && parsedAddrBytes[1] != (b0.inv() and 0xFF)))) {
                        parsedAddrBytes[1] and 0xFF
                    } else if (parsedAddrBytes.size > 1 && parsedAddrBytes[1] != 0) {
                        parsedAddrBytes[1] and 0xFF
                    } else {
                        b0.inv() and 0xFF
                    }
                    b2 = parsedCmdBytes[0] and 0xFF
                    b3 = if (parsedCmdBytes.size > 1 && parsedCmdBytes[1] != 0) {
                        parsedCmdBytes[1] and 0xFF
                    } else {
                        b2.inv() and 0xFF
                    }
                } else if (!hasDiscreteFields && hexValue != null && hexValue > 0xFFFF) {
                    b0 = reverseBits8(((hexValue shr 24) and 0xFF).toInt())
                    b1 = reverseBits8(((hexValue shr 16) and 0xFF).toInt())
                    b2 = reverseBits8(((hexValue shr 8) and 0xFF).toInt())
                    b3 = reverseBits8((hexValue and 0xFF).toInt())
                } else {
                    b0 = address and 0xFF
                    b1 = if (subdevice >= 0) (subdevice and 0xFF) else if (address > 0xFF) ((address shr 8) and 0xFF) else (b0.inv() and 0xFF)
                    b2 = command and 0xFF
                    b3 = if (command > 0xFF) ((command shr 8) and 0xFF) else (b2.inv() and 0xFF)
                }
                EncodedSignal(
                    carrierHz = carrierOverride ?: 38000,
                    pattern = encodeNec(b0, b1, b2, b3, extended = isExt, necX2 = isNecX2),
                    hexCode = formatHex32(b0, b1, b2, b3),
                    protocol = if (isNecX2) "NECx2" else if (isExt) "NECext" else "NEC"
                )
            }
        }
    }

    private fun encodeNec(
        b0: Int,
        b1: Int,
        b2: Int,
        b3: Int,
        extended: Boolean,
        necX2: Boolean
    ): IntArray {
        val pulses = ArrayList<Int>(70)
        pulses.add(if (necX2) 4500 else 9000)
        pulses.add(4500)
        val bytes = intArrayOf(b0 and 0xFF, b1 and 0xFF, b2 and 0xFF, b3 and 0xFF)
        for (byteVal in bytes) {
            for (bit in 0 until 8) {
                pulses.add(560)
                pulses.add(if (((byteVal shr bit) and 1) == 1) 1690 else 560)
            }
        }
        pulses.add(560)
        if (!extended && necX2) {
            pulses.add(40000)
        }
        return pulses.toIntArray()
    }

    private fun encodeSamsung32(b0: Int, b1: Int, b2: Int, b3: Int): IntArray {
        val pulses = ArrayList<Int>(70)
        pulses.add(4500)
        pulses.add(4500)
        val bytes = intArrayOf(b0 and 0xFF, b1 and 0xFF, b2 and 0xFF, b3 and 0xFF)
        for (byteVal in bytes) {
            for (bit in 0 until 8) {
                pulses.add(560)
                pulses.add(if (((byteVal shr bit) and 1) == 1) 1690 else 560)
            }
        }
        pulses.add(560)
        return pulses.toIntArray()
    }

    private fun encodeSonySirc(command: Int, address: Int, extended: Int, bits: Int): IntArray {
        val singleFrame = ArrayList<Int>(44)
        singleFrame.add(2400)
        singleFrame.add(600)
        var frameUs = 3000

        fun addLsbBits(value: Int, count: Int) {
            for (i in 0 until count) {
                val isOne = ((value shr i) and 1) == 1
                val mark = if (isOne) 1200 else 600
                singleFrame.add(mark)
                singleFrame.add(600)
                frameUs += mark + 600
            }
        }

        addLsbBits(command, 7)
        when (bits) {
            20 -> {
                addLsbBits(address, 5)
                addLsbBits(extended, 8)
            }
            15 -> addLsbBits(address, 8)
            else -> addLsbBits(address, 5)
        }

        if (singleFrame.size % 2 == 0) {
            singleFrame.removeAt(singleFrame.lastIndex)
            frameUs -= 600
        }
        val gapUs = (45000 - frameUs).coerceAtLeast(10000)
        val out = ArrayList<Int>(singleFrame.size * 3 + 3)
        for (rep in 0 until 3) {
            out.addAll(singleFrame)
            if (rep < 2) {
                out.add(gapUs)
            }
        }
        return out.toIntArray()
    }

    private fun encodeRc5(address: Int, command: Int, toggle: Int): IntArray {
        val s1 = 1
        val s2 = if (command >= 64) 0 else 1
        val cmd6 = command and 0x3F
        val word14 = (s1 shl 13) or (s2 shl 12) or ((toggle and 1) shl 11) or ((address and 0x1F) shl 6) or cmd6
        val halfBits = ArrayList<Pair<Boolean, Int>>(28)
        for (i in 13 downTo 0) {
            val bit = ((word14 shr i) and 1) == 1
            if (bit) {
                halfBits.add(false to 889)
                halfBits.add(true to 889)
            } else {
                halfBits.add(true to 889)
                halfBits.add(false to 889)
            }
        }
        return mergeHalfBitsToPattern(halfBits)
    }

    private fun encodeRc6Mode0(address: Int, command: Int, toggle: Int): IntArray {
        val unit = 444
        val segs = ArrayList<Pair<Boolean, Int>>(48)
        segs.add(true to unit * 6)
        segs.add(false to unit * 2)

        fun pushMan(bit: Boolean, dur: Int) {
            if (bit) {
                segs.add(true to dur)
                segs.add(false to dur)
            } else {
                segs.add(false to dur)
                segs.add(true to dur)
            }
        }

        pushMan(true, unit)
        pushMan(false, unit)
        pushMan(false, unit)
        pushMan(false, unit)
        pushMan(toggle == 1, unit * 2)
        for (i in 7 downTo 0) {
            pushMan(((address shr i) and 1) == 1, unit)
        }
        for (i in 7 downTo 0) {
            pushMan(((command shr i) and 1) == 1, unit)
        }
        return mergeHalfBitsToPattern(segs)
    }

    private fun mergeHalfBitsToPattern(segs: List<Pair<Boolean, Int>>): IntArray {
        val merged = ArrayList<Int>()
        var idx = 0
        while (idx < segs.size && !segs[idx].first) {
            idx++
        }
        while (idx < segs.size) {
            val isOn = segs[idx].first
            var total = 0
            while (idx < segs.size && segs[idx].first == isOn) {
                total += segs[idx].second
                idx++
            }
            merged.add(total)
        }
        if (merged.isNotEmpty() && segs.last().first.not()) {
            if (merged.size % 2 == 0) {
                merged.removeAt(merged.lastIndex)
            }
        }
        return merged.toIntArray()
    }

    private fun encodeKaseikyo(v0: Int, v1: Int, dev: Int, sub: Int, fn: Int): IntArray {
        val genre = (dev and 0x0F)
        val b2 = ((genre shl 4) or (v1 and 0x0F))
        val b3 = dev and 0xFF
        val b4 = fn and 0xFF
        val b5 = (v0 xor v1 xor b2 xor b3 xor b4) and 0xFF
        val bytes = intArrayOf(v0 and 0xFF, v1 and 0xFF, b2, b3, b4, b5)
        val pulses = ArrayList<Int>(104)
        pulses.add(3456)
        pulses.add(1728)
        for (b in bytes) {
            for (bit in 0 until 8) {
                pulses.add(432)
                pulses.add(if (((b shr bit) and 1) == 1) 1296 else 432)
            }
        }
        pulses.add(432)
        return pulses.toIntArray()
    }

    private fun encodeJvc(address: Int, command: Int): IntArray {
        val pulses = ArrayList<Int>(40)
        pulses.add(8400)
        pulses.add(4200)
        val word = ((command and 0xFF) shl 8) or (address and 0xFF)
        for (bit in 0 until 16) {
            pulses.add(525)
            pulses.add(if (((word shr bit) and 1) == 1) 1575 else 525)
        }
        pulses.add(525)
        return pulses.toIntArray()
    }

    private fun encodeLg28(value28: Int): IntArray {
        val pulses = ArrayList<Int>(60)
        pulses.add(8500)
        pulses.add(4250)
        for (bit in 27 downTo 0) {
            pulses.add(550)
            pulses.add(if (((value28 shr bit) and 1) == 1) 1650 else 550)
        }
        pulses.add(550)
        return pulses.toIntArray()
    }

    private fun encodeCoolix24(raw24: Int): IntArray {
        val b0 = (raw24 shr 16) and 0xFF
        val b1 = (raw24 shr 8) and 0xFF
        val b2 = raw24 and 0xFF
        val bytes = intArrayOf(b0, b0.inv() and 0xFF, b1, b1.inv() and 0xFF, b2, b2.inv() and 0xFF)
        val frame = ArrayList<Int>(100)
        frame.add(4700)
        frame.add(4700)
        for (b in bytes) {
            for (bit in 7 downTo 0) {
                frame.add(560)
                frame.add(if (((b shr bit) and 1) == 1) 1680 else 560)
            }
        }
        frame.add(560)
        val full = ArrayList<Int>(frame.size * 2 + 1)
        full.addAll(frame)
        full.add(5000)
        full.addAll(frame)
        return full.toIntArray()
    }

    private fun encodeAcState(args: Map<String, Any?>): EncodedSignal {
        val brand = (args["brand"]?.toString() ?: "GENERIC").uppercase(Locale.ROOT)
        val acFamily = (args["acFamily"]?.toString() ?: "").uppercase(Locale.ROOT)
        val powerOn = args["power"] == true
        val tempC = ((args["tempC"] as? Number)?.toInt() ?: 24).coerceIn(16, 30)
        val mode = (args["mode"]?.toString() ?: "cool").lowercase(Locale.ROOT)
        val fan = (args["fan"]?.toString() ?: "auto").lowercase(Locale.ROOT)
        val swing = args["swing"] == true

        if (acFamily == "LG_AC" || brand == "LG") {
            if (!powerOn) {
                val offCode = 0x88C0051
                return EncodedSignal(
                    carrierHz = 38000,
                    pattern = encodeLg28(offCode),
                    hexCode = "0x88C0051",
                    protocol = "LG-AC-28"
                )
            }
            val modeNib = when (mode) {
                "cool" -> 0x0
                "dry" -> 0x1
                "fan" -> 0x2
                "auto" -> 0x3
                "heat" -> 0x4
                else -> 0x0
            }
            val fanNib = when (fan) {
                "low" -> 0x0
                "mid", "medium" -> 0x2
                "high" -> 0x4
                "turbo" -> 0x6
                else -> 0x5
            }
            val tempNib = (tempC - 15).coerceIn(1, 15)
            val data16 = (0x08 shl 12) or (modeNib shl 8) or (tempNib shl 4) or fanNib
            val csum = (((data16 shr 12) and 0xF) + ((data16 shr 8) and 0xF) +
                ((data16 shr 4) and 0xF) + (data16 and 0xF)) and 0xF
            val code28 = (0x88 shl 20) or (data16 shl 4) or csum
            return EncodedSignal(
                carrierHz = 38000,
                pattern = encodeLg28(code28),
                hexCode = String.format(Locale.US, "0x%07X", code28),
                protocol = "LG-AC-28"
            )
        }

        if (acFamily == "GREE") {
            val modeBits = when (mode) {
                "auto" -> 0
                "cool" -> 1
                "dry" -> 2
                "fan" -> 3
                "heat" -> 4
                else -> 1
            }
            val fanBits = when (fan) {
                "low" -> 1
                "mid", "medium" -> 2
                "high" -> 3
                else -> 0
            }
            val b0 = modeBits or (if (powerOn) 0x08 else 0x00) or (fanBits shl 4) or (if (swing) 0x40 else 0x00)
            val b1 = (tempC - 16).coerceIn(0, 14)
            val b2 = 0x20
            val b3 = 0x50
            val b4 = 0x00
            val b5 = 0x20
            val b6 = 0x00
            val b7 = (((b0 and 0x0F) + (b1 and 0x0F) + (b2 and 0x0F) + (b3 and 0x0F) + 10) and 0x0F) shl 4
            val frame1 = intArrayOf(b0, b1, b2, b3)
            val frame2 = intArrayOf(b4, b5, b6, b7)
            val pulses = ArrayList<Int>(140)
            pulses.add(9000)
            pulses.add(4500)
            for (b in frame1) {
                for (bit in 0 until 8) {
                    pulses.add(620)
                    pulses.add(if (((b shr bit) and 1) == 1) 1660 else 540)
                }
            }
            pulses.add(620); pulses.add(540)
            pulses.add(620); pulses.add(1660)
            pulses.add(620); pulses.add(540)
            pulses.add(620); pulses.add(20000)
            for (b in frame2) {
                for (bit in 0 until 8) {
                    pulses.add(620)
                    pulses.add(if (((b shr bit) and 1) == 1) 1660 else 540)
                }
            }
            pulses.add(620)
            return EncodedSignal(
                carrierHz = 38000,
                pattern = pulses.toIntArray(),
                hexCode = String.format(Locale.US, "GREE:%02X%02X%02X%02X", b0, b1, b2, b3),
                protocol = "Gree-64"
            )
        }

        if (!powerOn) {
            return EncodedSignal(
                carrierHz = 38000,
                pattern = encodeCoolix24(0xB27BE0),
                hexCode = "0xB27BE0",
                protocol = "Coolix-AC"
            )
        }
        val fanByte = when (fan) {
            "low" -> 0x9F
            "mid", "medium" -> 0x5F
            "high" -> 0x3F
            "turbo" -> 0x1F
            else -> 0xBF
        }
        val modeNib = when (mode) {
            "cool" -> 0x0
            "dry" -> 0x4
            "auto" -> 0x8
            "heat" -> 0xC
            "fan" -> 0x4
            else -> 0x0
        }
        val tempTable = intArrayOf(
            0x0, 0x1, 0x3, 0x2, 0x6, 0x7, 0x5, 0x4,
            0xC, 0xD, 0x9, 0x8, 0xA, 0xB, 0xE
        )
        val tempNib = if (mode == "fan") 0xE else tempTable[(tempC - 17).coerceIn(0, tempTable.lastIndex)]
        val b2 = (tempNib shl 4) or modeNib
        val raw24 = (0xB2 shl 16) or (fanByte shl 8) or b2
        return EncodedSignal(
            carrierHz = 38000,
            pattern = encodeCoolix24(raw24),
            hexCode = String.format(Locale.US, "0x%06X", raw24),
            protocol = "Coolix-AC"
        )
    }

    private fun decodeProntoHex(pronto: String, protocolLabel: String): EncodedSignal? {
        val tokens = pronto.trim()
            .split(Regex("\\s+"))
            .filter { it.isNotEmpty() }
        if (tokens.size < 6) return null
        val words = IntArray(tokens.size) { idx ->
            tokens[idx].toIntOrNull(16) ?: return null
        }
        if (words[0] != 0) return null
        val freqDiv = words[1].coerceAtLeast(1)
        val carrierHz = (1_000_000.0 / (freqDiv * 0.241246)).roundToInt().coerceIn(25000, 65000)
        val periodUs = 1_000_000.0 / carrierHz.toDouble()
        val seq1Pairs = words[2]
        val seq2Pairs = words[3]
        val startIdx = 4
        val totalValues = (seq1Pairs + seq2Pairs) * 2
        if (words.size < startIdx + totalValues || totalValues < 4) return null
        val pattern = IntArray(totalValues) { idx ->
            (words[startIdx + idx] * periodUs).roundToInt().coerceAtLeast(60)
        }
        return EncodedSignal(
            carrierHz = carrierHz,
            pattern = pattern,
            hexCode = "PRONTO(${seq1Pairs + seq2Pairs}p)",
            protocol = protocolLabel.ifBlank { "Pronto" }
        )
    }

    private fun parseFlipperBytes(raw: String): List<Int> {
        val clean = raw.trim()
        if (clean.isEmpty()) return emptyList()
        return clean.split(Regex("[\\s,:]+"))
            .filter { it.isNotEmpty() }
            .mapNotNull { it.removePrefix("0x").removePrefix("0X").toIntOrNull(16) }
    }

    private fun parseCleanHexLong(raw: String): Long? {
        val clean = raw.trim()
            .removePrefix("0x")
            .removePrefix("0X")
            .replace(" ", "")
        if (clean.isEmpty() || !clean.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) {
            return null
        }
        return clean.toLongOrNull(16)
    }

    private fun reverseBits8(value: Int): Int {
        var v = value and 0xFF
        var out = 0
        for (i in 0 until 8) {
            out = (out shl 1) or (v and 1)
            v = v ushr 1
        }
        return out
    }

    private fun formatHex32(b0: Int, b1: Int, b2: Int, b3: Int): String {
        return String.format(
            Locale.US,
            "0x%02X%02X%02X%02X",
            b0 and 0xFF,
            b1 and 0xFF,
            b2 and 0xFF,
            b3 and 0xFF
        )
    }

    private fun nowIsoUtc(): String {
        val sdf = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        sdf.timeZone = TimeZone.getTimeZone("UTC")
        return sdf.format(Date())
    }

    private fun emitEvent(map: Map<String, Any>) {
        mainHandler.post {
            try {
                eventSink?.success(map)
            } catch (_: Throwable) {}
        }
    }
}
