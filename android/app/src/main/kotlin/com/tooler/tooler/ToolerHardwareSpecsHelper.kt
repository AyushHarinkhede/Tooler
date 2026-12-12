package com.tooler.tooler

import android.app.ActivityManager
import android.app.usage.StorageStatsManager
import android.content.Context
import android.content.Intent
import android.graphics.Rect
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES20
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.os.storage.StorageManager
import android.util.DisplayMetrics
import android.view.Display
import android.view.WindowManager
import java.io.File
import java.util.Locale
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * TOOLER HARDWARE BATTERY HEALTH, CYCLES & FULL DEVICE SPECS ENGINE
 * ---------------------------------------------------------------------------
 * - Reads real Battery remaining full-charge capacity (mAh), battery chemistry
 *   (Li-poly, Li-ion, Silicon-Carbon Si/C), hardware charge cycles vs OEM rated
 *   lifecycle, and accurate health %.
 * - Introspects Display (inches, px, DPI, Hz modes, HDR10/HLG/Dolby, Wide Color),
 *   Camera2 front & back sensor arrays (MP, aperture, OIS), RAM/Storage, CPU
 *   cluster frequencies, real OpenGL ES GPU renderer, and SoC / NPU / TPU info.
 */
object ToolerHardwareSpecsHelper {

    fun enrichBatteryHealthAndCycles(
        context: Context,
        batteryStatus: Intent?,
        bm: BatteryManager,
        designMah: Int,
        rawTech: String,
        brandName: String,
        rawModel: String,
        kernelCycles: Int,
        isDualCell: Boolean = false,
        voltageMv: Int = 4150,
        preResolvedDesignSource: String = "OEM Design Rated (Kernel Restricted)",
        preResolvedSysfsFullMah: Int? = null,
        preResolvedChargeCounterMah: Int? = null,
        outData: MutableMap<String, Any>
    ) {
        val level = batteryStatus?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = batteryStatus?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val pct = if (level >= 0 && scale > 0) ((level * 100f) / scale).roundToInt() else -1
        val batteryDirs = ToolerPowerTelemetryEngine.discoverBatterySysfsDirs()
        val isDualPack = isDualCell || voltageMv > 5800

        // 1. Extra Android 14+ / OEM cycle count check (accepting >= 0 so new devices report 0)
        var cycles = if (kernelCycles >= 0) kernelCycles else -1
        var cycleSource = if (cycles >= 0) "Android BatteryManager" else "Unavailable"
        if (cycles < 0 && batteryStatus != null && Build.VERSION.SDK_INT >= 34) {
            try {
                val extraCycles = batteryStatus.getIntExtra("android.os.extra.CYCLE_COUNT", -1)
                if (extraCycles >= 0) {
                    cycles = extraCycles
                    cycleSource = "Android OS Intent"
                }
            } catch (_: Exception) {}
        }
        if (cycles < 0) {
            for (dir in batteryDirs) {
                for (name in listOf("cycle_count", "batt_cycle", "battery_cc", "cycle_counts")) {
                    val v = readSysfsLong(File(dir, name).path)
                    if (v != null && v in 0L..10_000L) {
                        cycles = v.toInt()
                        cycleSource = "Kernel BMS Sysfs"
                        break
                    }
                }
                if (cycles >= 0) break
            }
        }

        // 2. Determine Battery Chemistry (Li-Poly / Li-Ion / Silicon-Carbon) & OEM Claimed Lifespan
        val sysTech = try {
            File("/sys/class/power_supply/battery/technology").readText().trim()
        } catch (_: Exception) {
            ""
        }
        val effectiveRawTech = if (rawTech.isNotBlank()) rawTech else sysTech
        val chemistry = resolveBatteryChemistry(effectiveRawTech, brandName, rawModel, designMah)
        val claimedCycles = resolveClaimedCycles(brandName, rawModel, chemistry)

        // 3. Measure Remaining Full-Charge Capacity (mAh)
        var currentFullMah = -1
        var capacitySource = preResolvedDesignSource

        if (preResolvedSysfsFullMah != null) {
            val matched = matchPlausibleMah(preResolvedSysfsFullMah, designMah, isDualPack)
            if (matched != null) {
                currentFullMah = matched.first
                capacitySource = if (matched.second) "Kernel BMS Fuel Gauge (Dual-Cell)" else "Kernel BMS Fuel Gauge"
            }
        }

        if (currentFullMah <= 0) {
            for (dir in batteryDirs) {
                for (name in listOf("charge_full", "battery_fcc", "batt_fcc", "fg_fullcap", "fullcap")) {
                    val raw = readSysfsLong(File(dir, name).path) ?: continue
                    val mah = normalizeToMah(raw, designMah, isDualPack)
                    if (mah != null) {
                        currentFullMah = mah
                        capacitySource = "Kernel BMS Fuel Gauge"
                        break
                    }
                }
                if (currentFullMah > 0) break
            }
        }

        // 3b. State of Health (SoH %) direct hardware property or sysfs check
        if (currentFullMah <= 0 && Build.VERSION.SDK_INT >= 34) {
            try {
                val osSoh = bm.getIntProperty(10) // BATTERY_PROPERTY_STATE_OF_HEALTH
                if (osSoh in 45..100) {
                    currentFullMah = (designMah * (osSoh / 100.0)).roundToInt()
                    capacitySource = "Android OS State of Health"
                }
            } catch (_: Exception) {}
        }
        if (currentFullMah <= 0) {
            for (dir in batteryDirs) {
                for (name in listOf("soh", "battery_soh", "fg_soh", "batt_soh")) {
                    val soh = readSysfsLong(File(dir, name).path)
                    if (soh != null && soh in 45L..100L) {
                        currentFullMah = (designMah * (soh / 100.0)).roundToInt()
                        capacitySource = "Kernel BMS State of Health"
                        break
                    }
                }
                if (currentFullMah > 0) break
            }
        }

        // 3c. Android ChargeCounter calibration (only reliable near full charge >= 88% so partial-SOC curves don't fabricate wear)
        if (currentFullMah <= 0 && pct >= 88 && preResolvedChargeCounterMah != null) {
            val matched = matchPlausibleMah(preResolvedChargeCounterMah, designMah, isDualPack)
            if (matched != null) {
                currentFullMah = matched.first
                capacitySource = if (matched.second) {
                    "Dual-Cell ChargeCounter"
                } else if (preResolvedDesignSource.contains("ChargeCounter")) {
                    preResolvedDesignSource
                } else {
                    "Android ChargeCounter Calibration"
                }
            }
        }
        if (currentFullMah <= 0 && pct >= 88) {
            try {
                val ccUah = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER)
                val remMah = when {
                    ccUah != Int.MIN_VALUE && ccRawIsUah(ccUah) -> ccUah / 1000.0
                    ccUah in 500..25_000 -> ccUah.toDouble()
                    else -> 0.0
                }
                if (remMah > 0.0) {
                    val estRaw = (remMah / (pct / 100.0)).roundToInt()
                    val matched = matchPlausibleMah(estRaw, designMah, isDualPack)
                    if (matched != null) {
                        currentFullMah = matched.first
                        capacitySource = if (matched.second) {
                            "Dual-Cell ChargeCounter"
                        } else {
                            "Android ChargeCounter Calibration"
                        }
                    }
                }
            } catch (_: Exception) {}
        }

