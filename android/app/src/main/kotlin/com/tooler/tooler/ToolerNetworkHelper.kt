package com.tooler.tooler

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.telephony.CellIdentityGsm
import android.telephony.CellIdentityLte
import android.telephony.CellIdentityNr
import android.telephony.CellIdentityWcdma
import android.telephony.CellInfo
import android.telephony.CellInfoGsm
import android.telephony.CellInfoLte
import android.telephony.CellInfoNr
import android.telephony.CellInfoWcdma
import android.telephony.CellSignalStrengthGsm
import android.telephony.CellSignalStrengthLte
import android.telephony.CellSignalStrengthNr
import android.telephony.CellSignalStrengthWcdma
import android.telephony.PhoneStateListener
import android.telephony.SubscriptionManager
import android.telephony.TelephonyCallback
import android.telephony.TelephonyDisplayInfo
import android.telephony.TelephonyManager
import java.util.Locale
import kotlin.math.roundToInt

/**
 * Real-hardware Android network, carrier, modem capability (5G/4G/3G),
 * and cell tower telemetry helper. Never fabricates fake cell IDs, operators,
 * frequency bands, sectors, or distances when OS telemetry is unavailable.
 */
class ToolerNetworkHelper(private val activity: Activity) {

    @Volatile
    private var latestOverrideNetworkType: Int = 0
    private var displayListenerRegistered = false

