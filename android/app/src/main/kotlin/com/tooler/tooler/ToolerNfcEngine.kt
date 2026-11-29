package com.tooler.tooler

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.nfc.NdefMessage
import android.nfc.NdefRecord
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.tech.IsoDep
import android.nfc.tech.MifareUltralight
import android.nfc.tech.Ndef
import android.nfc.tech.NdefFormatable
import android.nfc.tech.NfcA
import android.nfc.tech.NfcB
import android.nfc.tech.NfcF
import android.nfc.tech.NfcV
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.EventChannel
import java.io.ByteArrayOutputStream
import java.nio.charset.StandardCharsets
import java.util.Locale

/**
 * Native Android NFC hardware engine supporting Reader Mode (ISO 14443-A/B,
 * JIS X 6319-4, ISO 15693), standard NDEF read/write (URL, Text, WFA Wi-Fi,
 * vCard Business Card, Tel, SMS, Mail, Geo, AAR), cloning (once & infinity),
 * raw page HEX memory dumps, NTAG21x password protection, locking, formatting,
 * and raw APDU / NfcA transceive commands.
 */
class ToolerNfcEngine(private val activity: Activity) {

    var eventSink: EventChannel.EventSink? = null
    private var readerActive = false
    private var sessionMode: String = "read" // read, write, copy_once, copy_infinity, erase, format, lock, read_memory, set_password, remove_password, advanced_cmd, write_dump
    private var pendingRecords: List<Map<String, Any?>> = emptyList()
    private var pendingPassword: String = ""
    private var pendingOldPassword: String = ""
    private var pendingCommandHex: String = ""
    private var pendingDumpHex: String = ""
    private var cloneWriteCount: Int = 0

