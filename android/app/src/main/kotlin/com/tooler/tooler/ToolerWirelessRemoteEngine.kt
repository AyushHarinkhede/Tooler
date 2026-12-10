package com.tooler.tooler

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothSocket
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Base64
import android.view.KeyEvent
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.Socket
import java.net.URL
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocketFactory
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

/**
 * TOOLER WI-FI & BLUETOOTH REMOTE CONTROL ENGINE
 * ---------------------------------------------------------------------------
 * - Wi-Fi: Real LAN discovery (SSDP multicast + mDNS NsdManager + smart port
 *   probe) & real Smart TV / Bridge control (Samsung WS 8001/8002, LG webOS
 *   SSAP 3000/3001, Roku/TCL ECP 8060, Sony Bravia IRCC, Tasmota, ESPHome /
 *   Home Assistant / HTTP-HTTPS bridge).
 * - Bluetooth: Real Bluetooth HID Remote profile (API 28+ Combo Consumer
 *   Control + Keyboard for Android TV / Google TV / Fire TV / PCs), AVRCP
 *   Media/Volume control for BT Audio speakers/soundbars, and RFCOMM SPP /
 *   BLE UART bridge for ESP32/HC-05 IR blasters.
 */
class ToolerWirelessRemoteEngine(private val context: Context) {

