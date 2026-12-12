package com.tooler.tooler

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Resources
import android.os.BatteryManager
import android.os.Build
import org.xmlpull.v1.XmlPullParser
import java.io.File
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * TOOLER HARDWARE POWER & BATTERY TELEMETRY ENGINE
 * ---------------------------------------------------------------------------
 * Hardware-first battery capacity and charging telemetry engine:
 * 1. Discovers actual kernel fuel-gauge / BMS sysfs directories dynamically
 *    under /sys/class/power_supply and /sys/class/oplus_chg/battery.
 * 2. Reads battery design & full-charge capacity across sysfs, Android system
 *    power_profile.xml + PowerProfile API, and BatteryManager ChargeCounter /
 *    EnergyCounter HAL telemetry, reconciling 2S dual-cell packs and regional SKUs.
 * 3. Never overrides real hardware capacity with a generic 5000 mAh fallback.
 * 4. Normalizes current_now / current_average across µA and mA kernel units,
 *    preserves genuine slow-USB and high-drain readings, detects VBUS power,
 *    negotiated charger brick wattage, conversion efficiency, and cycle counts.
 */
object ToolerPowerTelemetryEngine {

    data class HardwareSpec(
        val capacityMah: Int,
        val maxWatts: Int,
        val fastChargeName: String,
        val friendlyModel: String? = null,
        val isDualCell: Boolean = false
    )

    data class CapacityResolution(
        val designMah: Int,
        val source: String,
        val sysfsFullMah: Int?,
        val chargeCounterFullMah: Int?,
        val dualCellDetected: Boolean
    )

    data class BrandChargingDefaults(
        val maxWatts: Int,
        val fastChargeName: String
    )

    @Volatile
    private var cachedBatterySysfsDirs: List<File>? = null

    @Volatile
    private var cachedUsbSysfsDirs: List<File>? = null

    @Volatile
    private var cachedPowerProfileMah: Double? = null

    @Volatile
    private var powerProfileLookedUp: Boolean = false

    @Volatile
    private var cachedMarketName: String? = null

    @Volatile
    private var detectedBmCurrentInUa: Boolean? = null

    @Volatile
    private var detectedSysCurrentInUa: Boolean? = null

    // Session peak charging brick tracker (reset on unplug or plug-type change)
    private val sessionLock = Any()
    private var sessionPeakBrickWatts: Int = 0
    private var wasChargingSession: Boolean = false
    private var lastPlugType: String = "UNPLUGGED"

    fun resolveBrand(rawMfr: String, rawBrand: String, rawModel: String): String {
        val b = rawBrand.trim().uppercase(Locale.ROOT)
        val m = rawMfr.trim().uppercase(Locale.ROOT)
        val mdl = rawModel.trim().uppercase(Locale.ROOT)

        return when {
            b.contains("MOTOROLA") || m.contains("MOTOROLA") || b == "MOTO" || mdl.contains("MOTO") -> "MOTOROLA"
            b.contains("SAMSUNG") || m.contains("SAMSUNG") || mdl.startsWith("SM-") -> "SAMSUNG"
            b.contains("APPLE") || m.contains("APPLE") || mdl.contains("IPHONE") || mdl.contains("IPAD") -> "APPLE"
            b.contains("GOOGLE") || m.contains("GOOGLE") || mdl.contains("PIXEL") -> "GOOGLE"
            b.contains("CMF") || m.contains("CMF") || mdl.contains("CMF") -> "CMF"
            b.contains("NOTHING") || m.contains("NOTHING") || mdl.contains("NOTHING") -> "NOTHING"
            b.contains("ONEPLUS") || m.contains("ONEPLUS") || mdl.contains("ONEPLUS") -> "ONEPLUS"
            b.contains("POCO") || mdl.contains("POCO") -> "POCO"
            b.contains("REDMI") || mdl.contains("REDMI") -> "REDMI"
            b.contains("XIAOMI") || m.contains("XIAOMI") || b == "MI" || mdl.contains("XIAOMI") || mdl.startsWith("MI ") -> "XIAOMI"
            b.contains("REALME") || m.contains("REALME") || mdl.contains("REALME") || mdl.startsWith("RMX") -> "REALME"
            b.contains("IQOO") || mdl.contains("IQOO") -> "IQOO"
            b.contains("VIVO") || m.contains("VIVO") -> "VIVO"
            b.contains("OPPO") || m.contains("OPPO") -> "OPPO"
            b.contains("HONOR") || m.contains("HONOR") || mdl.contains("HONOR") -> "HONOR"
            b.contains("HUAWEI") || m.contains("HUAWEI") || b.contains("HUWAI") -> "HUAWEI"
            b.contains("INFINIX") || m.contains("INFINIX") -> "INFINIX"
            b.contains("TECNO") || m.contains("TECNO") || b.contains("TECHNO") -> "TECNO"
            b.contains("AI+") || b.contains("AI PLUS") || m.contains("NXTQUANTUM") || mdl.contains("AI+") -> "AI+"
            b.contains("ITEL") || m.contains("ITEL") -> "ITEL"
            b.contains("LAVA") || m.contains("LAVA") -> "LAVA"
            b.contains("NOKIA") || m.contains("NOKIA") -> "NOKIA"
            b.contains("HMD") || m.contains("HMD") || b.contains("HMT") -> "HMD"
            b.contains("SONY") || m.contains("SONY") -> "SONY"
            b.contains("ASUS") || m.contains("ASUS") -> "ASUS"
            b.contains("LENOVO") || m.contains("LENOVO") -> "LENOVO"
            b.contains("LG") || m.contains("LG") || m.contains("LGE") -> "LG"
            m.isNotEmpty() && m != "UNKNOWN" -> m
            b.isNotEmpty() && b != "UNKNOWN" -> b
            else -> "ANDROID"
        }
    }

    /**
     * Reads read-only OEM marketing name properties (ignoring user-editable device nickname).
     */
    fun readReadOnlySystemMarketName(): String {
        cachedMarketName?.let { return it }
        val props = listOf(
            "ro.product.marketname",
            "ro.product.vendor.marketname",
            "ro.product.odm.marketname",
            "ro.vendor.oplus.market.name",
            "ro.oppo.market.name",
            "ro.vivo.market.name",
            "ro.config.marketing_name",
            "ro.product.model.display",
            "ro.sem.product.model"
        )
        for (prop in props) {
            val v = readSystemProp(prop)
            if (v.isNotBlank() && !v.equals("unknown", ignoreCase = true)) {
                cachedMarketName = v
                return v
            }
        }
        cachedMarketName = ""
        return ""
    }

    fun resolveBrandChargingDefaults(brand: String): BrandChargingDefaults {
        return when (brand.uppercase(Locale.ROOT)) {
            "MOTOROLA" -> BrandChargingDefaults(68, "TurboPower")
            "SAMSUNG" -> BrandChargingDefaults(45, "Super Fast Charging")
            "ONEPLUS" -> BrandChargingDefaults(80, "SUPERVOOC")
            "REALME" -> BrandChargingDefaults(67, "SUPERVOOC")
            "OPPO" -> BrandChargingDefaults(80, "SUPERVOOC")
            "VIVO" -> BrandChargingDefaults(80, "FlashCharge")
            "IQOO" -> BrandChargingDefaults(80, "FlashCharge")
            "XIAOMI" -> BrandChargingDefaults(90, "HyperCharge")
            "REDMI" -> BrandChargingDefaults(67, "Turbo Charge")
            "POCO" -> BrandChargingDefaults(67, "Turbo Charge")
            "HONOR" -> BrandChargingDefaults(66, "SuperCharge")
            "HUAWEI" -> BrandChargingDefaults(66, "SuperCharge")
            "GOOGLE" -> BrandChargingDefaults(30, "USB-PD 3.0 PPS")
            "APPLE" -> BrandChargingDefaults(27, "USB-PD Fast Charge")
            "NOTHING" -> BrandChargingDefaults(45, "PD 3.0 Fast Charge")
            "CMF" -> BrandChargingDefaults(33, "PD 3.0 Fast Charge")
            "INFINIX", "TECNO" -> BrandChargingDefaults(45, "All-Round FastCharge")
            "LAVA" -> BrandChargingDefaults(33, "Fast Charge")
            "ASUS" -> BrandChargingDefaults(65, "HyperCharge")
            "SONY" -> BrandChargingDefaults(30, "USB-PD 3.0")
            else -> BrandChargingDefaults(0, "USB-PD / Fast Charge")
        }
    }