        // 3d. EnergyCounter nWh calibration fallback (only near full charge >= 88%)
        if (currentFullMah <= 0 && pct >= 88) {
            try {
                val energyNwh = bm.getLongProperty(BatteryManager.BATTERY_PROPERTY_ENERGY_COUNTER)
                if (energyNwh != Long.MIN_VALUE && energyNwh > 1_000_000_000L) {
                    val vNom = if (voltageMv in 3000..9500) voltageMv / 1000.0 else if (isDualPack) 7.74 else 3.87
                    val estEnergyMah = ((energyNwh / 1_000_000.0) / vNom / (pct / 100.0)).roundToInt()
                    val matched = matchPlausibleMah(estEnergyMah, designMah, isDualPack)
                    if (matched != null) {
                        currentFullMah = matched.first
                        capacitySource = "EnergyCounter Telemetry"
                    }
                }
            } catch (_: Exception) {}
        }

        if (currentFullMah <= 0 && cycles >= 0) {
            val retention = (1.0 - (cycles.toDouble() * (0.20 / claimedCycles.toDouble())))
                .coerceIn(0.65, 1.0)
            currentFullMah = (designMah * retention).roundToInt()
            capacitySource = "Derived from Hardware Cycle Count"
        }

        if (currentFullMah <= 0) {
            currentFullMah = designMah
        }

        val clampedCurrentMah = currentFullMah.coerceIn(
            (designMah * 0.50).roundToInt(),
            designMah
        )
        val healthPct = if (designMah > 0) {
            ((clampedCurrentMah.toDouble() / designMah.toDouble()) * 100.0)
                .roundToInt()
                .coerceIn(50, 100)
        } else {
            100
        }

        val lossMah = (designMah - clampedCurrentMah).coerceAtLeast(0)

        // If kernel restricts cycle counter, derive estimated cycles only when real mAh wear was measured
        var cyclesEstimated = false
        if (cycles < 0 && lossMah > 0 && designMah > 0) {
            val wearFraction = lossMah.toDouble() / designMah.toDouble()
            cycles = ((wearFraction / 0.20) * claimedCycles.toDouble()).roundToInt().coerceAtLeast(1)
            cyclesEstimated = true
            cycleSource = "Estimated from mAh Wear"
        }

        val cyclesRemaining = if (cycles >= 0) {
            (claimedCycles - cycles).coerceAtLeast(0)
        } else {
            -1
        }