    companion object {
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
        private val NUS_SERVICE_UUID: UUID = UUID.fromString("6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
        private val NUS_RX_CHAR_UUID: UUID = UUID.fromString("6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
        private val HM10_SERVICE_UUID: UUID = UUID.fromString("0000FFE0-0000-1000-8000-00805F9B34FB")
        private val HM10_CHAR_UUID: UUID = UUID.fromString("0000FFE1-0000-1000-8000-00805F9B34FB")

        // Combined HID Report Descriptor:
        // Report ID 1: Standard Keyboard (8 bytes: modifier, reserved, 6 keycodes)
        // Report ID 2: Consumer Control (2 bytes: 16-bit Consumer Usage ID)
        private val HID_REPORT_DESCRIPTOR = byteArrayOf(
            // Keyboard
            0x05.toByte(), 0x01.toByte(), // Usage Page (Generic Desktop)
            0x09.toByte(), 0x06.toByte(), // Usage (Keyboard)
            0xA1.toByte(), 0x01.toByte(), // Collection (Application)
            0x85.toByte(), 0x01.toByte(), //   Report ID (1)
            0x05.toByte(), 0x07.toByte(), //   Usage Page (Key Codes)
            0x19.toByte(), 0xE0.toByte(), //   Usage Minimum (224)
            0x29.toByte(), 0xE7.toByte(), //   Usage Maximum (231)
            0x15.toByte(), 0x00.toByte(), //   Logical Minimum (0)
            0x25.toByte(), 0x01.toByte(), //   Logical Maximum (1)
            0x75.toByte(), 0x01.toByte(), //   Report Size (1)
            0x95.toByte(), 0x08.toByte(), //   Report Count (8)
            0x81.toByte(), 0x02.toByte(), //   Input (Data, Variable, Absolute)
            0x95.toByte(), 0x01.toByte(), //   Report Count (1)
            0x75.toByte(), 0x08.toByte(), //   Report Size (8)
            0x81.toByte(), 0x01.toByte(), //   Input (Constant)
            0x95.toByte(), 0x06.toByte(), //   Report Count (6)
            0x75.toByte(), 0x08.toByte(), //   Report Size (8)
            0x15.toByte(), 0x00.toByte(), //   Logical Minimum (0)
            0x25.toByte(), 0x65.toByte(), //   Logical Maximum (101)
            0x05.toByte(), 0x07.toByte(), //   Usage Page (Key Codes)
            0x19.toByte(), 0x00.toByte(), //   Usage Minimum (0)
            0x29.toByte(), 0x65.toByte(), //   Usage Maximum (101)
            0x81.toByte(), 0x00.toByte(), //   Input (Data, Array)
            0xC0.toByte(),                // End Collection

            // Consumer Control
            0x05.toByte(), 0x0C.toByte(), // Usage Page (Consumer Devices)
            0x09.toByte(), 0x01.toByte(), // Usage (Consumer Control)
            0xA1.toByte(), 0x01.toByte(), // Collection (Application)
            0x85.toByte(), 0x02.toByte(), //   Report ID (2)
            0x19.toByte(), 0x00.toByte(), //   Usage Minimum (0)
            0x2A.toByte(), 0xFF.toByte(), 0x03.toByte(), // Usage Maximum (0x03FF)
            0x15.toByte(), 0x00.toByte(), //   Logical Minimum (0)
            0x26.toByte(), 0xFF.toByte(), 0x03.toByte(), // Logical Maximum (0x03FF)
            0x75.toByte(), 0x10.toByte(), //   Report Size (16)
            0x95.toByte(), 0x01.toByte(), //   Report Count (1)
            0x81.toByte(), 0x00.toByte(), //   Input (Data, Array, Absolute)
            0xC0.toByte()                 // End Collection
        )
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioPool = Executors.newCachedThreadPool()

    // Active Bluetooth handles
    @Volatile
    private var hidDeviceProxy: BluetoothHidDevice? = null

    @Volatile
    private var hidAppRegistered = false

    @Volatile
    private var hidConnectedDevice: BluetoothDevice? = null

    @Volatile
    private var hidConnectLatch: CountDownLatch? = null

    @Volatile
    private var sppSocket: Socket? = null

    @Volatile
    private var btSppSocket: BluetoothSocket? = null

    @Volatile
    private var btSppAddress: String? = null

    @Volatile
    private var activeGatt: BluetoothGatt? = null

    @Volatile
    private var activeBleChar: BluetoothGattCharacteristic? = null

    @Volatile
    private var activeBtMode: String = "none" // 'hid' | 'spp' | 'ble_uart' | 'media_avrcp' | 'none'

    @Volatile
    private var activeBtName: String = ""

    @Volatile
    private var activeBtAddress: String = ""

    @Volatile
    private var scanReceiver: BroadcastReceiver? = null

    // =========================================================================
    // 1. WI-FI NETWORK STATUS & DISCOVERY
    // =========================================================================

    fun getWifiStatus(): Map<String, Any> {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        val isWifiEnabled = try { wm?.isWifiEnabled == true } catch (_: Throwable) { false }

        var isWifiConnected = false
        try {
            val active = cm?.activeNetwork
            val caps = cm?.getNetworkCapabilities(active)
            if (caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                isWifiConnected = true
            }
        } catch (_: Throwable) {}

        var ssid = ""
        try {
            @Suppress("DEPRECATION")
            val rawSsid = wm?.connectionInfo?.ssid ?: ""
            if (rawSsid.isNotBlank() && rawSsid != "<unknown ssid>") {
                ssid = rawSsid.removeSurrounding("\"")
            }
        } catch (_: Throwable) {}

        val localIp = findLocalSiteIpv4()
        if (localIp.isNotEmpty() && isWifiEnabled) {
            isWifiConnected = true
        }

        return hashMapOf(
            "enabled" to isWifiEnabled,
            "connected" to isWifiConnected,
            "ssid" to ssid,
            "localIp" to localIp
        )
    }

    fun openWifiSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_WIFI_SETTINGS).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            context.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun discoverWifiDevices(callback: (List<Map<String, Any>>) -> Unit) {
        ioPool.execute {
            val found = ConcurrentHashMap<String, MutableMap<String, Any>>()
            val localIp = findLocalSiteIpv4()
            val prefix = if (localIp.count { it == '.' } == 3) {
                localIp.substringBeforeLast('.')
            } else {
                ""
            }

            val latch = CountDownLatch(3)

            // Engine A: SSDP Multicast Discovery
            ioPool.execute {
                try {
                    discoverSsdp(found)
                } finally {
                    latch.countDown()
                }
            }

            // Engine B: Android NsdManager (mDNS) Discovery
            ioPool.execute {
                try {
                    discoverMdns(found)
                } finally {
                    latch.countDown()
                }
            }

            // Engine C: Fast Smart TV / Bridge Port Probe on local /24 subnet
            ioPool.execute {
                try {
                    if (prefix.isNotEmpty()) {
                        probeSubnetPorts(prefix, localIp, found)
                    }
                } finally {
                    latch.countDown()
                }
            }

            try {
                latch.await(3200, TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {}

            val sorted = found.values.sortedBy {
                (it["name"]?.toString() ?: "").lowercase()
            }.map { HashMap<String, Any>(it) }

            mainHandler.post { callback(sorted) }
        }
    }

    private fun discoverSsdp(found: ConcurrentHashMap<String, MutableMap<String, Any>>) {
        val wm = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        val lock = try {
            wm?.createMulticastLock("tooler_ssdp_lock")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Throwable) { null }

        var sock: DatagramSocket? = null
        try {
            sock = DatagramSocket().apply {
                soTimeout = 700
                reuseAddress = true
            }
            val group = InetAddress.getByName("239.255.255.250")
            val targets = listOf(
                "ssdp:all",
                "roku:ecp",
                "urn:samsung.com:device:RemoteControlReceiver:1",
                "urn:lge-com:service:webos-second-screen:1",
                "urn:schemas-upnp-org:device:MediaRenderer:1"
            )
            for (st in targets) {
                val msg = "M-SEARCH * HTTP/1.1\r\n" +
                    "HOST: 239.255.255.250:1900\r\n" +
                    "MAN: \"ssdp:discover\"\r\n" +
                    "MX: 2\r\n" +
                    "ST: $st\r\n\r\n"
                val bytes = msg.toByteArray(StandardCharsets.UTF_8)
                sock.send(DatagramPacket(bytes, bytes.size, group, 1900))
            }

            val deadline = System.currentTimeMillis() + 1800L
            val buf = ByteArray(2048)
            while (System.currentTimeMillis() < deadline) {
                try {
                    val pkt = DatagramPacket(buf, buf.size)
                    sock.receive(pkt)
                    val ip = pkt.address?.hostAddress ?: continue
                    val raw = String(pkt.data, 0, pkt.length, StandardCharsets.UTF_8)
                    val headers = parseHttpHeaders(raw)
                    val location = headers["location"] ?: ""
                    val server = headers["server"] ?: ""
                    val st = headers["st"] ?: ""

                    var friendlyName = ""
                    var manufacturer = ""
                    var model = ""
                    var port = 0
                    if (location.isNotEmpty()) {
                        try {
                            val url = URL(location)
                            if (url.port > 0) port = url.port
                            val xml = fetchLanHttpGet(url.host, if (url.port > 0) url.port else 80, url.file.ifEmpty { "/" })
                            friendlyName = extractXmlTag(xml, "friendlyName")
                            manufacturer = extractXmlTag(xml, "manufacturer")
                            model = extractXmlTag(xml, "modelName")
                        } catch (_: Throwable) {}
                    }

                    val combined = "$friendlyName $manufacturer $model $server $st".lowercase()
                    val protoType = when {
                        combined.contains("samsung") -> "samsung_ws"
                        combined.contains("webos") || combined.contains("lge") -> "lg_webos"
                        combined.contains("roku") -> "roku_ecp"
                        combined.contains("bravia") || combined.contains("sony") -> "sony_bravia"
                        combined.contains("tasmota") -> "tasmota_ir"
                        else -> "http_bridge"
                    }
                    val resolvedPort = when {
                        protoType == "samsung_ws" -> 8001
                        protoType == "lg_webos" -> 3000
                        protoType == "roku_ecp" -> 8060
                        port > 0 -> port
                        else -> 80
                    }

                    val displayName = friendlyName.ifBlank {
                        manufacturer.ifBlank {
                            when (protoType) {
                                "samsung_ws" -> "Samsung Smart TV"
                                "lg_webos" -> "LG webOS TV"
                                "roku_ecp" -> "Roku / Smart TV"
                                "sony_bravia" -> "Sony Bravia TV"
                                else -> "Smart Wi-Fi Device"
                            }
                        }
                    }

                    found.putIfAbsent(
                        ip,
                        mutableMapOf(
                            "id" to "wifi_${ip}_$resolvedPort",
                            "name" to displayName,
                            "ip" to ip,
                            "port" to resolvedPort,
                            "protocolType" to protoType,
                            "manufacturer" to manufacturer,
                            "model" to model,
                            "reachable" to true
                        )
                    )
                } catch (_: Throwable) {
                    // Timeout or socket read done
                }
            }
        } catch (_: Throwable) {
        } finally {
            try { sock?.close() } catch (_: Throwable) {}
            try { if (lock?.isHeld == true) lock.release() } catch (_: Throwable) {}
        }
    }

    @Suppress("DEPRECATION")
    private fun discoverMdns(found: ConcurrentHashMap<String, MutableMap<String, Any>>) {
        val nsd = try {
            context.getSystemService(Context.NSD_SERVICE) as? NsdManager
        } catch (_: Throwable) { null } ?: return

        val serviceTypes = listOf(
            "_androidtvremote2._tcp.",
            "_googlecast._tcp.",
            "_esphomelib._tcp.",
            "_samsungmsf._tcp.",
            "_http._tcp."
        )
        val listeners = mutableListOf<NsdManager.DiscoveryListener>()

        for (svcType in serviceTypes) {
            val listener = object : NsdManager.DiscoveryListener {
                override fun onDiscoveryStarted(regType: String?) {}
                override fun onServiceFound(service: NsdServiceInfo) {
                    try {
                        nsd.resolveService(service, object : NsdManager.ResolveListener {
                            override fun onResolveFailed(si: NsdServiceInfo?, err: Int) {}
                            override fun onServiceResolved(si: NsdServiceInfo) {
                                val ip = si.host?.hostAddress ?: return
                                if (ip.contains(':')) return // skip IPv6 link-local for LAN remote
                                val sName = (si.serviceName ?: "Smart Device").trim()
                                val lower = "$sName $svcType".lowercase()
                                val protoType = when {
                                    lower.contains("samsung") -> "samsung_ws"
                                    lower.contains("lg") || lower.contains("webos") -> "lg_webos"
                                    lower.contains("roku") -> "roku_ecp"
                                    lower.contains("bravia") || lower.contains("sony") -> "sony_bravia"
                                    lower.contains("esphome") -> "esphome"
                                    lower.contains("tasmota") -> "tasmota_ir"
                                    else -> "http_bridge"
                                }
                                val port = when {
                                    protoType == "samsung_ws" -> 8001
                                    protoType == "lg_webos" -> 3000
                                    protoType == "roku_ecp" -> 8060
                                    si.port > 0 -> si.port
                                    else -> 80
                                }
                                found.putIfAbsent(
                                    ip,
                                    mutableMapOf(
                                        "id" to "wifi_${ip}_$port",
                                        "name" to sName,
                                        "ip" to ip,
                                        "port" to port,
                                        "protocolType" to protoType,
                                        "manufacturer" to "",
                                        "model" to svcType.removeSuffix("."),
                                        "reachable" to true
                                    )
                                )
                            }
                        })
                    } catch (_: Throwable) {}
                }
                override fun onServiceLost(service: NsdServiceInfo?) {}
                override fun onDiscoveryStopped(serviceType: String?) {}
                override fun onStartDiscoveryFailed(serviceType: String?, errorCode: Int) {}
                override fun onStopDiscoveryFailed(serviceType: String?, errorCode: Int) {}
            }
            try {
                nsd.discoverServices(svcType, NsdManager.PROTOCOL_DNS_SD, listener)
                listeners.add(listener)
            } catch (_: Throwable) {}
        }

        try {
            Thread.sleep(1700)
        } catch (_: InterruptedException) {}

        for (l in listeners) {
            try {
                nsd.stopServiceDiscovery(l)
            } catch (_: Throwable) {}
        }
    }

    private fun probeSubnetPorts(
        prefix: String,
        selfIp: String,
        found: ConcurrentHashMap<String, MutableMap<String, Any>>
    ) {
        val probeExec = Executors.newFixedThreadPool(24)
        val candidatePorts = listOf(
            8001 to "samsung_ws",
            3000 to "lg_webos",
            8060 to "roku_ecp",
            8123 to "http_bridge"
        )
        val latch = CountDownLatch(254)
        for (host in 1..254) {
            val ip = "$prefix.$host"
            if (ip == selfIp) {
                latch.countDown()
                continue
            }
            probeExec.execute {
                try {
                    if (found.containsKey(ip)) return@execute
                    for ((port, proto) in candidatePorts) {
                        if (isTcpReachable(ip, port, 120)) {
                            val title = when (proto) {
                                "samsung_ws" -> "Samsung TV ($ip)"
                                "lg_webos" -> "LG webOS TV ($ip)"
                                "roku_ecp" -> "Roku / Smart TV ($ip)"
                                else -> "Home Assistant / Bridge ($ip)"
                            }
                            found.putIfAbsent(
                                ip,
                                mutableMapOf(
                                    "id" to "wifi_${ip}_$port",
                                    "name" to title,
                                    "ip" to ip,
                                    "port" to port,
                                    "protocolType" to proto,
                                    "manufacturer" to "",
                                    "model" to "Port $port",
                                    "reachable" to true
                                )
                            )
                            break
                        }
                    }
                } finally {
                    latch.countDown()
                }
            }
        }
        try {
            latch.await(2200, TimeUnit.MILLISECONDS)
        } catch (_: InterruptedException) {}
        probeExec.shutdownNow()
    }

    // =========================================================================
    // 2. WI-FI COMMAND EXECUTION (SAMSUNG / LG / ROKU / BRAVIA / BRIDGE)
    // =========================================================================

    fun sendWifiCommand(args: Map<String, Any?>, callback: (Map<String, Any>) -> Unit) {
        ioPool.execute {
            val ip = (args["ip"]?.toString() ?: "").trim()
            val port = (args["port"] as? Number)?.toInt() ?: 8001
            val protocolType = (args["protocolType"]?.toString() ?: "http_bridge").lowercase()
            val role = (args["role"]?.toString() ?: "custom").lowercase()
            val buttonLabel = args["buttonLabel"]?.toString() ?: "Key"
            val authToken = args["token"]?.toString() ?: ""
            val customPath = args["customPath"]?.toString() ?: ""
            val irProtocol = args["irProtocol"]?.toString() ?: "NEC"
            val hexCode = args["hexCode"]?.toString() ?: ""

            if (ip.isEmpty()) {
                mainHandler.post {
                    callback(hashMapOf("ok" to false, "error" to "No Wi-Fi device IP selected"))
                }
                return@execute
            }

            val res: Map<String, Any> = try {
                when (protocolType) {
                    "samsung_ws" -> sendSamsungWsKey(ip, port, role, buttonLabel, authToken)
                    "lg_webos" -> sendLgWebOsKey(ip, port, role, buttonLabel, authToken)
                    "roku_ecp" -> sendRokuEcpKey(ip, port, role, buttonLabel)
                    "sony_bravia" -> sendSonyBraviaKey(ip, port, role, buttonLabel, authToken)
                    "tasmota_ir" -> sendTasmotaIr(ip, port, irProtocol, hexCode, buttonLabel)
                    else -> sendLanHttpBridge(ip, port, customPath, args, buttonLabel)
                }
            } catch (t: Throwable) {
                hashMapOf(
                    "ok" to false,
                    "buttonLabel" to buttonLabel,
                    "error" to (t.message ?: "Wi-Fi command failed")
                )
            }
            mainHandler.post { callback(res) }
        }
    }

    private fun sendSamsungWsKey(
        ip: String,
        port: Int,
        role: String,
        buttonLabel: String,
        token: String
    ): Map<String, Any> {
        val keyCode = mapRoleToSamsungKey(role, buttonLabel)
        val appNameB64 = Base64.encodeToString("ToolerRemote".toByteArray(StandardCharsets.UTF_8), Base64.NO_WRAP)
        val tokenQuery = if (token.isNotBlank()) "&token=${URLEncoder.encode(token, "UTF-8")}" else ""
        val path = "/api/v2/channels/samsung.remote.control?name=$appNameB64$tokenQuery"

        val useTls = port == 8002
        val ws = openRawWebSocket(ip, port, path, useTls)
            ?: return hashMapOf("ok" to false, "error" to "Cannot connect to Samsung TV at $ip:$port")

        try {
            val initFrame = readWebSocketTextFrame(ws.input, 1400)
            var issuedToken = token
            if (!initFrame.isNullOrEmpty()) {
                try {
                    val json = JSONObject(initFrame)
                    val data = json.optJSONObject("data")
                    val tk = data?.optString("token", "") ?: ""
                    if (tk.isNotEmpty()) issuedToken = tk
                } catch (_: Throwable) {}
            }

            val payload = JSONObject().apply {
                put("method", "ms.remote.control")
                put(
                    "params",
                    JSONObject().apply {
                        put("Cmd", "Click")
                        put("DataOfCmd", keyCode)
                        put("Option", "false")
                        put("TypeOfRemote", "SendRemoteKey")
                    }
                )
            }.toString()
            writeWebSocketTextFrame(ws.output, payload)
            ws.output.flush()
            return hashMapOf(
                "ok" to true,
                "transport" to "wifi",
                "protocolType" to "samsung_ws",
                "buttonLabel" to buttonLabel,
                "token" to issuedToken,
                "detail" to "$keyCode -> $ip"
            )
        } finally {
            try { ws.socket.close() } catch (_: Throwable) {}
        }
    }

    private fun sendLgWebOsKey(
        ip: String,
        port: Int,
        role: String,
        buttonLabel: String,
        clientKey: String
    ): Map<String, Any> {
        val useTls = port == 3001
        val ws = openRawWebSocket(ip, port, "/", useTls)
            ?: return hashMapOf("ok" to false, "error" to "Cannot connect to LG webOS TV at $ip:$port")

        try {
            val reg = JSONObject().apply {
                put("type", "register")
                put("id", "reg_1")
                put(
                    "payload",
                    JSONObject().apply {
                        put("forcePairing", false)
                        put("pairingType", "PROMPT")
                        if (clientKey.isNotBlank()) put("client-key", clientKey)
                        put(
                            "manifest",
                            JSONObject().apply {
                                put("manifestVersion", 1)
                                put("appVersion", "1.0")
                                put(
                                    "permissions",
                                    org.json.JSONArray(
                                        listOf(
                                            "CONTROL_AUDIO",
                                            "CONTROL_POWER",
                                            "CONTROL_TV_SCREEN",
                                            "CONTROL_INPUT_MEDIA_PLAYBACK",
                                            "CONTROL_INPUT_TV",
                                            "CONTROL_MOUSE_AND_KEYBOARD"
                                        )
                                    )
                                )
                            }
                        )
                    }
                )
            }.toString()
            writeWebSocketTextFrame(ws.output, reg)
            ws.output.flush()

            var nextClientKey = clientKey
            val resp = readWebSocketTextFrame(ws.input, 1500)
            if (!resp.isNullOrEmpty()) {
                try {
                    val obj = JSONObject(resp)
                    val ck = obj.optJSONObject("payload")?.optString("client-key", "") ?: ""
                    if (ck.isNotEmpty()) nextClientKey = ck
                } catch (_: Throwable) {}
            }

            val ssapUri = mapRoleToLgSsapUri(role)
            if (ssapUri != null) {
                val cmdObj = JSONObject().apply {
                    put("type", "request")
                    put("id", "cmd_1")
                    put("uri", ssapUri.first)
                    if (ssapUri.second != null) put("payload", ssapUri.second)
                }.toString()
                writeWebSocketTextFrame(ws.output, cmdObj)
                ws.output.flush()
            } else {
                // Request pointer input socket for D-Pad navigation
                val ptrReq = JSONObject().apply {
                    put("type", "request")
                    put("id", "ptr_1")
                    put("uri", "ssap://com.webos.service.networkinput/getPointerInputSocket")
                }.toString()
                writeWebSocketTextFrame(ws.output, ptrReq)
                ws.output.flush()
                val ptrResp = readWebSocketTextFrame(ws.input, 1000)
                val sockPath = try {
                    val pathStr = JSONObject(ptrResp ?: "{}").optJSONObject("payload")?.optString("socketPath", "") ?: ""
                    if (pathStr.isNotEmpty()) URL(pathStr.replace("ws://", "http://").replace("wss://", "https://")) else null
                } catch (_: Throwable) { null }
                if (sockPath != null) {
                    val pWs = openRawWebSocket(sockPath.host, if (sockPath.port > 0) sockPath.port else port, sockPath.file, useTls)
                    if (pWs != null) {
                        try {
                            val btnName = mapRoleToLgButton(role, buttonLabel)
                            writeWebSocketTextFrame(pWs.output, "type:button\nname:$btnName\n\n")
                            pWs.output.flush()
                        } finally {
                            try { pWs.socket.close() } catch (_: Throwable) {}
                        }
                    }
                }
            }

            return hashMapOf(
                "ok" to true,
                "transport" to "wifi",
                "protocolType" to "lg_webos",
                "buttonLabel" to buttonLabel,
                "token" to nextClientKey,
                "detail" to "LG SSAP -> $ip"
            )
        } finally {
            try { ws.socket.close() } catch (_: Throwable) {}
        }
    }

    private fun buildWifiHttpResult(
        ok: Boolean,
        protocolType: String,
        buttonLabel: String,
        detail: String,
        errorDetail: String
    ): Map<String, Any> {
        return hashMapOf(
            "ok" to ok,
            "transport" to "wifi",
            "protocolType" to protocolType,
            "buttonLabel" to buttonLabel,
            "detail" to detail,
            if (!ok) ("error" to errorDetail) else ("status" to "OK")
        )
    }

    private fun sendRokuEcpKey(ip: String, port: Int, role: String, buttonLabel: String): Map<String, Any> {
        val key = mapRoleToRokuKey(role, buttonLabel)
        val ok = sendRawLanHttp(ip, port, "POST", "/keypress/${URLEncoder.encode(key, "UTF-8")}", null, emptyMap())
        return buildWifiHttpResult(
            ok = ok.first,
            protocolType = "roku_ecp",
            buttonLabel = buttonLabel,
            detail = "ECP $key (${ok.second})",
            errorDetail = "Roku ECP HTTP ${ok.second}"
        )
    }

    private fun sendSonyBraviaKey(
        ip: String,
        port: Int,
        role: String,
        buttonLabel: String,
        psk: String
    ): Map<String, Any> {
        val ircc = mapRoleToSonyIrcc(role)
        val soap = """<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:X_SendIRCC xmlns:u="urn:schemas-sony-com:service:IRCC:1"><IRCCCode>$ircc</IRCCCode></u:X_SendIRCC></s:Body></s:Envelope>"""
        val headers = mutableMapOf(
            "Content-Type" to "text/xml; charset=utf-8",
            "SOAPACTION" to "\"urn:schemas-sony-com:service:IRCC:1#X_SendIRCC\""
        )
        if (psk.isNotBlank()) headers["X-Auth-PSK"] = psk
        val res = sendRawLanHttp(ip, port, "POST", "/sony/ircc", soap, headers)
        return buildWifiHttpResult(
            ok = res.first,
            protocolType = "sony_bravia",
            buttonLabel = buttonLabel,
            detail = "Bravia IRCC (${res.second})",
            errorDetail = "Bravia HTTP ${res.second}"
        )
    }

    private fun sendTasmotaIr(
        ip: String,
        port: Int,
        irProtocol: String,
        hexCode: String,
        buttonLabel: String
    ): Map<String, Any> {
        val payload = JSONObject().apply {
            put("Protocol", irProtocol.uppercase())
            put("Bits", 32)
            put("Data", hexCode.ifBlank { "0x20DF10EF" })
        }.toString()
        val cmnd = URLEncoder.encode("IRsend $payload", "UTF-8")
        val res = sendRawLanHttp(ip, port, "GET", "/cm?cmnd=$cmnd", null, emptyMap())
        return buildWifiHttpResult(
            ok = res.first,
            protocolType = "tasmota_ir",
            buttonLabel = buttonLabel,
            detail = "Tasmota IRsend (${res.second})",
            errorDetail = "Tasmota HTTP ${res.second}"
        )
    }

    private fun sendLanHttpBridge(
        ip: String,
        port: Int,
        customPath: String,
        args: Map<String, Any?>,
        buttonLabel: String
    ): Map<String, Any> {
        val path = customPath.trim().ifEmpty { "/api/ir" }.let { if (it.startsWith("/")) it else "/$it" }
        val json = JSONObject().apply {
            put("brand", args["brand"]?.toString() ?: "")
            put("category", args["category"]?.toString() ?: "")
            put("button", buttonLabel)
            put("role", args["role"]?.toString() ?: "")
            put("protocol", args["irProtocol"]?.toString() ?: "NEC")
            put("hexCode", args["hexCode"]?.toString() ?: "")
        }.toString()
        val res = sendRawLanHttp(ip, port, "POST", path, json, mapOf("Content-Type" to "application/json"))
        return buildWifiHttpResult(
            ok = res.first,
            protocolType = "http_bridge",
            buttonLabel = buttonLabel,
            detail = "LAN Bridge HTTP ${res.second}",
            errorDetail = "Bridge HTTP ${res.second}"
        )
    }

    // =========================================================================
    // 3. BLUETOOTH STATUS, SCANNING, HID / SPP / BLE / AVRCP REMOTE CONTROL
    // =========================================================================

    fun hasBtConnectPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    fun hasBtScanPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    @SuppressLint("MissingPermission")
    fun getBluetoothStatus(): Map<String, Any> {
        val btMgr = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter = btMgr?.adapter
        val supported = adapter != null
        val enabled = try { adapter?.isEnabled == true } catch (_: Throwable) { false }
        val hasConnPerm = hasBtConnectPermission()
        val hasScanPerm = hasBtScanPermission()
        val hidSupported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P

        val bondedList = mutableListOf<Map<String, Any>>()
        if (adapter != null && enabled && hasConnPerm) {
            try {
                for (dev in adapter.bondedDevices.orEmpty()) {
                    bondedList.add(mapBtDevice(dev, isPaired = true))
                }
            } catch (_: Throwable) {}
        }

        val hidDev = hidConnectedDevice
        if (hidDev != null) {
            activeBtMode = "hid"
            activeBtAddress = hidDev.address ?: ""
            activeBtName = try {
                if (hasConnPerm) hidDev.name ?: activeBtAddress else activeBtAddress
            } catch (_: Throwable) { activeBtAddress }
        }

        return hashMapOf(
            "supported" to supported,
            "enabled" to enabled,
            "hasConnectPermission" to hasConnPerm,
            "hasScanPermission" to hasScanPerm,
            "hidProfileSupported" to hidSupported,
            "activeMode" to activeBtMode,
            "connectedAddress" to activeBtAddress,
            "connectedName" to activeBtName,
            "bondedDevices" to bondedList
        )
    }

    fun openBluetoothSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            context.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    @SuppressLint("MissingPermission")
    fun scanBluetoothDevices(callback: (List<Map<String, Any>>) -> Unit) {
        val btMgr = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter = btMgr?.adapter
        if (adapter == null || !adapter.isEnabled || !hasBtConnectPermission()) {
            mainHandler.post { callback(emptyList()) }
            return
        }

        val discovered = ConcurrentHashMap<String, MutableMap<String, Any>>()
        try {
            for (dev in adapter.bondedDevices.orEmpty()) {
                val addr = dev.address ?: continue
                discovered[addr] = mapBtDevice(dev, isPaired = true).toMutableMap()
            }
        } catch (_: Throwable) {}

        if (!hasBtScanPermission()) {
            mainHandler.post { callback(discovered.values.map { HashMap(it) }) }
            return
        }

        ioPool.execute {
            val bleScanner = try { adapter.bluetoothLeScanner } catch (_: Throwable) { null }
            val bleCb = object : ScanCallback() {
                override fun onScanResult(callbackType: Int, result: ScanResult) {
                    val dev = result.device ?: return
                    val addr = dev.address ?: return
                    val name = try { dev.name ?: result.scanRecord?.deviceName ?: "" } catch (_: Throwable) { "" }
                    if (name.isBlank() && !discovered.containsKey(addr)) return
                    discovered.putIfAbsent(addr, mapBtDevice(dev, isPaired = dev.bondState == BluetoothDevice.BOND_BONDED, overrideName = name).toMutableMap())
                }
            }

            val receiver = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context?, intent: Intent?) {
                    if (intent?.action != BluetoothDevice.ACTION_FOUND) return
                    val dev: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                    }
                    if (dev != null) {
                        val addr = dev.address ?: return
                        discovered.putIfAbsent(addr, mapBtDevice(dev, isPaired = dev.bondState == BluetoothDevice.BOND_BONDED).toMutableMap())
                    }
                }
            }
            scanReceiver = receiver

            try {
                ContextCompat.registerReceiver(
                    context,
                    receiver,
                    IntentFilter(BluetoothDevice.ACTION_FOUND),
                    ContextCompat.RECEIVER_EXPORTED
                )
                adapter.startDiscovery()
            } catch (_: Throwable) {}

            try {
                bleScanner?.startScan(bleCb)
            } catch (_: Throwable) {}

            try {
                Thread.sleep(3200)
            } catch (_: InterruptedException) {}

            try { bleScanner?.stopScan(bleCb) } catch (_: Throwable) {}
            try { adapter.cancelDiscovery() } catch (_: Throwable) {}
            try {
                context.unregisterReceiver(receiver)
                scanReceiver = null
            } catch (_: Throwable) {}

            val out = discovered.values.sortedWith(
                compareByDescending<MutableMap<String, Any>> { it["isPaired"] == true }
                    .thenBy { (it["name"]?.toString() ?: "").lowercase() }
            ).map { HashMap(it) }

            mainHandler.post { callback(out) }
        }
    }

    @SuppressLint("MissingPermission")
    fun connectBluetoothDevice(
        address: String,
        preferredMode: String,
        callback: (Map<String, Any>) -> Unit
    ) {
        val btMgr = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter = btMgr?.adapter
        if (adapter == null || !adapter.isEnabled || !hasBtConnectPermission()) {
            mainHandler.post {
                callback(hashMapOf("ok" to false, "error" to "Bluetooth disabled or permission denied"))
            }
            return
        }

        ioPool.execute {
            val device = try {
                adapter.bondedDevices?.firstOrNull { it.address.equals(address, ignoreCase = true) }
                    ?: adapter.getRemoteDevice(address)
            } catch (_: Throwable) { null }

            if (device == null) {
                mainHandler.post { callback(hashMapOf("ok" to false, "error" to "Device not found")) }
                return@execute
            }

            val devName = try { device.name ?: address } catch (_: Throwable) { address }
            val mode = preferredMode.lowercase()

            // Pair first if unbonded and HID requested
            if (device.bondState != BluetoothDevice.BOND_BONDED && mode == "hid") {
                try {
                    device.createBond()
                } catch (_: Throwable) {}
            }

            // 1. Audio / Soundbar AVRCP direct mode
            if (mode == "media_avrcp") {
                activeBtMode = "media_avrcp"
                activeBtAddress = address
                activeBtName = devName
                mainHandler.post {
                    callback(
                        hashMapOf(
                            "ok" to true,
                            "activeMode" to "media_avrcp",
                            "connectedAddress" to address,
                            "connectedName" to devName
                        )
                    )
                }
                return@execute
            }

            // 2. RFCOMM SPP Bridge (ESP32 / HC-05 IR Blaster)
            if (mode == "spp") {
                try {
                    btSppSocket?.close()
                } catch (_: Throwable) {}
                try {
                    if (hasBtScanPermission()) adapter.cancelDiscovery()
                    val sock = device.createRfcommSocketToServiceRecord(SPP_UUID)
                    sock.connect()
                    btSppSocket = sock
                    btSppAddress = address
                    activeBtMode = "spp"
                    activeBtAddress = address
                    activeBtName = devName
                    mainHandler.post {
                        callback(
                            hashMapOf(
                                "ok" to true,
                                "activeMode" to "spp",
                                "connectedAddress" to address,
                                "connectedName" to devName
                            )
                        )
                    }
                    return@execute
                } catch (t: Throwable) {
                    mainHandler.post {
                        callback(hashMapOf("ok" to false, "error" to (t.message ?: "Bluetooth SPP connection failed")))
                    }
                    return@execute
                }
            }

            // 3. BLE UART GATT Bridge
            if (mode == "ble_uart") {
                val res = connectBleUart(device, devName)
                mainHandler.post { callback(res) }
                return@execute
            }

            // 4. Bluetooth HID Remote (Android 9+ / API 28+)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val ok = connectBluetoothHid(adapter, device)
                if (ok) {
                    activeBtMode = "hid"
                    activeBtAddress = address
                    activeBtName = devName
                    mainHandler.post {
                        callback(
                            hashMapOf(
                                "ok" to true,
                                "activeMode" to "hid",
                                "connectedAddress" to address,
                                "connectedName" to devName
                            )
                        )
                    }
                    return@execute
                }
            }

            // Fallback to Media/AVRCP if audio device
            val major = try { device.bluetoothClass?.majorDeviceClass } catch (_: Throwable) { 0 }
            if (major == BluetoothClass.Device.Major.AUDIO_VIDEO) {
                activeBtMode = "media_avrcp"
                activeBtAddress = address
                activeBtName = devName
                mainHandler.post {
                    callback(
                        hashMapOf(
                            "ok" to true,
                            "activeMode" to "media_avrcp",
                            "connectedAddress" to address,
                            "connectedName" to devName
                        )
                    )
                }
                return@execute
            }

            mainHandler.post {
                callback(
                    hashMapOf(
                        "ok" to false,
                        "error" to "Device declined Bluetooth HID host; pair device in Android Bluetooth Settings first."
                    )
                )
            }
        }
    }