    /**
     * Optional exact model profile lookup.
     * IMPORTANT: Returns null when the exact model/SKU is not matched.
     * Never returns a generic 5000 mAh catch-all so unknown 5000/6000/7000+ mAh
     * devices always fall through to real hardware telemetry.
     */
    fun resolveKnownHardwareSpec(
        brand: String,
        rawModel: String,
        rawDevice: String,
        rawProduct: String,
        marketName: String = ""
    ): HardwareSpec? {
        val mdl = "$rawModel $marketName".trim().uppercase(Locale.ROOT)
        val dev = rawDevice.trim().uppercase(Locale.ROOT)
        val prd = rawProduct.trim().uppercase(Locale.ROOT)

        // 1. MOTOROLA
        if (brand == "MOTOROLA" || mdl.contains("MOTO") || dev.contains("MANAUS") || dev.contains("CORFU")) {
            return when {
                mdl.contains("EDGE 60 PRO") -> HardwareSpec(6000, 90, "TurboPower 90W", "EDGE 60 PRO", false)
                mdl.contains("EDGE 60 STYLUS") -> HardwareSpec(5000, 68, "TurboPower 68W", "EDGE 60 STYLUS", false)
                mdl.contains("EDGE 60 FUSION") -> HardwareSpec(5500, 68, "TurboPower 68W", "EDGE 60 FUSION", false)
                mdl.contains("EDGE 60") -> HardwareSpec(5200, 68, "TurboPower 68W", "EDGE 60", false)
                mdl.contains("EDGE 40 NEO") || dev.contains("MANAUS") || mdl.contains("XT2307") ->
                    HardwareSpec(5000, 68, "TurboPower 68W", "EDGE 40 NEO", true)
                mdl.contains("EDGE 40 PRO") || dev.contains("RTWO") || mdl.contains("XT2301") ->
                    HardwareSpec(4600, 125, "TurboPower 125W", "EDGE 40 PRO", true)
                mdl.contains("EDGE 40") || dev.contains("CORFU") || mdl.contains("XT2303") ->
                    HardwareSpec(4400, 68, "TurboPower 68W", "EDGE 40", true)
                mdl.contains("EDGE 50 PRO") || mdl.contains("XT2403") ->
                    HardwareSpec(4500, 125, "TurboPower 125W", "EDGE 50 PRO", true)
                mdl.contains("EDGE 50 FUSION") || mdl.contains("XT2429") ->
                    HardwareSpec(5000, 68, "TurboPower 68W", "EDGE 50 FUSION", true)
                mdl.contains("EDGE 50 ULTRA") || mdl.contains("XT2401") ->
                    HardwareSpec(4500, 125, "TurboPower 125W", "EDGE 50 ULTRA", true)
                mdl.contains("EDGE 50 NEO") || mdl.contains("XT2409") ->
                    HardwareSpec(4310, 68, "TurboPower 68W", "EDGE 50 NEO", false)
                mdl.contains("EDGE 50") -> HardwareSpec(5000, 68, "TurboPower 68W", "EDGE 50", false)
                mdl.contains("EDGE 30 NEO") || mdl.contains("XT2245") ->
                    HardwareSpec(4020, 68, "TurboPower 68W", "EDGE 30 NEO", false)
                mdl.contains("EDGE 30 ULTRA") -> HardwareSpec(4610, 125, "TurboPower 125W", "EDGE 30 ULTRA", true)
                mdl.contains("EDGE 30 FUSION") -> HardwareSpec(4400, 68, "TurboPower 68W", "EDGE 30 FUSION", true)
                mdl.contains("EDGE 30 PRO") -> HardwareSpec(4800, 68, "TurboPower 68W", "EDGE 30 PRO", true)
                mdl.contains("EDGE 30") -> HardwareSpec(4020, 33, "TurboPower 33W", "EDGE 30", false)
                mdl.contains("EDGE 20 PRO") -> HardwareSpec(4500, 30, "TurboPower 30W", "EDGE 20 PRO", false)
                mdl.contains("EDGE 20 FUSION") -> HardwareSpec(5000, 30, "TurboPower 30W", "EDGE 20 FUSION", false)
                mdl.contains("EDGE 20") -> HardwareSpec(4000, 30, "TurboPower 30W", "EDGE 20", false)
                mdl.contains("G64") || mdl.contains("G54") -> HardwareSpec(6000, 33, "TurboPower 33W", null, false)
                mdl.contains("G85") || mdl.contains("G84") || mdl.contains("G73") || mdl.contains("G72") ||
                mdl.contains("G62") || mdl.contains("G55") || mdl.contains("G52") || mdl.contains("G45") ||
                mdl.contains("G42") || mdl.contains("G35") || mdl.contains("G34") || mdl.contains("G32") ||
                mdl.contains("G24") || mdl.contains("G14") || mdl.contains("G04") || mdl.contains("G22") ->
                    HardwareSpec(5000, 30, "TurboPower 30W", null, false)
                mdl.contains("RAZR 50 ULTRA") -> HardwareSpec(4000, 45, "TurboPower 45W", "RAZR 50 ULTRA", false)
                mdl.contains("RAZR 40 ULTRA") -> HardwareSpec(3800, 30, "TurboPower 30W", "RAZR 40 ULTRA", false)
                else -> null
            }
        }

        // 2. SAMSUNG GALAXY
        if (brand == "SAMSUNG" || mdl.startsWith("SM-")) {
            return when {
                mdl.contains("S938") || mdl.contains("S25 ULTRA") -> HardwareSpec(5000, 45, "Super Fast Charging 2.0", "GALAXY S25 ULTRA")
                mdl.contains("S936") || mdl.contains("S25+") -> HardwareSpec(4900, 45, "Super Fast Charging 2.0", "GALAXY S25+")
                mdl.contains("S931") || mdl.contains("S25") -> HardwareSpec(4000, 25, "Super Fast Charging", "GALAXY S25")
                mdl.contains("S928") || mdl.contains("S24 ULTRA") -> HardwareSpec(5000, 45, "Super Fast Charging 2.0", "GALAXY S24 ULTRA")
                mdl.contains("S926") || mdl.contains("S24+") -> HardwareSpec(4900, 45, "Super Fast Charging 2.0", "GALAXY S24+")
                mdl.contains("S921") || mdl.contains("S24") -> HardwareSpec(4000, 25, "Super Fast Charging", "GALAXY S24")
                mdl.contains("S918") || mdl.contains("S23 ULTRA") -> HardwareSpec(5000, 45, "Super Fast Charging 2.0", "GALAXY S23 ULTRA")
                mdl.contains("S916") || mdl.contains("S23+") -> HardwareSpec(4700, 45, "Super Fast Charging 2.0", "GALAXY S23+")
                mdl.contains("S911") || mdl.contains("S23") -> HardwareSpec(3900, 25, "Super Fast Charging", "GALAXY S23")
                mdl.contains("S908") || mdl.contains("S22 ULTRA") -> HardwareSpec(5000, 45, "Super Fast Charging 2.0", "GALAXY S22 ULTRA")
                mdl.contains("S906") || mdl.contains("S22+") -> HardwareSpec(4500, 45, "Super Fast Charging 2.0", "GALAXY S22+")
                mdl.contains("S901") || mdl.contains("S22") -> HardwareSpec(3700, 25, "Super Fast Charging", "GALAXY S22")
                mdl.contains("G998") || mdl.contains("S21 ULTRA") -> HardwareSpec(5000, 25, "Super Fast Charging", "GALAXY S21 ULTRA")
                mdl.contains("F956") || mdl.contains("FOLD 6") -> HardwareSpec(4400, 25, "Super Fast Charging", "GALAXY Z FOLD 6", true)
                mdl.contains("F946") || mdl.contains("FOLD 5") -> HardwareSpec(4400, 25, "Super Fast Charging", "GALAXY Z FOLD 5", true)
                mdl.contains("F741") || mdl.contains("FLIP 6") -> HardwareSpec(4000, 25, "Super Fast Charging", "GALAXY Z FLIP 6", true)
                mdl.contains("F731") || mdl.contains("FLIP 5") -> HardwareSpec(3700, 25, "Super Fast Charging", "GALAXY Z FLIP 5", true)
                mdl.contains("M356") || mdl.contains("M346") || mdl.contains("M546") || mdl.contains("F546") ||
                mdl.contains("M156") || mdl.contains("E156") || mdl.contains("F156") ->
                    HardwareSpec(6000, 25, "Super Fast Charging", null)
                mdl.contains("A566") || mdl.contains("A366") ->
                    HardwareSpec(5000, 45, "Super Fast Charging 2.0", null)
                mdl.contains("A556") || mdl.contains("A546") || mdl.contains("A356") || mdl.contains("A346") ||
                mdl.contains("A156") || mdl.contains("A146") ->
                    HardwareSpec(5000, 25, "Super Fast Charging", null)
                else -> null
            }
        }

        // 3. ONEPLUS
        if (brand == "ONEPLUS") {
            return when {
                mdl.contains("ONEPLUS 13R") || mdl.contains("CPH2645") || mdl.contains("CPH2691") ->
                    HardwareSpec(6000, 80, "SUPERVOOC 80W", "ONEPLUS 13R", false)
                mdl.contains("ONEPLUS 13") || mdl.contains("CPH2653") || mdl.contains("CPH2655") || mdl.contains("PJZ110") ->
                    HardwareSpec(6000, 100, "SUPERVOOC 100W", "ONEPLUS 13", true)
                mdl.contains("ACE 5 PRO") || mdl.contains("PKR110") ->
                    HardwareSpec(6100, 100, "SUPERVOOC 100W", "ONEPLUS ACE 5 PRO", true)
                mdl.contains("ACE 5") || mdl.contains("PKG110") ->
                    HardwareSpec(6400, 80, "SUPERVOOC 80W", "ONEPLUS ACE 5", false)
                mdl.contains("NORD 4") || mdl.contains("CPH2661") || mdl.contains("CPH2663") ->
                    HardwareSpec(5500, 100, "SUPERVOOC 100W", "NORD 4", true)
                mdl.contains("12R") || mdl.contains("CPH2585") || mdl.contains("CPH2609") ->
                    HardwareSpec(5500, 100, "SUPERVOOC 100W", "ONEPLUS 12R", true)
                mdl.contains("ONEPLUS 12") || mdl.contains("CPH2573") || mdl.contains("CPH2581") || mdl.contains("CPH2583") || mdl.contains("PJD110") ->
                    HardwareSpec(5400, 100, "SUPERVOOC 100W", "ONEPLUS 12", true)
                mdl.contains("11R") || mdl.contains("ONEPLUS 11") || mdl.contains("CPH2447") || mdl.contains("CPH2449") ->
                    HardwareSpec(5000, 100, "SUPERVOOC 100W", null, true)
                mdl.contains("10 PRO") -> HardwareSpec(5000, 80, "SUPERVOOC 80W", "ONEPLUS 10 PRO", true)
                mdl.contains("10T") -> HardwareSpec(4800, 150, "SUPERVOOC 150W", "ONEPLUS 10T", true)
                mdl.contains("CE4") || mdl.contains("CPH2613") -> HardwareSpec(5500, 100, "SUPERVOOC 100W", "NORD CE4", true)
                mdl.contains("NORD 3") -> HardwareSpec(5000, 80, "SUPERVOOC 80W", "NORD 3", true)
                else -> null
            }
        }

        // 4. GOOGLE PIXEL
        if (brand == "GOOGLE" || mdl.contains("PIXEL")) {
            return when {
                mdl.contains("9A") -> HardwareSpec(5100, 23, "USB-PD 3.0 PPS", "PIXEL 9A")
                mdl.contains("9 PRO XL") -> HardwareSpec(5060, 37, "USB-PD 3.0 PPS", "PIXEL 9 PRO XL")
                mdl.contains("9 PRO") || mdl.contains("PIXEL 9") -> HardwareSpec(4700, 27, "USB-PD 3.0 PPS", null)
                mdl.contains("8 PRO") -> HardwareSpec(5050, 30, "USB-PD 3.0 PPS", "PIXEL 8 PRO")
                mdl.contains("8A") -> HardwareSpec(4492, 18, "USB-PD 3.0 PPS", "PIXEL 8A")
                mdl.contains("PIXEL 8") -> HardwareSpec(4575, 27, "USB-PD 3.0 PPS", "PIXEL 8")
                mdl.contains("7 PRO") -> HardwareSpec(5000, 23, "USB-PD 3.0 PPS", "PIXEL 7 PRO")
                mdl.contains("7A") -> HardwareSpec(4385, 18, "USB-PD 3.0 PPS", "PIXEL 7A")
                mdl.contains("PIXEL 7") -> HardwareSpec(4355, 20, "USB-PD 3.0 PPS", "PIXEL 7")
                mdl.contains("6 PRO") -> HardwareSpec(5003, 23, "USB-PD 3.0 PPS", "PIXEL 6 PRO")
                mdl.contains("6A") -> HardwareSpec(4410, 18, "USB-PD 3.0 PPS", "PIXEL 6A")
                mdl.contains("PIXEL 6") -> HardwareSpec(4614, 21, "USB-PD 3.0 PPS", "PIXEL 6")
                else -> null
            }
        }

        // 5. NOTHING & CMF
        if (brand == "NOTHING" || brand == "CMF") {
            return when {
                mdl.contains("3A PRO") || mdl.contains("3A") -> HardwareSpec(5000, 50, "Fast Charging 50W", null)
                mdl.contains("PHONE (2A)") || mdl.contains("PHONE 2A") || mdl.contains("A142") ->
                    HardwareSpec(5000, 45, "Fast Charging 45W", "PHONE (2A)")
                mdl.contains("PHONE (2)") || mdl.contains("PHONE 2") || mdl.contains("A065") ->
                    HardwareSpec(4700, 45, "Fast Charging 45W", "PHONE (2)")
                mdl.contains("PHONE (1)") || mdl.contains("PHONE 1") || mdl.contains("A063") ->
                    HardwareSpec(4500, 33, "Fast Charging 33W", "PHONE (1)")
                mdl.contains("CMF") -> HardwareSpec(5000, 33, "Fast Charging 33W", "CMF PHONE")
                else -> null
            }
        }

        // 6. XIAOMI / REDMI / POCO
        if (brand == "XIAOMI" || brand == "REDMI" || brand == "POCO") {
            return when {
                mdl.contains("TURBO 4 PRO") || mdl.contains("POCO F7") && !mdl.contains("PRO") && !mdl.contains("ULTRA") ->
                    HardwareSpec(7550, 90, "HyperCharge 90W", null)
                mdl.contains("POCO F7 ULTRA") -> HardwareSpec(5300, 120, "HyperCharge 120W", "POCO F7 ULTRA", true)
                mdl.contains("POCO F7 PRO") -> HardwareSpec(6000, 90, "HyperCharge 90W", "POCO F7 PRO")
                mdl.contains("TURBO 4") || mdl.contains("POCO X7 PRO") -> HardwareSpec(6550, 90, "HyperCharge 90W", null)
                mdl.contains("NOTE 14 PRO+") -> HardwareSpec(6200, 90, "HyperCharge 90W", "NOTE 14 PRO+")
                mdl.contains("15 ULTRA") -> HardwareSpec(5410, 90, "HyperCharge 90W", "XIAOMI 15 ULTRA")
                mdl.contains("15 PRO") -> HardwareSpec(6100, 90, "HyperCharge 90W", "XIAOMI 15 PRO")
                mdl.contains("XIAOMI 15") -> HardwareSpec(5400, 90, "HyperCharge 90W", "XIAOMI 15")
                mdl.contains("14 ULTRA") -> HardwareSpec(5000, 90, "HyperCharge 90W", "XIAOMI 14 ULTRA")
                mdl.contains("XIAOMI 14") -> HardwareSpec(4610, 90, "HyperCharge 90W", "XIAOMI 14")
                mdl.contains("13 PRO") || mdl.contains("12 PRO") -> HardwareSpec(4820, 120, "HyperCharge 120W", null, true)
                mdl.contains("NOTE 13 PRO+") -> HardwareSpec(5000, 120, "HyperCharge 120W", "NOTE 13 PRO+", true)
                mdl.contains("NOTE 13 PRO") || mdl.contains("NOTE 12 PRO") -> HardwareSpec(5100, 67, "Turbo Charge 67W", null)
                mdl.contains("NOTE 13") || mdl.contains("NOTE 12") -> HardwareSpec(5000, 33, "Turbo Charge 33W", null)
                mdl.contains("F6 PRO") -> HardwareSpec(5000, 120, "HyperCharge 120W", "POCO F6 PRO", true)
                mdl.contains("POCO F6") || mdl.contains("POCO X6 PRO") -> HardwareSpec(5000, 67, "Turbo Charge 67W", null)
                mdl.contains("POCO X6") -> HardwareSpec(5100, 67, "Turbo Charge 67W", "POCO X6")
                else -> null
            }
        }

        // 7. REALME
        if (brand == "REALME") {
            return when {
                mdl.contains("NEO 7") || mdl.contains("RMX5060") || mdl.contains("GT 7T") ->
                    HardwareSpec(7000, 80, "SUPERVOOC 80W", null)
                mdl.contains("GT 7 PRO") || mdl.contains("RMX5010") || mdl.contains("RMX5011") ->
                    HardwareSpec(6500, 120, "SUPERVOOC 120W", "GT 7 PRO", true)
                mdl.contains("GT 7") -> HardwareSpec(7000, 120, "SUPERVOOC 120W", "GT 7", true)
                mdl.contains("P3 ULTRA") || mdl.contains("P3 PRO") || mdl.contains("14 PRO+") || mdl.contains("14 PRO") ->
                    HardwareSpec(6000, 80, "SUPERVOOC 80W", null)
                mdl.contains("REALME P3") || mdl.contains("NARZO 80") ->
                    HardwareSpec(6000, 45, "SUPERVOOC 45W", null)
                mdl.contains("GT 6") || mdl.contains("GT 6T") -> HardwareSpec(5500, 120, "SUPERVOOC 120W", null, true)
                mdl.contains("12 PRO+") || mdl.contains("11 PRO+") -> HardwareSpec(5000, 100, "SUPERVOOC 100W", null, true)
                mdl.contains("12 PRO") || mdl.contains("11 PRO") -> HardwareSpec(5000, 67, "SUPERVOOC 67W", null)
                else -> null
            }
        }

        // 8. VIVO & IQOO
        if (brand == "VIVO" || brand == "IQOO") {
            return when {
                mdl.contains("Z10X") || mdl.contains("T4X") -> HardwareSpec(6500, 44, "FlashCharge 44W", null)
                mdl.contains("Z10") || mdl.contains("VIVO T4") -> HardwareSpec(7300, 90, "FlashCharge 90W", null)
                mdl.contains("NEO 10R") -> HardwareSpec(6400, 80, "FlashCharge 80W", "IQOO NEO 10R")
                mdl.contains("NEO 10") -> HardwareSpec(6100, 120, "FlashCharge 120W", null, true)
                mdl.contains("IQOO 13") -> HardwareSpec(6000, 120, "FlashCharge 120W", "IQOO 13", true)
                mdl.contains("Z9 TURBO") -> HardwareSpec(6000, 80, "FlashCharge 80W", "IQOO Z9 TURBO")
                mdl.contains("X200 PRO") || mdl.contains("V50") -> HardwareSpec(6000, 90, "FlashCharge 90W", null)
                mdl.contains("X200") -> HardwareSpec(5800, 90, "FlashCharge 90W", null)
                mdl.contains("IQOO 12") || mdl.contains("NEO 9 PRO") || mdl.contains("NEO 7") ->
                    HardwareSpec(5160, 120, "FlashCharge 120W", null, true)
                mdl.contains("V40 PRO") || mdl.contains("V40") -> HardwareSpec(5500, 80, "FlashCharge 80W", null)
                mdl.contains("V30 PRO") || mdl.contains("V30") || mdl.contains("X100") ->
                    HardwareSpec(5000, 80, "FlashCharge 80W", null)
                else -> null
            }
        }

        // 9. HONOR
        if (brand == "HONOR") {
            return when {
                mdl.contains("HONOR POWER") -> HardwareSpec(8000, 66, "SuperCharge 66W", null)
                mdl.contains("GT PRO") -> HardwareSpec(7200, 90, "SuperCharge 90W", null)
                mdl.contains("X9C") -> HardwareSpec(6600, 66, "SuperCharge 66W", null)
                mdl.contains("MAGIC 7 PRO") -> HardwareSpec(5850, 100, "SuperCharge 100W", null)
                else -> null
            }
        }

        // 10. INFINIX & TECNO
        if (brand == "INFINIX" || brand == "TECNO") {
            return when {
                mdl.contains("POVA 6") -> HardwareSpec(6000, 70, "All-Round FastCharge 70W", null)
                mdl.contains("NOTE 40") || mdl.contains("CAMON 30") -> HardwareSpec(5000, 70, "All-Round FastCharge 70W", null)
                else -> null
            }
        }

        // 11. LAVA
        if (brand == "LAVA") {
            return when {
                mdl.contains("AGNI 3") || mdl.contains("AGNI 2") -> HardwareSpec(5000, 66, "Super Fast Charge 66W", null)
                else -> null
            }
        }

        // 12. APPLE
        if (brand == "APPLE") {
            return when {
                mdl.contains("16 PRO MAX") -> HardwareSpec(4685, 30, "USB-PD Fast Charge", "IPHONE 16 PRO MAX")
                mdl.contains("16 PRO") -> HardwareSpec(3582, 30, "USB-PD Fast Charge", "IPHONE 16 PRO")
                mdl.contains("15 PRO MAX") -> HardwareSpec(4441, 27, "USB-PD Fast Charge", "IPHONE 15 PRO MAX")
                mdl.contains("15 PRO") -> HardwareSpec(3274, 25, "USB-PD Fast Charge", "IPHONE 15 PRO")
                mdl.contains("15 PLUS") -> HardwareSpec(4383, 27, "USB-PD Fast Charge", "IPHONE 15 PLUS")
                mdl.contains("15") -> HardwareSpec(3349, 20, "USB-PD Fast Charge", "IPHONE 15")
                else -> null
            }
        }

        // Unmatched product/device hint unused; explicitly return null so real hardware probing runs!
        if (prd.isEmpty()) return null
        return null
    }