    fun getNfcStatus(): Map<String, Any?> {
        val adapter = NfcAdapter.getDefaultAdapter(activity)
        val pm = activity.packageManager
        val hasHce = pm.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION)
        val hasNfcFeature = pm.hasSystemFeature(PackageManager.FEATURE_NFC) || adapter != null
        val isEnabled = adapter?.isEnabled == true
        var isSecureNfcEnabled = false
        if (adapter != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                isSecureNfcEnabled = adapter.isSecureNfcEnabled
            } catch (_: Exception) {}
        }
        return hashMapOf(
            "supported" to (adapter != null && hasNfcFeature),
            "enabled" to isEnabled,
            "hceSupported" to hasHce,
            "secureNfcEnabled" to isSecureNfcEnabled,
            "readerActive" to readerActive,
            "mode" to sessionMode
        )
    }

    fun openNfcSettings(): Boolean {
        val intents = listOf(
            Intent(Settings.ACTION_NFC_SETTINGS),
            Intent(Settings.ACTION_WIRELESS_SETTINGS),
            Intent(Settings.ACTION_SETTINGS)
        )
        for (intent in intents) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                activity.startActivity(intent)
                return true
            } catch (_: Exception) {}
        }
        return false
    }

    fun estimatePayloadBytes(records: List<Map<String, Any?>>): Int {
        return try {
            val msg = buildNdefMessage(records)
            msg.toByteArray().size
        } catch (_: Exception) {
            0
        }
    }

    fun startSession(
        mode: String,
        records: List<Map<String, Any?>> = emptyList(),
        password: String = "",
        oldPassword: String = "",
        commandHex: String = "",
        dumpHex: String = ""
    ): Map<String, Any?> {
        val adapter = NfcAdapter.getDefaultAdapter(activity)
            ?: return hashMapOf("ok" to false, "error" to "No NFC hardware detected on this device")
        if (!adapter.isEnabled) {
            return hashMapOf("ok" to false, "error" to "NFC is turned off. Enable NFC in device settings.")
        }

        sessionMode = mode
        pendingRecords = records
        pendingPassword = password
        pendingOldPassword = oldPassword
        pendingCommandHex = commandHex
        pendingDumpHex = dumpHex
        if (mode == "copy_infinity") {
            cloneWriteCount = 0
        }

        val flags = NfcAdapter.FLAG_READER_NFC_A or
            NfcAdapter.FLAG_READER_NFC_B or
            NfcAdapter.FLAG_READER_NFC_F or
            NfcAdapter.FLAG_READER_NFC_V or
            NfcAdapter.FLAG_READER_NFC_BARCODE

        try {
            adapter.enableReaderMode(
                activity,
                { tag -> handleTagDiscovered(tag) },
                flags,
                null
            )
            readerActive = true
            emitEvent(hashMapOf("event" to "armed", "mode" to sessionMode))
            return hashMapOf("ok" to true, "mode" to sessionMode)
        } catch (e: Exception) {
            readerActive = false
            return hashMapOf("ok" to false, "error" to (e.message ?: "Failed to start NFC reader"))
        }
    }

    fun stopSession(): Boolean {
        readerActive = false
        val adapter = NfcAdapter.getDefaultAdapter(activity) ?: return false
        return try {
            adapter.disableReaderMode(activity)
            emitEvent(hashMapOf("event" to "stopped"))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun handleTagDiscovered(tag: Tag) {
        when (sessionMode) {
            "read" -> {
                val data = readFullTag(tag, includeRawMemory = false)
                data["event"] = "tag_read"
                emitEvent(data)
            }
            "read_memory" -> {
                val data = readFullTag(tag, includeRawMemory = true)
                data["event"] = "memory_dump"
                emitEvent(data)
            }
            "write" -> performWrite(tag, continuous = false)
            "copy_once" -> performWrite(tag, continuous = false)
            "copy_infinity" -> performWrite(tag, continuous = true)
            "erase" -> performErase(tag)
            "format" -> performFormat(tag)
            "lock" -> performLock(tag)
            "set_password" -> performPasswordOp(tag, enable = true)
            "remove_password" -> performPasswordOp(tag, enable = false)
            "advanced_cmd" -> performAdvancedCommand(tag)
            "write_dump" -> performWriteDump(tag)
        }
    }

    private fun readFullTag(tag: Tag, includeRawMemory: Boolean): HashMap<String, Any?> {
        val uidHex = formatColonHex(tag.id)
        val techs = tag.techList.map { it.substringAfterLast('.') }

        var tagType = "ISO 14443"
        var chipModel = "Generic NFC Tag"
        var atqaStr = "--"
        var sakStr = "--"
        var dataFormat = if (techs.contains("Ndef")) "NFC Forum NDEF" else "Raw / Unformatted"
        var ndefSize = 0
        var ndefMaxSize = 0
        var isWritable = false
        var canMakeReadOnly = false
        var memoryBytes = 0
        var pageCount = 0
        var pageSize = 4
        var passwordProtected: Boolean? = null
        val decodedRecords = mutableListOf<Map<String, Any?>>()
        var memoryPages = mutableListOf<Map<String, Any?>>()

        // 1. NfcA ATQA / SAK & NXP GET_VERSION probe
        val nfcA = NfcA.get(tag)
        if (nfcA != null) {
            val atqa = nfcA.atqa
            if (atqa != null && atqa.size >= 2) {
                // Android returns ATQA in little-endian wire order (byte[1], byte[0])
                atqaStr = String.format(Locale.US, "0x%02X%02X", atqa[1], atqa[0])
            }
            sakStr = String.format(Locale.US, "0x%02X", nfcA.sak.toInt() and 0xFF)
            tagType = "ISO 14443-3A"
            if (techs.contains("IsoDep")) {
                tagType = "ISO 14443-4 (IsoDep)"
                chipModel = "SmartCard / MIFARE DESFire / HCE"
            }

            try {
                nfcA.connect()
                // Probe NXP NTAG / Ultralight EV1 GET_VERSION (0x60)
                val ver = try { nfcA.transceive(byteArrayOf(0x60)) } catch (_: Exception) { null }
                if (ver != null && ver.size >= 7 && (ver[1].toInt() and 0xFF) == 0x04) {
                    val prodType = ver[2].toInt() and 0xFF
                    val storSize = ver[6].toInt() and 0xFF
                    if (prodType == 0x04) { // NTAG
                        when (storSize) {
                            0x0F -> { chipModel = "NXP - NTAG213"; memoryBytes = 180; pageCount = 45 }
                            0x11 -> { chipModel = "NXP - NTAG215"; memoryBytes = 540; pageCount = 135 }
                            0x13 -> { chipModel = "NXP - NTAG216"; memoryBytes = 924; pageCount = 231 }
                            else -> { chipModel = "NXP - NTAG" }
                        }
                        dataFormat = "NFC Forum Type 2"
                    } else if (prodType == 0x03) {
                        chipModel = "NXP - MIFARE Ultralight EV1"
                        dataFormat = "NFC Forum Type 2"
                    }
                }

                // Check AUTH0 byte on NTAG213/215/216 CFG0 page for real password protection state
                val cfg0Page = when (pageCount) {
                    45 -> 0x29
                    135 -> 0x83
                    231 -> 0xE3
                    else -> -1
                }
                if (cfg0Page > 0) {
                    val cfgResp = try {
                        nfcA.transceive(byteArrayOf(0x30.toByte(), cfg0Page.toByte()))
                    } catch (_: Exception) { null }
                    if (cfgResp != null && cfgResp.size >= 4) {
                        val auth0 = cfgResp[3].toInt() and 0xFF
                        passwordProtected = auth0 < pageCount
                    }
                }

                if (includeRawMemory) {
                    memoryPages = readType2MemoryViaNfcA(nfcA, if (pageCount > 0) pageCount else 48)
                }
            } catch (_: Exception) {
            } finally {
                try { nfcA.close() } catch (_: Exception) {}
            }
        } else if (NfcB.get(tag) != null) {
            tagType = "ISO 14443-3B"
            chipModel = "ISO 14443-B Tag / eID"
        } else if (NfcF.get(tag) != null) {
            tagType = "JIS X 6319-4 (FeliCa)"
            chipModel = "Sony FeliCa"
            dataFormat = "NFC Forum Type 3"
        } else if (NfcV.get(tag) != null) {
            tagType = "ISO 15693 (Vicinity)"
            chipModel = "ISO-V / ICODE SLIX"
            dataFormat = "NFC Forum Type 5"
            if (includeRawMemory) {
                memoryPages = readIso15693Memory(NfcV.get(tag)!!)
            }
        }

        // MifareUltralight fallback info if NfcA GET_VERSION wasn't supported
        val ul = MifareUltralight.get(tag)
        if (ul != null && pageCount == 0) {
            if (ul.type == MifareUltralight.TYPE_ULTRALIGHT_C) {
                chipModel = "MIFARE Ultralight C"
                pageCount = 48
                memoryBytes = 192
            } else if (ul.type == MifareUltralight.TYPE_ULTRALIGHT) {
                chipModel = "MIFARE Ultralight / NTAG"
                pageCount = 16
                memoryBytes = 64
            }
            dataFormat = "NFC Forum Type 2"
            if (includeRawMemory && memoryPages.isEmpty()) {
                memoryPages = readType2MemoryViaUltralight(ul, pageCount.coerceAtLeast(16))
            }
        }

        // 2. Read NDEF content
        val ndef = Ndef.get(tag)
        if (ndef != null) {
            try {
                ndef.connect()
                ndefMaxSize = ndef.maxSize
                isWritable = ndef.isWritable
                canMakeReadOnly = ndef.canMakeReadOnly()
                dataFormat = when (ndef.type) {
                    Ndef.NFC_FORUM_TYPE_1 -> "NFC Forum Type 1"
                    Ndef.NFC_FORUM_TYPE_2 -> "NFC Forum Type 2"
                    Ndef.NFC_FORUM_TYPE_3 -> "NFC Forum Type 3"
                    Ndef.NFC_FORUM_TYPE_4 -> "NFC Forum Type 4"
                    else -> ndef.type ?: dataFormat
                }
                val msg = ndef.ndefMessage ?: ndef.cachedNdefMessage
                if (msg != null) {
                    ndefSize = msg.toByteArray().size
                    msg.records.forEachIndexed { idx, rec ->
                        decodedRecords.add(decodeNdefRecord(idx, rec))
                    }
                }
            } catch (_: Exception) {
            } finally {
                try { ndef.close() } catch (_: Exception) {}
            }
        } else {
            val form = NdefFormatable.get(tag)
            if (form != null) {
                isWritable = true
                dataFormat = "NDEF Formatable (Blank)"
            }
        }

        val memoryInfo = if (memoryBytes > 0 && pageCount > 0) {
            "$memoryBytes bytes : $pageCount pages ($pageSize bytes each)"
        } else if (ndefMaxSize > 0) {
            "User capacity: $ndefMaxSize bytes"
        } else {
            "Unavailable on this tag type"
        }

        return hashMapOf(
            "uidHex" to uidHex,
            "tagType" to tagType,
            "chipModel" to chipModel,
            "technologies" to techs,
            "atqa" to atqaStr,
            "sak" to sakStr,
            "passwordProtected" to passwordProtected,
            "memoryInfo" to memoryInfo,
            "memoryBytes" to memoryBytes,
            "pageCount" to pageCount,
            "pageSize" to pageSize,
            "dataFormat" to dataFormat,
            "ndefSize" to ndefSize,
            "ndefMaxSize" to ndefMaxSize,
            "isWritable" to isWritable,
            "canMakeReadOnly" to canMakeReadOnly,
            "records" to decodedRecords,
            "memoryPages" to memoryPages
        )
    }

    private fun readType2MemoryViaNfcA(nfcA: NfcA, maxPages: Int): MutableList<Map<String, Any?>> {
        val pages = mutableListOf<Map<String, Any?>>()
        var page = 0
        while (page < maxPages) {
            val block = try {
                nfcA.transceive(byteArrayOf(0x30.toByte(), page.toByte()))
            } catch (_: Exception) { null }
            if (block == null || block.size < 4) break
            // Type-2 READ command returns 4 pages (16 bytes) at once
            val numRead = (block.size / 4).coerceAtMost(maxPages - page)
            for (pOffset in 0 until numRead) {
                val pIdx = page + pOffset
                val slice = block.copyOfRange(pOffset * 4, pOffset * 4 + 4)
                pages.add(formatMemoryPage(pIdx, slice))
            }
            page += numRead.coerceAtLeast(1)
        }
        return pages
    }

    private fun readType2MemoryViaUltralight(ul: MifareUltralight, maxPages: Int): MutableList<Map<String, Any?>> {
        val pages = mutableListOf<Map<String, Any?>>()
        try {
            ul.connect()
            var page = 0
            while (page < maxPages) {
                val block = try { ul.readPages(page) } catch (_: Exception) { null }
                if (block == null || block.size < 4) break
                val numRead = (block.size / 4).coerceAtMost(maxPages - page)
                for (pOffset in 0 until numRead) {
                    val pIdx = page + pOffset
                    val slice = block.copyOfRange(pOffset * 4, pOffset * 4 + 4)
                    pages.add(formatMemoryPage(pIdx, slice))
                }
                page += numRead.coerceAtLeast(1)
            }
        } catch (_: Exception) {
        } finally {
            try { ul.close() } catch (_: Exception) {}
        }
        return pages
    }

    private fun readIso15693Memory(nfcV: NfcV): MutableList<Map<String, Any?>> {
        val pages = mutableListOf<Map<String, Any?>>()
        try {
            nfcV.connect()
            val uid = nfcV.tag.id
            for (blk in 0 until 64) {
                val cmd = ByteArray(10)
                cmd[0] = 0x22.toByte() // Addressed flag
                cmd[1] = 0x20.toByte() // READ SINGLE BLOCK
                System.arraycopy(uid, 0, cmd, 2, uid.size.coerceAtMost(8))
                cmd[9] = blk.toByte()
                val resp = try { nfcV.transceive(cmd) } catch (_: Exception) { null }
                if (resp == null || resp.isEmpty() || (resp[0].toInt() and 0x01) != 0) break
                val data = resp.copyOfRange(1, resp.size)
                pages.add(formatMemoryPage(blk, data))
            }
        } catch (_: Exception) {
        } finally {
            try { nfcV.close() } catch (_: Exception) {}
        }
        return pages
    }

    private fun formatMemoryPage(pageIndex: Int, bytes: ByteArray): Map<String, Any?> {
        val label = when (pageIndex) {
            0 -> "UID0 - UID2 / BCC0"
            1 -> "UID3 - UID6"
            2 -> "BCC1 / INT. / LOCK0 - LOCK1"
            3 -> "CC / OTP0 - OTP3"
            else -> "DATA"
        }
        val ascii = bytes.map { b ->
            val v = b.toInt() and 0xFF
            if (v in 32..126) v.toChar() else '.'
        }.joinToString("")
        return hashMapOf(
            "addr" to String.format(Locale.US, "%02X", pageIndex),
            "label" to label,
            "hex" to formatColonHex(bytes),
            "ascii" to ascii
        )
    }

    private fun decodeNdefRecord(index: Int, rec: NdefRecord): Map<String, Any?> {
        val tnf = rec.tnf.toInt()
        val tnfLabel = when (rec.tnf) {
            NdefRecord.TNF_EMPTY -> "Empty (0x00)"
            NdefRecord.TNF_WELL_KNOWN -> "Well Known (0x01)"
            NdefRecord.TNF_MIME_MEDIA -> "MIME Media (0x02)"
            NdefRecord.TNF_ABSOLUTE_URI -> "Absolute URI (0x03)"
            NdefRecord.TNF_EXTERNAL_TYPE -> "External Type (0x04)"
            else -> "TNF $tnf"
        }
        val mimeOrType = String(rec.type, StandardCharsets.US_ASCII)
        val payload = rec.payload
        val totalBytes = rec.toByteArray().size

        var kind = "unknown"
        var title = "Record ${index + 1}"
        var value = formatColonHex(payload)
        var actionUri: String? = null
        val extras = HashMap<String, String>()

        val parsedUri = rec.toUri()
        if (parsedUri != null) {
            val uriStr = parsedUri.toString()
            value = uriStr
            actionUri = uriStr
            when {
                uriStr.startsWith("tel:", ignoreCase = true) -> {
                    kind = "tel"
                    title = "Telephone"
                    value = uriStr.removePrefix("tel:")
                }
                uriStr.startsWith("sms:", ignoreCase = true) || uriStr.startsWith("smsto:", ignoreCase = true) -> {
                    kind = "sms"
                    title = "SMS"
                }
                uriStr.startsWith("mailto:", ignoreCase = true) -> {
                    kind = "email"
                    title = "Email"
                    value = uriStr.removePrefix("mailto:").substringBefore("?")
                }
                uriStr.startsWith("geo:", ignoreCase = true) -> {
                    kind = "location"
                    title = "Location"
                }
                uriStr.startsWith("tooler://", ignoreCase = true) -> {
                    kind = "tooler_task"
                    title = "Tooler Task"
                }
                else -> {
                    kind = "url"
                    title = "URL"
                }
            }
        } else if (rec.tnf == NdefRecord.TNF_WELL_KNOWN && rec.type.contentEquals(NdefRecord.RTD_TEXT)) {
            kind = "text"
            title = "Text"
            if (payload.isNotEmpty()) {
                val status = payload[0].toInt() and 0xFF
                val enc = if ((status and 0x80) == 0) StandardCharsets.UTF_8 else StandardCharsets.UTF_16
                val langLen = status and 0x3F
                if (1 + langLen <= payload.size) {
                    val lang = String(payload, 1, langLen, StandardCharsets.US_ASCII)
                    val text = String(payload, 1 + langLen, payload.size - 1 - langLen, enc)
                    value = text
                    extras["language"] = lang
                }
            }
        } else if (rec.tnf == NdefRecord.TNF_EXTERNAL_TYPE && mimeOrType == "android.com:pkg") {
            kind = "app"
            title = "Application"
            value = String(payload, StandardCharsets.UTF_8)
            actionUri = "pkg:$value"
        } else if (rec.tnf == NdefRecord.TNF_MIME_MEDIA &&
            mimeOrType.equals("application/vnd.wfa.wsc", ignoreCase = true)
        ) {
            kind = "wifi"
            title = "Wi-Fi Network"
            val parsed = parseWfaWsc(payload)
            extras.putAll(parsed)
            val ssid = parsed["ssid"] ?: "Hidden SSID"
            val sec = parsed["auth"] ?: "WPA/WPA2"
            value = "$ssid ($sec)"
        } else if (rec.tnf == NdefRecord.TNF_MIME_MEDIA &&
            (mimeOrType.equals("text/vcard", ignoreCase = true) || mimeOrType.equals("text/x-vcard", ignoreCase = true))
        ) {
            kind = "vcard"
            title = "Business Card"
            val rawCard = String(payload, StandardCharsets.UTF_8)
            extras["rawVcard"] = rawCard
            val fnLine = rawCard.lines().firstOrNull { it.startsWith("FN:", ignoreCase = true) }
            value = fnLine?.substringAfter(':')?.trim()?.ifEmpty { "Contact Card" } ?: "Contact Card"
        } else if (rec.tnf == NdefRecord.TNF_MIME_MEDIA) {
            kind = "mime"
            title = mimeOrType
            val textTry = String(payload, StandardCharsets.UTF_8)
            if (textTry.all { it == '\n' || it == '\r' || it == '\t' || it.code in 32..126 || it.code > 127 }) {
                value = textTry
            }
        }

        return hashMapOf(
            "index" to index,
            "kind" to kind,
            "title" to title,
            "value" to value,
            "tnf" to tnfLabel,
            "typeStr" to mimeOrType,
            "byteLength" to totalBytes,
            "payloadHex" to formatColonHex(payload),
            "actionUri" to actionUri,
            "extras" to extras
        )
    }

    private fun parseWfaWsc(bytes: ByteArray): Map<String, String> {
        val out = HashMap<String, String>()
        var i = 0
        fun scanTlvs(start: Int, end: Int) {
            var pos = start
            while (pos + 4 <= end) {
                val type = ((bytes[pos].toInt() and 0xFF) shl 8) or (bytes[pos + 1].toInt() and 0xFF)
                val len = ((bytes[pos + 2].toInt() and 0xFF) shl 8) or (bytes[pos + 3].toInt() and 0xFF)
                pos += 4
                if (pos + len > end) break
                when (type) {
                    0x100E -> scanTlvs(pos, pos + len) // Credential container
                    0x1045 -> out["ssid"] = String(bytes, pos, len, StandardCharsets.UTF_8)
                    0x1027 -> out["password"] = String(bytes, pos, len, StandardCharsets.UTF_8)
                    0x1003 -> if (len >= 2) {
                        val code = ((bytes[pos].toInt() and 0xFF) shl 8) or (bytes[pos + 1].toInt() and 0xFF)
                        out["auth"] = when (code) {
                            0x0001 -> "Open"
                            0x0002 -> "WPA-Personal"
                            0x0020 -> "WPA2-Personal"
                            0x0022 -> "WPA/WPA2"
                            0x0004 -> "WEP"
                            else -> "WPA/WPA2"
                        }
                    }
                }
                pos += len
            }
        }
        scanTlvs(0, bytes.size)
        return out
    }

    private fun buildNdefMessage(records: List<Map<String, Any?>>): NdefMessage {
        if (records.isEmpty()) {
            return NdefMessage(arrayOf(NdefRecord(NdefRecord.TNF_EMPTY, byteArrayOf(), byteArrayOf(), byteArrayOf())))
        }
        val list = mutableListOf<NdefRecord>()
        for (item in records) {
            val type = item["kind"]?.toString() ?: "text"
            val valStr = item["value"]?.toString() ?: ""
            val rawExtras = item["extras"]
            val extras = if (rawExtras is Map<*, *>) {
                rawExtras.entries.associate { it.key.toString() to (it.value?.toString() ?: "") }
            } else {
                emptyMap()
            }

            val rec: NdefRecord = when (type) {
                "url" -> NdefRecord.createUri(ensureUrlScheme(valStr))
                "tel" -> NdefRecord.createUri("tel:${valStr.trim()}")
                "sms" -> {
                    val body = extras["body"] ?: ""
                    val num = valStr.trim()
                    NdefRecord.createUri(if (body.isNotEmpty()) "sms:$num?body=${UriEncode(body)}" else "sms:$num")
                }
                "email" -> {
                    val subj = extras["subject"] ?: ""
                    val body = extras["body"] ?: ""
                    val email = valStr.trim()
                    val params = mutableListOf<String>()
                    if (subj.isNotEmpty()) params.add("subject=${UriEncode(subj)}")
                    if (body.isNotEmpty()) params.add("body=${UriEncode(body)}")
                    NdefRecord.createUri(if (params.isEmpty()) "mailto:$email" else "mailto:$email?${params.joinToString("&")}")
                }
                "location" -> {
                    val lat = extras["lat"] ?: "0"
                    val lng = extras["lng"] ?: "0"
                    NdefRecord.createUri("geo:$lat,$lng")
                }
                "app" -> NdefRecord.createApplicationRecord(valStr.trim())
                "wifi" -> {
                    val ssid = extras["ssid"] ?: valStr
                    val pwd = extras["password"] ?: ""
                    val auth = extras["auth"] ?: "WPA2"
                    NdefRecord.createMime("application/vnd.wfa.wsc", encodeWfaWsc(ssid, pwd, auth))
                }
                "vcard" -> {
                    val vcardText = extras["rawVcard"] ?: valStr
                    NdefRecord.createMime("text/vcard", vcardText.toByteArray(StandardCharsets.UTF_8))
                }
                "custom_uri", "tooler_task" -> NdefRecord.createUri(valStr)
                else -> NdefRecord.createTextRecord("en", valStr)
            }
            list.add(rec)
        }
        return NdefMessage(list.toTypedArray())
    }

    private fun UriEncode(s: String): String = android.net.Uri.encode(s)

    private fun ensureUrlScheme(url: String): String {
        val t = url.trim()
        return if (t.contains("://")) t else "https://$t"
    }

    private fun encodeWfaWsc(ssid: String, password: String, auth: String): ByteArray {
        val inner = ByteArrayOutputStream()
        fun writeTlv(type: Int, data: ByteArray) {
            inner.write((type shr 8) and 0xFF)
            inner.write(type and 0xFF)
            inner.write((data.size shr 8) and 0xFF)
            inner.write(data.size and 0xFF)
            inner.write(data)
        }
        // Network Index = 1
        writeTlv(0x1026, byteArrayOf(0x01))
        // SSID
        writeTlv(0x1045, ssid.toByteArray(StandardCharsets.UTF_8))
        // Auth type
        val isOpen = auth.equals("Open", ignoreCase = true) || password.isEmpty()
        val authCode = if (isOpen) 0x0001 else if (auth.equals("WPA", ignoreCase = true)) 0x0002 else 0x0020
        writeTlv(0x1003, byteArrayOf(((authCode shr 8) and 0xFF).toByte(), (authCode and 0xFF).toByte()))
        // Encryption type (AES for WPA2, None for Open)
        val encCode = if (isOpen) 0x0001 else 0x0008
        writeTlv(0x100F, byteArrayOf(((encCode shr 8) and 0xFF).toByte(), (encCode and 0xFF).toByte()))
        // Network Key
        writeTlv(0x1027, password.toByteArray(StandardCharsets.UTF_8))
        // Broadcast MAC
        writeTlv(0x1020, byteArrayOf(0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte()))

        val innerBytes = inner.toByteArray()
        val outer = ByteArrayOutputStream()
        outer.write(0x10)
        outer.write(0x0E)
        outer.write((innerBytes.size shr 8) and 0xFF)
        outer.write(innerBytes.size and 0xFF)
        outer.write(innerBytes)
        return outer.toByteArray()
    }

    private fun performWrite(tag: Tag, continuous: Boolean) {
        val uidHex = formatColonHex(tag.id)
        try {
            val msg = buildNdefMessage(pendingRecords)
            val byteLen = msg.toByteArray().size
            val ndef = Ndef.get(tag)
            if (ndef != null) {
                ndef.connect()
                try {
                    if (!ndef.isWritable) {
                        emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Tag is read-only and cannot be written"))
                        return
                    }
                    if (byteLen > ndef.maxSize) {
                        emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Data too large ($byteLen bytes > tag capacity ${ndef.maxSize} bytes)"))
                        return
                    }
                    ndef.writeNdefMessage(msg)
                    if (continuous) cloneWriteCount++ else stopAfterSingleOp()
                    emitEvent(hashMapOf(
                        "event" to "write_success",
                        "mode" to sessionMode,
                        "uidHex" to uidHex,
                        "bytesWritten" to byteLen,
                        "cloneCount" to cloneWriteCount,
                        "continuous" to continuous
                    ))
                    return
                } finally {
                    try { ndef.close() } catch (_: Exception) {}
                }
            }

            val form = NdefFormatable.get(tag)
            if (form != null) {
                form.connect()
                try {
                    form.format(msg)
                    if (continuous) cloneWriteCount++ else stopAfterSingleOp()
                    emitEvent(hashMapOf(
                        "event" to "write_success",
                        "mode" to sessionMode,
                        "uidHex" to uidHex,
                        "bytesWritten" to byteLen,
                        "cloneCount" to cloneWriteCount,
                        "continuous" to continuous
                    ))
                    return
                } finally {
                    try { form.close() } catch (_: Exception) {}
                }
            }

            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Tag is not NDEF compatible"))
        } catch (e: Exception) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to (e.message ?: "Write failed — keep tag steady")))
        }
    }

    private fun performErase(tag: Tag) {
        val uidHex = formatColonHex(tag.id)
        val emptyMsg = NdefMessage(arrayOf(NdefRecord(NdefRecord.TNF_EMPTY, byteArrayOf(), byteArrayOf(), byteArrayOf())))
        try {
            val ndef = Ndef.get(tag)
            if (ndef != null) {
                ndef.connect()
                try {
                    if (!ndef.isWritable) {
                        emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Tag is locked Read-Only"))
                        return
                    }
                    ndef.writeNdefMessage(emptyMsg)
                    stopAfterSingleOp()
                    emitEvent(hashMapOf("event" to "op_success", "mode" to "erase", "uidHex" to uidHex, "message" to "Tag erased cleanly"))
                    return
                } finally {
                    try { ndef.close() } catch (_: Exception) {}
                }
            }
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "No NDEF partition to erase"))
        } catch (e: Exception) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to (e.message ?: "Erase failed")))
        }
    }

    private fun performFormat(tag: Tag) {
        val uidHex = formatColonHex(tag.id)
        val emptyMsg = NdefMessage(arrayOf(NdefRecord(NdefRecord.TNF_EMPTY, byteArrayOf(), byteArrayOf(), byteArrayOf())))
        try {
            val form = NdefFormatable.get(tag)
            if (form != null) {
                form.connect()
                try {
                    form.format(emptyMsg)
                    stopAfterSingleOp()
                    emitEvent(hashMapOf("event" to "op_success", "mode" to "format", "uidHex" to uidHex, "message" to "Tag formatted to NFC Forum NDEF"))
                    return
                } finally {
                    try { form.close() } catch (_: Exception) {}
                }
            }
            // If already NDEF, erase and reset user memory cleanly
            val ndef = Ndef.get(tag)
            if (ndef != null) {
                ndef.connect()
                try {
                    if (!ndef.isWritable) {
                        emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Tag is Read-Only"))
                        return
                    }
                    ndef.writeNdefMessage(emptyMsg)
                    stopAfterSingleOp()
                    emitEvent(hashMapOf("event" to "op_success", "mode" to "format", "uidHex" to uidHex, "message" to "NDEF memory formatted cleanly"))
                    return
                } finally {
                    try { ndef.close() } catch (_: Exception) {}
                }
            }
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Tag cannot be NDEF formatted"))
        } catch (e: Exception) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to (e.message ?: "Format failed")))
        }
    }

    private fun performLock(tag: Tag) {
        val uidHex = formatColonHex(tag.id)
        try {
            val ndef = Ndef.get(tag)
            if (ndef == null) {
                emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "NDEF not present on this tag"))
                return
            }
            ndef.connect()
            try {
                if (!ndef.canMakeReadOnly()) {
                    emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Hardware lock not supported by this tag"))
                    return
                }
                val locked = ndef.makeReadOnly()
                if (locked) {
                    stopAfterSingleOp()
                    emitEvent(hashMapOf("event" to "op_success", "mode" to "lock", "uidHex" to uidHex, "message" to "Tag permanently locked as Read-Only"))
                } else {
                    emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Failed to lock tag Read-Only"))
                }
            } finally {
                try { ndef.close() } catch (_: Exception) {}
            }
        } catch (e: Exception) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to (e.message ?: "Lock failed")))
        }
    }

    private fun performPasswordOp(tag: Tag, enable: Boolean) {
        val uidHex = formatColonHex(tag.id)
        val nfcA = NfcA.get(tag)
        if (nfcA == null) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Requires ISO 14443-3A (NTAG213/215/216) hardware"))
            return
        }
        try {
            nfcA.connect()
            val ver = try { nfcA.transceive(byteArrayOf(0x60)) } catch (_: Exception) { null }
            val cfg0Page: Int = when {
                ver != null && ver.size >= 7 && (ver[2].toInt() and 0xFF) == 0x04 -> when (ver[6].toInt() and 0xFF) {
                    0x0F -> 0x29 // NTAG213
                    0x11 -> 0x83 // NTAG215
                    0x13 -> 0xE3 // NTAG216
                    else -> -1
                }
                else -> -1
            }
            if (cfg0Page < 0) {
                emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Hardware password requires NXP NTAG213 / NTAG215 / NTAG216"))
                return
            }

            // Authenticate with existing password first if tag is currently protected or removing
            val authPwd = if (!enable || pendingOldPassword.isNotEmpty()) pendingOldPassword.ifEmpty { pendingPassword } else ""
            if (authPwd.isNotEmpty()) {
                val pwd4 = normalizePassword4Bytes(authPwd)
                val authResp = try {
                    nfcA.transceive(byteArrayOf(0x1B, pwd4[0], pwd4[1], pwd4[2], pwd4[3]))
                } catch (_: Exception) { null }
                if (!enable && (authResp == null || authResp.size < 2)) {
                    emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Password authentication rejected by tag"))
                    return
                }
            }

            if (enable) {
                val pwd4 = normalizePassword4Bytes(pendingPassword)
                val pwdPage = cfg0Page + 2
                val packPage = cfg0Page + 3
                // Write 4-byte PWD
                nfcA.transceive(byteArrayOf(0xA2.toByte(), pwdPage.toByte(), pwd4[0], pwd4[1], pwd4[2], pwd4[3]))
                // Write 2-byte PACK (0x00, 0x00)
                nfcA.transceive(byteArrayOf(0xA2.toByte(), packPage.toByte(), 0x54, 0x4C, 0x00, 0x00))
                // Read existing CFG0 and update AUTH0 byte (index 3) to 0x04 (protect write from page 4)
                val curCfg0 = nfcA.transceive(byteArrayOf(0x30.toByte(), cfg0Page.toByte()))
                nfcA.transceive(byteArrayOf(0xA2.toByte(), cfg0Page.toByte(), curCfg0[0], curCfg0[1], curCfg0[2], 0x04))
                stopAfterSingleOp()
                emitEvent(hashMapOf("event" to "op_success", "mode" to "set_password", "uidHex" to uidHex, "message" to "Hardware write password enabled from Page 04"))
            } else {
                val curCfg0 = nfcA.transceive(byteArrayOf(0x30.toByte(), cfg0Page.toByte()))
                nfcA.transceive(byteArrayOf(0xA2.toByte(), cfg0Page.toByte(), curCfg0[0], curCfg0[1], curCfg0[2], 0xFF.toByte()))
                stopAfterSingleOp()
                emitEvent(hashMapOf("event" to "op_success", "mode" to "remove_password", "uidHex" to uidHex, "message" to "Hardware password protection removed"))
            }
        } catch (e: Exception) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to (e.message ?: "Password command rejected")))
        } finally {
            try { nfcA.close() } catch (_: Exception) {}
        }
    }

    private fun performAdvancedCommand(tag: Tag) {
        val cmdBytes = parseHexString(pendingCommandHex)
        if (cmdBytes.isEmpty()) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Enter valid hex bytes (e.g. 60 or 30 00)"))
            return
        }
        val uidHex = formatColonHex(tag.id)
        val t0 = System.currentTimeMillis()
        try {
            val iso = IsoDep.get(tag)
            if (iso != null) {
                iso.connect()
                try {
                    val resp = iso.transceive(cmdBytes)
                    stopAfterSingleOp()
                    emitEvent(hashMapOf(
                        "event" to "advanced_response",
                        "tech" to "IsoDep",
                        "uidHex" to uidHex,
                        "txHex" to formatColonHex(cmdBytes),
                        "rxHex" to formatColonHex(resp),
                        "durationMs" to (System.currentTimeMillis() - t0)
                    ))
                    return
                } finally {
                    try { iso.close() } catch (_: Exception) {}
                }
            }
            val nfcA = NfcA.get(tag)
            if (nfcA != null) {
                nfcA.connect()
                try {
                    val resp = nfcA.transceive(cmdBytes)
                    stopAfterSingleOp()
                    emitEvent(hashMapOf(
                        "event" to "advanced_response",
                        "tech" to "NfcA",
                        "uidHex" to uidHex,
                        "txHex" to formatColonHex(cmdBytes),
                        "rxHex" to formatColonHex(resp),
                        "durationMs" to (System.currentTimeMillis() - t0)
                    ))
                    return
                } finally {
                    try { nfcA.close() } catch (_: Exception) {}
                }
            }
            val nfcV = NfcV.get(tag)
            if (nfcV != null) {
                nfcV.connect()
                try {
                    val resp = nfcV.transceive(cmdBytes)
                    stopAfterSingleOp()
                    emitEvent(hashMapOf(
                        "event" to "advanced_response",
                        "tech" to "NfcV",
                        "uidHex" to uidHex,
                        "txHex" to formatColonHex(cmdBytes),
                        "rxHex" to formatColonHex(resp),
                        "durationMs" to (System.currentTimeMillis() - t0)
                    ))
                    return
                } finally {
                    try { nfcV.close() } catch (_: Exception) {}
                }
            }
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "No IsoDep / NfcA / NfcV transceive interface on tag"))
        } catch (e: Exception) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to (e.message ?: "Command failed")))
        }
    }

    private fun performWriteDump(tag: Tag) {
        val rawBytes = parseHexString(pendingDumpHex)
        if (rawBytes.size < 4 || rawBytes.size % 4 != 0) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Dump hex must be a non-empty multiple of 4 bytes (pages start at 0x04)"))
            return
        }
        val uidHex = formatColonHex(tag.id)
        val nfcA = NfcA.get(tag)
        if (nfcA == null) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to "Page dump write requires ISO 14443-3A (Type 2) tag"))
            return
        }
        try {
            nfcA.connect()
            var page = 4
            var offset = 0
            while (offset + 4 <= rawBytes.size) {
                nfcA.transceive(
                    byteArrayOf(
                        0xA2.toByte(),
                        page.toByte(),
                        rawBytes[offset],
                        rawBytes[offset + 1],
                        rawBytes[offset + 2],
                        rawBytes[offset + 3]
                    )
                )
                page++
                offset += 4
            }
            stopAfterSingleOp()
            emitEvent(hashMapOf(
                "event" to "op_success",
                "mode" to "write_dump",
                "uidHex" to uidHex,
                "message" to "Wrote ${rawBytes.size / 4} user pages (${rawBytes.size} bytes) cleanly"
            ))
        } catch (e: Exception) {
            emitEvent(hashMapOf("event" to "op_error", "mode" to sessionMode, "error" to (e.message ?: "Dump write failed")))
        } finally {
            try { nfcA.close() } catch (_: Exception) {}
        }
    }

    private fun stopAfterSingleOp() {
        readerActive = false
        try {
            NfcAdapter.getDefaultAdapter(activity)?.disableReaderMode(activity)
        } catch (_: Exception) {}
    }

    private fun normalizePassword4Bytes(raw: String): ByteArray {
        val hexCandidate = parseHexString(raw)
        if (raw.contains(" ") || (raw.length == 8 && hexCandidate.size == 4 && raw.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' })) {
            return ByteArray(4) { idx -> if (idx < hexCandidate.size) hexCandidate[idx] else 0x00 }
        }
        val utf = raw.toByteArray(StandardCharsets.UTF_8)
        return ByteArray(4) { idx -> if (idx < utf.size) utf[idx] else 0x00 }
    }

    private fun parseHexString(hex: String): ByteArray {
        val clean = hex.replace(Regex("[^0-9a-fA-F]"), "")
        if (clean.length < 2 || clean.length % 2 != 0) return byteArrayOf()
        return ByteArray(clean.length / 2) { i ->
            clean.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
    }

    private fun formatColonHex(bytes: ByteArray?): String {
        if (bytes == null || bytes.isEmpty()) return "--"
        return bytes.joinToString(":") { String.format(Locale.US, "%02X", it.toInt() and 0xFF) }
    }

    private fun emitEvent(map: Map<String, Any?>) {
        activity.runOnUiThread {
            try {
                eventSink?.success(map)
            } catch (_: Exception) {}
        }
    }
}
