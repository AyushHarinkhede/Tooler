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
        outData: MutableMap<String, Any>
    ) {
        val level = batteryStatus?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = batteryStatus?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val pct = if (level >= 0 && scale > 0) ((level * 100f) / scale).roundToInt() else -1

        // 1. Extra Android 14+ / OEM cycle count check
        var cycles = kernelCycles
        if (cycles <= 0 && batteryStatus != null && Build.VERSION.SDK_INT >= 34) {
            try {
                val extraCycles = batteryStatus.getIntExtra("android.os.extra.CYCLE_COUNT", -1)
                if (extraCycles > 0) cycles = extraCycles
            } catch (_: Exception) {}
        }
        if (cycles <= 0) {
            val cyclePaths = listOf(
                "/sys/class/power_supply/battery/cycle_count",
                "/sys/class/power_supply/bms/cycle_count",
                "/sys/class/power_supply/maxfg/cycle_count",
                "/sys/class/power_supply/bq27xxx-0/cycle_count"
            )
            for (path in cyclePaths) {
                val v = readSysfsLong(path)
                if (v != null && v > 0) {
                    cycles = v.toInt()
                    break
                }
            }
        }

        // 2. Determine realistic OEM Claimed Cycle Lifespan (to 80% health) + Battery Chemistry
        val chemistry = resolveBatteryChemistry(rawTech, brandName, rawModel, designMah)
        val claimedCycles = resolveClaimedCycles(brandName, rawModel, chemistry)

        // 3. Measure Remaining Full-Charge Capacity (mAh)
        var currentFullMah = -1
        var capacitySource = "OEM Design Rated (Kernel Restricted)"

        val fullPaths = listOf(
            "/sys/class/power_supply/battery/charge_full",
            "/sys/class/power_supply/bms/charge_full",
            "/sys/class/power_supply/maxfg/charge_full",
            "/sys/class/power_supply/fg/charge_full",
            "/sys/class/power_supply/bq27xxx-0/charge_full"
        )
        for (path in fullPaths) {
            val raw = readSysfsLong(path) ?: continue
            val mah = normalizeToMah(raw, designMah)
            if (mah != null) {
                currentFullMah = mah
                capacitySource = "Kernel BMS Fuel Gauge"
                break
            }
        }

        if (currentFullMah <= 0 && pct in 18..100) {
            try {
                val ccUah = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER)
                if (ccUah != Int.MIN_VALUE && ccUah > 100_000) {
                    val estFullMah = ((ccUah / 1000.0) / (pct / 100.0)).roundToInt()
                    val minPlausible = (designMah * 0.55).roundToInt()
                    val maxPlausible = (designMah * 1.04).roundToInt()
                    if (estFullMah in minPlausible..maxPlausible) {
                        currentFullMah = estFullMah
                        capacitySource = "Android ChargeCounter Calibration"
                    }
                }
            } catch (_: Exception) {}
        }

        if (currentFullMah <= 0 && cycles > 0) {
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
            (designMah * 1.03).roundToInt()
        )
        val healthPct = if (designMah > 0) {
            ((clampedCurrentMah.toDouble() / designMah.toDouble()) * 100.0)
                .roundToInt()
                .coerceIn(50, 100)
        } else {
            100
        }

        val lossMah = (designMah - clampedCurrentMah).coerceAtLeast(0)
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
        outData["claimedCycles"] = claimedCycles
        outData["cyclesRemaining"] = cyclesRemaining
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
            designMah >= 5800 && (
                br in listOf("ONEPLUS", "REALME", "XIAOMI", "REDMI", "POCO", "VIVO", "IQOO", "OPPO", "HUAWEI") ||
                    mdl.contains("GT 7") || mdl.contains("13") || mdl.contains("X200") ||
                    mdl.contains("FIND X8") || mdl.contains("MAGIC") || mdl.contains("15")
                )
        if (isKnownSiC) {
            return "Silicon-Carbon (Si/C)"
        }
        return when {
            techClean.contains("si", ignoreCase = true) && techClean.contains("carb", ignoreCase = true) ->
                "Silicon-Carbon (Si/C)"
            techClean.contains("poly", ignoreCase = true) || techClean.contains("li-po", ignoreCase = true) ->
                "Li-Polymer (Li-poly)"
            techClean.contains("li-ion", ignoreCase = true) ->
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
            br in listOf("XIAOMI", "REDMI", "POCO", "VIVO", "IQOO") -> 1000
            else -> 800
        }
    }

    private fun normalizeToMah(raw: Long, designMah: Int): Int? {
        val mah = when {
            raw in 100_000L..20_000_000L -> (raw / 1000.0).roundToInt()
            raw in 1_000L..20_000L -> raw.toInt()
            else -> return null
        }
        val minOk = (designMah * 0.50).roundToInt()
        val maxOk = (designMah * 1.15).roundToInt()
        return if (mah in minOk..maxOk) mah else null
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
        map["brand"] = brandName
        map["model"] = modelName
        map["rawModel"] = Build.MODEL ?: modelName
        map["deviceCodename"] = Build.DEVICE ?: ""
        map["board"] = Build.BOARD ?: ""
        map["hardware"] = Build.HARDWARE ?: ""
        map["androidVersion"] = "${Build.VERSION.RELEASE ?: "14"} (API ${Build.VERSION.SDK_INT})"
        map["abiList"] = Build.SUPPORTED_ABIS.joinToString(", ")

        // 1. Display Specs (Screen size, resolution, density, refresh rates, HDR, Wide Color)
        populateDisplaySpecs(context, map)

        // 2. Cameras (Front & Back MP via Camera2)
        populateCameraSpecs(context, map)

        // 3. RAM & Storage
        populateMemoryAndStorage(context, map)

        // 4. Processor: Chipset, CPU cores/freqs, GPU (OpenGL ES renderer), NPU / TPU
        populateProcessorSpecs(context, map)

        return map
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
            val bucket = when {
                dpi >= 560 -> "xxxhdpi"
                dpi >= 440 -> "xxhdpi"
                dpi >= 300 -> "xhdpi"
                dpi >= 220 -> "hdpi"
                else -> "mdpi"
            }
            map["density"] = "$dpi dpi ($bucket)"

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
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    @Suppress("DEPRECATION")
                    val types = display.hdrCapabilities?.supportedHdrTypes ?: intArrayOf()
                    for (t in types) {
                        when (t) {
                            1 -> hdrNames.add("Dolby Vision")
                            2 -> hdrNames.add("HDR10")
                            3 -> hdrNames.add("HLG")
                            4 -> hdrNames.add("HDR10+")
                        }
                    }
                }
                map["hdrWideColor"] = buildString {
                    append(if (hdrNames.isNotEmpty()) hdrNames.distinct().joinToString(" • ") else "SDR")
                    append(" • ")
                    append(if (wideColor) "Wide Color (DCI-P3)" else "sRGB Gamut")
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
        try {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            for (id in cm.cameraIdList) {
                val ch = cm.getCameraCharacteristics(id)
                val facing = ch.get(CameraCharacteristics.LENS_FACING) ?: continue
                val pixelSize = ch.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
                val activeRect: Rect? = ch.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
                val mpRaw = if (pixelSize != null) {
                    (pixelSize.width.toDouble() * pixelSize.height.toDouble()) / 1_000_000.0
                } else if (activeRect != null) {
                    (activeRect.width().toDouble() * activeRect.height().toDouble()) / 1_000_000.0
                } else {
                    0.0
                }
                val mpLabel = formatMegapixels(mpRaw)
                val apertures = ch.get(CameraCharacteristics.LENS_INFO_AVAILABLE_APERTURES)
                val fStop = if (apertures != null && apertures.isNotEmpty()) {
                    String.format(Locale.US, " f/%.1f", apertures[0])
                } else {
                    ""
                }
                val oisModes = ch.get(CameraCharacteristics.LENS_INFO_AVAILABLE_OPTICAL_STABILIZATION)
                val hasOis = oisModes?.any {
                    it == CameraCharacteristics.LENS_OPTICAL_STABILIZATION_MODE_ON
                } == true
                val oisTag = if (hasOis) ", OIS" else ""
                val entry = "$mpLabel$fStop$oisTag".trim()

                if (facing == CameraCharacteristics.LENS_FACING_BACK) {
                    backList.add(entry)
                } else if (facing == CameraCharacteristics.LENS_FACING_FRONT) {
                    frontList.add(entry)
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
            if (kotlin.math.abs(mp - tier) <= tier * 0.05) {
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
            val advertisedRam = snapRamTierGb(totalGb)
            map["ramSummary"] = String.format(
                Locale.US,
                "%d GB RAM (%.1f GB total • %.1f GB free)",
                advertisedRam,
                totalGb,
                availGb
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
            val snappedStorage = snapStorageTierGb(totalGb)
            map["storageSummary"] = String.format(
                Locale.US,
                "%d GB Total • %.1f GB Free",
                snappedStorage,
                freeGb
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

        // 2. CPU Cores & Per-Core Max Frequencies
        val coreCount = Runtime.getRuntime().availableProcessors()
        val freqsMhz = mutableListOf<Int>()
        for (i in 0 until coreCount.coerceAtMost(16)) {
            val khz = readSysfsLong("/sys/devices/system/cpu/cpu$i/cpufreq/cpuinfo_max_freq")
                ?: readSysfsLong("/sys/devices/system/cpu/cpu$i/cpufreq/scaling_max_freq")
            if (khz != null && khz > 0) {
                freqsMhz.add((khz / 1000L).toInt())
            }
        }
        val cpuSummary = if (freqsMhz.isNotEmpty()) {
            val grouped = freqsMhz
                .groupBy { ((it + 25) / 50) * 50 }
                .entries
                .sortedByDescending { it.key }
                .joinToString(" + ") { (mhz, cores) ->
                    String.format(Locale.US, "%d×%.2f GHz", cores.size, mhz / 1000.0)
                }
            "$coreCount Cores ($grouped)"
        } else {
            "$coreCount Cores (${Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a"})"
        }
        map["cpu"] = cpuSummary

        // 3. GPU (Real OpenGL ES GL_RENDERER query)
        val gpuRenderer = queryGlGpuRenderer()
        map["gpu"] = if (gpuRenderer.isNotBlank()) gpuRenderer else "Integrated SoC GPU"

        // 4. NPU / TPU / Neural Engine
        map["npuTpu"] = resolveNpuOrTpu(chipsetName, gpuRenderer, combinedSocRaw, context)
    }

    private fun resolveMarketingChipset(socMfr: String, socModel: String, rawAll: String): String {
        val up = rawAll.uppercase(Locale.ROOT)
        return when {
            up.contains("MT6879") -> "MediaTek Dimensity 7030 / 1080 (6nm)"
            up.contains("MT6877") -> "MediaTek Dimensity 900 / 7050 (6nm)"
            up.contains("MT6897") -> "MediaTek Dimensity 8300 (4nm)"
            up.contains("MT6989") -> "MediaTek Dimensity 9300 (4nm)"
            up.contains("MT6991") -> "MediaTek Dimensity 9400 (3nm)"
            up.contains("SM8750") -> "Qualcomm Snapdragon 8 Elite (3nm)"
            up.contains("SM8650") -> "Qualcomm Snapdragon 8 Gen 3 (4nm)"
            up.contains("SM8550") -> "Qualcomm Snapdragon 8 Gen 2 (4nm)"
            up.contains("SM8475") || up.contains("SM8450") -> "Qualcomm Snapdragon 8+ Gen 1 (4nm)"
            up.contains("SM7550") -> "Qualcomm Snapdragon 7 Gen 3 (4nm)"
            up.contains("SM7450") -> "Qualcomm Snapdragon 7 Gen 1 (4nm)"
            up.contains("SM7435") -> "Qualcomm Snapdragon 7s Gen 2 (4nm)"
            up.contains("SM6450") -> "Qualcomm Snapdragon 6 Gen 1 (4nm)"
            up.contains("TENSOR G4") || up.contains("ZUMAPRO") -> "Google Tensor G4 (4nm)"
            up.contains("TENSOR G3") || up.contains("ZUMA") -> "Google Tensor G3 (4nm)"
            up.contains("TENSOR G2") -> "Google Tensor G2 (5nm)"
            up.contains("EXYNOS 2400") || up.contains("S5E9945") -> "Samsung Exynos 2400 (4nm)"
            up.contains("EXYNOS 1480") || up.contains("S5E8845") -> "Samsung Exynos 1480 (4nm)"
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
            up.contains("TENSOR G4") || up.contains("TENSOR G3") || up.contains("TENSOR") ->
                "Google Edge TPU ($nnApiLevel)"
            up.contains("DIMENSITY 9400") -> "MediaTek NPU 890 (GenAI Engine)"
            up.contains("DIMENSITY 9300") -> "MediaTek APU 790 AI Processor"
            up.contains("DIMENSITY 8300") -> "MediaTek APU 780 NPU"
            up.contains("DIMENSITY 7030") || up.contains("MT6879") || up.contains("DIMENSITY") ->
                "MediaTek APU 550 AI NPU ($nnApiLevel)"
            up.contains("SNAPDRAGON 8 ELITE") || up.contains("8 GEN 3") ->
                "Qualcomm Hexagon NPU (INT4/FP16)"
            up.contains("SNAPDRAGON") || up.contains("SM") || up.contains("ADRENO") ->
                "Qualcomm Hexagon NPU / HVX DSP"
            up.contains("EXYNOS") -> "Samsung Dual-Core Xclipse NPU"
            else -> {
                val hasNnapi = try {
                    context.packageManager.hasSystemFeature("android.hardware.neuralnetworks")
                } catch (_: Exception) {
                    false
                }
                if (hasNnapi) "Dedicated NPU ($nnApiLevel)" else "Integrated DSP / Neural Runtime"
            }
        }
    }

    private fun queryGlGpuRenderer(): String {
        return try {
            val dpy = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            if (dpy == EGL14.EGL_NO_DISPLAY) return ""
            val vers = IntArray(2)
            if (!EGL14.eglInitialize(dpy, vers, 0, vers, 1)) return ""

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
                return ""
            }
            val surfAttribs = intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE)
            val surf = EGL14.eglCreatePbufferSurface(dpy, cfg, surfAttribs, 0)
            val ctxAttribs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
            val eglCtx = EGL14.eglCreateContext(dpy, cfg, EGL14.EGL_NO_CONTEXT, ctxAttribs, 0)
            EGL14.eglMakeCurrent(dpy, surf, surf, eglCtx)
            val vendor = GLES20.glGetString(GLES20.GL_VENDOR) ?: ""
            val renderer = GLES20.glGetString(GLES20.GL_RENDERER) ?: ""
            EGL14.eglMakeCurrent(dpy, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
            EGL14.eglDestroySurface(dpy, surf)
            EGL14.eglDestroyContext(dpy, eglCtx)
            EGL14.eglTerminate(dpy)
            if (renderer.isNotBlank() && !renderer.contains(vendor, ignoreCase = true) && vendor.isNotBlank()) {
                "$vendor $renderer".trim()
            } else {
                renderer.trim()
            }
        } catch (_: Exception) {
            ""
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