        outData["designCapacityMah"] = designMah
        outData["currentCapacityMah"] = clampedCurrentMah
        outData["capacityLossMah"] = lossMah
        outData["capacitySource"] = capacitySource
        outData["batteryChemistry"] = chemistry
        outData["batteryHealthPercent"] = healthPct
        outData["cycleCount"] = cycles
        outData["cycleSource"] = cycleSource
        outData["cyclesEstimated"] = cyclesEstimated
        outData["claimedCycles"] = claimedCycles
        outData["cyclesRemaining"] = cyclesRemaining
    }

    private fun ccRawIsUah(ccRaw: Int): Boolean = ccRaw > 100_000

    private fun matchPlausibleMah(
        estMah: Int,
        designMah: Int,
        isDualCell: Boolean
    ): Pair<Int, Boolean>? {
        val minSingle = (designMah * 0.55).roundToInt()
        val maxSingle = (designMah * 1.02).roundToInt()
        if (estMah in minSingle..maxSingle) {
            return estMah to false
        }
        val doubled = estMah * 2
        if (isDualCell && estMah <= (designMah * 0.54).roundToInt()) {
            val minDual = (designMah * 0.65).roundToInt()
            val maxDual = (designMah * 1.02).roundToInt()
            if (doubled in minDual..maxDual) {
                return doubled to true
            }
        } else if (designMah >= 4400 && estMah <= (designMah * 0.525).roundToInt()) {
            val minDual = (designMah * 0.76).roundToInt()
            val maxDual = (designMah * 1.02).roundToInt()
            if (doubled in minDual..maxDual) {
                return doubled to true
            }
        }
        return null
    }

    private fun resolveBatteryChemistry(
        rawTech: String,
        brandName: String,
        rawModel: String,
        designMah: Int
    ): String {
        val mdl = rawModel.uppercase(Locale.ROOT)
        val br = brandName.uppercase(Locale.ROOT)
        val techClean = rawTech.trim()
        val isKnownSiC =
            (techClean.contains("si", ignoreCase = true) &&
                (techClean.contains("carb", ignoreCase = true) || techClean.contains("si/c", ignoreCase = true))) ||
                (designMah >= 5450 && br in listOf("HONOR", "ONEPLUS", "REALME", "XIAOMI", "REDMI", "POCO", "VIVO", "IQOO", "OPPO", "HUAWEI")) ||
                (designMah >= 6200 && br in listOf("MOTOROLA", "NOTHING")) ||
                mdl.contains("GT 7") || mdl.contains("NEO 7") || mdl.contains("X200") ||
                mdl.contains("FIND X8") || mdl.contains("MAGIC") || mdl.contains("ONEPLUS 13") ||
                mdl.contains("ACE 5") || mdl.contains("IQOO 13") || mdl.contains("Z10") ||
                mdl.contains("TURBO 4")
        if (isKnownSiC) {
            return "Silicon-Carbon (Si/C)"
        }
        return when {
            techClean.contains("poly", ignoreCase = true) || techClean.contains("li-po", ignoreCase = true) ->
                "Li-Polymer (Li-poly)"
            techClean.contains("li-ion", ignoreCase = true) || techClean.contains("lithium-ion", ignoreCase = true) ->
                "Lithium-Ion (Li-ion)"
            techClean.isNotEmpty() -> techClean
            else -> "Li-Polymer (Li-poly)"
        }
    }

    private fun resolveClaimedCycles(brandName: String, rawModel: String, chemistry: String): Int {
        val br = brandName.uppercase(Locale.ROOT)
        val mdl = rawModel.uppercase(Locale.ROOT)
        if (chemistry.contains("Silicon-Carbon")) return 1200
        return when {
            br in listOf("ONEPLUS", "OPPO", "REALME") -> 1600
            br == "SAMSUNG" && (mdl.contains("S24") || mdl.contains("S25") || mdl.contains("FOLD 6") || mdl.contains("FLIP 6")) -> 1200
            br == "APPLE" && (mdl.contains("15") || mdl.contains("16")) -> 1000
            br == "GOOGLE" && (mdl.contains("PIXEL 8") || mdl.contains("PIXEL 9")) -> 1000
            br in listOf("XIAOMI", "REDMI", "POCO", "VIVO", "IQOO", "HONOR") -> 1000
            else -> 800
        }
    }

    private fun normalizeToMah(raw: Long, designMah: Int, isDualCell: Boolean = false): Int? {
        val mah = ToolerPowerTelemetryEngine.normalizeRawCapacityToMah(raw) ?: return null
        return matchPlausibleMah(mah, designMah, isDualCell)?.first
    }

    /**
     * Collects full live Android hardware details for the Brand / Device Spec hover page:
     * Display (inches, px, DPI, Hz modes, HDR, Wide Color), Front & Back Cameras, RAM,
     * Total & Free Storage, SoC chipset, CPU cores & clock frequencies, GPU (EGL), NPU/TPU.
     */
    fun getDetailedDeviceHardwareSpecs(
        context: Context,
        brandName: String,
        modelName: String
    ): Map<String, Any> {
        val map = HashMap<String, Any>()
        val marketName = resolveSystemMarketingName(context, brandName, modelName)
        map["brand"] = brandName
        map["model"] = modelName
        map["marketName"] = marketName
        map["rawModel"] = Build.MODEL ?: modelName
        map["deviceCodename"] = Build.DEVICE ?: ""
        map["board"] = Build.BOARD ?: ""
        map["hardware"] = Build.HARDWARE ?: ""
        map["androidVersion"] = "${Build.VERSION.RELEASE ?: "14"} (API ${Build.VERSION.SDK_INT})"
        map["abiList"] = Build.SUPPORTED_ABIS.joinToString(", ")

        // 1. Display Specs (Screen size, resolution, density, refresh rates, HDR, Wide Color)
        populateDisplaySpecs(context, map)

        // 2. Cameras (Front & Back MP including physical multi-lens arrays via Camera2)
        populateCameraSpecs(context, map)

        // 3. RAM & Storage (Total marketed tier + Available / Used)
        populateMemoryAndStorage(context, map)

        // 4. Processor: Chipset, CPU cores + ARM microarchitecture + clocks, GPU (OpenGL ES), NPU / TPU
        populateProcessorSpecs(context, map)

        return map
    }

    private fun resolveSystemMarketingName(
        context: Context,
        brandName: String,
        fallbackModel: String
    ): String {
        val props = listOf(
            "ro.product.marketname",
            "ro.product.vendor.marketname",
            "ro.product.odm.marketname",
            "ro.vendor.oplus.market.name",
            "ro.oppo.market.name",
            "ro.vivo.market.name",
            "ro.config.marketing_name",
            "persist.sys.device_name"
        )
        for (prop in props) {
            val v = readSystemProp(prop)
            if (v.isNotBlank() && !v.equals("unknown", ignoreCase = true)) {
                return v
            }
        }
        try {
            val devName = android.provider.Settings.Global.getString(
                context.contentResolver,
                android.provider.Settings.Global.DEVICE_NAME
            )?.trim() ?: ""
            if (devName.isNotBlank() && !devName.equals(Build.MODEL, ignoreCase = true)) {
                return devName
            }
        } catch (_: Exception) {}
        return fallbackModel
    }

    private fun populateDisplaySpecs(context: Context, map: MutableMap<String, Any>) {
        try {
            val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            val dm = DisplayMetrics()
            @Suppress("DEPRECATION")
            val display: Display? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                try { context.display } catch (_: Exception) { wm.defaultDisplay }
            } else {
                wm.defaultDisplay
            }
            @Suppress("DEPRECATION")
            display?.getRealMetrics(dm)

            val wPx = dm.widthPixels
            val hPx = dm.heightPixels
            val shortPx = minOf(wPx, hPx)
            val longPx = maxOf(wPx, hPx)
            map["resolution"] = if (shortPx > 0 && longPx > 0) "$shortPx × $longPx px" else "Unavailable"

            val dpi = dm.densityDpi
            val ppi = if (dm.xdpi > 40f && dm.ydpi > 40f) ((dm.xdpi + dm.ydpi) / 2f).roundToInt() else dpi
            val bucket = when {
                dpi >= 560 -> "xxxhdpi"
                dpi >= 440 -> "xxhdpi"
                dpi >= 300 -> "xhdpi"
                dpi >= 220 -> "hdpi"
                else -> "mdpi"
            }
            map["density"] = if (ppi != dpi && kotlin.math.abs(ppi - dpi) > 8) {
                "$dpi dpi ($bucket · ~$ppi ppi)"
            } else {
                "$dpi dpi ($bucket)"
            }

            val xInches = if (dm.xdpi > 40f) wPx / dm.xdpi else 0f
            val yInches = if (dm.ydpi > 40f) hPx / dm.ydpi else 0f
            val diag = sqrt((xInches * xInches + yInches * yInches).toDouble())
            map["screenSizeInches"] = if (diag in 3.0..15.0) {
                String.format(Locale.US, "%.2f\"", diag)
            } else {
                "Unavailable"
            }

            if (display != null) {
                val activeHz = display.refreshRate.roundToInt()
                val hzList = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    display.supportedModes
                        .map { it.refreshRate.roundToInt() }
                        .distinct()
                        .sortedDescending()
                } else {
                    listOf(activeHz)
                }
                val maxHz = hzList.maxOrNull() ?: activeHz
                map["refreshRate"] = if (hzList.size > 1) {
                    "Up to ${maxHz}Hz (${hzList.joinToString("/")}Hz • Active ${activeHz}Hz)"
                } else {
                    "${activeHz}Hz"
                }

                val wideColor = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    display.isWideColorGamut
                } else {
                    false
                }
                val hdrNames = mutableListOf<String>()
                var maxNitsStr = ""
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    @Suppress("DEPRECATION")
                    val hdrCaps = display.hdrCapabilities
                    @Suppress("DEPRECATION")
                    val types = hdrCaps?.supportedHdrTypes ?: intArrayOf()
                    for (t in types) {
                        when (t) {
                            1 -> hdrNames.add("Dolby Vision")
                            2 -> hdrNames.add("HDR10")
                            3 -> hdrNames.add("HLG")
                            4 -> hdrNames.add("HDR10+")
                        }
                    }
                    val peak = hdrCaps?.desiredMaxLuminance ?: 0f
                    if (peak >= 200f && peak <= 10_000f) {
                        maxNitsStr = " • ${peak.roundToInt()} nits peak"
                    }
                }
                map["hdrWideColor"] = buildString {
                    append(if (hdrNames.isNotEmpty()) hdrNames.distinct().joinToString(" • ") else "SDR")
                    append(" • ")
                    append(if (wideColor) "Wide Color (DCI-P3)" else "sRGB Gamut")
                    append(maxNitsStr)
                }
            }
        } catch (_: Exception) {
            map["resolution"] = "Unavailable"
            map["density"] = "Unavailable"
            map["screenSizeInches"] = "Unavailable"
            map["refreshRate"] = "60Hz"
            map["hdrWideColor"] = "sRGB"
        }
    }

    private fun populateCameraSpecs(context: Context, map: MutableMap<String, Any>) {
        val backList = mutableListOf<String>()
        val frontList = mutableListOf<String>()
        val seenSensorSignatures = HashSet<String>()

        try {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            fun describeCameraChars(ch: CameraCharacteristics, facing: Int) {
                val pixelSize = ch.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
                val activeRect: Rect? = ch.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
                val mpRaw = if (pixelSize != null) {
                    (pixelSize.width.toDouble() * pixelSize.height.toDouble()) / 1_000_000.0
                } else if (activeRect != null) {
                    (activeRect.width().toDouble() * activeRect.height().toDouble()) / 1_000_000.0
                } else {
                    0.0
                }
                if (mpRaw <= 0.2) return
                val mpLabel = formatMegapixels(mpRaw)
                val apertures = ch.get(CameraCharacteristics.LENS_INFO_AVAILABLE_APERTURES)
                val fStop = if (apertures != null && apertures.isNotEmpty()) {
                    String.format(Locale.US, " f/%.1f", apertures[0])
                } else {
                    ""
                }
                val focalArr = ch.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
                val focalMm = focalArr?.firstOrNull() ?: 0f
                val oisModes = ch.get(CameraCharacteristics.LENS_INFO_AVAILABLE_OPTICAL_STABILIZATION)
                val hasOis = oisModes?.any {
                    it == CameraCharacteristics.LENS_OPTICAL_STABILIZATION_MODE_ON
                } == true
                val oisTag = if (hasOis) ", OIS" else ""
                val sig = "$facing|$mpLabel|$fStop|${(focalMm * 10).roundToInt()}"
                if (!seenSensorSignatures.add(sig)) return
                val entry = "$mpLabel$fStop$oisTag".trim()
                if (facing == CameraCharacteristics.LENS_FACING_BACK) {
                    backList.add(entry)
                } else if (facing == CameraCharacteristics.LENS_FACING_FRONT) {
                    frontList.add(entry)
                }
            }

            for (id in cm.cameraIdList) {
                val ch = cm.getCameraCharacteristics(id)
                val facing = ch.get(CameraCharacteristics.LENS_FACING) ?: continue
                describeCameraChars(ch, facing)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    for (physId in ch.physicalCameraIds) {
                        try {
                            val physChars = cm.getCameraCharacteristics(physId)
                            val pFacing = physChars.get(CameraCharacteristics.LENS_FACING) ?: facing
                            describeCameraChars(physChars, pFacing)
                        } catch (_: Exception) {}
                    }
                }
            }
        } catch (_: Exception) {
        }
        map["backCamera"] = if (backList.isNotEmpty()) backList.distinct().joinToString(" + ") else "Unavailable"
        map["frontCamera"] = if (frontList.isNotEmpty()) frontList.distinct().joinToString(" + ") else "Unavailable"
    }

    private fun formatMegapixels(mp: Double): String {
        if (mp <= 0.1) return "Sensor"
        val marketingTiers = listOf(2, 5, 8, 12, 13, 16, 20, 24, 32, 48, 50, 64, 108, 200)
        for (tier in marketingTiers) {
            if (kotlin.math.abs(mp - tier) <= tier * 0.06) {
                return "$tier MP"
            }
        }
        return String.format(Locale.US, "%.1f MP", mp)
    }

    private fun populateMemoryAndStorage(context: Context, map: MutableMap<String, Any>) {
        // RAM
        try {
            val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            val mi = ActivityManager.MemoryInfo()
            am.getMemoryInfo(mi)
            val totalGb = mi.totalMem.toDouble() / (1024.0 * 1024.0 * 1024.0)
            val availGb = mi.availMem.toDouble() / (1024.0 * 1024.0 * 1024.0)
            val usedGb = (totalGb - availGb).coerceAtLeast(0.0)
            val advertisedRam = snapRamTierGb(totalGb)
            map["ramSummary"] = String.format(
                Locale.US,
                "%d GB RAM (%.1f GB usable • %.1f GB free • %.1f GB used)",
                advertisedRam,
                totalGb,
                availGb,
                usedGb
            )
        } catch (_: Exception) {
            map["ramSummary"] = "Unavailable"
        }

        // Storage
        try {
            val dataDir = Environment.getDataDirectory()
            val stat = StatFs(dataDir.path)
            val usableTotal = stat.totalBytes
            val freeBytes = stat.availableBytes

            var physicalTotal = usableTotal
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                try {
                    val ssm = context.getSystemService(Context.STORAGE_STATS_SERVICE) as StorageStatsManager
                    val totalSys = ssm.getTotalBytes(StorageManager.UUID_DEFAULT)
                    if (totalSys > 0L) physicalTotal = totalSys
                } catch (_: Exception) {}
            }
            val totalGb = physicalTotal.toDouble() / 1_000_000_000.0
            val freeGb = freeBytes.toDouble() / 1_000_000_000.0
            val usedGb = ((physicalTotal - freeBytes).coerceAtLeast(0L)).toDouble() / 1_000_000_000.0
            val snappedStorage = snapStorageTierGb(totalGb)
            map["storageSummary"] = String.format(
                Locale.US,
                "%d GB Total • %.1f GB Available (%.1f GB Used)",
                snappedStorage,
                freeGb,
                usedGb
            )
        } catch (_: Exception) {
            map["storageSummary"] = "Unavailable"
        }
    }

    private fun snapRamTierGb(rawGb: Double): Int {
        val tiers = listOf(2, 3, 4, 6, 8, 12, 16, 24, 32)
        for (t in tiers) {
            if (rawGb <= t + 0.35 && rawGb >= t * 0.72) return t
        }
        return rawGb.roundToInt().coerceAtLeast(1)
    }

    private fun snapStorageTierGb(rawGb: Double): Int {
        val tiers = listOf(32, 64, 128, 256, 512, 1024, 2048)
        for (t in tiers) {
            if (rawGb <= t * 1.08 && rawGb >= t * 0.76) return t
        }
        return rawGb.roundToInt().coerceAtLeast(16)
    }

    private fun populateProcessorSpecs(context: Context, map: MutableMap<String, Any>) {
        // 1. Chipset Identification
        val socMfr = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (Build.SOC_MANUFACTURER ?: "").trim()
        } else ""
        val socModel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (Build.SOC_MODEL ?: "").trim()
        } else ""
        val boardPlatform = readSystemProp("ro.board.platform")
        val chipName = readSystemProp("ro.hardware.chipname")
        val cpuInfoHw = readProcCpuInfoHardware()

        val combinedSocRaw = listOf(socMfr, socModel, chipName, boardPlatform, Build.HARDWARE, cpuInfoHw)
            .filter { it.isNotBlank() && !it.equals("unknown", ignoreCase = true) }
            .joinToString(" ")

        val chipsetName = resolveMarketingChipset(socMfr, socModel, combinedSocRaw)
        map["chipset"] = chipsetName

        // 2. CPU Cores, ARM Microarchitecture (from /proc/cpuinfo CPU part) & Per-Core Clocks
        val coreCount = Runtime.getRuntime().availableProcessors()
        val cpuPartIds = readPerCoreCpuParts()
        val coreSpecs = mutableListOf<Pair<Int, String>>()
        for (i in 0 until coreCount.coerceAtMost(16)) {
            val khz = readSysfsLong("/sys/devices/system/cpu/cpu$i/cpufreq/cpuinfo_max_freq")
                ?: readSysfsLong("/sys/devices/system/cpu/cpu$i/cpufreq/scaling_max_freq")
            val mhz = if (khz != null && khz > 0) (khz / 1000L).toInt() else 0
            val archName = mapArmPartHex(cpuPartIds[i] ?: "")
            if (mhz > 0 || archName.isNotEmpty()) {
                val bucketMhz = if (mhz > 0) ((mhz + 25) / 50) * 50 else 0
                coreSpecs.add(bucketMhz to archName)
            }
        }

        val cpuSummary = if (coreSpecs.isNotEmpty()) {
            val grouped = coreSpecs
                .groupBy { it }
                .entries
                .sortedByDescending { it.key.first }
                .joinToString(" + ") { (spec, cores) ->
                    val (mhz, arch) = spec
                    val corePrefix = if (arch.isNotEmpty()) "${cores.size}×$arch" else "${cores.size}×"
                    if (mhz > 0) {
                        String.format(Locale.US, "%s @ %.2f GHz", corePrefix, mhz / 1000.0)
                    } else {
                        corePrefix
                    }
                }
            "$coreCount Cores ($grouped)"
        } else {
            "$coreCount Cores (${Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a"})"
        }
        map["cpu"] = cpuSummary

        // 3. GPU (Real OpenGL ES GL_RENDERER + GL_VERSION query)
        val (gpuRenderer, glVersion) = queryGlGpuRenderer()
        map["gpu"] = when {
            gpuRenderer.isNotBlank() && glVersion.isNotBlank() -> "$gpuRenderer ($glVersion)"
            gpuRenderer.isNotBlank() -> gpuRenderer
            else -> "Integrated SoC GPU"
        }

        // 4. NPU / TPU / Neural Engine
        map["npuTpu"] = resolveNpuOrTpu(chipsetName, gpuRenderer, combinedSocRaw, context)
    }

    private fun readPerCoreCpuParts(): Map<Int, String> {
        val map = HashMap<Int, String>()
        try {
            var currentProc = -1
            for (line in File("/proc/cpuinfo").readLines()) {
                val trimmed = line.trim()
                if (trimmed.startsWith("processor", ignoreCase = true)) {
                    currentProc = trimmed.substringAfter(':').trim().toIntOrNull() ?: -1
                } else if (trimmed.startsWith("CPU part", ignoreCase = true) && currentProc >= 0) {
                    val hex = trimmed.substringAfter(':').trim().lowercase(Locale.ROOT)
                    map[currentProc] = hex
                }
            }
        } catch (_: Exception) {}
        return map
    }

    private fun mapArmPartHex(hex: String): String {
        return when (hex) {
            "0xd03" -> "Cortex-A53"
            "0xd05" -> "Cortex-A55"
            "0xd07" -> "Cortex-A57"
            "0xd08" -> "Cortex-A72"
            "0xd09" -> "Cortex-A73"
            "0xd0a" -> "Cortex-A75"
            "0xd0b" -> "Cortex-A76"
            "0xd0d" -> "Cortex-A77"
            "0xd41" -> "Cortex-A78"
            "0xd44" -> "Cortex-X1"
            "0xd46" -> "Cortex-A510"
            "0xd47" -> "Cortex-A710"
            "0xd48" -> "Cortex-X2"
            "0xd4b" -> "Cortex-A78C"
            "0xd4d" -> "Cortex-A715"
            "0xd4e" -> "Cortex-X3"
            "0xd80" -> "Cortex-A520"
            "0xd81" -> "Cortex-A720"
            "0xd82" -> "Cortex-X4"
            "0xd85" -> "Cortex-X925"
            "0xd87" -> "Cortex-A725"
            else -> ""
        }
    }

    private fun resolveMarketingChipset(socMfr: String, socModel: String, rawAll: String): String {
        val up = rawAll.uppercase(Locale.ROOT)
        return when {
            up.contains("MT6879") -> "MediaTek Dimensity 7030 / 1080 (6nm)"
            up.contains("MT6877") -> "MediaTek Dimensity 900 / 7050 (6nm)"
            up.contains("MT6878") -> "MediaTek Dimensity 7300 (4nm)"
            up.contains("MT6886") -> "MediaTek Dimensity 7200 (4nm)"
            up.contains("MT6897") -> "MediaTek Dimensity 8300 / 8350 (4nm)"
            up.contains("MT6899") -> "MediaTek Dimensity 8400 (4nm)"
            up.contains("MT6985") -> "MediaTek Dimensity 9200 (4nm)"
            up.contains("MT6989") -> "MediaTek Dimensity 9300 (4nm)"
            up.contains("MT6991") -> "MediaTek Dimensity 9400 (3nm)"
            up.contains("MT6835") -> "MediaTek Dimensity 6100+ / 6300 (6nm)"
            up.contains("SM8750") -> "Qualcomm Snapdragon 8 Elite (3nm)"
            up.contains("SM8650") -> "Qualcomm Snapdragon 8 Gen 3 (4nm)"
            up.contains("SM8635") -> "Qualcomm Snapdragon 8s Gen 3 (4nm)"
            up.contains("SM8550") -> "Qualcomm Snapdragon 8 Gen 2 (4nm)"
            up.contains("SM8475") || up.contains("SM8450") -> "Qualcomm Snapdragon 8+ Gen 1 (4nm)"
            up.contains("SM7675") -> "Qualcomm Snapdragon 7+ Gen 3 (4nm)"
            up.contains("SM7550") -> "Qualcomm Snapdragon 7 Gen 3 (4nm)"
            up.contains("SM7450") -> "Qualcomm Snapdragon 7 Gen 1 (4nm)"
            up.contains("SM7435") -> "Qualcomm Snapdragon 7s Gen 2 (4nm)"
            up.contains("SM6450") -> "Qualcomm Snapdragon 6 Gen 1 (4nm)"
            up.contains("SM4450") -> "Qualcomm Snapdragon 4 Gen 2 (4nm)"
            up.contains("TENSOR G4") || up.contains("ZUMAPRO") -> "Google Tensor G4 (4nm)"
            up.contains("TENSOR G3") || up.contains("ZUMA") -> "Google Tensor G3 (4nm)"
            up.contains("TENSOR G2") -> "Google Tensor G2 (5nm)"
            up.contains("EXYNOS 2400") || up.contains("S5E9945") -> "Samsung Exynos 2400 (4nm)"
            up.contains("EXYNOS 1480") || up.contains("S5E8845") -> "Samsung Exynos 1480 (4nm)"
            up.contains("EXYNOS 1380") || up.contains("S5E8835") -> "Samsung Exynos 1380 (5nm)"
            socMfr.isNotBlank() && socModel.isNotBlank() -> "$socMfr $socModel"
            socModel.isNotBlank() -> socModel
            else -> rawAll.trim().ifEmpty { Build.HARDWARE ?: "SoC Processor" }
        }
    }

    private fun resolveNpuOrTpu(
        chipset: String,
        gpu: String,
        rawAll: String,
        context: Context
    ): String {
        val up = "$chipset $gpu $rawAll".uppercase(Locale.ROOT)
        val nnApiLevel = if (Build.VERSION.SDK_INT >= 27) "Android NNAPI" else "DSP Compute"
        return when {
            up.contains("TENSOR G4") -> "Google Edge TPU (G4 AI Core • $nnApiLevel)"
            up.contains("TENSOR G3") || up.contains("TENSOR") ->
                "Google Edge TPU ($nnApiLevel)"
            up.contains("DIMENSITY 9400") -> "MediaTek NPU 890 (GenAI • 8th-Gen AI)"
            up.contains("DIMENSITY 9300") -> "MediaTek APU 790 AI Processor"
            up.contains("DIMENSITY 8400") -> "MediaTek NPU 880 AI Engine"
            up.contains("DIMENSITY 8300") || up.contains("DIMENSITY 8350") -> "MediaTek APU 780 NPU"
            up.contains("DIMENSITY 7300") -> "MediaTek NPU 655 AI Engine"
            up.contains("DIMENSITY 7030") || up.contains("MT6879") || up.contains("DIMENSITY") ->
                "MediaTek APU 550 AI NPU ($nnApiLevel)"
            up.contains("SNAPDRAGON 8 ELITE") ->
                "Qualcomm Hexagon NPU (Oryon AI • INT4/FP16)"
            up.contains("8 GEN 3") || up.contains("8S GEN 3") ->
                "Qualcomm Hexagon NPU (INT4/FP16 • 45+ TOPS)"
            up.contains("SNAPDRAGON 7") || up.contains("SNAPDRAGON 8") ->
                "Qualcomm Hexagon NPU + Tensor Accelerator"
            up.contains("SNAPDRAGON") || up.contains("SM") || up.contains("ADRENO") ->
                "Qualcomm Hexagon NPU / HVX DSP"
            up.contains("EXYNOS") -> "Samsung Dual-Core Xclipse AI NPU"
            else -> {
                val hasNnapi = try {
                    context.packageManager.hasSystemFeature("android.hardware.neuralnetworks")
                } catch (_: Exception) {
                    false
                }
                if (hasNnapi) "Dedicated Hardware NPU ($nnApiLevel)" else "Integrated DSP / Neural Runtime"
            }
        }
    }

    private fun queryGlGpuRenderer(): Pair<String, String> {
        return try {
            val dpy = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            if (dpy == EGL14.EGL_NO_DISPLAY) return "" to ""
            val vers = IntArray(2)
            if (!EGL14.eglInitialize(dpy, vers, 0, vers, 1)) return "" to ""

            val configAttribs = intArrayOf(
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_NONE
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val numCfg = IntArray(1)
            EGL14.eglChooseConfig(dpy, configAttribs, 0, configs, 0, 1, numCfg, 0)
            val cfg = configs[0] ?: run {
                EGL14.eglTerminate(dpy)
                return "" to ""
            }
            val surfAttribs = intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE)
            val surf = EGL14.eglCreatePbufferSurface(dpy, cfg, surfAttribs, 0)
            val ctxAttribs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
            val eglCtx = EGL14.eglCreateContext(dpy, cfg, EGL14.EGL_NO_CONTEXT, ctxAttribs, 0)
            EGL14.eglMakeCurrent(dpy, surf, surf, eglCtx)
            val vendor = GLES20.glGetString(GLES20.GL_VENDOR) ?: ""
            val renderer = GLES20.glGetString(GLES20.GL_RENDERER) ?: ""
            val glVersion = GLES20.glGetString(GLES20.GL_VERSION) ?: ""
            EGL14.eglMakeCurrent(dpy, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
            EGL14.eglDestroySurface(dpy, surf)
            EGL14.eglDestroyContext(dpy, eglCtx)
            EGL14.eglTerminate(dpy)
            val fullName = if (renderer.isNotBlank() && !renderer.contains(vendor, ignoreCase = true) && vendor.isNotBlank()) {
                "$vendor $renderer".trim()
            } else {
                renderer.trim()
            }
            val cleanVer = Regex("""OpenGL\s+ES(?:-CM)?\s+[\d.]+""", RegexOption.IGNORE_CASE)
                .find(glVersion)?.value ?: ""
            fullName to cleanVer
        } catch (_: Exception) {
            "" to ""
        }
    }

    private fun readSysfsLong(path: String): Long? {
        return try {
            val f = File(path)
            if (f.exists()) f.readText().trim().toLongOrNull() else null
        } catch (_: Exception) {
            null
        }
    }

    private fun readSystemProp(prop: String): String {
        return try {
            val spClass = Class.forName("android.os.SystemProperties")
            val getMethod = spClass.getMethod("get", String::class.java, String::class.java)
            (getMethod.invoke(null, prop, "") as? String)?.trim() ?: ""
        } catch (_: Exception) {
            ""
        }
    }

    private fun readProcCpuInfoHardware(): String {
        return try {
            File("/proc/cpuinfo").readLines()
                .firstOrNull { it.startsWith("Hardware", ignoreCase = true) }
                ?.substringAfter(':')
                ?.trim()
                ?: ""
        } catch (_: Exception) {
            ""
        }
    }
}