    @SuppressLint("MissingPermission")
    fun disconnectBluetoothDevice(): Map<String, Any> {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val dev = hidConnectedDevice
                if (dev != null) hidDeviceProxy?.disconnect(dev)
            }
        } catch (_: Throwable) {}
        try { btSppSocket?.close() } catch (_: Throwable) {}
        try { activeGatt?.close() } catch (_: Throwable) {}
        hidConnectedDevice = null
        btSppSocket = null
        btSppAddress = null
        activeGatt = null
        activeBleChar = null
        activeBtMode = "none"
        activeBtAddress = ""
        activeBtName = ""
        return getBluetoothStatus()
    }

    @SuppressLint("MissingPermission")
    fun sendBluetoothCommand(args: Map<String, Any?>, callback: (Map<String, Any>) -> Unit) {
        ioPool.execute {
            val role = (args["role"]?.toString() ?: "custom").lowercase()
            val buttonLabel = args["buttonLabel"]?.toString() ?: "Key"
            val mode = (args["mode"]?.toString() ?: activeBtMode).lowercase()

            // 1. HID Remote Report (Consumer Control or Keyboard)
            if (mode == "hid" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val proxy = hidDeviceProxy
                val dev = hidConnectedDevice
                if (proxy != null && dev != null) {
                    val sent = sendHidRoleReport(proxy, dev, role, buttonLabel)
                    if (sent) {
                        mainHandler.post {
                            callback(
                                hashMapOf(
                                    "ok" to true,
                                    "transport" to "bluetooth",
                                    "mode" to "hid",
                                    "buttonLabel" to buttonLabel,
                                    "detail" to "BT HID -> $activeBtName"
                                )
                            )
                        }
                        return@execute
                    }
                }
            }

            // 2. Bluetooth SPP RFCOMM IR Bridge
            if (mode == "spp" || btSppSocket?.isConnected == true) {
                val sock = btSppSocket
                if (sock != null && sock.isConnected) {
                    try {
                        val line = JSONObject().apply {
                            put("button", buttonLabel)
                            put("role", role)
                            put("protocol", args["irProtocol"]?.toString() ?: "NEC")
                            put("hexCode", args["hexCode"]?.toString() ?: "")
                            put("carrierHz", (args["carrierHz"] as? Number)?.toInt() ?: 38000)
                        }.toString() + "\n"
                        sock.outputStream.write(line.toByteArray(StandardCharsets.UTF_8))
                        sock.outputStream.flush()
                        mainHandler.post {
                            callback(
                                hashMapOf(
                                    "ok" to true,
                                    "transport" to "bluetooth",
                                    "mode" to "spp",
                                    "buttonLabel" to buttonLabel,
                                    "detail" to "BT SPP -> $activeBtName"
                                )
                            )
                        }
                        return@execute
                    } catch (_: Throwable) {}
                }
            }

            // 3. BLE UART Bridge
            if (mode == "ble_uart" && activeGatt != null && activeBleChar != null) {
                try {
                    val line = "${args["irProtocol"] ?: "NEC"}:${args["hexCode"] ?: buttonLabel}\n"
                    val ch = activeBleChar!!
                    val gatt = activeGatt!!
                    val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        gatt.writeCharacteristic(ch, line.toByteArray(StandardCharsets.UTF_8), BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT) == 0
                    } else {
                        @Suppress("DEPRECATION")
                        ch.value = line.toByteArray(StandardCharsets.UTF_8)
                        @Suppress("DEPRECATION")
                        gatt.writeCharacteristic(ch)
                    }
                    if (ok) {
                        mainHandler.post {
                            callback(
                                hashMapOf(
                                    "ok" to true,
                                    "transport" to "bluetooth",
                                    "mode" to "ble_uart",
                                    "buttonLabel" to buttonLabel,
                                    "detail" to "BLE UART -> $activeBtName"
                                )
                            )
                        }
                        return@execute
                    }
                } catch (_: Throwable) {}
            }

            // 4. Media / AVRCP + Volume control over Bluetooth Audio
            val mediaOk = dispatchBluetoothMediaCommand(role)
            if (mediaOk) {
                mainHandler.post {
                    callback(
                        hashMapOf(
                            "ok" to true,
                            "transport" to "bluetooth",
                            "mode" to "media_avrcp",
                            "buttonLabel" to buttonLabel,
                            "detail" to "BT Audio/AVRCP -> ${activeBtName.ifBlank { "Paired Audio" }}"
                        )
                    )
                }
                return@execute
            }

            mainHandler.post {
                callback(
                    hashMapOf(
                        "ok" to false,
                        "buttonLabel" to buttonLabel,
                        "error" to "Connect a Bluetooth TV, HID, or Audio device first"
                    )
                )
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectBluetoothHid(adapter: BluetoothAdapter, target: BluetoothDevice): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false

        val readyLatch = CountDownLatch(1)
        if (hidDeviceProxy == null) {
            adapter.getProfileProxy(
                context,
                object : BluetoothProfile.ServiceListener {
                    override fun onServiceConnected(profile: Int, proxy: BluetoothProfile?) {
                        if (profile == BluetoothProfile.HID_DEVICE && proxy is BluetoothHidDevice) {
                            hidDeviceProxy = proxy
                            registerHidApp(proxy)
                        }
                        readyLatch.countDown()
                    }

                    override fun onServiceDisconnected(profile: Int) {
                        if (profile == BluetoothProfile.HID_DEVICE) {
                            hidDeviceProxy = null
                            hidAppRegistered = false
                            hidConnectedDevice = null
                        }
                    }
                },
                BluetoothProfile.HID_DEVICE
            )
            try { readyLatch.await(1800, TimeUnit.MILLISECONDS) } catch (_: InterruptedException) {}
        }

        val proxy = hidDeviceProxy ?: return false
        if (!hidAppRegistered) {
            registerHidApp(proxy)
            try { Thread.sleep(250) } catch (_: InterruptedException) {}
        }

        val connLatch = CountDownLatch(1)
        hidConnectLatch = connLatch
        val initiated = try { proxy.connect(target) } catch (_: Throwable) { false }
        if (!initiated && hidConnectedDevice?.address != target.address) {
            hidConnectLatch = null
            return false
        }
        try { connLatch.await(3500, TimeUnit.MILLISECONDS) } catch (_: InterruptedException) {}
        hidConnectLatch = null
        return hidConnectedDevice?.address.equals(target.address, ignoreCase = true)
    }

    @SuppressLint("MissingPermission")
    private fun registerHidApp(proxy: BluetoothHidDevice) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        val sdp = BluetoothHidDeviceAppSdpSettings(
            "Tooler Remote",
            "Universal HID Remote",
            "Tooler",
            BluetoothHidDevice.SUBCLASS1_COMBO,
            HID_REPORT_DESCRIPTOR
        )
        try {
            proxy.registerApp(
                sdp,
                null,
                null,
                ioPool,
                object : BluetoothHidDevice.Callback() {
                    override fun onAppStatusChanged(pluggedDevice: BluetoothDevice?, registered: Boolean) {
                        hidAppRegistered = registered
                        if (registered && pluggedDevice != null) {
                            hidConnectedDevice = pluggedDevice
                            hidConnectLatch?.countDown()
                        }
                    }

                    override fun onConnectionStateChanged(device: BluetoothDevice?, state: Int) {
                        if (state == BluetoothProfile.STATE_CONNECTED && device != null) {
                            hidConnectedDevice = device
                            activeBtMode = "hid"
                            activeBtAddress = device.address ?: ""
                            activeBtName = try { device.name ?: activeBtAddress } catch (_: Throwable) { activeBtAddress }
                            hidConnectLatch?.countDown()
                        } else if (state == BluetoothProfile.STATE_DISCONNECTED && device?.address == hidConnectedDevice?.address) {
                            hidConnectedDevice = null
                            if (activeBtMode == "hid") activeBtMode = "none"
                        }
                    }
                }
            )
        } catch (_: Throwable) {}
    }

    @SuppressLint("MissingPermission")
    private fun sendHidRoleReport(
        proxy: BluetoothHidDevice,
        dev: BluetoothDevice,
        role: String,
        label: String
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false

        // Consumer Usage IDs (Report ID 2)
        val consumerUsage: Int? = when (role) {
            "power" -> 0x0030
            "home" -> 0x0223
            "back" -> 0x0224
            "menu" -> 0x0040
            "mute" -> 0x00E2
            "vol_up" -> 0x00E9
            "vol_down" -> 0x00EA
            "ch_up" -> 0x009C
            "ch_down" -> 0x009D
            "play", "pause" -> 0x00CD
            "next" -> 0x00B5
            "prev" -> 0x00B6
            else -> null
        }

        if (consumerUsage != null) {
            val down = byteArrayOf((consumerUsage and 0xFF).toByte(), ((consumerUsage shr 8) and 0xFF).toByte())
            val up = byteArrayOf(0x00, 0x00)
            val ok1 = try { proxy.sendReport(dev, 2, down) } catch (_: Throwable) { false }
            try { Thread.sleep(28) } catch (_: InterruptedException) {}
            val ok2 = try { proxy.sendReport(dev, 2, up) } catch (_: Throwable) { false }
            return ok1 || ok2
        }

        // Keyboard HID Key Codes (Report ID 1)
        val kbCode: Byte? = when (role) {
            "up" -> 0x52.toByte()
            "down" -> 0x51.toByte()
            "left" -> 0x50.toByte()
            "right" -> 0x4F.toByte()
            "ok" -> 0x28.toByte() // Enter
            "exit" -> 0x29.toByte() // Escape
            "num_1" -> 0x1E.toByte()
            "num_2" -> 0x1F.toByte()
            "num_3" -> 0x20.toByte()
            "num_4" -> 0x21.toByte()
            "num_5" -> 0x22.toByte()
            "num_6" -> 0x23.toByte()
            "num_7" -> 0x24.toByte()
            "num_8" -> 0x25.toByte()
            "num_9" -> 0x26.toByte()
            "num_0" -> 0x27.toByte()
            else -> if (label.equals("OK", ignoreCase = true)) 0x28.toByte() else null
        }
        if (kbCode != null) {
            val down = byteArrayOf(0, 0, kbCode, 0, 0, 0, 0, 0)
            val up = ByteArray(8)
            val ok1 = try { proxy.sendReport(dev, 1, down) } catch (_: Throwable) { false }
            try { Thread.sleep(28) } catch (_: InterruptedException) {}
            val ok2 = try { proxy.sendReport(dev, 1, up) } catch (_: Throwable) { false }
            return ok1 || ok2
        }
        return false
    }

    @SuppressLint("MissingPermission")
    private fun connectBleUart(device: BluetoothDevice, devName: String): Map<String, Any> {
        val latch = CountDownLatch(1)
        var connected = false
        try { activeGatt?.close() } catch (_: Throwable) {}
        activeBleChar = null

        val gatt = device.connectGatt(
            context,
            false,
            object : BluetoothGattCallback() {
                override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
                    if (newState == BluetoothProfile.STATE_CONNECTED) {
                        g.discoverServices()
                    } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                        latch.countDown()
                    }
                }

                override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
                    val nus = g.getService(NUS_SERVICE_UUID)?.getCharacteristic(NUS_RX_CHAR_UUID)
                    val hm10 = g.getService(HM10_SERVICE_UUID)?.getCharacteristic(HM10_CHAR_UUID)
                    activeBleChar = nus ?: hm10
                    connected = activeBleChar != null
                    latch.countDown()
                }
            }
        )
        activeGatt = gatt
        try { latch.await(4500, TimeUnit.MILLISECONDS) } catch (_: InterruptedException) {}

        return if (connected) {
            activeBtMode = "ble_uart"
            activeBtAddress = device.address ?: ""
            activeBtName = devName
            hashMapOf(
                "ok" to true,
                "activeMode" to "ble_uart",
                "connectedAddress" to activeBtAddress,
                "connectedName" to devName
            )
        } else {
            try { gatt?.close() } catch (_: Throwable) {}
            activeGatt = null
            hashMapOf("ok" to false, "error" to "BLE UART service not found on $devName")
        }
    }

    private fun dispatchBluetoothMediaCommand(role: String): Boolean {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
        return try {
            when (role) {
                "vol_up" -> {
                    am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_RAISE, AudioManager.FLAG_SHOW_UI)
                    true
                }
                "vol_down" -> {
                    am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_LOWER, AudioManager.FLAG_SHOW_UI)
                    true
                }
                "mute" -> {
                    am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_TOGGLE_MUTE, AudioManager.FLAG_SHOW_UI)
                    true
                }
                "play", "pause" -> {
                    val code = if (role == "pause") KeyEvent.KEYCODE_MEDIA_PAUSE else KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
                    am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
                    am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
                    true
                }
                "next" -> {
                    am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_MEDIA_NEXT))
                    am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_MEDIA_NEXT))
                    true
                }
                "prev" -> {
                    am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_MEDIA_PREVIOUS))
                    am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_MEDIA_PREVIOUS))
                    true
                }
                else -> false
            }
        } catch (_: Throwable) {
            false
        }
    }

    @SuppressLint("MissingPermission")
    private fun mapBtDevice(
        dev: BluetoothDevice,
        isPaired: Boolean,
        overrideName: String = ""
    ): Map<String, Any> {
        val name = try {
            val n = dev.name ?: ""
            n.ifBlank { overrideName }.ifBlank { dev.address ?: "Bluetooth Device" }
        } catch (_: Throwable) {
            overrideName.ifBlank { dev.address ?: "Bluetooth Device" }
        }
        val major = try { dev.bluetoothClass?.majorDeviceClass ?: 0 } catch (_: Throwable) { 0 }
        val category = when (major) {
            BluetoothClass.Device.Major.AUDIO_VIDEO -> "Audio / TV"
            BluetoothClass.Device.Major.COMPUTER -> "PC / Display"
            BluetoothClass.Device.Major.PERIPHERAL -> "Remote / HID"
            BluetoothClass.Device.Major.PHONE -> "Phone"
            else -> "Smart Device"
        }
        val isConnectedNow = try {
            val m = dev.javaClass.getMethod("isConnected")
            m.invoke(dev) == true
        } catch (_: Throwable) { false }

        val addr = dev.address ?: ""
        return hashMapOf(
            "name" to name,
            "address" to addr,
            "category" to category,
            "isPaired" to isPaired,
            "isConnected" to (isConnectedNow || addr.equals(activeBtAddress, ignoreCase = true)),
            "supportsHid" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P),
            "supportsAudio" to (major == BluetoothClass.Device.Major.AUDIO_VIDEO)
        )
    }

    fun shutdown() {
        try {
            scanReceiver?.let { context.unregisterReceiver(it) }
            scanReceiver = null
        } catch (_: Throwable) {}
        disconnectBluetoothDevice()
        try { sppSocket?.close() } catch (_: Throwable) {}
        try { ioPool.shutdownNow() } catch (_: Throwable) {}
    }

    // =========================================================================
    // 4. LIGHTWEIGHT SOCKET HTTP & RFC6455 WEBSOCKET HELPERS (LAN SAFE)
    // =========================================================================

    private data class WsConn(
        val socket: Socket,
        val input: BufferedInputStream,
        val output: OutputStream
    )

    private fun openRawWebSocket(host: String, port: Int, path: String, tls: Boolean): WsConn? {
        return try {
            val socket = if (tls) {
                createPermissiveLanSslFactory().createSocket(host, port).apply { soTimeout = 2500 }
            } else {
                Socket().apply {
                    connect(InetSocketAddress(host, port), 1800)
                    soTimeout = 2500
                }
            }
            val keyBytes = ByteArray(16)
            SecureRandom().nextBytes(keyBytes)
            val wsKey = Base64.encodeToString(keyBytes, Base64.NO_WRAP)
            val req = "GET $path HTTP/1.1\r\n" +
                "Host: $host:$port\r\n" +
                "Upgrade: websocket\r\n" +
                "Connection: Upgrade\r\n" +
                "Sec-WebSocket-Key: $wsKey\r\n" +
                "Sec-WebSocket-Version: 13\r\n\r\n"
            val out = socket.getOutputStream()
            out.write(req.toByteArray(StandardCharsets.UTF_8))
            out.flush()

            val inp = BufferedInputStream(socket.getInputStream())
            val hdr = readHttpHeaderBlock(inp)
            if (!hdr.contains("101")) {
                socket.close()
                return null
            }
            WsConn(socket, inp, out)
        } catch (_: Throwable) {
            null
        }
    }

    private fun readHttpHeaderBlock(inp: InputStream): String {
        val buf = ByteArrayOutputStream()
        var state = 0
        while (buf.size() < 8192) {
            val b = inp.read()
            if (b < 0) break
            buf.write(b)
            state = when (state) {
                0 -> if (b == '\r'.code) 1 else 0
                1 -> if (b == '\n'.code) 2 else if (b == '\r'.code) 1 else 0
                2 -> if (b == '\r'.code) 3 else 0
                3 -> if (b == '\n'.code) break else 0
                else -> 0
            }
        }
        return buf.toString(StandardCharsets.UTF_8.name())
    }

    private fun writeWebSocketTextFrame(out: OutputStream, text: String) {
        val payload = text.toByteArray(StandardCharsets.UTF_8)
        val mask = ByteArray(4)
        SecureRandom().nextBytes(mask)
        val hdr = ByteArrayOutputStream()
        hdr.write(0x81) // FIN + text frame
        val len = payload.size
        when {
            len <= 125 -> hdr.write(0x80 or len)
            len <= 65535 -> {
                hdr.write(0x80 or 126)
                hdr.write((len shr 8) and 0xFF)
                hdr.write(len and 0xFF)
            }
            else -> {
                hdr.write(0x80 or 127)
                for (shift in 56 downTo 0 step 8) {
                    hdr.write(((len.toLong() shr shift) and 0xFF).toInt())
                }
            }
        }
        hdr.write(mask)
        for (i in payload.indices) {
            hdr.write(payload[i].toInt() xor mask[i % 4].toInt())
        }
        out.write(hdr.toByteArray())
    }

    private fun readWebSocketTextFrame(inp: BufferedInputStream, timeoutMs: Int): String? {
        return try {
            val b0 = inp.read()
            if (b0 < 0) return null
            val b1 = inp.read()
            if (b1 < 0) return null
            var len = b1 and 0x7F
            if (len == 126) {
                len = ((inp.read() and 0xFF) shl 8) or (inp.read() and 0xFF)
            } else if (len == 127) {
                var l = 0L
                for (i in 0 until 8) l = (l shl 8) or (inp.read().toLong() and 0xFF)
                len = l.coerceAtMost(65535).toInt()
            }
            val masked = (b1 and 0x80) != 0
            val mask = if (masked) ByteArray(4).also { inp.read(it) } else null
            val data = ByteArray(len)
            var off = 0
            while (off < len) {
                val r = inp.read(data, off, len - off)
                if (r <= 0) break
                off += r
            }
            if (mask != null) {
                for (i in 0 until off) data[i] = (data[i].toInt() xor mask[i % 4].toInt()).toByte()
            }
            String(data, 0, off, StandardCharsets.UTF_8)
        } catch (_: Throwable) {
            null
        }
    }

    private fun sendRawLanHttp(
        host: String,
        port: Int,
        method: String,
        path: String,
        body: String?,
        headers: Map<String, String>
    ): Pair<Boolean, Int> {
        if (port == 443) {
            val conn = URL("https://$host$path").openConnection() as HttpsURLConnection
            conn.requestMethod = method
            conn.connectTimeout = 2500
            conn.readTimeout = 2500
            headers.forEach { (k, v) -> conn.setRequestProperty(k, v) }
            if (body != null) {
                conn.doOutput = true
                conn.outputStream.write(body.toByteArray(StandardCharsets.UTF_8))
            }
            val code = conn.responseCode
            conn.disconnect()
            return (code in 200..299) to code
        }

        val sock = Socket()
        return try {
            sock.connect(InetSocketAddress(host, port), 1800)
            sock.soTimeout = 2000
            val sb = StringBuilder()
            sb.append("$method $path HTTP/1.1\r\n")
            sb.append("Host: $host:$port\r\n")
            sb.append("Connection: close\r\n")
            headers.forEach { (k, v) -> sb.append("$k: $v\r\n") }
            val bodyBytes = body?.toByteArray(StandardCharsets.UTF_8)
            if (bodyBytes != null) {
                sb.append("Content-Length: ${bodyBytes.size}\r\n")
            }
            sb.append("\r\n")
            val out = sock.getOutputStream()
            out.write(sb.toString().toByteArray(StandardCharsets.UTF_8))
            if (bodyBytes != null) out.write(bodyBytes)
            out.flush()

            val firstLine = BufferedInputStream(sock.getInputStream())
                .bufferedReader()
                .readLine() ?: ""
            val code = firstLine.split(" ").getOrNull(1)?.toIntOrNull() ?: 200
            (code in 200..299) to code
        } finally {
            try { sock.close() } catch (_: Throwable) {}
        }
    }

    private fun fetchLanHttpGet(host: String, port: Int, path: String): String {
        val sock = Socket()
        return try {
            sock.connect(InetSocketAddress(host, port), 700)
            sock.soTimeout = 700
            val req = "GET $path HTTP/1.1\r\nHost: $host:$port\r\nConnection: close\r\n\r\n"
            sock.getOutputStream().write(req.toByteArray(StandardCharsets.UTF_8))
            sock.getOutputStream().flush()
            sock.getInputStream().bufferedReader().readText()
        } catch (_: Throwable) {
            ""
        } finally {
            try { sock.close() } catch (_: Throwable) {}
        }
    }

    private fun isTcpReachable(ip: String, port: Int, timeoutMs: Int): Boolean {
        val sock = Socket()
        return try {
            sock.connect(InetSocketAddress(ip, port), timeoutMs)
            true
        } catch (_: Throwable) {
            false
        } finally {
            try { sock.close() } catch (_: Throwable) {}
        }
    }

    private fun createPermissiveLanSslFactory(): SSLSocketFactory {
        val trustAll = arrayOf<TrustManager>(
            object : X509TrustManager {
                override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
                override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {}
                override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {}
            }
        )
        val ctx = SSLContext.getInstance("TLS")
        ctx.init(null, trustAll, SecureRandom())
        return ctx.socketFactory
    }

    private fun findLocalSiteIpv4(): String {
        try {
            val ifaces = NetworkInterface.getNetworkInterfaces() ?: return ""
            while (ifaces.hasMoreElements()) {
                val iface = ifaces.nextElement()
                if (!iface.isUp || iface.isLoopback) continue
                val addrs = iface.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is Inet4Address && !addr.isLoopbackAddress && addr.isSiteLocalAddress) {
                        return addr.hostAddress ?: ""
                    }
                }
            }
        } catch (_: Throwable) {}
        return ""
    }

    private fun parseHttpHeaders(raw: String): Map<String, String> {
        val out = HashMap<String, String>()
        for (line in raw.lines()) {
            val idx = line.indexOf(':')
            if (idx > 0) {
                out[line.substring(0, idx).trim().lowercase()] = line.substring(idx + 1).trim()
            }
        }
        return out
    }

    private fun extractXmlTag(xml: String, tag: String): String {
        if (xml.isEmpty()) return ""
        val m = Regex("<$tag>(.*?)</$tag>", RegexOption.IGNORE_CASE).find(xml)
        return m?.groupValues?.getOrNull(1)?.trim() ?: ""
    }

    // =========================================================================
    // 5. SMART TV KEY MAPPINGS
    // =========================================================================

    private fun mapRoleToSamsungKey(role: String, label: String): String = when (role) {
        "power" -> "KEY_POWER"
        "input" -> "KEY_SOURCE"
        "mute" -> "KEY_MUTE"
        "vol_up" -> "KEY_VOLUP"
        "vol_down" -> "KEY_VOLDOWN"
        "ch_up" -> "KEY_CHUP"
        "ch_down" -> "KEY_CHDOWN"
        "up" -> "KEY_UP"
        "down" -> "KEY_DOWN"
        "left" -> "KEY_LEFT"
        "right" -> "KEY_RIGHT"
        "ok" -> "KEY_ENTER"
        "back" -> "KEY_RETURN"
        "home" -> "KEY_HOME"
        "menu" -> "KEY_MENU"
        "exit" -> "KEY_EXIT"
        "play" -> "KEY_PLAY"
        "pause" -> "KEY_PAUSE"
        "prev" -> "KEY_REWIND"
        "next" -> "KEY_FF"
        "red" -> "KEY_RED"
        "green" -> "KEY_GREEN"
        "yellow" -> "KEY_YELLOW"
        "blue" -> "KEY_BLUE"
        else -> if (role.startsWith("num_")) "KEY_${role.removePrefix("num_")}" else "KEY_${label.uppercase().replace(" ", "_")}"
    }

    private fun mapRoleToLgSsapUri(role: String): Pair<String, JSONObject?>? = when (role) {
        "power" -> "ssap://system/turnOff" to null
        "vol_up" -> "ssap://audio/volumeUp" to null
        "vol_down" -> "ssap://audio/volumeDown" to null
        "mute" -> "ssap://audio/setMute" to JSONObject().apply { put("mute", true) }
        "ch_up" -> "ssap://tv/channelUp" to null
        "ch_down" -> "ssap://tv/channelDown" to null
        "play" -> "ssap://media.controls/play" to null
        "pause" -> "ssap://media.controls/pause" to null
        "prev" -> "ssap://media.controls/rewind" to null
        "next" -> "ssap://media.controls/fastForward" to null
        else -> null
    }

    private fun mapRoleToLgButton(role: String, label: String): String = when (role) {
        "up" -> "UP"
        "down" -> "DOWN"
        "left" -> "LEFT"
        "right" -> "RIGHT"
        "ok" -> "ENTER"
        "back" -> "BACK"
        "home" -> "HOME"
        "menu" -> "MENU"
        "exit" -> "EXIT"
        else -> label.uppercase()
    }

    private fun mapRoleToRokuKey(role: String, label: String): String = when (role) {
        "power" -> "Power"
        "input" -> "InputTuner"
        "mute" -> "VolumeMute"
        "vol_up" -> "VolumeUp"
        "vol_down" -> "VolumeDown"
        "ch_up" -> "ChannelUp"
        "ch_down" -> "ChannelDown"
        "up" -> "Up"
        "down" -> "Down"
        "left" -> "Left"
        "right" -> "Right"
        "ok" -> "Select"
        "back" -> "Back"
        "home" -> "Home"
        "menu" -> "Info"
        "exit" -> "Home"
        "play", "pause" -> "Play"
        "prev" -> "Rev"
        "next" -> "Fwd"
        else -> if (role.startsWith("num_")) "Lit_${role.removePrefix("num_")}" else label
    }

    private fun mapRoleToSonyIrcc(role: String): String = when (role) {
        "power" -> "AAAAAQAAAAEAAAAVAw=="
        "input" -> "AAAAAQAAAAEAAAAlAw=="
        "mute" -> "AAAAAQAAAAEAAAAUAw=="
        "vol_up" -> "AAAAAQAAAAEAAAASAw=="
        "vol_down" -> "AAAAAQAAAAEAAAATAw=="
        "ch_up" -> "AAAAAQAAAAEAAAAQAw=="
        "ch_down" -> "AAAAAQAAAAEAAAARAw=="
        "up" -> "AAAAAQAAAAEAAAB0Aw=="
        "down" -> "AAAAAQAAAAEAAAB1Aw=="
        "left" -> "AAAAAQAAAAEAAAA0Aw=="
        "right" -> "AAAAAQAAAAEAAAAzAw=="
        "ok" -> "AAAAAQAAAAEAAABlAw=="
        "back" -> "AAAAAgAAAJcAAAAjAw=="
        "home" -> "AAAAAQAAAAEAAABgAw=="
        "menu" -> "AAAAAgAAAJcAAAA2Aw=="
        "exit" -> "AAAAAQAAAAEAAABjAw=="
        "play" -> "AAAAAgAAAJcAAAAaAw=="
        "pause" -> "AAAAAgAAAJcAAAAZAw=="
        else -> "AAAAAQAAAAEAAABlAw=="
    }
}