    fun resolveModelName(
        brandName: String,
        rawModel: String,
        marketName: String,
        friendlySpec: String?
    ): String {
        if (!friendlySpec.isNullOrBlank()) return friendlySpec

        val candidate = if (marketName.isNotBlank() && !marketName.equals(rawModel, ignoreCase = true)) {
            marketName
        } else {
            rawModel
        }
        val modelUpper = candidate.trim().uppercase(Locale.ROOT)
        val brandUpper = brandName.trim().uppercase(Locale.ROOT)

        var cleanModel = modelUpper
        if (cleanModel.startsWith("$brandUpper ")) {
            cleanModel = cleanModel.substring(brandUpper.length).trim()
        } else if (cleanModel.startsWith(brandUpper) && cleanModel.length > brandUpper.length) {
            cleanModel = cleanModel.substring(brandUpper.length).trim()
        }
        return if (cleanModel.isNotEmpty()) cleanModel else rawModel.trim().uppercase(Locale.ROOT)
    }

    /**
     * Collects full live battery and power telemetry from Android hardware subsystems.
     */
    fun collectPowerTelemetry(context: Context): Map<String, Any> {
        val data = HashMap<String, Any>()
        val appCtx = context.applicationContext

        // 1. Device Hardware Identification
        val rawManufacturer = (Build.MANUFACTURER ?: "Android").trim()
        val rawBrand = (Build.BRAND ?: "").trim()
        val rawModel = (Build.MODEL ?: "Device").trim()
        val rawDevice = (Build.DEVICE ?: "Generic").trim()
        val rawProduct = (Build.PRODUCT ?: "").trim()
        val systemMarketName = readReadOnlySystemMarketName()

        val brandName = resolveBrand(rawManufacturer, rawBrand, "$rawModel $systemMarketName")
        val spec = resolveKnownHardwareSpec(brandName, rawModel, rawDevice, rawProduct, systemMarketName)
        val brandDefaults = resolveBrandChargingDefaults(brandName)
        val modelName = resolveModelName(brandName, rawModel, systemMarketName, spec?.friendlyModel)

        data["brand"] = brandName
        data["model"] = modelName
        data["rawModel"] = rawModel
        data["marketName"] = systemMarketName
        data["device"] = rawDevice
        data["fullDeviceName"] = "$brandName • $modelName"
        data["maxSupportedWatts"] = spec?.maxWatts ?: brandDefaults.maxWatts
        data["fastChargeProtocol"] = spec?.fastChargeName ?: brandDefaults.fastChargeName

        // 2. Battery Status via Sticky Intent & BatteryManager
        val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        val batteryStatus: Intent? = appCtx.registerReceiver(null, filter)
        val bm = appCtx.getSystemService(Context.BATTERY_SERVICE) as BatteryManager

        val rawLevel = batteryStatus?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val rawScale = batteryStatus?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        var percentage = if (rawLevel >= 0 && rawScale > 0) {
            ((rawLevel.toFloat() / rawScale.toFloat()) * 100f).roundToInt()
        } else {
            -1
        }
        if (percentage < 0) {
            try {
                val propCap = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
                if (propCap in 0..100) percentage = propCap
            } catch (_: Exception) {}
        }
        if (percentage < 0) percentage = 50
        percentage = percentage.coerceIn(0, 100)
        data["percentage"] = percentage

        val status = batteryStatus?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val isCharging = status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL
        val isFull = status == BatteryManager.BATTERY_STATUS_FULL || (isCharging && percentage >= 100)
        data["isCharging"] = isCharging
        data["isFull"] = isFull
        data["isPowerSaveMode"] = isDevicePowerSaveMode(appCtx)

        val plugged = batteryStatus?.getIntExtra(BatteryManager.EXTRA_PLUGGED, -1) ?: -1
        val plugType = when (plugged) {
            BatteryManager.BATTERY_PLUGGED_AC -> "AC"
            BatteryManager.BATTERY_PLUGGED_USB -> "USB"
            BatteryManager.BATTERY_PLUGGED_WIRELESS -> "WIRELESS"
            BatteryManager.BATTERY_PLUGGED_DOCK -> "AC"
            else -> if (isCharging) "AC" else "UNPLUGGED"
        }
        data["plugType"] = plugType

        // Discover battery & USB sysfs paths once
        val batteryDirs = discoverBatterySysfsDirs()
        val usbDirs = discoverUsbSysfsDirs()

        // High precision Voltage (prefer OS EXTRA_VOLTAGE and main "battery" node so sub-PMIC rails can't spoof 2S pack voltage)
        val extraVoltageMv = batteryStatus?.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1) ?: -1
        val extraVoltageV = if (extraVoltageMv in 2200..15000) extraVoltageMv / 1000.0 else null
        var mainSysVoltageV: Double? = null
        var fallbackSysVoltageV: Double? = null
        for (dir in batteryDirs) {
            val rawV = readSysfsDouble(File(dir, "voltage_now").path) ?: continue
            val parsedV = normalizeVoltageToVolts(rawV) ?: continue
            if (dir.name == "battery" && mainSysVoltageV == null) {
                mainSysVoltageV = parsedV
                break
            }
            if (fallbackSysVoltageV == null) {
                fallbackSysVoltageV = parsedV
            }
        }
        val sysVoltageV = mainSysVoltageV ?: fallbackSysVoltageV
        val voltageV = when {
            extraVoltageV != null && sysVoltageV != null && kotlin.math.abs(extraVoltageV - sysVoltageV) <= 0.6 -> sysVoltageV
            extraVoltageV != null -> extraVoltageV
            sysVoltageV != null -> sysVoltageV
            else -> 4.15
        }
        val is2SPackVoltage = voltageV > 5.8 && voltageV <= 10.5
        data["voltageV"] = voltageV