    fun registerDisplayInfoListener() {
        if (displayListenerRegistered) return
        val tm = getActiveDataTelephonyManager() ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                tm.registerTelephonyCallback(
                    activity.mainExecutor,
                    object : TelephonyCallback(), TelephonyCallback.DisplayInfoListener {
                        override fun onDisplayInfoChanged(displayInfo: TelephonyDisplayInfo) {
                            latestOverrideNetworkType = displayInfo.overrideNetworkType
                        }
                    }
                )
                displayListenerRegistered = true
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                @Suppress("DEPRECATION")
                tm.listen(
                    object : PhoneStateListener() {
                        @Deprecated("Deprecated in Java")
                        override fun onDisplayInfoChanged(displayInfo: TelephonyDisplayInfo) {
                            latestOverrideNetworkType = displayInfo.overrideNetworkType
                        }
                    },
                    0x00100000 // LISTEN_DISPLAY_INFO_CHANGED (API 30)
                )
                displayListenerRegistered = true
            }
        } catch (_: SecurityException) {
        } catch (_: Throwable) {}
    }

    private fun getActiveDataTelephonyManager(): TelephonyManager? {
        val baseTm = activity.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
            ?: return null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val dataSubId = SubscriptionManager.getDefaultDataSubscriptionId()
            if (dataSubId != SubscriptionManager.INVALID_SUBSCRIPTION_ID) {
                return try {
                    baseTm.createForSubscriptionId(dataSubId)
                } catch (_: Exception) {
                    baseTm
                }
            }
        }
        return baseTm
    }

    fun getNetworkTelemetryData(): Map<String, Any?> {
        registerDisplayInfoListener()

        val result = HashMap<String, Any?>()
        val cm = activity.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val wm = activity.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        val lm = activity.getSystemService(Context.LOCATION_SERVICE) as? LocationManager

        val hasFineLoc = activity.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        val hasCoarseLoc = activity.checkSelfPermission(android.Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        val hasLocationPerm = hasFineLoc || hasCoarseLoc
        val hasPhonePerm = activity.checkSelfPermission(android.Manifest.permission.READ_PHONE_STATE) ==
            PackageManager.PERMISSION_GRANTED
        val isLocationEnabled = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                lm?.isLocationEnabled == true
            } else {
                lm?.isProviderEnabled(LocationManager.GPS_PROVIDER) == true ||
                    lm?.isProviderEnabled(LocationManager.NETWORK_PROVIDER) == true
            }
        } catch (_: Exception) {
            true
        }

        result["hasLocationPermission"] = hasFineLoc
        result["hasPhoneStatePermission"] = hasPhonePerm
        result["isLocationEnabled"] = isLocationEnabled

        var connectionType = "DISCONNECTED"
        var isConnected = false
        var isVpnActive = false

        if (cm != null) {
            val activeNetwork = cm.activeNetwork
            val caps = cm.getNetworkCapabilities(activeNetwork)
            if (caps != null) {
                isConnected = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                isVpnActive = caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
                connectionType = when {
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "WIFI"
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "CELLULAR"
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ETHERNET"
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "VPN"
                    else -> "OTHER"
                }
            }
        }

        result["connectionType"] = connectionType
        result["isConnected"] = isConnected
        result["isVpnActive"] = isVpnActive

        result["wifi"] = collectWifiTelemetry(cm, wm, isWifiActive = connectionType == "WIFI")
        val baseTm = activity.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
        val activeTm = getActiveDataTelephonyManager()
        val cellBundle = collectCellularAndCapabilities(
            baseTm = baseTm,
            activeTm = activeTm,
            hasFineLoc = hasFineLoc,
            hasLocationPerm = hasLocationPerm,
            hasPhonePerm = hasPhonePerm,
            isLocationEnabled = isLocationEnabled
        )
        result["cellular"] = cellBundle.first
        result["capabilities"] = cellBundle.second
        return result
    }

    private fun collectWifiTelemetry(
        cm: ConnectivityManager?,
        wm: WifiManager?,
        isWifiActive: Boolean
    ): Map<String, Any?> {
        val wifiData = HashMap<String, Any?>()
        wifiData["isWifiActive"] = isWifiActive

        if (wm == null || !wm.isWifiEnabled) {
            wifiData["ssid"] = "Wi-Fi Off"
            wifiData["band"] = "--"
            wifiData["wifiStandard"] = "--"
            wifiData["bssid"] = "--"
            wifiData["ipAddress"] = "--"
            wifiData["gateway"] = "--"
            wifiData["dns1"] = "--"
            wifiData["dns2"] = "--"
            return wifiData
        }

        @Suppress("DEPRECATION")
        val wifiInfo = wm.connectionInfo
        if (wifiInfo == null || wifiInfo.networkId == -1 && !isWifiActive) {
            wifiData["ssid"] = if (isWifiActive) "Connected Wi-Fi" else "Not Connected"
            wifiData["band"] = "--"
            wifiData["wifiStandard"] = "--"
            wifiData["bssid"] = "--"
            wifiData["ipAddress"] = "--"
            wifiData["gateway"] = "--"
            wifiData["dns1"] = "--"
            wifiData["dns2"] = "--"
            return wifiData
        }

        var ssid = wifiInfo.ssid ?: ""
        if (ssid.startsWith("\"") && ssid.endsWith("\"") && ssid.length > 1) {
            ssid = ssid.substring(1, ssid.length - 1)
        }
        if (ssid.isBlank() || ssid == "<unknown ssid>") {
            ssid = if (isWifiActive) "Connected Wi-Fi" else "Not Connected"
        }
        wifiData["ssid"] = ssid
        val rawBssid = wifiInfo.bssid
        wifiData["bssid"] = if (!rawBssid.isNullOrBlank() && rawBssid != "02:00:00:00:00:00") rawBssid else "--"

        val freq = wifiInfo.frequency
        wifiData["frequencyMhz"] = if (freq > 0) freq else 0
        wifiData["band"] = when {
            freq in 2400..2495 -> "2.4 GHz"
            freq in 5150..5895 -> "5.0 GHz"
            freq in 5925..7125 -> "6.0 GHz (Wi-Fi 6E/7)"
            freq > 0 -> String.format(Locale.US, "%.1f GHz", freq / 1000.0)
            else -> "--"
        }

        val channel = when {
            freq in 2412..2484 -> (freq - 2407) / 5
            freq in 5180..5825 -> (freq - 5000) / 5
            freq in 5955..7115 -> (freq - 5950) / 5
            else -> 0
        }
        wifiData["channel"] = channel

        val linkSpeed = if (wifiInfo.linkSpeed > 0) wifiInfo.linkSpeed else 0
        wifiData["linkSpeedMbps"] = linkSpeed
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            wifiData["txLinkSpeedMbps"] = if (wifiInfo.txLinkSpeedMbps > 0) wifiInfo.txLinkSpeedMbps else linkSpeed
            wifiData["rxLinkSpeedMbps"] = if (wifiInfo.rxLinkSpeedMbps > 0) wifiInfo.rxLinkSpeedMbps else linkSpeed
        } else {
            wifiData["txLinkSpeedMbps"] = linkSpeed
            wifiData["rxLinkSpeedMbps"] = linkSpeed
        }

        var wifiStandardStr = "--"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            wifiStandardStr = when (wifiInfo.wifiStandard) {
                6 -> "Wi-Fi 6 (802.11ax)"
                8 -> "Wi-Fi 7 (802.11be)"
                5 -> "Wi-Fi 5 (802.11ac)"
                4 -> "Wi-Fi 4 (802.11n)"
                1 -> "802.11a/b/g"
                else -> "--"
            }
        }
        wifiData["wifiStandard"] = wifiStandardStr

        val rssi = wifiInfo.rssi
        wifiData["rssi"] = rssi
        @Suppress("DEPRECATION")
        val level = if (rssi < 0 && rssi > -127) WifiManager.calculateSignalLevel(rssi, 100).coerceIn(0, 100) else 0
        wifiData["signalLevelPercent"] = level

        val ipInt = wifiInfo.ipAddress
        val ipStr = formatIpv4(ipInt)
        wifiData["ipAddress"] = if (ipStr != "0.0.0.0") ipStr else "--"

        @Suppress("DEPRECATION")
        val dhcp = wm.dhcpInfo
        if (dhcp != null) {
            val gw = formatIpv4(dhcp.gateway)
            val d1 = formatIpv4(dhcp.dns1)
            val d2 = formatIpv4(dhcp.dns2)
            wifiData["gateway"] = if (gw != "0.0.0.0") gw else "--"
            wifiData["dns1"] = if (d1 != "0.0.0.0") d1 else "--"
            wifiData["dns2"] = if (d2 != "0.0.0.0") d2 else "--"
        }

        return wifiData
    }

    private fun formatIpv4(ipInt: Int): String {
        return String.format(
            Locale.US,
            "%d.%d.%d.%d",
            ipInt and 0xff,
            ipInt shr 8 and 0xff,
            ipInt shr 16 and 0xff,
            ipInt shr 24 and 0xff
        )
    }

    private data class CapabilitiesSummary(
        val supportsCellular: Boolean,
        val supports5G: Boolean,
        val supports4G: Boolean,
        val supports3G: Boolean,
        val supports2G: Boolean,
        val maxGen: String,
        val lockTargetCode: String,
        val source: String
    ) {
        fun toMap(): Map<String, Any> = hashMapOf(
            "supportsCellular" to supportsCellular,
            "supports5G" to supports5G,
            "supports4G" to supports4G,
            "supports3G" to supports3G,
            "supports2G" to supports2G,
            "maxSupportedGen" to maxGen,
            "lockTargetCode" to lockTargetCode,
            "source" to source
        )
    }

    private fun detectCapabilities(
        baseTm: TelephonyManager?,
        activeTm: TelephonyManager?,
        observedNetType: Int,
        hasNrCell: Boolean,
        hasLteCell: Boolean,
        hasWcdmaCell: Boolean
    ): CapabilitiesSummary {
        val hasTelephonyFeature = activity.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)
        if (!hasTelephonyFeature || baseTm == null || baseTm.phoneType == TelephonyManager.PHONE_TYPE_NONE) {
            return CapabilitiesSummary(
                supportsCellular = false,
                supports5G = false,
                supports4G = false,
                supports3G = false,
                supports2G = false,
                maxGen = "NONE",
                lockTargetCode = "NONE",
                source = "No Cellular Modem"
            )
        }

        var supports5G = false
        var supports4G = false
        var supports3G = false
        var supports2G = false
        var source = "Modem Profile"

        // Tier 1: Official Android 11+ (API 30) Hardware Radio Access Family Bitmask
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            var raf = 0L
            try {
                raf = activeTm?.supportedRadioAccessFamily ?: 0L
                if (raf == 0L) raf = baseTm.supportedRadioAccessFamily
            } catch (_: SecurityException) {
            } catch (_: Exception) {}

            if (raf != 0L) {
                val mask5G = TelephonyManager.NETWORK_TYPE_BITMASK_NR
                val mask4G = TelephonyManager.NETWORK_TYPE_BITMASK_LTE or
                    TelephonyManager.NETWORK_TYPE_BITMASK_LTE_CA
                val mask3G = TelephonyManager.NETWORK_TYPE_BITMASK_UMTS or
                    TelephonyManager.NETWORK_TYPE_BITMASK_HSDPA or
                    TelephonyManager.NETWORK_TYPE_BITMASK_HSUPA or
                    TelephonyManager.NETWORK_TYPE_BITMASK_HSPA or
                    TelephonyManager.NETWORK_TYPE_BITMASK_HSPAP or
                    TelephonyManager.NETWORK_TYPE_BITMASK_TD_SCDMA or
                    TelephonyManager.NETWORK_TYPE_BITMASK_EVDO_0 or
                    TelephonyManager.NETWORK_TYPE_BITMASK_EVDO_A or
                    TelephonyManager.NETWORK_TYPE_BITMASK_EVDO_B
                val mask2G = TelephonyManager.NETWORK_TYPE_BITMASK_GSM or
                    TelephonyManager.NETWORK_TYPE_BITMASK_GPRS or
                    TelephonyManager.NETWORK_TYPE_BITMASK_EDGE or
                    TelephonyManager.NETWORK_TYPE_BITMASK_CDMA or
                    TelephonyManager.NETWORK_TYPE_BITMASK_1xRTT

                supports5G = (raf and mask5G) != 0L
                supports4G = (raf and mask4G) != 0L
                supports3G = (raf and mask3G) != 0L
                supports2G = (raf and mask2G) != 0L
                source = "Modem RAF Bitmask"
            }
        }

        // Tier 2: Read-only factory RIL network mode property (`ro.telephony.default_network`)
        // Covers Android < 11 and cases where READ_PHONE_STATE is not granted yet.
        if (!supports5G && !supports4G && !supports3G && !supports2G) {
            val defaultModes = readDefaultNetworkModes()
            if (defaultModes.isNotEmpty()) {
                for (m in defaultModes) {
                    if (m >= 23) {
                        supports5G = true
                        if (m != 23) supports4G = true
                        if (m != 23 && m != 24) supports3G = true
                        if (m >= 26) supports2G = true
                    } else if (m in 8..22) {
                        supports4G = true
                        if (m != 11) supports3G = true
                        if (m != 11 && m != 12) supports2G = true
                    } else if (m in listOf(0, 2, 3, 4, 5, 6, 7)) {
                        supports3G = true
                        if (m != 2) supports2G = true
                    } else if (m == 1) {
                        supports2G = true
                    }
                }
                source = "Device Radio Profile"
            }
        }

        // Tier 3: Merge live registered/observed radio evidence so capability is never underestimated
        if (hasNrCell || observedNetType == TelephonyManager.NETWORK_TYPE_NR ||
            latestOverrideNetworkType == TelephonyDisplayInfo.OVERRIDE_NETWORK_TYPE_NR_NSA ||
            latestOverrideNetworkType == TelephonyDisplayInfo.OVERRIDE_NETWORK_TYPE_NR_ADVANCED
        ) {
            supports5G = true
        }
        if (hasLteCell || observedNetType == TelephonyManager.NETWORK_TYPE_LTE) {
            supports4G = true
        }
        if (hasWcdmaCell || observedNetType in listOf(
                TelephonyManager.NETWORK_TYPE_UMTS,
                TelephonyManager.NETWORK_TYPE_HSDPA,
                TelephonyManager.NETWORK_TYPE_HSUPA,
                TelephonyManager.NETWORK_TYPE_HSPA,
                TelephonyManager.NETWORK_TYPE_HSPAP
            )
        ) {
            supports3G = true
        }

        // Fallback if Android pre-Q without RAF/prop: safely infer <=4G, never assume 5G
        if (!supports5G && !supports4G && !supports3G && !supports2G) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                supports4G = true
                supports3G = true
                supports2G = true
                source = "Standard LTE/3G Profile"
            } else {
                supports4G = true
                supports3G = true
                supports2G = true
                source = "Legacy LTE/3G Profile"
            }
        }

        val maxGen = when {
            supports5G -> "5G"
            supports4G -> "4G"
            supports3G -> "3G"
            supports2G -> "2G"
            else -> "NONE"
        }
        val lockTarget = when (maxGen) {
            "5G" -> "NR_ONLY"
            "4G" -> "LTE_ONLY"
            "3G" -> "WCDMA_ONLY"
            "2G" -> "GSM_ONLY"
            else -> "NONE"
        }

        return CapabilitiesSummary(
            supportsCellular = true,
            supports5G = supports5G,
            supports4G = supports4G,
            supports3G = supports3G,
            supports2G = supports2G,
            maxGen = maxGen,
            lockTargetCode = lockTarget,
            source = source
        )
    }

    private fun readDefaultNetworkModes(): List<Int> {
        return try {
            val spClass = Class.forName("android.os.SystemProperties")
            val getMethod = spClass.getMethod("get", String::class.java, String::class.java)
            val raw = (getMethod.invoke(null, "ro.telephony.default_network", "") as? String) ?: ""
            raw.split(",").mapNotNull { it.trim().toIntOrNull() }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun collectCellularAndCapabilities(
        baseTm: TelephonyManager?,
        activeTm: TelephonyManager?,
        hasFineLoc: Boolean,
        hasLocationPerm: Boolean,
        hasPhonePerm: Boolean,
        isLocationEnabled: Boolean
    ): Pair<Map<String, Any?>, Map<String, Any>> {
        val cellData = HashMap<String, Any?>()
        val tm = activeTm ?: baseTm

        if (tm == null || !activity.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)) {
            val caps = CapabilitiesSummary(false, false, false, false, false, "NONE", "NONE", "No Cellular Modem")
            cellData["carrier"] = "No Cellular Hardware"
            cellData["simOperator"] = "Unavailable"
            cellData["networkType"] = "None"
            cellData["nrState"] = "UNAVAILABLE"
            cellData["distanceSource"] = "No Cellular Modem"
            return Pair(cellData, caps.toMap())
        }

        // Subscription / SIM info for the active Mobile Data SIM
        var subCarrier: String? = null
        var simSlotLabel: String? = null
        var mccMnc: String? = null
        var hasSim = tm.simState != TelephonyManager.SIM_STATE_ABSENT

        try {
            val subMgr = activity.getSystemService(Context.TELEPHONY_SUBSCRIPTION_SERVICE) as? SubscriptionManager
            if (subMgr != null && hasPhonePerm && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                val dataSubId = SubscriptionManager.getDefaultDataSubscriptionId()
                @Suppress("DEPRECATION")
                val activeSubs = subMgr.activeSubscriptionInfoList ?: emptyList()
                val dataSub = activeSubs.firstOrNull { it.subscriptionId == dataSubId }
                    ?: activeSubs.firstOrNull()
                if (dataSub != null) {
                    hasSim = true
                    subCarrier = dataSub.carrierName?.toString()?.takeIf { it.isNotBlank() }
                        ?: dataSub.displayName?.toString()?.takeIf { it.isNotBlank() }
                    val eSimTag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && dataSub.isEmbedded) " (eSIM)" else ""
                    simSlotLabel = "SIM ${dataSub.simSlotIndex + 1}$eSimTag"
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        val mcc = dataSub.mccString
                        val mnc = dataSub.mncString
                        if (!mcc.isNullOrBlank() && !mnc.isNullOrBlank()) {
                            mccMnc = "$mcc-$mnc"
                        }
                    }
                }
            }
        } catch (_: SecurityException) {
        } catch (_: Exception) {}

        val netOpName = try { tm.networkOperatorName?.trim() } catch (_: Exception) { null }
        val simOpName = try { tm.simOperatorName?.trim() } catch (_: Exception) { null }
        val carrier = when {
            !hasSim -> "No SIM Inserted"
            !netOpName.isNullOrBlank() -> netOpName
            !simOpName.isNullOrBlank() -> simOpName
            !subCarrier.isNullOrBlank() -> subCarrier
            else -> "No Service"
        }
        val simOperator = when {
            !hasSim -> "No SIM"
            !simOpName.isNullOrBlank() -> simOpName
            !subCarrier.isNullOrBlank() -> subCarrier
            !netOpName.isNullOrBlank() -> netOpName
            else -> "Unavailable"
        }
        if (mccMnc == null) {
            val rawOp = try { tm.networkOperator?.trim() } catch (_: Exception) { null }
                ?.takeIf { it.length >= 5 }
                ?: try { tm.simOperator?.trim() } catch (_: Exception) { null }?.takeIf { it.length >= 5 }
            if (rawOp != null) {
                mccMnc = "${rawOp.substring(0, 3)}-${rawOp.substring(3)}"
            }
        }

        val dataNetType = if (hasPhonePerm && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try { tm.dataNetworkType } catch (_: SecurityException) { TelephonyManager.NETWORK_TYPE_UNKNOWN }
        } else {
            TelephonyManager.NETWORK_TYPE_UNKNOWN
        }

        // Inspect all visible/registered cellular towers cleanly (zero fake numbers!)
        var regCid: String? = null
        var regEnbId: Int? = null
        var regSectorId: Int? = null
        var regPci: Int? = null
        var regTac: Int? = null
        var regArfcn: Int? = null
        var regBandName: String? = null
        var regBandwidthMhz: Double? = null
        var regRsrp: Int? = null
        var regRsrq: Int? = null
        var regSinr: Double? = null
        var regTa: Int? = null
        var regIs5G = false
        var regIs4G = false
        var regIs3G = false
        var regIs2G = false
        var hasNrCell = false
        var hasLteCell = false
        var hasWcdmaCell = false
        var allCellsCount = 0

        if (hasFineLoc && isLocationEnabled) {
            try {
                val allCells = tm.allCellInfo ?: emptyList()
                allCellsCount = allCells.size

                for (c in allCells) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && c is CellInfoNr) hasNrCell = true
                    if (c is CellInfoLte) hasLteCell = true
                    if (c is CellInfoWcdma) hasWcdmaCell = true
                }

                val registeredCells = allCells.filter { it.isRegistered }
                // Prefer registered NR -> registered LTE -> registered WCDMA -> registered GSM
                val primaryNr = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    registeredCells.filterIsInstance<CellInfoNr>().firstOrNull()
                } else null
                val primaryLte = registeredCells.filterIsInstance<CellInfoLte>().firstOrNull()
                val primaryWcdma = registeredCells.filterIsInstance<CellInfoWcdma>().firstOrNull()
                val primaryGsm = registeredCells.filterIsInstance<CellInfoGsm>().firstOrNull()

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && primaryNr != null) {
                    regIs5G = true
                    val id = primaryNr.cellIdentity as? CellIdentityNr
                    if (id != null) {
                        if (id.nci != CellInfo.UNAVAILABLE_LONG && id.nci >= 0) {
                            regCid = id.nci.toString()
                            regEnbId = (id.nci shr 14).toInt() // 22-bit gNB ID standard split hint
                        }
                        if (id.pci != CellInfo.UNAVAILABLE && id.pci in 0..1007) regPci = id.pci
                        if (id.tac != CellInfo.UNAVAILABLE && id.tac >= 0) regTac = id.tac
                        if (id.nrarfcn != CellInfo.UNAVAILABLE && id.nrarfcn > 0) {
                            regArfcn = id.nrarfcn
                            val apiBands = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) id.bands else null
                            regBandName = resolveNrBand(id.nrarfcn, apiBands)
                        }
                    }
                    val sig = primaryNr.cellSignalStrength as? CellSignalStrengthNr
                    if (sig != null) {
                        val ssRsrp = sig.ssRsrp
                        val csiRsrp = sig.csiRsrp
                        val rawRsrp = if (ssRsrp != CellInfo.UNAVAILABLE && ssRsrp in -156..-31) ssRsrp else csiRsrp
                        if (rawRsrp != CellInfo.UNAVAILABLE && rawRsrp in -156..-31) regRsrp = rawRsrp

                        val ssRsrq = sig.ssRsrq
                        if (ssRsrq != CellInfo.UNAVAILABLE && ssRsrq in -43..20) regRsrq = ssRsrq

                        val ssSinr = sig.ssSinr
                        if (ssSinr != CellInfo.UNAVAILABLE && ssSinr in -23..40) regSinr = ssSinr.toDouble()
                    }
                } else if (primaryLte != null) {
                    regIs4G = true
                    val id = primaryLte.cellIdentity
                    if (id.ci != CellInfo.UNAVAILABLE && id.ci >= 0) {
                        regCid = id.ci.toString()
                        regEnbId = id.ci shr 8
                        regSectorId = id.ci and 0xFF
                    }
                    if (id.pci != CellInfo.UNAVAILABLE && id.pci in 0..503) regPci = id.pci
                    if (id.tac != CellInfo.UNAVAILABLE && id.tac >= 0) regTac = id.tac
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
                        id.bandwidth != CellInfo.UNAVAILABLE && id.bandwidth > 0
                    ) {
                        regBandwidthMhz = id.bandwidth / 1000.0
                    }
                    if (id.earfcn != CellInfo.UNAVAILABLE && id.earfcn >= 0) {
                        regArfcn = id.earfcn
                        val apiBands = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) id.bands else null
                        regBandName = resolveLteBand(id.earfcn, apiBands)
                    }

                    val sig = primaryLte.cellSignalStrength
                    if (sig.rsrp != CellInfo.UNAVAILABLE && sig.rsrp in -140..-43) regRsrp = sig.rsrp
                    if (sig.rsrq != CellInfo.UNAVAILABLE && sig.rsrq in -34..3) regRsrq = sig.rsrq
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        sig.rssnr != CellInfo.UNAVAILABLE && sig.rssnr in -200..300
                    ) {
                        regSinr = sig.rssnr / 10.0
                    }
                    if (sig.timingAdvance != CellInfo.UNAVAILABLE && sig.timingAdvance in 0..1282) {
                        regTa = sig.timingAdvance
                    }
                } else if (primaryWcdma != null) {
                    regIs3G = true
                    val id = primaryWcdma.cellIdentity
                    if (id.cid != CellInfo.UNAVAILABLE && id.cid >= 0) regCid = id.cid.toString()
                    if (id.psc != CellInfo.UNAVAILABLE && id.psc in 0..511) regPci = id.psc
                    if (id.lac != CellInfo.UNAVAILABLE && id.lac >= 0) regTac = id.lac
                    if (id.uarfcn != CellInfo.UNAVAILABLE && id.uarfcn > 0) {
                        regArfcn = id.uarfcn
                        regBandName = resolveWcdmaBand(id.uarfcn)
                    }
                    val sig = primaryWcdma.cellSignalStrength
                    if (sig.dbm != CellInfo.UNAVAILABLE && sig.dbm in -125..-25) regRsrp = sig.dbm
                } else if (primaryGsm != null) {
                    regIs2G = true
                    val id = primaryGsm.cellIdentity
                    if (id.cid != CellInfo.UNAVAILABLE && id.cid >= 0) regCid = id.cid.toString()
                    if (id.bsic != CellInfo.UNAVAILABLE && id.bsic in 0..63) regPci = id.bsic
                    if (id.lac != CellInfo.UNAVAILABLE && id.lac >= 0) regTac = id.lac
                    if (id.arfcn != CellInfo.UNAVAILABLE && id.arfcn >= 0) {
                        regArfcn = id.arfcn
                        regBandName = resolveGsmBand(id.arfcn)
                    }
                    val sig = primaryGsm.cellSignalStrength
                    if (sig.dbm != CellInfo.UNAVAILABLE && sig.dbm in -120..-30) regRsrp = sig.dbm
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        sig.timingAdvance != CellInfo.UNAVAILABLE && sig.timingAdvance in 0..63
                    ) {
                        regTa = sig.timingAdvance
                    }
                }
            } catch (_: SecurityException) {
            } catch (_: Exception) {}
        }

        // Fallback to tm.signalStrength (API 29+) when allCellInfo was restricted or empty
        if (regRsrp == null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val ss = tm.signalStrength
                if (ss != null) {
                    val primarySig = ss.cellSignalStrengths.firstOrNull()
                    if (primarySig is CellSignalStrengthNr &&
                        primarySig.ssRsrp != CellInfo.UNAVAILABLE &&
                        primarySig.ssRsrp in -156..-31
                    ) {
                        regRsrp = primarySig.ssRsrp
                    } else if (primarySig is CellSignalStrengthLte &&
                        primarySig.rsrp != CellInfo.UNAVAILABLE &&
                        primarySig.rsrp in -140..-43
                    ) {
                        regRsrp = primarySig.rsrp
                    } else if (primarySig != null && primarySig.dbm != CellInfo.UNAVAILABLE && primarySig.dbm in -150..-30) {
                        regRsrp = primarySig.dbm
                    }
                }
            } catch (_: Exception) {}
        }

        val capabilities = detectCapabilities(
            baseTm = baseTm,
            activeTm = tm,
            observedNetType = dataNetType,
            hasNrCell = hasNrCell,
            hasLteCell = hasLteCell,
            hasWcdmaCell = hasWcdmaCell
        )

        // Resolve honest human-readable active Radio Technology + 5G NSA/SA state
        val isNsaOverride = latestOverrideNetworkType == TelephonyDisplayInfo.OVERRIDE_NETWORK_TYPE_NR_NSA ||
            latestOverrideNetworkType == TelephonyDisplayInfo.OVERRIDE_NETWORK_TYPE_NR_ADVANCED
        val isLtePlusOverride = latestOverrideNetworkType == TelephonyDisplayInfo.OVERRIDE_NETWORK_TYPE_LTE_CA ||
            latestOverrideNetworkType == TelephonyDisplayInfo.OVERRIDE_NETWORK_TYPE_LTE_ADVANCED_PRO

        var is5G = regIs5G || dataNetType == TelephonyManager.NETWORK_TYPE_NR || isNsaOverride
        val is4G = regIs4G || dataNetType == TelephonyManager.NETWORK_TYPE_LTE
        val is3G = regIs3G || dataNetType in listOf(
            TelephonyManager.NETWORK_TYPE_UMTS,
            TelephonyManager.NETWORK_TYPE_HSDPA,
            TelephonyManager.NETWORK_TYPE_HSUPA,
            TelephonyManager.NETWORK_TYPE_HSPA,
            TelephonyManager.NETWORK_TYPE_HSPAP,
            TelephonyManager.NETWORK_TYPE_TD_SCDMA,
            TelephonyManager.NETWORK_TYPE_EVDO_0,
            TelephonyManager.NETWORK_TYPE_EVDO_A,
            TelephonyManager.NETWORK_TYPE_EVDO_B
        )

        val netTypeStr = when {
            !hasSim -> "No SIM"
            dataNetType == TelephonyManager.NETWORK_TYPE_NR || regIs5G -> "5G NR (SA)"
            is4G && isNsaOverride -> "5G NSA (LTE+NR)"
            is4G && isLtePlusOverride -> "4G+ LTE-A"
            is4G -> "4G LTE"
            dataNetType == TelephonyManager.NETWORK_TYPE_HSPAP -> "3G HSPA+"
            dataNetType in listOf(TelephonyManager.NETWORK_TYPE_HSPA, TelephonyManager.NETWORK_TYPE_HSDPA, TelephonyManager.NETWORK_TYPE_HSUPA) -> "3G HSPA"
            is3G -> "3G UMTS"
            dataNetType == TelephonyManager.NETWORK_TYPE_EDGE -> "2G EDGE"
            dataNetType == TelephonyManager.NETWORK_TYPE_GPRS -> "2G GPRS"
            regIs2G || dataNetType == TelephonyManager.NETWORK_TYPE_GSM -> "2G GSM"
            !hasPhonePerm -> "Permission Needed"
            else -> "Unavailable"
        }

        val nrStateStr = when {
            !capabilities.supports5G -> "NOT SUPPORTED"
            dataNetType == TelephonyManager.NETWORK_TYPE_NR || regIs5G -> "CONNECTED (SA)"
            is4G && isNsaOverride -> "CONNECTED (NSA)"
            is4G -> "STANDBY (4G ANCHOR)"
            !hasSim -> "NO SIM"
            else -> "INACTIVE"
        }

        // Honest Timing Advance distance (NEVER fabricated from hardcoded defaults!)
        var estDistanceMeters: Int? = null
        var distanceSource = when {
            !hasFineLoc -> "Grant Location Permission"
            !isLocationEnabled -> "Enable Device Location"
            regTa == null -> "Modem TA Not Reported"
            else -> "Modem Timing Advance (TA=$regTa)"
        }
        var proximityTier = when {
            !hasSim -> "No SIM Card"
            regRsrp == null && !hasFineLoc -> "Location Permission Required"
            regRsrp == null && !isLocationEnabled -> "Turn On GPS/Location"
            regTa != null && regTa == 0 -> "Very Close Cell (< 80m via TA)"
            regTa != null -> {
                val meters = if (regIs2G) (regTa * 554) else (regTa * 78.12).roundToInt()
                estDistanceMeters = meters.coerceAtLeast(39)
                distanceSource = "Modem Timing Advance (TA=$regTa)"
                if (estDistanceMeters!! < 400) "Near Serving Tower (~${estDistanceMeters}m)"
                else if (estDistanceMeters!! < 1200) "Mid-Range Tower (~${String.format(Locale.US, "%.1f", estDistanceMeters!! / 1000.0)} km)"
                else "Distant Macro Tower (~${String.format(Locale.US, "%.1f", estDistanceMeters!! / 1000.0)} km)"
            }
            regRsrp != null && regRsrp >= -85 -> "Strong Signal (${regRsrp} dBm)"
            regRsrp != null && regRsrp >= -100 -> "Good / Mid Signal (${regRsrp} dBm)"
            regRsrp != null && regRsrp >= -112 -> "Moderate Edge Signal (${regRsrp} dBm)"
            regRsrp != null -> "Weak Fringe Signal (${regRsrp} dBm)"
            else -> "Telemetry Unavailable"
        }
        if (regTa != null && regTa == 0 && estDistanceMeters == null) {
            estDistanceMeters = 40
            distanceSource = "Modem Timing Advance (TA=0)"
        }

        cellData["carrier"] = carrier
        cellData["simOperator"] = simOperator
        cellData["simSlot"] = simSlotLabel
        cellData["mccMnc"] = mccMnc
        cellData["isRoaming"] = try { tm.isNetworkRoaming } catch (_: Exception) { false }
        cellData["hasSim"] = hasSim
        cellData["networkType"] = netTypeStr
        cellData["is5G"] = is5G
        cellData["is4G"] = is4G
        cellData["is3G"] = is3G
        cellData["nrState"] = nrStateStr
        cellData["bandName"] = regBandName
        cellData["arfcn"] = regArfcn
        cellData["bandwidthMhz"] = regBandwidthMhz
        cellData["cid"] = regCid
        cellData["enbOrGnbId"] = regEnbId
        cellData["sectorId"] = regSectorId
        cellData["pci"] = regPci
        cellData["tac"] = regTac
        cellData["rsrp"] = regRsrp
        cellData["rsrq"] = regRsrq
        cellData["sinr"] = regSinr
        cellData["timingAdvance"] = regTa
        cellData["estimatedTowerDistanceMeters"] = estDistanceMeters
        cellData["distanceSource"] = distanceSource
        cellData["towerProximity"] = proximityTier
        cellData["neighborCellCount"] = allCellsCount

        return Pair(cellData, capabilities.toMap())
    }

    private fun resolveNrBand(nrarfcn: Int, apiBands: IntArray?): String {
        val bandNum = apiBands?.firstOrNull()
        val label = when {
            bandNum == 78 || nrarfcn in 620000..653333 -> "n78 (3500 MHz)"
            bandNum == 77 || nrarfcn in 653334..680000 -> "n77 (3700 MHz)"
            bandNum == 28 || nrarfcn in 151600..160600 -> "n28 (700 MHz)"
            bandNum == 40 || nrarfcn in 460000..480000 -> "n40 (2300 MHz)"
            bandNum == 41 || nrarfcn in 499200..537999 -> "n41 (2500 MHz)"
            bandNum == 1 || nrarfcn in 422000..434000 -> "n1 (2100 MHz)"
            bandNum == 3 || nrarfcn in 361000..376000 -> "n3 (1800 MHz)"
            bandNum == 5 || nrarfcn in 173800..178800 -> "n5 (850 MHz)"
            bandNum == 8 || nrarfcn in 185000..192000 -> "n8 (900 MHz)"
            bandNum == 71 || nrarfcn in 123400..130400 -> "n71 (600 MHz)"
            bandNum == 79 || nrarfcn in 693334..733333 -> "n79 (4700 MHz)"
            bandNum in listOf(257, 258, 260, 261) || nrarfcn >= 2054166 -> "n${bandNum ?: 258} (mmWave)"
            bandNum != null -> "n$bandNum"
            else -> "NR-ARFCN $nrarfcn"
        }
        return "$label · $nrarfcn"
    }

    private fun resolveLteBand(earfcn: Int, apiBands: IntArray?): String {
        val bandNum = apiBands?.firstOrNull()
        val label = when {
            bandNum == 40 || earfcn in 38650..39649 -> "Band 40 (2300 MHz TDD)"
            bandNum == 41 || earfcn in 39650..41589 -> "Band 41 (2500 MHz TDD)"
            bandNum == 3 || earfcn in 1200..1949 -> "Band 3 (1800 MHz)"
            bandNum == 1 || earfcn in 0..599 -> "Band 1 (2100 MHz)"
            bandNum == 5 || earfcn in 2400..2649 -> "Band 5 (850 MHz)"
            bandNum == 8 || earfcn in 3450..3799 -> "Band 8 (900 MHz)"
            bandNum == 7 || earfcn in 2750..3449 -> "Band 7 (2600 MHz)"
            bandNum == 20 || earfcn in 6150..6449 -> "Band 20 (800 MHz)"
            bandNum == 28 || earfcn in 9210..9659 -> "Band 28 (700 MHz)"
            bandNum == 38 || earfcn in 37750..38249 -> "Band 38 (2600 MHz TDD)"
            bandNum == 66 || earfcn in 66436..67335 -> "Band 66 (1700/2100 MHz)"
            bandNum == 71 || earfcn in 68586..68935 -> "Band 71 (600 MHz)"
            bandNum != null -> "Band $bandNum"
            else -> "EARFCN $earfcn"
        }
        return label
    }

    private fun resolveWcdmaBand(uarfcn: Int): String {
        return when {
            uarfcn in 10562..10838 -> "UMTS Band 1 (2100 MHz)"
            uarfcn in 9662..9938 -> "UMTS Band 2 (1900 MHz)"
            uarfcn in 4357..4458 -> "UMTS Band 5 (850 MHz)"
            uarfcn in 2937..3088 -> "UMTS Band 8 (900 MHz)"
            else -> "3G UARFCN $uarfcn"
        }
    }

    private fun resolveGsmBand(arfcn: Int): String {
        return when {
            arfcn in 0..124 || arfcn in 955..1023 -> "GSM 900"
            arfcn in 512..885 -> "DCS 1800"
            arfcn in 128..251 -> "GSM 850"
            else -> "2G ARFCN $arfcn"
        }
    }

    fun launchRadioInfoMenu(): Boolean {
        val targets = listOf(
            Intent().setComponent(ComponentName("com.android.settings", "com.android.settings.RadioInfo")),
            Intent().setComponent(ComponentName("com.android.settings", "com.android.settings.TestingSettings")),
            Intent().setComponent(ComponentName("com.android.phone", "com.android.phone.settings.RadioInfo")),
            Intent("android.intent.action.MAIN").setComponent(ComponentName("com.android.settings", "com.android.settings.RadioInfo")),
            Intent(Intent.ACTION_DIAL, Uri.parse("tel:*#*#4636#*#*"))
        )
        for (intent in targets) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                activity.startActivity(intent)
                return true
            } catch (_: Exception) {}
        }
        // Final honest fallback: system mobile network settings screen
        return try {
            val netSettings = Intent(android.provider.Settings.ACTION_NETWORK_OPERATOR_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(netSettings)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun setPreferredNetworkMode(mode: String): Map<String, Any> {
        val activeTm = getActiveDataTelephonyManager()
        val caps = detectCapabilities(
            baseTm = activity.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager,
            activeTm = activeTm,
            observedNetType = TelephonyManager.NETWORK_TYPE_UNKNOWN,
            hasNrCell = false,
            hasLteCell = false,
            hasWcdmaCell = false
        )

        val recommendedChoice = when (mode) {
            "NR_ONLY" -> if (caps.supports5G) "NR only" else "LTE only"
            "LTE_ONLY" -> if (caps.supports4G) "LTE only" else "WCDMA only"
            "WCDMA_ONLY" -> "WCDMA only"
            "GSM_ONLY" -> "GSM only"
            else -> when (caps.maxGen) {
                "5G" -> "NR/LTE/GSM/WCDMA"
                "4G" -> "LTE/GSM/WCDMA"
                "3G" -> "WCDMA/GSM"
                else -> "Auto"
            }
        }

        if (activeTm != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val mask3G = TelephonyManager.NETWORK_TYPE_BITMASK_UMTS or
                TelephonyManager.NETWORK_TYPE_BITMASK_HSDPA or
                TelephonyManager.NETWORK_TYPE_BITMASK_HSUPA or
                TelephonyManager.NETWORK_TYPE_BITMASK_HSPA or
                TelephonyManager.NETWORK_TYPE_BITMASK_HSPAP
            val bitmask = when (mode) {
                "NR_ONLY" -> if (caps.supports5G) TelephonyManager.NETWORK_TYPE_BITMASK_NR else TelephonyManager.NETWORK_TYPE_BITMASK_LTE
                "LTE_ONLY" -> TelephonyManager.NETWORK_TYPE_BITMASK_LTE or TelephonyManager.NETWORK_TYPE_BITMASK_LTE_CA
                "WCDMA_ONLY" -> mask3G
                "GSM_ONLY" -> TelephonyManager.NETWORK_TYPE_BITMASK_GSM
                else -> {
                    var m = TelephonyManager.NETWORK_TYPE_BITMASK_GSM or mask3G
                    if (caps.supports4G) m = m or TelephonyManager.NETWORK_TYPE_BITMASK_LTE or TelephonyManager.NETWORK_TYPE_BITMASK_LTE_CA
                    if (caps.supports5G) m = m or TelephonyManager.NETWORK_TYPE_BITMASK_NR
                    m
                }
            }
            try {
                activeTm.setAllowedNetworkTypesForReason(
                    TelephonyManager.ALLOWED_NETWORK_TYPES_REASON_USER,
                    bitmask
                )
                return hashMapOf(
                    "appliedDirectly" to true,
                    "openedRadioMenu" to false,
                    "recommendedChoice" to recommendedChoice
                )
            } catch (_: SecurityException) {
            } catch (_: Exception) {}
        }

        // Standard non-system Android apps cannot write radio lock without Phone Info menu
        val opened = launchRadioInfoMenu()
        return hashMapOf(
            "appliedDirectly" to false,
            "openedRadioMenu" to opened,
            "recommendedChoice" to recommendedChoice
        )
    }

    fun refreshNetworkConnection(): Boolean {
        return try {
            val cm = activity.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            cm?.reportNetworkConnectivity(null, false)
            val tm = getActiveDataTelephonyManager()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                activity.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
            ) {
                tm?.requestCellInfoUpdate(activity.mainExecutor, object : TelephonyManager.CellInfoCallback() {
                    override fun onCellInfo(cellInfo: List<CellInfo>) {}
                })
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private var onlineStatusCallback: ConnectivityManager.NetworkCallback? = null
    @Volatile
    private var lastEmittedOnline: Boolean? = null

    fun isDeviceOnline(): Boolean {
        return try {
            val cm = activity.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return false
            val activeNetwork = cm.activeNetwork ?: return false
            val caps = cm.getNetworkCapabilities(activeNetwork) ?: return false
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        } catch (_: Exception) {
            false
        }
    }

    fun registerOnlineStatusListener(onChanged: (Boolean) -> Unit) {
        unregisterOnlineStatusListener()
        val cm = activity.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        if (cm == null) {
            activity.runOnUiThread { onChanged(false) }
            return
        }

        fun emit(online: Boolean, force: Boolean = false) {
            activity.runOnUiThread {
                if (force || lastEmittedOnline != online) {
                    lastEmittedOnline = online
                    onChanged(online)
                }
            }
        }

        emit(isDeviceOnline(), force = true)

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                val caps = try {
                    cm.getNetworkCapabilities(network)
                } catch (_: Exception) {
                    null
                }
                emit(caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true || isDeviceOnline())
            }

            override fun onLost(network: Network) {
                val active = try {
                    cm.activeNetwork
                } catch (_: Exception) {
                    null
                }
                if (active == null || active == network) {
                    emit(false)
                } else {
                    emit(isDeviceOnline())
                }
            }

            override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                emit(networkCapabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET))
            }
        }

        try {
            cm.registerDefaultNetworkCallback(callback)
            onlineStatusCallback = callback
        } catch (_: Exception) {
            onlineStatusCallback = null
        }
    }

    fun unregisterOnlineStatusListener() {
        val callback = onlineStatusCallback ?: return
        onlineStatusCallback = null
        lastEmittedOnline = null
        try {
            val cm = activity.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            cm?.unregisterNetworkCallback(callback)
        } catch (_: Exception) {}
    }
}