        // High precision Temperature in Celsius
        var temperatureC = 33.5
        var tempFound = false
        for (dir in batteryDirs) {
            val rawT = readSysfsDouble(File(dir, "temp").path) ?: continue
            val c = when {
                rawT in 100.0..1000.0 -> rawT / 10.0
                rawT in 10.0..99.9 -> rawT
                else -> null
            }
            if (c != null) {
                temperatureC = c
                tempFound = true
                break
            }
        }
        if (!tempFound) {
            val rawTemp = batteryStatus?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 335) ?: 335
            if (rawTemp > 0) temperatureC = rawTemp / 10.0
        }
        data["temperatureC"] = temperatureC

        // Battery Health
        val healthCode = batteryStatus?.getIntExtra(BatteryManager.EXTRA_HEALTH, BatteryManager.BATTERY_HEALTH_GOOD)
            ?: BatteryManager.BATTERY_HEALTH_GOOD
        val health = when (healthCode) {
            BatteryManager.BATTERY_HEALTH_GOOD -> "Good"
            BatteryManager.BATTERY_HEALTH_OVERHEAT -> "Overheat"
            BatteryManager.BATTERY_HEALTH_DEAD -> "Dead"
            BatteryManager.BATTERY_HEALTH_OVER_VOLTAGE -> "Over Voltage"
            BatteryManager.BATTERY_HEALTH_UNSPECIFIED_FAILURE -> "Failure"
            BatteryManager.BATTERY_HEALTH_COLD -> "Cold"
            else -> "Good"
        }
        data["health"] = health

        val hasDualCellSysfs = detectDualCellSysfs(batteryDirs)
        val rawExtraTech = batteryStatus?.getStringExtra(BatteryManager.EXTRA_TECHNOLOGY)?.trim() ?: ""

        // 3. Hardware-First Battery Capacity Resolution (5000 / 6000 / 7000+ mAh)
        val capRes = resolveBatteryDesignCapacity(
            context = appCtx,
            bm = bm,
            percentage = percentage,
            is2SPackVoltage = is2SPackVoltage,
            hasDualCellSysfs = hasDualCellSysfs,
            knownSpec = spec,
            batteryDirs = batteryDirs,
            nominalVoltageV = if (is2SPackVoltage) 7.74 else 3.87
        )

        val designMahInt = capRes.designMah
        val isDualCell = capRes.dualCellDetected
        data["isDualCell"] = isDualCell
        data["capacityMah"] = designMahInt
        data["technology"] = if (rawExtraTech.isNotEmpty()) {
            rawExtraTech
        } else if (isDualCell) {
            "Li-poly (Dual-Cell)"
        } else {
            "Li-poly"
        }

        // Cycle Count: Android 14+ Intent Extra FIRST (avoid invalid property ID 34), then sysfs
        var cycleCount = -1
        if (batteryStatus != null && Build.VERSION.SDK_INT >= 34) {
            try {
                val extraCycles = batteryStatus.getIntExtra(BatteryManager.EXTRA_CYCLE_COUNT, -1)
                if (extraCycles >= 0) {
                    cycleCount = extraCycles
                }
            } catch (_: Exception) {}
        }
        if (cycleCount < 0) {
            cycleCount = readCycleCountFromSysfs(batteryDirs)
        }

        val voltageMvRaw = (voltageV * 1000.0).roundToInt()
        ToolerHardwareSpecsHelper.enrichBatteryHealthAndCycles(
            context = appCtx,
            batteryStatus = batteryStatus,
            bm = bm,
            designMah = designMahInt,
            rawTech = rawExtraTech,
            brandName = brandName,
            rawModel = "$rawModel $systemMarketName",
            kernelCycles = cycleCount,
            isDualCell = isDualCell,
            voltageMv = voltageMvRaw,
            preResolvedDesignSource = capRes.source,
            preResolvedSysfsFullMah = capRes.sysfsFullMah,
            preResolvedChargeCounterMah = capRes.chargeCounterFullMah,
            outData = data
        )

        // Ensure capacityMah and designCapacityMah always agree
        val finalDesign = (data["designCapacityMah"] as? Int) ?: designMahInt
        data["capacityMah"] = finalDesign

        // 4. Real Hardware Current (mA), Average Current (mA), and Delivered Wattage (W)
        val currentNowRaw = try {
            bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)
        } catch (_: Exception) { Int.MIN_VALUE }
        val currentAvgRaw = try {
            bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_AVERAGE)
        } catch (_: Exception) { Int.MIN_VALUE }

        var sysCurrentRaw: Double? = null
        var sysCurrentAvgRaw: Double? = null
        for (dir in batteryDirs) {
            if (sysCurrentRaw == null) {
                val c = readSysfsDouble(File(dir, "current_now").path)
                if (c != null && c != 0.0) sysCurrentRaw = c
            }
            if (sysCurrentAvgRaw == null) {
                val ca = readSysfsDouble(File(dir, "current_avg").path)
                    ?: readSysfsDouble(File(dir, "current_average").path)
                if (ca != null && ca != 0.0) sysCurrentAvgRaw = ca
            }
            if (sysCurrentRaw != null && sysCurrentAvgRaw != null) break
        }

        val sysCurrentPreferUa = detectedSysCurrentInUa ?: ((abs(sysCurrentRaw ?: 0.0) >= 15_000.0) || (abs(sysCurrentAvgRaw ?: 0.0) >= 15_000.0))
        if (abs(sysCurrentRaw ?: 0.0) >= 15_000.0 || abs(sysCurrentAvgRaw ?: 0.0) >= 15_000.0) {
            detectedSysCurrentInUa = true
        }
        val bmCurrentMaxAbs = maxOf(
            if (currentNowRaw != Int.MIN_VALUE) abs(currentNowRaw.toDouble()) else 0.0,
            if (currentAvgRaw != Int.MIN_VALUE) abs(currentAvgRaw.toDouble()) else 0.0
        )
        if (bmCurrentMaxAbs >= 15_000.0) {
            detectedBmCurrentInUa = true
        }
        val bmPreferUa = detectedBmCurrentInUa == true

        var currentMa = normalizeCurrentToMa(
            if (currentNowRaw != Int.MIN_VALUE && currentNowRaw != 0) currentNowRaw.toDouble() else null,
            isCharging = isCharging,
            isFull = isFull,
            preferMicroAmps = bmPreferUa
        ) ?: normalizeCurrentToMa(sysCurrentRaw, isCharging = isCharging, isFull = isFull, preferMicroAmps = sysCurrentPreferUa)
            ?: normalizeCurrentToMa(
                if (currentAvgRaw != Int.MIN_VALUE && currentAvgRaw != 0) currentAvgRaw.toDouble() else null,
                isCharging = isCharging,
                isFull = isFull,
                preferMicroAmps = bmPreferUa
            )

        var averageCurrentMa = normalizeCurrentToMa(
            if (currentAvgRaw != Int.MIN_VALUE && currentAvgRaw != 0) currentAvgRaw.toDouble() else null,
            isCharging = isCharging,
            isFull = isFull,
            preferMicroAmps = bmPreferUa
        ) ?: normalizeCurrentToMa(sysCurrentAvgRaw, isCharging = isCharging, isFull = isFull, preferMicroAmps = sysCurrentPreferUa)

        var isCurrentEstimated = false
        if (currentMa == null || currentMa <= 0.5) {
            isCurrentEstimated = true
            currentMa = estimateFallbackCurrentMa(isCharging, isFull, percentage, isDualCell)
        }
        if (averageCurrentMa == null || averageCurrentMa <= 0.5) {
            averageCurrentMa = currentMa
        }

        // Read direct VBUS USB input power & voltage/current only while charging
        val usbPowerStats = if (isCharging) {
            readUsbInputTelemetry(batteryStatus, usbDirs, batteryDirs)
        } else {
            UsbTelemetryResult(-1L, -1L, 0.0, null, null, pdActive = false, usbFastDetected = false)
        }
        val usbInputWatts = usbPowerStats.inputWatts

        // Battery-side power: V_bat * I_bat; adjust single-cell CC/half-pack reporting on active fast-charge 2S packs
        var deliveredWatts = voltageV * (currentMa / 1000.0)
        if (isCharging && !isFull && percentage < 85 && isDualCell && !is2SPackVoltage && voltageV < 5.5) {
            if (usbInputWatts != null && usbInputWatts > 12.0 && deliveredWatts > 2.0 && usbInputWatts / deliveredWatts > 1.75) {
                deliveredWatts *= 2.0
                currentMa *= 2.0
            }
        }

        val efficiencyPercent = if (isCharging && usbInputWatts != null && usbInputWatts > 1.0 && deliveredWatts > 0.5 && deliveredWatts <= usbInputWatts * 1.02) {
            ((deliveredWatts / usbInputWatts) * 100.0).coerceIn(65.0, 99.5)
        } else {
            -1.0
        }

        data["currentMa"] = currentMa
        data["averageCurrentMa"] = averageCurrentMa
        data["isCurrentEstimated"] = isCurrentEstimated
        data["deliveredWatts"] = deliveredWatts
        data["inputWatts"] = usbInputWatts ?: 0.0
        data["efficiencyPercent"] = efficiencyPercent

        // 5. Charger Hardware & Fast Charging Technology Recognition
        val sysUsbType = usbPowerStats.usbTypeString
        val sysPdActive = usbPowerStats.pdActive
        val usbFastDetected = usbPowerStats.usbFastDetected
        val resolvedMaxVoltageUv = usbPowerStats.maxVoltageUv
        val resolvedMaxCurrentUa = usbPowerStats.maxCurrentUa
        val hwNegotiatedWatts = usbPowerStats.hwNegotiatedWatts

        var isOemChargerConfirmed = false
        if (brandName == "MOTOROLA") {
            if (readSysfsStr("/sys/class/power_supply/usb/turbo_power") == "1" ||
                (readSysfsLong("/sys/class/power_supply/battery/fastcharge_mode") ?: 0L) > 0L ||
                (resolvedMaxVoltageUv in 9_000_000L..22_000_000L && resolvedMaxCurrentUa >= 3_000_000L) ||
                usbFastDetected
            ) {
                isOemChargerConfirmed = true
            }
        } else if (brandName in listOf("ONEPLUS", "OPPO", "REALME")) {
            val isVooc = (sysUsbType?.contains("VOOC", ignoreCase = true) == true) ||
                (sysUsbType?.contains("WARP", ignoreCase = true) == true) ||
                (sysUsbType?.contains("DART", ignoreCase = true) == true) ||
                (readSysfsLong("/sys/class/oplus_chg/usb/voocchg_ing") ?: 0L) > 0L
            if (isVooc) isOemChargerConfirmed = true
        } else if (brandName in listOf("VIVO", "IQOO")) {
            if (sysUsbType?.contains("FLASH", ignoreCase = true) == true) isOemChargerConfirmed = true
        } else if (brandName in listOf("XIAOMI", "REDMI", "POCO")) {
            if ((readSysfsLong("/sys/class/power_supply/battery/fastcharge_mode") ?: 0L) > 0L ||
                (readSysfsLong("/sys/class/power_supply/usb/quick_charge_type") ?: 0L) > 0L
            ) {
                isOemChargerConfirmed = true
            }
        } else if (brandName == "SAMSUNG") {
            if (resolvedMaxVoltageUv in 9_000_000L..15_000_000L && resolvedMaxCurrentUa >= 2_500_000L) {
                isOemChargerConfirmed = true
            }
        }

        var negotiatedChargerWatts = 0
        var brickSource = "Unplugged"

        synchronized(sessionLock) {
            if (!isCharging) {
                wasChargingSession = false
                sessionPeakBrickWatts = 0
                lastPlugType = "UNPLUGGED"
                negotiatedChargerWatts = 0
                brickSource = "Unplugged"
            } else {
                if (!wasChargingSession || lastPlugType != plugType) {
                    wasChargingSession = true
                    sessionPeakBrickWatts = 0
                    lastPlugType = plugType
                }

                if (plugType == "WIRELESS") {
                    negotiatedChargerWatts = if (hwNegotiatedWatts >= 5.0) snapBrickWattage(hwNegotiatedWatts) else 15
                    brickSource = if (hwNegotiatedWatts >= 5.0) "Hardware Wireless" else "Qi Wireless 15W"
                } else if (plugType == "USB") {
                    negotiatedChargerWatts = if (hwNegotiatedWatts >= 7.0) snapBrickWattage(hwNegotiatedWatts) else 5
                    brickSource = "USB Host Port"
                } else {
                    val batteryCompensatedW = if (!isFull && deliveredWatts > 6.0) {
                        val factor = if (percentage < 85) 0.86 else 0.88
                        deliveredWatts / factor
                    } else {
                        0.0
                    }
                    val combinedWatts = maxOf(hwNegotiatedWatts, batteryCompensatedW)

                    if (combinedWatts >= 12.0) {
                        negotiatedChargerWatts = snapBrickWattage(combinedWatts)
                        brickSource = if (hwNegotiatedWatts >= batteryCompensatedW) {
                            "Hardware V×I Negotiation"
                        } else {
                            "Software Efficiency Curve"
                        }
                    } else if (isOemChargerConfirmed || sysPdActive || usbFastDetected) {
                        val fallbackFastW = spec?.maxWatts ?: brandDefaults.maxWatts
                        negotiatedChargerWatts = if (fallbackFastW > 0) fallbackFastW else 33
                        brickSource = "Hardware Protocol Profile"
                    } else if (hwNegotiatedWatts >= 4.0) {
                        negotiatedChargerWatts = snapBrickWattage(hwNegotiatedWatts)
                        brickSource = "Hardware USB Negotiation"
                    } else if (deliveredWatts >= 3.5) {
                        negotiatedChargerWatts = snapBrickWattage(deliveredWatts / 0.88)
                        brickSource = "Battery Current Inference"
                    } else {
                        negotiatedChargerWatts = 10
                        brickSource = "Standard 5V/2A DCP"
                    }

                    if (negotiatedChargerWatts > sessionPeakBrickWatts) {
                        sessionPeakBrickWatts = negotiatedChargerWatts
                    } else if (sessionPeakBrickWatts > negotiatedChargerWatts) {
                        negotiatedChargerWatts = sessionPeakBrickWatts
                        brickSource = "Session Peak Brick Hold"
                    }
                }
            }
        }

        // Resolve Charger Brand Name & Protocol
        var chargerBrandName = "None"
        var chargerProtocolName = "Discharging"
        var chargerTechnology = "Battery Discharge"

        if (!isCharging) {
            chargerBrandName = "None"
            chargerProtocolName = "Discharging"
            chargerTechnology = "Battery Discharge"
        } else if (plugType == "WIRELESS") {
            chargerBrandName = "Qi Wireless"
            chargerProtocolName = "Qi Wireless Induction"
            chargerTechnology = "Wireless Qi (${negotiatedChargerWatts}W)"
        } else if (plugType == "USB") {
            chargerBrandName = "PC USB Host"
            chargerProtocolName = "USB 2.0 / 3.0"
            chargerTechnology = "Standard USB Host (5V 0.5A - 0.9A)"
        } else {
            val expectedFastW = spec?.maxWatts ?: brandDefaults.maxWatts
            if (isOemChargerConfirmed || (expectedFastW >= 25 && negotiatedChargerWatts >= expectedFastW)) {
                chargerBrandName = brandName
                chargerProtocolName = spec?.fastChargeName ?: "${brandDefaults.fastChargeName} ${negotiatedChargerWatts}W"
                chargerTechnology = "$chargerProtocolName (OEM Authentic)"
            } else if (sysPdActive || usbFastDetected || negotiatedChargerWatts >= 20) {
                chargerBrandName = "Universal GaN / USB-PD"
                chargerProtocolName = "USB-PD 3.0 PPS"
                chargerTechnology = "USB-PD 3.0 PPS (${negotiatedChargerWatts}W Universal)"
            } else if (negotiatedChargerWatts >= 15) {
                chargerBrandName = "Qualcomm Quick Charge"
                chargerProtocolName = "Quick Charge 3.0"
                chargerTechnology = "Qualcomm Quick Charge 3.0 (${negotiatedChargerWatts}W)"
            } else {
                chargerBrandName = "Standard Adapter"
                chargerProtocolName = "USB DCP (5V/2A)"
                chargerTechnology = "Standard 5V/2A (${negotiatedChargerWatts}W USB)"
            }
        }

        val cableMaxWatts = when {
            negotiatedChargerWatts > 100 -> 240
            negotiatedChargerWatts >= 65 || (spec?.maxWatts ?: 0) >= 65 -> 100
            else -> 60
        }

        data["chargerBrand"] = chargerBrandName
        data["chargerProtocol"] = chargerProtocolName
        data["chargerTechnology"] = chargerTechnology
        data["isOemConfirmed"] = isOemChargerConfirmed
        data["negotiatedChargerWatts"] = negotiatedChargerWatts
        data["brickSource"] = brickSource
        data["cableMaxWatts"] = cableMaxWatts

        val chargingMode = when {
            !isCharging -> "DISCHARGING"
            isFull || percentage >= 100 -> "TRICKLE FLOAT PROTECTION"
            plugType == "WIRELESS" -> "WIRELESS QI"
            isOemChargerConfirmed -> chargerProtocolName
            sysPdActive || deliveredWatts >= 18.0 -> "USB-PD 3.0 PPS"
            deliveredWatts >= 12.0 -> "QUICK CHARGE 3.0"
            else -> "STANDARD CHARGE ${negotiatedChargerWatts}W"
        }
        data["chargingMode"] = chargingMode

        // 6. Native Charge Time Remaining
        var nativeChargeTimeMs: Long = -1
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && isCharging && !isFull) {
            try {
                nativeChargeTimeMs = bm.computeChargeTimeRemaining()
            } catch (_: Exception) {}
        }
        data["nativeChargeTimeMs"] = nativeChargeTimeMs

        return data
    }

    /**
     * Pure testable hardware capacity arbitration logic.
     * Prioritizes true OEM design sources (kernel BMS design, Android PowerProfile,
     * verified model profile, kernel charge_full) and NEVER lets noisy partial-SOC
     * ChargeCounter division or over-broad dual-cell doubling inflate real mAh.
     */
    fun arbitrateDesignCapacity(
        sysfsDesignMahRaw: Int?,
        sysfsDesignNode: String?,
        sysfsFullMahRaw: Int?,
        powerProfileMahRaw: Double?,
        chargeCounterFullMahRaw: Int?,
        energyCounterFullMahRaw: Int?,
        minPossiblePackMah: Int?,
        percentage: Int,
        is2SPackVoltage: Boolean,
        hasDualCellSysfs: Boolean,
        knownSpec: HardwareSpec?
    ): CapacityResolution {
        val powerProfileMah = powerProfileMahRaw?.takeIf { it > 1050.0 && it <= 25_000.0 }
        val knownMah = knownSpec?.capacityMah?.takeIf { it in 1200..25_000 }
        var dualCell = (knownSpec?.isDualCell == true) || is2SPackVoltage || hasDualCellSysfs

        // Only double a genuine half-cell (<= 3550 mAh) when confirmed dual-cell AND no authoritative ref disproves it.
        // Never double values > 3550 mAh (prevents 3700-4200 mAh single-cell or worn batteries turning into 7400-8400 mAh).
        fun adjustDualCell(rawMah: Int?, allowHeuristicDual: Boolean): Int? {
            if (rawMah == null || rawMah <= 0) return null
            val refMah = knownMah ?: powerProfileMah?.roundToInt()?.takeIf { it > 2200 }
            if (refMah != null && rawMah in 1200..3600) {
                val ratio = refMah.toDouble() / rawMah.toDouble()
                if (ratio in 1.82..2.18) {
                    dualCell = true
                    return rawMah * 2
                }
                // Authoritative ref says ~1x capacity -> already combined total pack!
                if (ratio in 0.72..1.35) {
                    return rawMah
                }
            }
            if (allowHeuristicDual && (is2SPackVoltage || hasDualCellSysfs || knownSpec?.isDualCell == true) && rawMah in 1400..3550) {
                if (refMah == null || refMah >= rawMah * 1.6) {
                    dualCell = true
                    return rawMah * 2
                }
            }
            return rawMah
        }

        val sysfsDesignMah = adjustDualCell(sysfsDesignMahRaw, allowHeuristicDual = true)
        val sysfsFullMah = adjustDualCell(sysfsFullMahRaw, allowHeuristicDual = true)
        // Never blindly 2x-inflate noisy ChargeCounter/EnergyCounter estimates unless an authoritative ref proves 1/2-cell
        val ccMah = adjustDualCell(chargeCounterFullMahRaw, allowHeuristicDual = is2SPackVoltage || hasDualCellSysfs)
            ?: adjustDualCell(energyCounterFullMahRaw, allowHeuristicDual = is2SPackVoltage || hasDualCellSysfs)

        // 1. Kernel Sysfs Design Capacity (highest hardware fidelity when readable)
        if (sysfsDesignMah != null && sysfsDesignMah in 1500..25_000) {
            val ppInt = powerProfileMah?.roundToInt()?.takeIf { it > 2200 }
            // Catch unrecognized 2S single-cell sysfs only when confirmed by 2x PowerProfile / knownMah / physical stored charge
            if (sysfsDesignMah in 1400..3550) {
                val physicalDoubled = minPossiblePackMah != null && minPossiblePackMah > sysfsDesignMah * 1.15
                val refIs2x = (ppInt != null && ppInt.toDouble() / sysfsDesignMah.toDouble() in 1.82..2.18) ||
                    (knownMah != null && knownMah.toDouble() / sysfsDesignMah.toDouble() in 1.82..2.18)
                if (refIs2x || (physicalDoubled && (is2SPackVoltage || hasDualCellSysfs))) {
                    dualCell = true
                    return CapacityResolution(
                        designMah = sysfsDesignMah * 2,
                        source = "Kernel BMS Design Dual-Cell (${sysfsDesignNode ?: "sysfs"})",
                        sysfsFullMah = sysfsFullMah,
                        chargeCounterFullMah = ccMah,
                        dualCellDetected = true
                    )
                }
            }
            // Reject implausible sub-gauge sysfs outliers when contradicted by PowerProfile & physical charge
            if (ppInt != null && sysfsDesignMah > ppInt * 1.45 && (minPossiblePackMah == null || minPossiblePackMah <= ppInt * 1.05)) {
                return CapacityResolution(
                    designMah = ppInt,
                    source = "Android PowerProfile",
                    sysfsFullMah = sysfsFullMah,
                    chargeCounterFullMah = ccMah,
                    dualCellDetected = dualCell
                )
            }
            if (ppInt != null && sysfsDesignMah < 2200 && ppInt >= 3000) {
                return CapacityResolution(
                    designMah = ppInt,
                    source = "Android PowerProfile",
                    sysfsFullMah = sysfsFullMah,
                    chargeCounterFullMah = ccMah,
                    dualCellDetected = dualCell
                )
            }
            return CapacityResolution(
                designMah = sysfsDesignMah,
                source = "Kernel BMS Design (${sysfsDesignNode ?: "sysfs"})",
                sysfsFullMah = sysfsFullMah,
                chargeCounterFullMah = ccMah,
                dualCellDetected = dualCell
            )
        }

        // 2. Android Framework PowerProfile (ignore AOSP <= 2200 placeholder; never let partial ChargeCounter override upward)
        if (powerProfileMah != null && powerProfileMah > 2200.0) {
            val ppInt = powerProfileMah.roundToInt()
            // Physical proof only: raw currently-stored mAh (not divided by %) exceeds PowerProfile
            val contradictedByPhysicalMin = minPossiblePackMah != null && minPossiblePackMah > ppInt * 1.08
            val contradictedByFullSysfs = sysfsFullMah != null && sysfsFullMah > ppInt * 1.12 && sysfsFullMah <= 15_000

            if (ppInt in 1500..3550 && ((is2SPackVoltage || hasDualCellSysfs || knownSpec?.isDualCell == true) || contradictedByPhysicalMin)) {
                if (knownMah == null || knownMah >= ppInt * 1.7) {
                    dualCell = true
                    return CapacityResolution(
                        designMah = ppInt * 2,
                        source = "Android PowerProfile (Dual-Cell)",
                        sysfsFullMah = sysfsFullMah,
                        chargeCounterFullMah = ccMah,
                        dualCellDetected = true
                    )
                }
            }

            if (contradictedByPhysicalMin || contradictedByFullSysfs) {
                if (knownMah != null && (minPossiblePackMah == null || minPossiblePackMah <= knownMah * 1.08)) {
                    return CapacityResolution(
                        designMah = knownMah,
                        source = "Verified Hardware Profile",
                        sysfsFullMah = sysfsFullMah,
                        chargeCounterFullMah = ccMah,
                        dualCellDetected = dualCell
                    )
                }
                if (sysfsFullMah != null && sysfsFullMah > ppInt * 1.12) {
                    return CapacityResolution(
                        designMah = sysfsFullMah,
                        source = "Kernel BMS Full Charge",
                        sysfsFullMah = sysfsFullMah,
                        chargeCounterFullMah = ccMah,
                        dualCellDetected = dualCell
                    )
                }
                if (percentage >= 80 && ccMah != null && ccMah in 1500..15_000) {
                    val stabilizedCc = ((ccMah + 5) / 10) * 10
                    return CapacityResolution(
                        designMah = stabilizedCc,
                        source = "Android ChargeCounter Telemetry",
                        sysfsFullMah = sysfsFullMah,
                        chargeCounterFullMah = ccMah,
                        dualCellDetected = dualCell
                    )
                }
            }

            return CapacityResolution(
                designMah = ppInt,
                source = "Android PowerProfile",
                sysfsFullMah = sysfsFullMah,
                chargeCounterFullMah = ccMah,
                dualCellDetected = dualCell
            )
        }

        // 3. Exact Hardware Profile (only explicitly matched SKUs)
        if (knownMah != null) {
            val contradictedByMin = minPossiblePackMah != null && minPossiblePackMah > knownMah * 1.08
            if (!contradictedByMin) {
                return CapacityResolution(
                    designMah = knownMah,
                    source = "Verified Hardware Profile",
                    sysfsFullMah = sysfsFullMah,
                    chargeCounterFullMah = ccMah,
                    dualCellDetected = dualCell
                )
            }
        }

        // 4. Kernel Sysfs Current Full Charge (when design file isn't readable)
        if (sysfsFullMah != null && sysfsFullMah in 1500..25_000) {
            return CapacityResolution(
                designMah = sysfsFullMah,
                source = "Kernel BMS Full Charge",
                sysfsFullMah = sysfsFullMah,
                chargeCounterFullMah = ccMah,
                dualCellDetected = dualCell
            )
        }

        // 5. High-SOC Android BatteryManager ChargeCounter / EnergyCounter (only trusted when percentage >= 45% to prevent SOC division inflation)
        if (percentage >= 45 && ccMah != null && ccMah in 1500..15_000) {
            val stabilizedCc = ((ccMah + 25) / 50) * 50
            return CapacityResolution(
                designMah = stabilizedCc,
                source = "Android ChargeCounter Telemetry",
                sysfsFullMah = sysfsFullMah,
                chargeCounterFullMah = ccMah,
                dualCellDetected = dualCell
            )
        }

        // 6. Last-resort fallback ONLY if all hardware/OS/exact sources failed (triggers Online Datasheet lookup in Flutter UI)
        return CapacityResolution(
            designMah = 5000,
            source = "Generic Fallback (Hardware Locked)",
            sysfsFullMah = null,
            chargeCounterFullMah = null,
            dualCellDetected = dualCell
        )
    }

    private fun resolveBatteryDesignCapacity(
        context: Context,
        bm: BatteryManager,
        percentage: Int,
        is2SPackVoltage: Boolean,
        hasDualCellSysfs: Boolean,
        knownSpec: HardwareSpec?,
        batteryDirs: List<File>,
        nominalVoltageV: Double
    ): CapacityResolution {
        // Read sysfs design capacity
        var sysfsDesignMah: Int? = null
        var sysfsDesignNode: String? = null
        val designFiles = listOf(
            "charge_full_design",
            "batt_full_capacity",
            "design_capacity",
            "fg_fullcapnom",
            "fullcapnom"
        )
        for (dir in batteryDirs) {
            for (fileName in designFiles) {
                val raw = readSysfsLong(File(dir, fileName).path) ?: continue
                val allowDeci = fileName in listOf("fg_fullcapnom", "fullcapnom", "batt_full_capacity")
                val mah = normalizeRawCapacityToMah(raw, allowDeciMah = allowDeci)
                if (mah != null) {
                    sysfsDesignMah = mah
                    sysfsDesignNode = "${dir.name}/$fileName"
                    break
                }
            }
            if (sysfsDesignMah != null) break
            // Fallback inside dir: energy_full_design (µWh)
            val energyDesignUwh = readSysfsLong(File(dir, "energy_full_design").path)
            if (energyDesignUwh != null && energyDesignUwh in 5_000_000L..120_000_000L) {
                val vDesignUv = readSysfsDouble(File(dir, "voltage_max_design").path)
                val vNom = normalizeVoltageToVolts(vDesignUv ?: 0.0)?.let { it * 0.89 } ?: nominalVoltageV
                val mah = ((energyDesignUwh / 1000.0) / vNom).roundToInt()
                if (mah in 1500..25_000) {
                    sysfsDesignMah = mah
                    sysfsDesignNode = "${dir.name}/energy_full_design"
                    break
                }
            }
        }

        // Read sysfs current full capacity
        var sysfsFullMah: Int? = null
        val fullFiles = listOf("charge_full", "battery_fcc", "batt_fcc", "fg_fullcap", "fullcap")
        for (dir in batteryDirs) {
            for (fileName in fullFiles) {
                val raw = readSysfsLong(File(dir, fileName).path) ?: continue
                val allowDeci = fileName in listOf("fg_fullcap", "fullcap", "batt_fcc")
                val mah = normalizeRawCapacityToMah(raw, allowDeciMah = allowDeci)
                if (mah != null) {
                    sysfsFullMah = mah
                    break
                }
            }
            if (sysfsFullMah != null) break
        }

        // Read Android PowerProfile (XML + reflection)
        val powerProfileMah = readFrameworkPowerProfileMah(context)

        // Read Android BatteryManager ChargeCounter & EnergyCounter
        var chargeCounterFullMah: Int? = null
        var minPossiblePackMah: Int? = null
        try {
            val ccRaw = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER)
            val remainingMah = when {
                ccRaw != Int.MIN_VALUE && ccRaw > 100_000 -> ccRaw / 1000.0
                ccRaw in 500..25_000 -> ccRaw.toDouble()
                else -> 0.0
            }
            if (remainingMah > 0.0) {
                minPossiblePackMah = remainingMah.roundToInt()
                if (percentage >= 45) {
                    val est = (remainingMah / (percentage / 100.0)).roundToInt()
                    if (est in 1200..25_000) {
                        chargeCounterFullMah = est
                    }
                }
            }
        } catch (_: Exception) {}

        var energyCounterFullMah: Int? = null
        if (chargeCounterFullMah == null && percentage >= 45) {
            try {
                val energyNwh = bm.getLongProperty(BatteryManager.BATTERY_PROPERTY_ENERGY_COUNTER)
                if (energyNwh != Long.MIN_VALUE && energyNwh > 1_000_000_000L) {
                    val est = ((energyNwh / 1_000_000.0) / nominalVoltageV / (percentage / 100.0)).roundToInt()
                    if (est in 1200..25_000) {
                        energyCounterFullMah = est
                    }
                }
            } catch (_: Exception) {}
        }

        return arbitrateDesignCapacity(
            sysfsDesignMahRaw = sysfsDesignMah,
            sysfsDesignNode = sysfsDesignNode,
            sysfsFullMahRaw = sysfsFullMah,
            powerProfileMahRaw = powerProfileMah,
            chargeCounterFullMahRaw = chargeCounterFullMah,
            energyCounterFullMahRaw = energyCounterFullMah,
            minPossiblePackMah = minPossiblePackMah,
            percentage = percentage,
            is2SPackVoltage = is2SPackVoltage,
            hasDualCellSysfs = hasDualCellSysfs,
            knownSpec = knownSpec
        )
    }

    /**
     * Reads battery.capacity from Android system power_profile.xml (public Resources API)
     * and com.android.internal.os.PowerProfile reflection fallback.
     */
    private fun readFrameworkPowerProfileMah(context: Context): Double? {
        if (powerProfileLookedUp) return cachedPowerProfileMah
        var found: Double? = null

        // 1. Direct public XML resource lookup (immune to Android hidden-API restrictions)
        try {
            val sysRes = Resources.getSystem()
            val resId = sysRes.getIdentifier("power_profile", "xml", "android")
            if (resId != 0) {
                val parser = sysRes.getXml(resId)
                try {
                    var eventType = parser.eventType
                    while (eventType != XmlPullParser.END_DOCUMENT) {
                        if (eventType == XmlPullParser.START_TAG && parser.name == "item") {
                            val itemName = parser.getAttributeValue(null, "name")
                            if (itemName == "battery.capacity") {
                                val text = parser.nextText()?.trim()
                                val v = text?.toDoubleOrNull()
                                if (v != null && v > 1050.0 && v <= 25_000.0) {
                                    found = v
                                    break
                                }
                            }
                        }
                        eventType = parser.next()
                    }
                } finally {
                    try { parser.close() } catch (_: Exception) {}
                }
            }
        } catch (_: Exception) {}

        // 2. Reflection fallback on com.android.internal.os.PowerProfile
        if (found == null) {
            try {
                val cls = Class.forName("com.android.internal.os.PowerProfile")
                val instance = cls.getConstructor(Context::class.java).newInstance(context)
                val rawCap = try {
                    cls.getMethod("getBatteryCapacity").invoke(instance)
                } catch (_: Exception) {
                    cls.getMethod("getAveragePower", String::class.java).invoke(instance, "battery.capacity")
                }
                val numCap = (rawCap as? Number)?.toDouble()
                if (numCap != null && numCap > 1050.0 && numCap <= 25_000.0) {
                    found = numCap
                }
            } catch (_: Exception) {}
        }

        cachedPowerProfileMah = found
        powerProfileLookedUp = true
        return found
    }

    /**
     * Normalizes raw capacity values across µAh, mAh, and vendor 0.1mAh kernel units,
     * rejecting common invalid fuel-gauge register sentinels (0xFFFF, 0x7FFF).
     */
    fun normalizeRawCapacityToMah(raw: Long, allowDeciMah: Boolean = false): Int? {
        if (raw == 65535L || raw == 65534L || raw == 32767L || raw == 32768L || raw == 131070L) {
            return null
        }
        return when {
            raw in 1_000_000L..25_000_000L -> (raw / 1000.0).roundToInt()
            raw in 1_000L..25_000L -> raw.toInt()
            allowDeciMah && raw in 25_001L..150_000L -> (raw / 10.0).roundToInt().takeIf { it in 2500..15_000 }
            else -> null
        }
    }

    fun normalizeVoltageToVolts(raw: Double): Double? {
        val v = when {
            raw > 100_000.0 -> raw / 1_000_000.0
            raw in 2000.0..20_000.0 -> raw / 1000.0
            raw in 2.2..15.0 -> raw
            else -> return null
        }
        return if (v in 2.2..15.0) v else null
    }

    /**
     * Normalizes current across µA, mA, and nA kernel/HAL variations without discarding
     * valid slow-USB currents or misclassifying µA trickle/idle draw as multi-amp loads.
     */
    fun normalizeCurrentToMa(
        raw: Double?,
        isCharging: Boolean,
        isFull: Boolean,
        preferMicroAmps: Boolean = false
    ): Double? {
        if (raw == null || raw.isNaN() || raw == 0.0) return null
        val absVal = abs(raw)
        if (absVal >= 2_147_000_000.0) return null // Int.MIN_VALUE sentinel

        val ma = when {
            absVal >= 25_000_000.0 -> absVal / 1_000_000.0 // nA
            absVal >= 15_000.0 -> absVal / 1000.0          // µA (15 mA .. 25,000 mA)
            absVal >= 1000.0 -> {
                when {
                    isFull || preferMicroAmps -> absVal / 1000.0
                    !isCharging && absVal > 3500.0 -> absVal / 1000.0 // Discharging phone never draws > 3.5A; value is in µA
                    else -> absVal
                }
            }
            absVal >= 40.0 -> {
                if (preferMicroAmps) (absVal / 1000.0).takeIf { it >= 2.0 } ?: absVal else absVal
            }
            isCharging && isFull && absVal >= 5.0 -> absVal
            else -> return null
        }
        return if (ma in 2.0..25_000.0) ma else null
    }

    private fun estimateFallbackCurrentMa(
        isCharging: Boolean,
        isFull: Boolean,
        percentage: Int,
        isDualCell: Boolean
    ): Double {
        return if (isCharging) {
            when {
                isFull || percentage >= 100 -> 220.0
                percentage >= 85 -> 1150.0
                percentage >= 70 -> 2350.0
                else -> if (isDualCell) 4200.0 else 3200.0
            }
        } else {
            340.0
        }
    }

    private data class UsbTelemetryResult(
        val maxVoltageUv: Long,
        val maxCurrentUa: Long,
        val hwNegotiatedWatts: Double,
        val inputWatts: Double?,
        val usbTypeString: String?,
        val pdActive: Boolean,
        val usbFastDetected: Boolean
    )

    private fun readUsbInputTelemetry(
        batteryStatus: Intent?,
        usbDirs: List<File>,
        batteryDirs: List<File>
    ): UsbTelemetryResult {
        var maxChargingVoltageUv = -1L
        var maxChargingCurrentUa = -1L
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val rawV = (batteryStatus?.getIntExtra("max_charging_voltage", -1) ?: -1).toLong()
            val rawI = (batteryStatus?.getIntExtra("max_charging_current", -1) ?: -1).toLong()
            if (rawV > 0L) maxChargingVoltageUv = normalizeVoltageToUv(rawV)
            if (rawI > 0L) maxChargingCurrentUa = normalizeCurrentToUa(rawI)
        }

        val voltMaxList = mutableListOf<Long>()
        val currMaxList = mutableListOf<Long>()
        if (maxChargingVoltageUv > 0L) voltMaxList.add(maxChargingVoltageUv)
        if (maxChargingCurrentUa > 0L) currMaxList.add(maxChargingCurrentUa)

        var usbPowerUw: Long? = null
        var usbVoltUv: Long? = null
        var usbCurrUa: Long? = null
        val typeParts = mutableListOf<String>()
        var pdActive = false

        for (dir in usbDirs) {
            readSysfsLong(File(dir, "voltage_max").path)?.let {
                val uv = normalizeVoltageToUv(it)
                if (uv > 0L) voltMaxList.add(uv)
            }
            readSysfsLong(File(dir, "current_max").path)?.let {
                val ua = normalizeCurrentToUa(it)
                if (ua > 0L) currMaxList.add(ua)
            }
            readSysfsLong(File(dir, "input_current_limit").path)?.let {
                val ua = normalizeCurrentToUa(it)
                if (ua > 0L) currMaxList.add(ua)
            }
            if (usbPowerUw == null) {
                readSysfsLong(File(dir, "power_now").path)?.takeIf { it > 0L }?.let { usbPowerUw = it }
            }
            if (usbVoltUv == null) {
                readSysfsLong(File(dir, "voltage_now").path)?.let {
                    val uv = normalizeVoltageToUv(it)
                    if (uv > 0L) usbVoltUv = uv
                }
            }
            if (usbCurrUa == null) {
                readSysfsLong(File(dir, "current_now").path)?.let {
                    val ua = normalizeCurrentToUa(abs(it))
                    if (ua > 0L) usbCurrUa = ua
                }
            }
            for (tFile in listOf("type", "real_type", "usb_type", "charge_type")) {
                readSysfsStr(File(dir, tFile).path)?.takeIf { it.isNotBlank() }?.let { typeParts.add(it) }
            }
            if (readSysfsStr(File(dir, "pd_active").path) == "1") pdActive = true
        }

        for (dir in batteryDirs) {
            readSysfsLong(File(dir, "input_current_limit").path)?.let {
                val ua = normalizeCurrentToUa(it)
                if (ua > 0L) currMaxList.add(ua)
            }
            readSysfsStr(File(dir, "charge_type").path)?.takeIf { it.isNotBlank() }?.let { typeParts.add(it) }
        }

        val resolvedMaxV = voltMaxList.maxOrNull() ?: -1L
        val resolvedMaxI = currMaxList.maxOrNull() ?: -1L
        val sysUsbType = typeParts.joinToString(" ").trim().ifEmpty { null }
        if (sysUsbType != null && (sysUsbType.contains("PD", ignoreCase = true) || sysUsbType.contains("PPS", ignoreCase = true))) {
            pdActive = true
        }
        val usbFastDetected = (sysUsbType != null) && (
            sysUsbType.contains("HVDCP", ignoreCase = true) ||
                sysUsbType.contains("TURBO", ignoreCase = true) ||
                sysUsbType.contains("VOOC", ignoreCase = true) ||
                sysUsbType.contains("WARP", ignoreCase = true) ||
                sysUsbType.contains("DART", ignoreCase = true) ||
                sysUsbType.contains("FLASH", ignoreCase = true) ||
                sysUsbType.contains("AFC", ignoreCase = true) ||
                sysUsbType.contains("FAST", ignoreCase = true)
            )

        var hwNegotiatedWatts = 0.0
        if (resolvedMaxV > 0L && resolvedMaxI > 0L) {
            val w = (resolvedMaxV / 1_000_000.0) * (resolvedMaxI / 1_000_000.0)
            if (w in 2.0..240.0) hwNegotiatedWatts = maxOf(hwNegotiatedWatts, w)
        }

        var liveInputWatts: Double? = null
        val pUw = usbPowerUw
        if (pUw != null && pUw > 0L) {
            val w = if (pUw > 100_000L) pUw / 1_000_000.0 else pUw / 1000.0
            if (w in 1.0..240.0) {
                liveInputWatts = w
                hwNegotiatedWatts = maxOf(hwNegotiatedWatts, w)
            }
        }
        val vUv = usbVoltUv
        val cUa = usbCurrUa
        if (vUv != null && vUv > 0L && cUa != null && cUa > 0L) {
            val w = (vUv / 1_000_000.0) * (cUa / 1_000_000.0)
            if (w in 1.0..240.0) {
                liveInputWatts = maxOf(liveInputWatts ?: 0.0, w)
                hwNegotiatedWatts = maxOf(hwNegotiatedWatts, w)
            }
        }

        return UsbTelemetryResult(
            maxVoltageUv = resolvedMaxV,
            maxCurrentUa = resolvedMaxI,
            hwNegotiatedWatts = hwNegotiatedWatts,
            inputWatts = liveInputWatts,
            usbTypeString = sysUsbType,
            pdActive = pdActive,
            usbFastDetected = usbFastDetected
        )
    }

    private fun normalizeVoltageToUv(raw: Long): Long {
        return when {
            raw >= 1_000_000L -> raw
            raw in 3_000L..25_000L -> raw * 1000L // mV -> µV
            else -> -1L
        }
    }

    private fun normalizeCurrentToUa(raw: Long): Long {
        return when {
            raw >= 50_000L -> raw
            raw in 100L..25_000L -> raw * 1000L // mA -> µA
            else -> -1L
        }
    }

    fun snapBrickWattage(rawWatts: Double): Int {
        val tiers = intArrayOf(5, 10, 15, 18, 20, 25, 27, 30, 33, 44, 45, 50, 55, 65, 67, 68, 80, 90, 100, 120, 125, 150, 160, 200, 240)
        for (tier in tiers) {
            val tol = if (tier <= 20) 1.4 else (tier * 0.06)
            if (abs(rawWatts - tier) <= tol) {
                return tier
            }
        }
        return rawWatts.roundToInt().coerceAtLeast(1)
    }

    fun discoverBatterySysfsDirs(): List<File> {
        cachedBatterySysfsDirs?.let { return it }
        val ordered = mutableListOf<File>()
        val seen = HashSet<String>()

        fun addDir(dir: File) {
            if (dir.exists() && dir.isDirectory && seen.add(dir.absolutePath)) {
                ordered.add(dir)
            }
        }

        val preferredNames = listOf(
            "battery", "bms", "maxfg", "max77759fg", "max77705-fuelgauge",
            "fg", "fuelgauge", "qg_battery", "sec-battery", "oplus_chg",
            "sc27xx-fgu", "mt6375-gauge", "mt6379-gauge", "mt6360-gauge",
            "bq27xxx-0", "bq27z561", "cw2217-battery"
        )
        for (name in preferredNames) {
            addDir(File("/sys/class/power_supply/$name"))
        }
        addDir(File("/sys/class/oplus_chg/battery"))

        try {
            val root = File("/sys/class/power_supply")
            val children = root.listFiles() ?: emptyArray()
            for (child in children) {
                if (!child.isDirectory) continue
                val nameLower = child.name.lowercase(Locale.ROOT)
                if (nameLower in listOf("usb", "ac", "dc", "mains", "wireless", "pc_port", "typec")) continue
                val typeStr = readSysfsStr(File(child, "type").path)?.lowercase(Locale.ROOT) ?: ""
                if (typeStr in listOf("usb", "mains", "wireless", "usb_pd", "usb_c")) continue
                if (typeStr == "battery" ||
                    nameLower.contains("batt") ||
                    nameLower.contains("bms") ||
                    nameLower.contains("fg") ||
                    nameLower.contains("fuel") ||
                    nameLower.contains("gauge") ||
                    nameLower.contains("max77") ||
                    nameLower.contains("max17") ||
                    nameLower.contains("bq27") ||
                    nameLower.contains("cw2") ||
                    nameLower.contains("sc27") ||
                    nameLower.contains("mt63")
                ) {
                    addDir(child)
                }
            }
        } catch (_: Exception) {}

        cachedBatterySysfsDirs = ordered
        return ordered
    }

    private fun discoverUsbSysfsDirs(): List<File> {
        cachedUsbSysfsDirs?.let { return it }
        val ordered = mutableListOf<File>()
        val seen = HashSet<String>()
        fun addDir(dir: File) {
            if (dir.exists() && dir.isDirectory && seen.add(dir.absolutePath)) {
                ordered.add(dir)
            }
        }
        for (name in listOf("usb", "charger", "ac", "dc", "mains", "wireless")) {
            addDir(File("/sys/class/power_supply/$name"))
        }
        addDir(File("/sys/class/oplus_chg/usb"))
        try {
            val children = File("/sys/class/power_supply").listFiles() ?: emptyArray()
            for (child in children) {
                if (!child.isDirectory) continue
                val n = child.name.lowercase(Locale.ROOT)
                val typeStr = readSysfsStr(File(child, "type").path)?.lowercase(Locale.ROOT) ?: ""
                if (typeStr in listOf("usb", "mains", "wireless", "usb_pd", "usb_c") ||
                    n.contains("usb") || n.contains("charger") || n.contains("pd") || n.contains("wls")
                ) {
                    addDir(child)
                }
            }
        } catch (_: Exception) {}
        cachedUsbSysfsDirs = ordered
        return ordered
    }

    private fun detectDualCellSysfs(batteryDirs: List<File>): Boolean {
        for (dir in batteryDirs) {
            if (File(dir, "cell_1_vol").exists() || File(dir, "vcell1").exists() || File(dir, "sub_bat_vol").exists()) {
                return true
            }
            val tech = readSysfsStr(File(dir, "technology").path) ?: ""
            val bType = readSysfsStr(File(dir, "batt_type").path) ?: ""
            if (tech.contains("dual", ignoreCase = true) ||
                bType.contains("dual", ignoreCase = true) ||
                bType.contains("2s", ignoreCase = true)
            ) {
                return true
            }
        }
        return false
    }

    private fun readCycleCountFromSysfs(batteryDirs: List<File>): Int {
        val cycleFileNames = listOf("cycle_count", "batt_cycle", "battery_cc", "cycle_counts")
        for (dir in batteryDirs) {
            for (name in cycleFileNames) {
                val v = readSysfsLong(File(dir, name).path)
                if (v != null && v in 0L..10_000L) {
                    return v.toInt()
                }
            }
        }
        return -1
    }

    fun isDevicePowerSaveMode(context: Context): Boolean {
        try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
            if (pm != null && pm.isPowerSaveMode) return true
        } catch (_: Exception) {}
        return try {
            val cr = context.contentResolver
            android.provider.Settings.Global.getInt(cr, "low_power", 0) == 1 ||
                android.provider.Settings.Global.getInt(cr, "low_power_sticky", 0) == 1 ||
                android.provider.Settings.System.getInt(cr, "POWER_SAVE_MODE_OPEN", 0) == 1 ||
                android.provider.Settings.System.getInt(cr, "power_supersave_mode_open", 0) == 1 ||
                android.provider.Settings.System.getInt(cr, "powersaving_switch", 0) == 1
        } catch (_: Exception) {
            false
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

    private fun readSysfsDouble(path: String): Double? {
        return try {
            val f = File(path)
            if (f.exists()) f.readText().trim().toDoubleOrNull() else null
        } catch (_: Exception) {
            null
        }
    }

    private fun readSysfsStr(path: String): String? {
        return try {
            val f = File(path)
            if (f.exists()) f.readText().trim() else null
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
}
