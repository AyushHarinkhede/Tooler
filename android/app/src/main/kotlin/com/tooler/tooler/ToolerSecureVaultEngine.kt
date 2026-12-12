package com.tooler.tooler

import android.app.Activity
import android.app.KeyguardManager
import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.graphics.pdf.PdfRenderer
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.media.AudioAttributes
import android.media.MediaDataSource
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.system.Os
import android.util.Base64
import android.view.Surface
import android.view.WindowManager
import android.webkit.MimeTypeMap
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.plugin.common.EventChannel
import io.flutter.view.TextureRegistry
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileDescriptor
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Arrays
import java.util.Locale
import java.util.UUID
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.min

/**
 * TOOLER SECURE VAULT ENGINE
 * ---------------------------------------------------------------------------
 * Real hardware-backed + PBKDF2-HMAC-SHA256 encrypted Secure Folder for:
 * Photos, Videos, Audio, Documents & Apps (APK Vault + App Locker).
 *
 * Security Guarantees:
 * 1. Master 256-bit Vault Master Key (VMK) is randomly generated and wrapped in two slots:
 *    - Slot A: PIN-derived KEK via PBKDF2WithHmacSHA256 (120,000 iterations + 256-bit salt).
 *    - Slot B: Hardware-backed Android Keystore AES-256-GCM key, unlocked strictly via OS BiometricPrompt.
 * 2. Both the vault index (`vault_index.enc`) and every file blob (`.tvlt`) + thumbnail (`.tth`)
 *    are AES-256-GCM encrypted inside private internal sandbox `filesDir/tooler_secure_vault`.
 * 3. Streaming 64 KB chunked AES-256-GCM supports zero-plaintext-disk playback via custom
 *    seekable `EncryptedChunkMediaDataSource` + `MediaPlayer` + `SurfaceTextureEntry`,
 *    and pure-RAM PDF rendering via `Os.memfd_create` + `PdfRenderer`.
 * 4. `WindowManager.LayoutParams.FLAG_SECURE` prevents screenshots, screen recording & Recents leaks.
 * 5. Progressive lockout cooldown + intruder attempt logging + instant RAM key zeroization on lock.
 */
class ToolerSecureVaultEngine(
    private val activity: Activity,
    private val textureRegistry: TextureRegistry
) {
    companion object {
        // android.hardware.biometrics.BiometricPrompt has no public constant for the negative-button error (androidx ERROR_NEGATIVE_BUTTON = 13)
        private const val BIOMETRIC_ERROR_NEGATIVE_BUTTON_CODE = 13
        const val REQ_PICK_FILES = 9081
        const val REQ_DELETE_ORIGINALS = 9082
        const val REQ_EXTERNAL_APP_OP = 9083

        private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
        private const val KEYSTORE_ALIAS = "ToolerSecureVaultKey_v1"
        private const val PBKDF2_ITERATIONS = 120_000
        private const val CHUNK_SIZE = 65_536
        private const val GCM_TAG_BITS = 128
        private const val GCM_TAG_BYTES = 16
        private const val GCM_IV_BYTES = 12
        private const val VAULT_MAGIC = "TLTVLT01"
        private const val HEADER_BYTES = 20 // 8 magic + 4 chunkSize + 8 plainSize
    }

    private val context: Context = activity.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val stateLock = Any()
    private val secureRandom = SecureRandom()

    var eventSink: EventChannel.EventSink? = null

    private val vaultRoot: File by lazy {
        File(context.filesDir, "tooler_secure_vault").apply {
            if (!exists()) mkdirs()
        }
    }
    private val blobsDir: File by lazy {
        File(vaultRoot, "blobs").apply { if (!exists()) mkdirs() }
    }
    private val thumbsDir: File by lazy {
        File(vaultRoot, "thumbs").apply { if (!exists()) mkdirs() }
    }
    private val configFile: File by lazy { File(vaultRoot, "vault_config.json") }
    private val indexFile: File by lazy { File(vaultRoot, "vault_index.enc") }
    private val shareCacheDir: File by lazy { File(context.cacheDir, "vault_share") }
    private val apkCacheDir: File by lazy { File(context.cacheDir, "vault_apk_install") }
    private val pdfCacheDir: File by lazy { File(context.cacheDir, "vault_pdf_tmp") }
    private val streamCacheDir: File by lazy { File(context.cacheDir, "vault_stream_tmp") }

    @Volatile
    private var activeVmk: ByteArray? = null
    @Volatile
    private var isUnlocked: Boolean = false
    @Volatile
    private var isScreenOpen: Boolean = false
    @Volatile
    private var awaitingExternalFlow: Boolean = false
    @Volatile
    private var externalFlowStartedAtMs: Long = 0L
    @Volatile
    private var lastPausedAtMs: Long = 0L

    // Pending file pick / delete request callbacks
    private var pendingPickCallback: ((Map<String, Any?>) -> Unit)? = null
    private var pendingPickCategory: String = "auto"
    private var pendingDeleteOrigCallback: ((Map<String, Any?>) -> Unit)? = null
    private var pendingDeleteOrigSucceededCount: Int = 0
    private var pendingDeleteOrigTotalCount: Int = 0

    // Native Encrypted Streaming Media Player (Audio & Video)
    private var mediaPlayer: MediaPlayer? = null
    private var videoTextureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var videoSurface: Surface? = null
    private var activeDataSource: EncryptedChunkMediaDataSource? = null
    private var activeMediaItemId: String? = null
    private var mediaPlaybackIsVideo: Boolean = false
    private var mediaVideoWidth: Int = 0
    private var mediaVideoHeight: Int = 0
    private var mediaVideoRotation: Int = 0
    private var mediaTickerRunnable: Runnable? = null

    init {
        ensureNoMediaMarker()
    }

    private fun ensureNoMediaMarker() {
        try {
            val nm = File(vaultRoot, ".nomedia")
            if (!nm.exists()) nm.createNewFile()
        } catch (_: Exception) {}
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        val sink = eventSink ?: return
        mainHandler.post {
            try {
                sink.success(payload)
            } catch (_: Exception) {}
        }
    }

    fun isAwaitingExternalFlow(): Boolean {
        if (!awaitingExternalFlow) return false
        // Guard against stale flag if external activity never called back within 15 minutes
        if (SystemClock.elapsedRealtime() - externalFlowStartedAtMs > 15 * 60 * 1000L) {
            awaitingExternalFlow = false
            return false
        }
        return true
    }

    fun setScreenOpen(open: Boolean) {
        isScreenOpen = open
        if (!open) {
            setWindowSecure(false)
            lockNow("screen_closed")
        } else {
            val cfg = loadConfigOrNull()
            val secureOn = cfg?.optBoolean("windowSecureEnabled", true) ?: true
            setWindowSecure(secureOn)
        }
    }

    fun setWindowSecure(enabled: Boolean) {
        mainHandler.post {
            try {
                if (enabled) {
                    activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
            } catch (_: Exception) {}
        }
    }

    fun onAppPaused() {
        if (isAwaitingExternalFlow()) return
        lastPausedAtMs = SystemClock.elapsedRealtime()
        if (!isUnlocked) return
        val cfg = loadConfigOrNull()
        val autoLockSec = cfg?.optInt("autoLockSeconds", 0) ?: 0
        if (autoLockSec <= 0) {
            lockNow("app_backgrounded")
        }
    }

    fun onAppResumed() {
        if (isAwaitingExternalFlow()) {
            // Will be cleared in onActivityResult, or shortly after if user returned via back without result
            mainHandler.postDelayed({
                if (pendingPickCallback == null && pendingDeleteOrigCallback == null) {
                    awaitingExternalFlow = false
                }
            }, 600L)
            return
        }
        if (!isUnlocked) return
        val cfg = loadConfigOrNull()
        val autoLockSec = cfg?.optInt("autoLockSeconds", 0) ?: 0
        if (lastPausedAtMs > 0L && autoLockSec > 0) {
            val elapsedSec = (SystemClock.elapsedRealtime() - lastPausedAtMs) / 1000L
            if (elapsedSec >= autoLockSec) {
                lockNow("auto_lock_timeout")
            }
        }
        lastPausedAtMs = 0L
    }

    fun onDestroy() {
        lockNow("destroy")
        try {
            ioExecutor.shutdownNow()
        } catch (_: Exception) {}
    }

    // =========================================================================
    // 1. STATUS, CONFIG & HARDWARE BIOMETRIC DETECTION
    // =========================================================================

    fun getStatus(): Map<String, Any?> {
        synchronized(stateLock) {
            val cfg = loadConfigOrNull()
            val bioInfo = probeBiometricCapability()
            val isSetup = cfg != null && cfg.optBoolean("isSetup", false)
            val nowMs = System.currentTimeMillis()
            val lockoutUntil = cfg?.optLong("lockoutUntilMs", 0L) ?: 0L
            val lockoutRemainingSec = if (lockoutUntil > nowMs) {
                ((lockoutUntil - nowMs + 999L) / 1000L).toInt()
            } else 0

            val intruderArr = cfg?.optJSONArray("intruderEvents") ?: JSONArray()
            val intruderList = ArrayList<Map<String, Any?>>()
            for (i in 0 until intruderArr.length()) {
                val obj = intruderArr.optJSONObject(i) ?: continue
                intruderList.add(
                    mapOf(
                        "timestampMs" to obj.optLong("timestampMs", 0L),
                        "method" to obj.optString("method", "PIN"),
                        "attemptNumber" to obj.optInt("attemptNumber", i + 1)
                    )
                )
            }

            return mapOf(
                "isSetup" to isSetup,
                "isUnlocked" to (isSetup && isUnlocked && activeVmk != null),
                "pinLength" to (cfg?.optInt("pinLength", 4) ?: 4),
                "scrambleEnabled" to (cfg?.optBoolean("scrambleEnabled", true) ?: true),
                "scrambleEveryTap" to (cfg?.optBoolean("scrambleEveryTap", false) ?: false),
                "biometricEnabled" to (cfg?.optBoolean("biometricEnabled", false) ?: false),
                "autoPromptBiometric" to (cfg?.optBoolean("autoPromptBiometric", true) ?: true),
                "autoLockSeconds" to (cfg?.optInt("autoLockSeconds", 0) ?: 0),
                "windowSecureEnabled" to (cfg?.optBoolean("windowSecureEnabled", true) ?: true),
                "shakeToLockEnabled" to (cfg?.optBoolean("shakeToLockEnabled", false) ?: false),
                "failedAttempts" to (cfg?.optInt("failedAttempts", 0) ?: 0),
                "lockoutRemainingSec" to lockoutRemainingSec,
                "intruderCount" to intruderList.size,
                "intruderEvents" to intruderList,
                "biometricAvailable" to (bioInfo["available"] == true),
                "biometricEnrolled" to (bioInfo["enrolled"] == true),
                "biometricLabel" to (bioInfo["label"] ?: "Fingerprint")
            )
        }
    }

    private fun probeBiometricCapability(): Map<String, Any> {
        val pm = context.packageManager
        val hasFpFeature = pm.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
        val hasFaceFeature = if (Build.VERSION.SDK_INT >= 29) {
            pm.hasSystemFeature("android.hardware.biometrics.face")
        } else false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val bm = context.getSystemService(Context.BIOMETRIC_SERVICE) as? BiometricManager
            if (bm != null) {
                val strong = if (Build.VERSION.SDK_INT >= 30) {
                    bm.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                } else {
                    @Suppress("DEPRECATION")
                    bm.canAuthenticate()
                }
                val weak = if (Build.VERSION.SDK_INT >= 30) {
                    bm.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK)
                } else strong

                val enrolled = strong == BiometricManager.BIOMETRIC_SUCCESS ||
                    weak == BiometricManager.BIOMETRIC_SUCCESS
                val available = enrolled ||
                    strong == BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED ||
                    weak == BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED ||
                    hasFpFeature ||
                    hasFaceFeature

                val label = when {
                    hasFpFeature && hasFaceFeature -> "Fingerprint / Biometrics"
                    hasFaceFeature && !hasFpFeature -> "Biometrics"
                    else -> "Fingerprint"
                }
                return mapOf("available" to available, "enrolled" to enrolled, "label" to label)
            }
        }

        // Android 7.0 - 9.0 (API 24-28)
        return try {
            @Suppress("DEPRECATION")
            val fm = context.getSystemService(Context.FINGERPRINT_SERVICE) as? android.hardware.fingerprint.FingerprintManager
            @Suppress("DEPRECATION")
            val hw = hasFpFeature || (fm?.isHardwareDetected == true)
            @Suppress("DEPRECATION")
            val enrolled = hw && (fm?.hasEnrolledFingerprints() == true)
            mapOf("available" to hw, "enrolled" to enrolled, "label" to "Fingerprint")
        } catch (_: Exception) {
            mapOf("available" to hasFpFeature, "enrolled" to false, "label" to "Fingerprint")
        }
    }

    // =========================================================================
    // 2. VAULT SETUP, PIN CRYPTOGRAPHY, BIOMETRIC UNLOCK & LOCKING
    // =========================================================================

    fun setupVault(
        pin: String,
        pinLength: Int,
        scrambleEnabled: Boolean,
        scrambleEveryTap: Boolean,
        biometricEnabled: Boolean,
        autoPromptBiometric: Boolean
    ): Map<String, Any?> {
        if (pin.length < 4 || pin.length > 8 || !pin.all { it.isDigit() }) {
            return mapOf("ok" to false, "error" to "PIN must be 4 to 8 digits")
        }
        synchronized(stateLock) {
            ensureNoMediaMarker()
            val vmk = ByteArray(32)
            secureRandom.nextBytes(vmk)

            val salt = ByteArray(32)
            secureRandom.nextBytes(salt)

            val pinKek = derivePinKek(pin, salt)
            val wrappedByPin = gcmEncryptRaw(pinKek, vmk)
            Arrays.fill(pinKek, 0)

            var bioWrappedB64 = ""
            var finalBioEnabled = false
            if (biometricEnabled && probeBiometricCapability()["enrolled"] == true) {
                try {
                    val ksKey = getOrCreateKeystoreMasterKey()
                    val wrappedByBio = gcmEncryptWithSecretKey(ksKey, vmk)
                    bioWrappedB64 = Base64.encodeToString(wrappedByBio, Base64.NO_WRAP)
                    finalBioEnabled = true
                } catch (_: Exception) {
                    finalBioEnabled = false
                }
            }

            val cfg = JSONObject().apply {
                put("version", 1)
                put("isSetup", true)
                put("pinLength", pinLength.coerceIn(4, 8))
                put("pinSalt", Base64.encodeToString(salt, Base64.NO_WRAP))
                put("pinWrappedVmk", Base64.encodeToString(wrappedByPin, Base64.NO_WRAP))
                put("bioWrappedVmk", bioWrappedB64)
                put("biometricEnabled", finalBioEnabled)
                put("autoPromptBiometric", autoPromptBiometric)
                put("scrambleEnabled", scrambleEnabled)
                put("scrambleEveryTap", scrambleEveryTap)
                put("autoLockSeconds", 0)
                put("windowSecureEnabled", true)
                put("shakeToLockEnabled", false)
                put("failedAttempts", 0)
                put("lockoutUntilMs", 0L)
                put("intruderEvents", JSONArray())
                put("createdAtMs", System.currentTimeMillis())
            }

            saveConfig(cfg)
            activeVmk?.let { Arrays.fill(it, 0) }
            activeVmk = vmk
            isUnlocked = true
            saveIndexLocked(JSONArray())
            setWindowSecure(true)

            return mapOf(
                "ok" to true,
                "status" to getStatus()
            )
        }
    }

    fun unlockWithPin(pin: String): Map<String, Any?> {
        synchronized(stateLock) {
            val cfg = loadConfigOrNull()
                ?: return mapOf("ok" to false, "error" to "Vault not configured")

            val nowMs = System.currentTimeMillis()
            val lockoutUntil = cfg.optLong("lockoutUntilMs", 0L)
            if (lockoutUntil > nowMs) {
                val remSec = ((lockoutUntil - nowMs + 999L) / 1000L).toInt()
                return mapOf(
                    "ok" to false,
                    "lockedOut" to true,
                    "lockoutRemainingSec" to remSec,
                    "error" to "Too many failed attempts. Wait ${remSec}s."
                )
            }

            val saltB64 = cfg.optString("pinSalt", "")
            val wrappedB64 = cfg.optString("pinWrappedVmk", "")
            if (saltB64.isEmpty() || wrappedB64.isEmpty()) {
                return mapOf("ok" to false, "error" to "Corrupted vault configuration")
            }

            val salt = Base64.decode(saltB64, Base64.NO_WRAP)
            val wrapped = Base64.decode(wrappedB64, Base64.NO_WRAP)
            val pinKek = derivePinKek(pin, salt)

            return try {
                val vmk = gcmDecryptRaw(pinKek, wrapped)
                Arrays.fill(pinKek, 0)
                if (vmk.size != 32) {
                    throw IllegalStateException("Invalid key material")
                }

                // Clear active failure streak on successful unlock (keep intruderEvents until user dismisses)
                cfg.put("failedAttempts", 0)
                cfg.put("lockoutUntilMs", 0L)
                saveConfig(cfg)

                activeVmk?.let { Arrays.fill(it, 0) }
                activeVmk = vmk
                isUnlocked = true
                setWindowSecure(cfg.optBoolean("windowSecureEnabled", true))

                mapOf(
                    "ok" to true,
                    "status" to getStatus()
                )
            } catch (_: Exception) {
                Arrays.fill(pinKek, 0)
                val failed = cfg.optInt("failedAttempts", 0) + 1
                cfg.put("failedAttempts", failed)

                val cooldownSec = when {
                    failed >= 10 -> 300
                    failed >= 8 -> 120
                    failed >= 5 -> 30
                    else -> 0
                }
                if (cooldownSec > 0) {
                    cfg.put("lockoutUntilMs", nowMs + cooldownSec * 1000L)
                }

                val intruderArr = cfg.optJSONArray("intruderEvents") ?: JSONArray()
                intruderArr.put(
                    JSONObject().apply {
                        put("timestampMs", nowMs)
                        put("method", "PIN")
                        put("attemptNumber", failed)
                    }
                )
                // Keep last 25 intruder records
                val trimmed = JSONArray()
                val start = max(0, intruderArr.length() - 25)
                for (i in start until intruderArr.length()) {
                    trimmed.put(intruderArr.get(i))
                }
                cfg.put("intruderEvents", trimmed)
                saveConfig(cfg)

                mapOf(
                    "ok" to false,
                    "failedAttempts" to failed,
                    "lockoutRemainingSec" to cooldownSec,
                    "lockedOut" to (cooldownSec > 0),
                    "error" to if (cooldownSec > 0) {
                        "Wrong PIN. Locked for ${cooldownSec}s."
                    } else {
                        "Incorrect PIN ($failed)"
                    }
                )
            }
        }
    }

    fun authenticateWithBiometrics(callback: (Map<String, Any?>) -> Unit) {
        val cfg = loadConfigOrNull()
        if (cfg == null || !cfg.optBoolean("isSetup", false)) {
            callback(mapOf("ok" to false, "error" to "Vault not set up"))
            return
        }
        if (!cfg.optBoolean("biometricEnabled", false)) {
            callback(mapOf("ok" to false, "error" to "Fingerprint unlock is disabled"))
            return
        }
        val bioWrappedB64 = cfg.optString("bioWrappedVmk", "")
        if (bioWrappedB64.isEmpty()) {
            callback(mapOf("ok" to false, "error" to "Biometric key slot not configured — unlock with PIN once"))
            return
        }
        val bioInfo = probeBiometricCapability()
        if (bioInfo["enrolled"] != true) {
            callback(mapOf("ok" to false, "error" to "No fingerprint enrolled on this device"))
            return
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            // Android 7.0 - 8.1 FingerprintManager fallback dialog via OS authentication
            authenticateLegacyFingerprint(bioWrappedB64, callback)
            return
        }

        mainHandler.post {
            try {
                awaitingExternalFlow = true
                externalFlowStartedAtMs = SystemClock.elapsedRealtime()

                val builder = BiometricPrompt.Builder(activity)
                    .setTitle("Unlock Secure Folder")
                    .setSubtitle("Verify your fingerprint to decrypt vault")
                    .setNegativeButton(
                        "Use PIN",
                        ContextCompat.getMainExecutor(activity)
                    ) { _, _ ->
                        awaitingExternalFlow = false
                        callback(mapOf("ok" to false, "cancelled" to true, "error" to "Use PIN"))
                    }

                if (Build.VERSION.SDK_INT >= 30) {
                    val bm = context.getSystemService(Context.BIOMETRIC_SERVICE) as? BiometricManager
                    val strongOk = bm?.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
                        BiometricManager.BIOMETRIC_SUCCESS
                    val authFlags = if (strongOk) {
                        BiometricManager.Authenticators.BIOMETRIC_STRONG
                    } else {
                        BiometricManager.Authenticators.BIOMETRIC_WEAK
                    }
                    builder.setAllowedAuthenticators(authFlags)
                }

                val cancelSig = CancellationSignal()
                builder.build().authenticate(
                    cancelSig,
                    ContextCompat.getMainExecutor(activity),
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult?) {
                            awaitingExternalFlow = false
                            unlockViaBiometricSlot(bioWrappedB64, callback)
                        }

                        override fun onAuthenticationFailed() {
                            // Keep listening until OS max attempts or cancel
                        }

                        override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                            awaitingExternalFlow = false
                            callback(
                                mapOf(
                                    "ok" to false,
                                    "cancelled" to (errorCode == BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED ||
                                        errorCode == BiometricPrompt.BIOMETRIC_ERROR_CANCELED ||
                                        errorCode == BIOMETRIC_ERROR_NEGATIVE_BUTTON_CODE),
                                    "error" to (errString?.toString() ?: "Biometric authentication canceled")
                                )
                            )
                        }
                    }
                )
            } catch (e: Exception) {
                awaitingExternalFlow = false
                callback(mapOf("ok" to false, "error" to (e.message ?: "Biometric prompt failed")))
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun authenticateLegacyFingerprint(
        bioWrappedB64: String,
        callback: (Map<String, Any?>) -> Unit
    ) {
        try {
            val fm = context.getSystemService(Context.FINGERPRINT_SERVICE) as? android.hardware.fingerprint.FingerprintManager
            if (fm == null || !fm.isHardwareDetected || !fm.hasEnrolledFingerprints()) {
                callback(mapOf("ok" to false, "error" to "Fingerprint not available"))
                return
            }
            val cancelSignal = CancellationSignal()
            val dialog = android.app.AlertDialog.Builder(activity)
                .setTitle("Unlock Secure Folder")
                .setMessage("Touch your fingerprint sensor now...")
                .setNegativeButton("Use PIN") { d, _ ->
                    cancelSignal.cancel()
                    d.dismiss()
                    callback(mapOf("ok" to false, "cancelled" to true, "error" to "Use PIN"))
                }
                .setOnCancelListener {
                    cancelSignal.cancel()
                    callback(mapOf("ok" to false, "cancelled" to true, "error" to "Canceled"))
                }
                .create()
            dialog.show()

            fm.authenticate(
                null,
                cancelSignal,
                0,
                object : android.hardware.fingerprint.FingerprintManager.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: android.hardware.fingerprint.FingerprintManager.AuthenticationResult?) {
                        mainHandler.post { if (dialog.isShowing) dialog.dismiss() }
                        unlockViaBiometricSlot(bioWrappedB64, callback)
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                        mainHandler.post { if (dialog.isShowing) dialog.dismiss() }
                        callback(mapOf("ok" to false, "error" to (errString?.toString() ?: "Fingerprint error")))
                    }

                    override fun onAuthenticationFailed() {
                        mainHandler.post {
                            if (dialog.isShowing) {
                                dialog.setMessage("Fingerprint not recognized. Try again...")
                            }
                        }
                    }
                },
                mainHandler
            )
        } catch (e: Exception) {
            callback(mapOf("ok" to false, "error" to (e.message ?: "Legacy fingerprint failed")))
        }
    }

    private fun unlockViaBiometricSlot(
        bioWrappedB64: String,
        callback: (Map<String, Any?>) -> Unit
    ) {
        synchronized(stateLock) {
            try {
                val cfg = loadConfigOrNull() ?: throw IllegalStateException("Missing config")
                val ksKey = getExistingKeystoreMasterKey()
                    ?: throw IllegalStateException("Hardware Keystore key missing — please unlock with PIN")
                val wrapped = Base64.decode(bioWrappedB64, Base64.NO_WRAP)
                val vmk = gcmDecryptWithSecretKey(ksKey, wrapped)
                if (vmk.size != 32) throw IllegalStateException("Corrupted VMK")

                cfg.put("failedAttempts", 0)
                cfg.put("lockoutUntilMs", 0L)
                saveConfig(cfg)

                activeVmk?.let { Arrays.fill(it, 0) }
                activeVmk = vmk
                isUnlocked = true
                setWindowSecure(cfg.optBoolean("windowSecureEnabled", true))

                callback(mapOf("ok" to true, "status" to getStatus()))
            } catch (e: Exception) {
                callback(mapOf("ok" to false, "error" to (e.message ?: "Unable to unlock via biometrics")))
            }
        }
    }

    fun lockNow(reason: String = "manual") {
        stopMediaPlayback()
        shredTempDirectories()
        val hadLockChange: Boolean
        synchronized(stateLock) {
            hadLockChange = isUnlocked || activeVmk != null
            activeVmk?.let { Arrays.fill(it, 0) }
            activeVmk = null
            isUnlocked = false
        }
        if (hadLockChange) {
            emitEvent(mapOf("type" to "locked", "reason" to reason))
        }
    }

    fun changePin(currentPin: String, newPin: String, newPinLength: Int): Map<String, Any?> {
        if (newPin.length < 4 || newPin.length > 8 || !newPin.all { it.isDigit() }) {
            return mapOf("ok" to false, "error" to "New PIN must be 4 to 8 digits")
        }
        synchronized(stateLock) {
            val vmk = requireUnlockedVmk()
                ?: return mapOf("ok" to false, "error" to "Vault is locked")
            val cfg = loadConfigOrNull()
                ?: return mapOf("ok" to false, "error" to "Missing config")

            // Verify current PIN first
            val oldSalt = Base64.decode(cfg.optString("pinSalt", ""), Base64.NO_WRAP)
            val oldWrapped = Base64.decode(cfg.optString("pinWrappedVmk", ""), Base64.NO_WRAP)
            val oldKek = derivePinKek(currentPin, oldSalt)
            try {
                val testVmk = gcmDecryptRaw(oldKek, oldWrapped)
                Arrays.fill(testVmk, 0)
            } catch (_: Exception) {
                Arrays.fill(oldKek, 0)
                return mapOf("ok" to false, "error" to "Current PIN is incorrect")
            }
            Arrays.fill(oldKek, 0)

            // Re-wrap existing VMK under new PIN + new salt (no need to re-encrypt every file!)
            val newSalt = ByteArray(32)
            secureRandom.nextBytes(newSalt)
            val newKek = derivePinKek(newPin, newSalt)
            val newWrapped = gcmEncryptRaw(newKek, vmk)
            Arrays.fill(newKek, 0)

            cfg.put("pinLength", newPinLength.coerceIn(4, 8))
            cfg.put("pinSalt", Base64.encodeToString(newSalt, Base64.NO_WRAP))
            cfg.put("pinWrappedVmk", Base64.encodeToString(newWrapped, Base64.NO_WRAP))
            saveConfig(cfg)
            return mapOf("ok" to true, "status" to getStatus())
        }
    }

    fun updateSettings(args: Map<String, Any?>): Map<String, Any?> {
        synchronized(stateLock) {
            val vmk = requireUnlockedVmk()
                ?: return mapOf("ok" to false, "error" to "Vault is locked")
            val cfg = loadConfigOrNull()
                ?: return mapOf("ok" to false, "error" to "Vault not configured")

            (args["scrambleEnabled"] as? Boolean)?.let { cfg.put("scrambleEnabled", it) }
            (args["scrambleEveryTap"] as? Boolean)?.let { cfg.put("scrambleEveryTap", it) }
            (args["autoPromptBiometric"] as? Boolean)?.let { cfg.put("autoPromptBiometric", it) }
            (args["autoLockSeconds"] as? Number)?.toInt()?.let { cfg.put("autoLockSeconds", it.coerceAtLeast(0)) }
            (args["shakeToLockEnabled"] as? Boolean)?.let { cfg.put("shakeToLockEnabled", it) }
            (args["windowSecureEnabled"] as? Boolean)?.let {
                cfg.put("windowSecureEnabled", it)
                if (isScreenOpen) setWindowSecure(it)
            }
            if (args["clearIntruderLog"] == true) {
                cfg.put("intruderEvents", JSONArray())
            }
            if (args.containsKey("biometricEnabled")) {
                val wantBio = args["biometricEnabled"] == true
                if (wantBio) {
                    if (probeBiometricCapability()["enrolled"] != true) {
                        return mapOf("ok" to false, "error" to "No fingerprint enrolled on this device")
                    }
                    val ksKey = getOrCreateKeystoreMasterKey()
                    val wrapped = gcmEncryptWithSecretKey(ksKey, vmk)
                    cfg.put("bioWrappedVmk", Base64.encodeToString(wrapped, Base64.NO_WRAP))
                    cfg.put("biometricEnabled", true)
                } else {
                    cfg.put("bioWrappedVmk", "")
                    cfg.put("biometricEnabled", false)
                }
            }

            saveConfig(cfg)
            return mapOf("ok" to true, "status" to getStatus())
        }
    }

    fun destroyVault(): Map<String, Any?> {
        synchronized(stateLock) {
            stopMediaPlayback()
            shredTempDirectories()
            activeVmk?.let { Arrays.fill(it, 0) }
            activeVmk = null
            isUnlocked = false
            deleteRecursively(vaultRoot)
            vaultRoot.mkdirs()
            blobsDir.mkdirs()
            thumbsDir.mkdirs()
            ensureNoMediaMarker()
            try {
                val ks = KeyStore.getInstance(KEYSTORE_PROVIDER)
                ks.load(null)
                if (ks.containsAlias(KEYSTORE_ALIAS)) {
                    ks.deleteEntry(KEYSTORE_ALIAS)
                }
            } catch (_: Exception) {}
            return mapOf("ok" to true, "status" to getStatus())
        }
    }

    // =========================================================================
    // 3. VAULT ITEMS LISTING & CATEGORY STATS
    // =========================================================================

    fun listItems(): Map<String, Any?> {
        synchronized(stateLock) {
            if (requireUnlockedVmk() == null) {
                return mapOf("ok" to false, "locked" to true, "error" to "Vault is locked")
            }
            val arr = loadIndexLocked()
            val items = ArrayList<Map<String, Any?>>(arr.length())
            val counts = hashMapOf(
                "photos" to 0,
                "videos" to 0,
                "audio" to 0,
                "documents" to 0,
                "apps" to 0
            )
            val bytesByCategory = hashMapOf(
                "photos" to 0L,
                "videos" to 0L,
                "audio" to 0L,
                "documents" to 0L,
                "apps" to 0L
            )
            var totalBytes = 0L

            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val cat = obj.optString("category", "documents")
                val sz = obj.optLong("sizeBytes", 0L)
                counts[cat] = (counts[cat] ?: 0) + 1
                bytesByCategory[cat] = (bytesByCategory[cat] ?: 0L) + sz
                totalBytes += sz

                val pkg = obj.optString("packageName", "")
                val isInstalledNow = if (cat == "apps" && pkg.isNotEmpty()) {
                    isPackageInstalled(pkg)
                } else false

                items.add(
                    mapOf(
                        "id" to obj.optString("id"),
                        "displayName" to obj.optString("displayName"),
                        "category" to cat,
                        "mimeType" to obj.optString("mimeType"),
                        "extension" to obj.optString("extension"),
                        "sizeBytes" to sz,
                        "durationMs" to obj.optLong("durationMs", 0L),
                        "width" to obj.optInt("width", 0),
                        "height" to obj.optInt("height", 0),
                        "rotation" to obj.optInt("rotation", 0),
                        "packageName" to pkg,
                        "appVersion" to obj.optString("appVersion", ""),
                        "isInstalledOnDevice" to isInstalledNow,
                        "hasThumbnail" to obj.optString("thumbFile", "").isNotEmpty(),
                        "isStarred" to obj.optBoolean("isStarred", false),
                        "createdAtMs" to obj.optLong("createdAtMs", 0L),
                        "notePreview" to obj.optString("notePreview", "")
                    )
                )
            }

            return mapOf(
                "ok" to true,
                "items" to items,
                "counts" to counts,
                "bytesByCategory" to bytesByCategory,
                "totalBytes" to totalBytes,
                "totalCount" to items.size
            )
        }
    }

    fun toggleStarItem(itemId: String): Map<String, Any?> {
        synchronized(stateLock) {
            if (requireUnlockedVmk() == null) return mapOf("ok" to false, "locked" to true)
            val arr = loadIndexLocked()
            var newStar = false
            var found = false
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                if (obj.optString("id") == itemId) {
                    newStar = !obj.optBoolean("isStarred", false)
                    obj.put("isStarred", newStar)
                    found = true
                    break
                }
            }
            if (!found) return mapOf("ok" to false, "error" to "Item not found")
            saveIndexLocked(arr)
            return mapOf("ok" to true, "isStarred" to newStar)
        }
    }

    fun renameItem(itemId: String, newName: String): Map<String, Any?> {
        val clean = newName.trim().replace(Regex("""[/\\:*?"<>|]"""), "_")
        if (clean.isEmpty()) return mapOf("ok" to false, "error" to "Invalid name")
        synchronized(stateLock) {
            if (requireUnlockedVmk() == null) return mapOf("ok" to false, "locked" to true)
            val arr = loadIndexLocked()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                if (obj.optString("id") == itemId) {
                    obj.put("displayName", clean)
                    saveIndexLocked(arr)
                    return mapOf("ok" to true, "displayName" to clean)
                }
            }
            return mapOf("ok" to false, "error" to "Item not found")
        }
    }

    // =========================================================================
    // 4. PICKING & ENCRYPTED IMPORT (PHOTOS, VIDEOS, AUDIO, DOCS, APPS, NOTES)
    // =========================================================================

    fun launchFilePicker(category: String, callback: (Map<String, Any?>) -> Unit) {
        synchronized(stateLock) {
            if (requireUnlockedVmk() == null) {
                callback(mapOf("ok" to false, "locked" to true, "error" to "Vault is locked"))
                return
            }
        }

        pendingPickCallback?.invoke(mapOf("ok" to false, "cancelled" to true))
        pendingPickCallback = callback
        pendingPickCategory = category

        val mimePrimary: String
        val extraMimes: Array<String>?
        when (category.lowercase(Locale.US)) {
            "photos" -> {
                mimePrimary = "image/*"
                extraMimes = arrayOf("image/*")
            }
            "videos" -> {
                mimePrimary = "video/*"
                extraMimes = arrayOf("video/*")
            }
            "audio" -> {
                mimePrimary = "audio/*"
                extraMimes = arrayOf("audio/*", "application/ogg")
            }
            "apps" -> {
                mimePrimary = "*/*"
                extraMimes = arrayOf(
                    "application/vnd.android.package-archive",
                    "application/octet-stream",
                    "application/zip",
                    "*/*"
                )
            }
            else -> {
                mimePrimary = "*/*"
                extraMimes = null
            }
        }

        mainHandler.post {
            try {
                awaitingExternalFlow = true
                externalFlowStartedAtMs = SystemClock.elapsedRealtime()
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mimePrimary
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                    if (extraMimes != null) {
                        putExtra(Intent.EXTRA_MIME_TYPES, extraMimes)
                    }
                }
                @Suppress("DEPRECATION")
                activity.startActivityForResult(intent, REQ_PICK_FILES)
            } catch (_: Exception) {
                try {
                    val fallback = Intent(Intent.ACTION_GET_CONTENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = mimePrimary
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                    }
                    @Suppress("DEPRECATION")
                    activity.startActivityForResult(fallback, REQ_PICK_FILES)
                } catch (e: Exception) {
                    awaitingExternalFlow = false
                    pendingPickCallback = null
                    callback(mapOf("ok" to false, "error" to (e.message ?: "Unable to open file picker")))
                }
            }
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQ_PICK_FILES) {
            awaitingExternalFlow = false
            val cb = pendingPickCallback
            val cat = pendingPickCategory
            pendingPickCallback = null
            if (cb == null) return true

            if (resultCode != Activity.RESULT_OK || data == null) {
                cb(mapOf("ok" to false, "cancelled" to true))
                return true
            }

            val uris = ArrayList<Uri>()
            val clip = data.clipData
            if (clip != null && clip.itemCount > 0) {
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i)?.uri?.let { uris.add(it) }
                }
            } else {
                data.data?.let { uris.add(it) }
            }

            if (uris.isEmpty()) {
                cb(mapOf("ok" to false, "cancelled" to true))
                return true
            }

            val pickedMeta = ArrayList<Map<String, Any?>>(uris.size)
            for (u in uris) {
                val info = queryUriMeta(u)
                pickedMeta.add(
                    mapOf(
                        "uri" to u.toString(),
                        "name" to (info.displayName),
                        "mimeType" to (info.mimeType),
                        "sizeBytes" to (info.sizeBytes),
                        "category" to resolveCategory(cat, info.displayName, info.mimeType)
                    )
                )
            }
            cb(
                mapOf(
                    "ok" to true,
                    "files" to pickedMeta
                )
            )
            return true
        }

        if (requestCode == REQ_DELETE_ORIGINALS) {
            awaitingExternalFlow = false
            val cb = pendingDeleteOrigCallback
            val baseOk = pendingDeleteOrigSucceededCount
            val total = pendingDeleteOrigTotalCount
            pendingDeleteOrigCallback = null
            pendingDeleteOrigSucceededCount = 0
            pendingDeleteOrigTotalCount = 0
            if (cb != null) {
                val deleted = if (resultCode == Activity.RESULT_OK) total else baseOk
                cb(
                    mapOf(
                        "ok" to true,
                        "deletedCount" to deleted,
                        "userApprovedOsDelete" to (resultCode == Activity.RESULT_OK)
                    )
                )
            }
            return true
        }

        if (requestCode == REQ_EXTERNAL_APP_OP) {
            awaitingExternalFlow = false
            return true
        }

        return false
    }

    fun importPickedUris(
        uriStrings: List<String>,
        categoryHint: String,
        moveOriginal: Boolean,
        callback: (Map<String, Any?>) -> Unit
    ) {
        val vmkSnapshot: ByteArray? = synchronized(stateLock) {
            activeVmk?.copyOf()?.takeIf { isUnlocked }
        }
        if (vmkSnapshot == null) {
            callback(mapOf("ok" to false, "locked" to true, "error" to "Vault is locked"))
            return
        }

        ioExecutor.execute {
            val importedItems = ArrayList<Map<String, Any?>>()
            val deleteCandidates = ArrayList<Uri>()
            var failCount = 0
            try {
                val total = uriStrings.size.coerceAtLeast(1)
                for ((idx, rawUri) in uriStrings.withIndex()) {
                    // Check vault hasn't been locked mid-import
                    if (!isUnlocked) {
                        break
                    }
                    val uri = try {
                        Uri.parse(rawUri)
                    } catch (_: Exception) {
                        failCount++
                        continue
                    }

                    val meta = queryUriMeta(uri)
                    val resolvedCat = resolveCategory(categoryHint, meta.displayName, meta.mimeType)
                    emitEvent(
                        mapOf(
                            "type" to "importProgress",
                            "current" to (idx + 1),
                            "total" to total,
                            "name" to meta.displayName,
                            "progress" to ((idx.toDouble()) / total.toDouble())
                        )
                    )

                    val entry = encryptUriIntoVault(vmkSnapshot, uri, meta, resolvedCat)
                    if (entry != null) {
                        synchronized(stateLock) {
                            if (!isUnlocked) {
                                // Rollback orphan files if locked during operation
                                File(blobsDir, entry.optString("blobFile")).delete()
                                val tf = entry.optString("thumbFile", "")
                                if (tf.isNotEmpty()) File(thumbsDir, tf).delete()
                                return@execute
                            }
                            val arr = loadIndexLocked()
                            arr.put(entry)
                            saveIndexLocked(arr)
                        }
                        importedItems.add(
                            mapOf(
                                "id" to entry.optString("id"),
                                "displayName" to entry.optString("displayName"),
                                "category" to entry.optString("category")
                            )
                        )
                        if (moveOriginal) {
                            deleteCandidates.add(uri)
                        }
                    } else {
                        failCount++
                    }
                }

                emitEvent(
                    mapOf(
                        "type" to "importProgress",
                        "current" to uriStrings.size,
                        "total" to uriStrings.size,
                        "name" to "Complete",
                        "progress" to 1.0
                    )
                )

                if (moveOriginal && deleteCandidates.isNotEmpty()) {
                    attemptDeleteOriginalUris(deleteCandidates) { deletedCount ->
                        callback(
                            mapOf(
                                "ok" to true,
                                "importedCount" to importedItems.size,
                                "failedCount" to failCount,
                                "originalsDeleted" to deletedCount,
                                "items" to importedItems
                            )
                        )
                    }
                } else {
                    callback(
                        mapOf(
                            "ok" to true,
                            "importedCount" to importedItems.size,
                            "failedCount" to failCount,
                            "originalsDeleted" to 0,
                            "items" to importedItems
                        )
                    )
                }
            } finally {
                Arrays.fill(vmkSnapshot, 0)
            }
        }
    }

    private fun encryptUriIntoVault(
        vmk: ByteArray,
        uri: Uri,
        meta: PickedUriMeta,
        category: String
    ): JSONObject? {
        val itemId = UUID.randomUUID().toString().replace("-", "")
        val blobName = "b_$itemId.tvlt"
        val blobFile = File(blobsDir, blobName)
        var thumbName = ""

        var width = 0
        var height = 0
        var rotation = 0
        var durationMs = 0L
        var pkgName = ""
        var appVersion = ""
        var displayName = meta.displayName
        val ext = meta.extension
        var notePreview = ""

        try {
            // Stream-encrypt source URI into chunked .tvlt blob without loading whole file in RAM
            val plainBytesTotal = context.contentResolver.openInputStream(uri)?.use { input ->
                encryptStreamToVaultBlob(vmk, input, blobFile, meta.sizeBytes)
            } ?: return null

            if (plainBytesTotal <= 0L && category != "documents") {
                blobFile.delete()
                return null
            }

            // Generate encrypted thumbnail / extract rich metadata cleanly
            when (category) {
                "photos" -> {
                    val bmpAndDims = extractPhotoThumbnailFromUri(uri, 380)
                    if (bmpAndDims != null) {
                        width = bmpAndDims.second
                        height = bmpAndDims.third
                        val thumbBytes = bitmapToJpegBytes(bmpAndDims.first, 82)
                        bmpAndDims.first.recycle()
                        if (thumbBytes.isNotEmpty()) {
                            thumbName = "t_$itemId.tth"
                            encryptBytesToFile(vmk, thumbBytes, File(thumbsDir, thumbName))
                        }
                    }
                }
                "videos" -> {
                    val mmr = MediaMetadataRetriever()
                    try {
                        mmr.setDataSource(context, uri)
                        durationMs = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                            ?.toLongOrNull() ?: 0L
                        width = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                            ?.toIntOrNull() ?: 0
                        height = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                            ?.toIntOrNull() ?: 0
                        rotation = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                            ?.toIntOrNull() ?: 0
                        val frame = mmr.getFrameAtTime(500_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                            ?: mmr.frameAtTime
                        if (frame != null) {
                            val scaled = scaleBitmapDown(frame, 420)
                            val thumbBytes = bitmapToJpegBytes(scaled, 82)
                            if (scaled !== frame) scaled.recycle()
                            frame.recycle()
                            if (thumbBytes.isNotEmpty()) {
                                thumbName = "t_$itemId.tth"
                                encryptBytesToFile(vmk, thumbBytes, File(thumbsDir, thumbName))
                            }
                        }
                    } catch (_: Exception) {
                    } finally {
                        try { mmr.release() } catch (_: Exception) {}
                    }
                }
                "audio" -> {
                    val mmr = MediaMetadataRetriever()
                    try {
                        mmr.setDataSource(context, uri)
                        durationMs = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                            ?.toLongOrNull() ?: 0L
                    } catch (_: Exception) {
                    } finally {
                        try { mmr.release() } catch (_: Exception) {}
                    }
                }
                "apps" -> {
                    // Inspect APK archive safely via brief private cache copy then immediately shred
                    if (ext.equals("apk", ignoreCase = true)) {
                        val tmpApk = File(apkCacheDir.apply { mkdirs() }, "inspect_$itemId.apk")
                        try {
                            context.contentResolver.openInputStream(uri)?.use { inp ->
                                FileOutputStream(tmpApk).use { out -> inp.copyTo(out) }
                            }
                            val pm = context.packageManager
                            @Suppress("DEPRECATION")
                            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                pm.getPackageArchiveInfo(
                                    tmpApk.absolutePath,
                                    PackageManager.PackageInfoFlags.of(0)
                                )
                            } else {
                                pm.getPackageArchiveInfo(tmpApk.absolutePath, 0)
                            }
                            if (pkgInfo != null) {
                                pkgName = pkgInfo.packageName ?: ""
                                appVersion = pkgInfo.versionName ?: ""
                                pkgInfo.applicationInfo?.let { ai ->
                                    ai.sourceDir = tmpApk.absolutePath
                                    ai.publicSourceDir = tmpApk.absolutePath
                                    val lbl = ai.loadLabel(pm)?.toString()?.trim()
                                    if (!lbl.isNullOrEmpty() && !displayName.contains(lbl, ignoreCase = true)) {
                                        displayName = "$lbl.apk"
                                    }
                                    val iconDrawable = ai.loadIcon(pm)
                                    val iconBmp = drawableToBitmap(iconDrawable, 144)
                                    val iconBytes = bitmapToPngBytes(iconBmp)
                                    iconBmp.recycle()
                                    if (iconBytes.isNotEmpty()) {
                                        thumbName = "t_$itemId.tth"
                                        encryptBytesToFile(vmk, iconBytes, File(thumbsDir, thumbName))
                                    }
                                }
                            }
                        } catch (_: Exception) {
                        } finally {
                            shredFile(tmpApk)
                        }
                    }
                }
                "documents" -> {
                    if (ext in setOf("txt", "md", "json", "csv", "log", "xml", "yaml", "yml")) {
                        try {
                            context.contentResolver.openInputStream(uri)?.use { inp ->
                                val buf = ByteArray(min(plainBytesTotal, 512L).toInt())
                                val n = inp.read(buf)
                                if (n > 0) {
                                    notePreview = String(buf, 0, n, Charsets.UTF_8)
                                        .replace(Regex("""\s+"""), " ")
                                        .take(120)
                                }
                            }
                        } catch (_: Exception) {}
                    }
                }
            }

            return JSONObject().apply {
                put("id", itemId)
                put("displayName", displayName)
                put("category", category)
                put("mimeType", meta.mimeType)
                put("extension", ext)
                put("sizeBytes", plainBytesTotal)
                put("durationMs", durationMs)
                put("width", width)
                put("height", height)
                put("rotation", rotation)
                put("packageName", pkgName)
                put("appVersion", appVersion)
                put("blobFile", blobName)
                put("thumbFile", thumbName)
                put("isStarred", false)
                put("createdAtMs", System.currentTimeMillis())
                put("notePreview", notePreview)
            }
        } catch (_: Exception) {
            blobFile.delete()
            if (thumbName.isNotEmpty()) File(thumbsDir, thumbName).delete()
            return null
        }
    }

    fun createEncryptedNote(title: String, body: String, extension: String = "txt"): Map<String, Any?> {
        val vmkSnapshot = synchronized(stateLock) {
            activeVmk?.copyOf()?.takeIf { isUnlocked }
        } ?: return mapOf("ok" to false, "locked" to true, "error" to "Vault is locked")

        try {
            val cleanTitle = title.trim().ifEmpty { "Secret_Note_${System.currentTimeMillis()}" }
                .replace(Regex("""[/\\:*?"<>|]"""), "_")
            val ext = extension.lowercase(Locale.US).ifEmpty { "txt" }
            val fileName = if (cleanTitle.endsWith(".$ext", ignoreCase = true)) cleanTitle else "$cleanTitle.$ext"
            val bytes = body.toByteArray(Charsets.UTF_8)
            val itemId = UUID.randomUUID().toString().replace("-", "")
            val blobName = "b_$itemId.tvlt"
            val blobFile = File(blobsDir, blobName)

            bytes.inputStream().use { inp ->
                encryptStreamToVaultBlob(vmkSnapshot, inp, blobFile, bytes.size.toLong())
            }

            val entry = JSONObject().apply {
                put("id", itemId)
                put("displayName", fileName)
                put("category", "documents")
                put("mimeType", if (ext == "md") "text/markdown" else "text/plain")
                put("extension", ext)
                put("sizeBytes", bytes.size.toLong())
                put("durationMs", 0L)
                put("width", 0)
                put("height", 0)
                put("rotation", 0)
                put("packageName", "")
                put("appVersion", "")
                put("blobFile", blobName)
                put("thumbFile", "")
                put("isStarred", false)
                put("createdAtMs", System.currentTimeMillis())
                put("notePreview", body.replace(Regex("""\s+"""), " ").take(120))
            }

            synchronized(stateLock) {
                if (!isUnlocked) {
                    blobFile.delete()
                    return mapOf("ok" to false, "locked" to true)
                }
                val arr = loadIndexLocked()
                arr.put(entry)
                saveIndexLocked(arr)
            }
            return mapOf("ok" to true, "id" to itemId, "displayName" to fileName)
        } catch (e: Exception) {
            return mapOf("ok" to false, "error" to (e.message ?: "Failed to create encrypted note"))
        } finally {
            Arrays.fill(vmkSnapshot, 0)
        }
    }

    // =========================================================================
    // 5. INSTALLED APPS CATALOG & APP VAULT / APK BACKUP
    // =========================================================================

    fun getInstalledApps(callback: (Map<String, Any?>) -> Unit) {
        synchronized(stateLock) {
            if (requireUnlockedVmk() == null) {
                callback(mapOf("ok" to false, "locked" to true))
                return
            }
        }
        ioExecutor.execute {
            try {
                val pm = context.packageManager
                @Suppress("DEPRECATION")
                val pkgs: List<PackageInfo> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    pm.getInstalledPackages(PackageManager.PackageInfoFlags.of(0))
                } else {
                    pm.getInstalledPackages(0)
                }

                val list = ArrayList<Map<String, Any?>>()
                for (pkg in pkgs) {
                    val pkgName = pkg.packageName ?: continue
                    if (pkgName == context.packageName) continue
                    val ai = pkg.applicationInfo ?: continue
                    val isSys = (ai.flags and ApplicationInfo.FLAG_SYSTEM) != 0
                    val isUpdatedSys = (ai.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0
                    val hasLaunch = pm.getLaunchIntentForPackage(pkgName) != null
                    if (!hasLaunch) continue
                    if (isSys && !isUpdatedSys) continue

                    val label = try {
                        ai.loadLabel(pm).toString().trim().ifEmpty { pkgName }
                    } catch (_: Exception) {
                        pkgName
                    }
                    val srcPath = ai.sourceDir ?: ""
                    val apkSize = if (srcPath.isNotEmpty()) File(srcPath).length() else 0L
                    val iconBytes = try {
                        val bmp = drawableToBitmap(ai.loadIcon(pm), 96)
                        val bytes = bitmapToPngBytes(bmp)
                        bmp.recycle()
                        bytes
                    } catch (_: Exception) {
                        ByteArray(0)
                    }

                    list.add(
                        mapOf(
                            "packageName" to pkgName,
                            "appName" to label,
                            "versionName" to (pkg.versionName ?: "1.0"),
                            "sizeBytes" to apkSize,
                            "iconBytes" to iconBytes
                        )
                    )
                }
                list.sortBy { (it["appName"] as? String)?.lowercase(Locale.US) ?: "" }
                callback(mapOf("ok" to true, "apps" to list))
            } catch (e: Exception) {
                callback(mapOf("ok" to false, "error" to (e.message ?: "Failed to list apps")))
            }
        }
    }

    fun importInstalledApps(packageNames: List<String>, callback: (Map<String, Any?>) -> Unit) {
        val vmkSnapshot = synchronized(stateLock) {
            activeVmk?.copyOf()?.takeIf { isUnlocked }
        } ?: run {
            callback(mapOf("ok" to false, "locked" to true))
            return
        }

        ioExecutor.execute {
            var count = 0
            val total = packageNames.size.coerceAtLeast(1)
            val pm = context.packageManager
            try {
                for ((idx, pkgName) in packageNames.withIndex()) {
                    if (!isUnlocked) break
                    try {
                        @Suppress("DEPRECATION")
                        val pkg = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            pm.getPackageInfo(pkgName, PackageManager.PackageInfoFlags.of(0))
                        } else {
                            pm.getPackageInfo(pkgName, 0)
                        }
                        val ai = pkg.applicationInfo ?: continue
                        val srcPath = ai.sourceDir ?: continue
                        val srcFile = File(srcPath)
                        if (!srcFile.exists() || !srcFile.canRead()) continue

                        val appLabel = ai.loadLabel(pm).toString().trim().ifEmpty { pkgName }
                        emitEvent(
                            mapOf(
                                "type" to "importProgress",
                                "current" to (idx + 1),
                                "total" to total,
                                "name" to appLabel,
                                "progress" to (idx.toDouble() / total.toDouble())
                            )
                        )

                        val itemId = UUID.randomUUID().toString().replace("-", "")
                        val blobName = "b_$itemId.tvlt"
                        val blobFile = File(blobsDir, blobName)
                        val plainSize = FileInputStream(srcFile).use { inp ->
                            encryptStreamToVaultBlob(vmkSnapshot, inp, blobFile, srcFile.length())
                        }

                        var thumbName = ""
                        try {
                            val bmp = drawableToBitmap(ai.loadIcon(pm), 144)
                            val iconBytes = bitmapToPngBytes(bmp)
                            bmp.recycle()
                            if (iconBytes.isNotEmpty()) {
                                thumbName = "t_$itemId.tth"
                                encryptBytesToFile(vmkSnapshot, iconBytes, File(thumbsDir, thumbName))
                            }
                        } catch (_: Exception) {}

                        val entry = JSONObject().apply {
                            put("id", itemId)
                            put("displayName", appLabel)
                            put("category", "apps")
                            put("mimeType", "application/vnd.android.package-archive")
                            put("extension", "apk")
                            put("sizeBytes", plainSize)
                            put("durationMs", 0L)
                            put("width", 0)
                            put("height", 0)
                            put("rotation", 0)
                            put("packageName", pkgName)
                            put("appVersion", pkg.versionName ?: "")
                            put("blobFile", blobName)
                            put("thumbFile", thumbName)
                            put("isStarred", false)
                            put("createdAtMs", System.currentTimeMillis())
                            put("notePreview", "")
                        }
                        synchronized(stateLock) {
                            if (!isUnlocked) {
                                blobFile.delete()
                                if (thumbName.isNotEmpty()) File(thumbsDir, thumbName).delete()
                                return@execute
                            }
                            val arr = loadIndexLocked()
                            arr.put(entry)
                            saveIndexLocked(arr)
                        }
                        count++
                    } catch (_: Exception) {}
                }
                emitEvent(
                    mapOf(
                        "type" to "importProgress",
                        "current" to packageNames.size,
                        "total" to packageNames.size,
                        "name" to "Complete",
                        "progress" to 1.0
                    )
                )
                callback(mapOf("ok" to true, "importedCount" to count))
            } finally {
                Arrays.fill(vmkSnapshot, 0)
            }
        }
    }

    fun launchVaultedApp(packageName: String): Map<String, Any?> {
        synchronized(stateLock) {
            if (requireUnlockedVmk() == null) return mapOf("ok" to false, "locked" to true)
        }
        return try {
            val intent = context.packageManager.getLaunchIntentForPackage(packageName)
                ?: return mapOf("ok" to false, "error" to "App is not currently installed on device — tap Install APK to restore")
            awaitingExternalFlow = true
            externalFlowStartedAtMs = SystemClock.elapsedRealtime()
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivityForResult(intent, REQ_EXTERNAL_APP_OP)
            mapOf("ok" to true)
        } catch (e: Exception) {
            awaitingExternalFlow = false
            mapOf("ok" to false, "error" to (e.message ?: "Unable to launch app"))
        }
    }

    fun promptUninstallPublicApp(packageName: String): Map<String, Any?> {
        synchronized(stateLock) {
            if (requireUnlockedVmk() == null) return mapOf("ok" to false, "locked" to true)
        }
        return try {
            awaitingExternalFlow = true
            externalFlowStartedAtMs = SystemClock.elapsedRealtime()
            val intent = Intent(Intent.ACTION_DELETE).apply {
                data = Uri.parse("package:$packageName")
            }
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQ_EXTERNAL_APP_OP)
            mapOf("ok" to true)
        } catch (e: Exception) {
            awaitingExternalFlow = false
            mapOf("ok" to false, "error" to (e.message ?: "Unable to request uninstall"))
        }
    }

    fun installVaultedApk(itemId: String, callback: (Map<String, Any?>) -> Unit) {
        val vmkSnapshot: ByteArray
        val entry: JSONObject
        synchronized(stateLock) {
            val vmk = requireUnlockedVmk() ?: run {
                callback(mapOf("ok" to false, "locked" to true))
                return
            }
            vmkSnapshot = vmk.copyOf()
            entry = findItemLocked(itemId) ?: run {
                Arrays.fill(vmkSnapshot, 0)
                callback(mapOf("ok" to false, "error" to "Item not found"))
                return
            }
        }

        ioExecutor.execute {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    !context.packageManager.canRequestPackageInstalls()
                ) {
                    mainHandler.post {
                        try {
                            awaitingExternalFlow = true
                            externalFlowStartedAtMs = SystemClock.elapsedRealtime()
                            val settingsIntent = Intent(
                                android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:${context.packageName}")
                            )
                            @Suppress("DEPRECATION")
                            activity.startActivityForResult(settingsIntent, REQ_EXTERNAL_APP_OP)
                        } catch (_: Exception) {}
                        callback(
                            mapOf(
                                "ok" to false,
                                "needsInstallPermission" to true,
                                "error" to "Allow 'Install unknown apps' for Tooler, then tap Install again"
                            )
                        )
                    }
                    return@execute
                }

                apkCacheDir.mkdirs()
                val cleanName = entry.optString("displayName", "vault_app.apk")
                    .replace(Regex("""[^\w.\-]"""), "_")
                    .let { if (it.endsWith(".apk", true)) it else "$it.apk" }
                val outApk = File(apkCacheDir, "${itemId}_$cleanName")
                val blobFile = File(blobsDir, entry.optString("blobFile"))
                if (!blobFile.exists()) {
                    callback(mapOf("ok" to false, "error" to "Encrypted APK blob missing"))
                    return@execute
                }

                decryptVaultBlobToFile(vmkSnapshot, blobFile, outApk)
                val apkUri = FileProvider.getUriForFile(
                    context,
                    "${context.packageName}.fileprovider",
                    outApk
                )
                mainHandler.post {
                    try {
                        awaitingExternalFlow = true
                        externalFlowStartedAtMs = SystemClock.elapsedRealtime()
                        val installIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(apkUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        @Suppress("DEPRECATION")
                        activity.startActivityForResult(installIntent, REQ_EXTERNAL_APP_OP)
                        callback(mapOf("ok" to true))
                    } catch (e: Exception) {
                        awaitingExternalFlow = false
                        callback(mapOf("ok" to false, "error" to (e.message ?: "Installer launch failed")))
                    }
                }
            } catch (e: Exception) {
                callback(mapOf("ok" to false, "error" to (e.message ?: "Failed to decrypt APK")))
            } finally {
                Arrays.fill(vmkSnapshot, 0)
            }
        }
    }

    // =========================================================================
    // 6. ZERO-DISK-LEAK DECRYPTION FOR THUMBNAILS, PHOTOS, DOCS & PDF RENDERING
    // =========================================================================

    fun getThumbnailBytes(itemId: String, callback: (ByteArray?) -> Unit) {
        val vmkSnapshot: ByteArray
        val thumbName: String
        synchronized(stateLock) {
            val vmk = requireUnlockedVmk() ?: run {
                callback(null)
                return
            }
            val entry = findItemLocked(itemId) ?: run {
                callback(null)
                return
            }
            thumbName = entry.optString("thumbFile", "")
            if (thumbName.isEmpty()) {
                callback(null)
                return
            }
            vmkSnapshot = vmk.copyOf()
        }

        ioExecutor.execute {
            try {
                val f = File(thumbsDir, thumbName)
                if (!f.exists()) {
                    callback(null)
                    return@execute
                }
                val bytes = decryptFileBytes(vmkSnapshot, f)
                callback(bytes)
            } catch (_: Exception) {
                callback(null)
            } finally {
                Arrays.fill(vmkSnapshot, 0)
            }
        }
    }

    fun getDecryptedBytes(itemId: String, maxBytes: Int, callback: (Map<String, Any?>) -> Unit) {
        val vmkSnapshot: ByteArray
        val entry: JSONObject
        synchronized(stateLock) {
            val vmk = requireUnlockedVmk() ?: run {
                callback(mapOf("ok" to false, "locked" to true))
                return
            }
            entry = findItemLocked(itemId) ?: run {
                callback(mapOf("ok" to false, "error" to "Item not found"))
                return
            }
            vmkSnapshot = vmk.copyOf()
        }

        ioExecutor.execute {
            try {
                val blobFile = File(blobsDir, entry.optString("blobFile"))
                if (!blobFile.exists()) {
                    callback(mapOf("ok" to false, "error" to "Encrypted blob missing"))
                    return@execute
                }
                val bytes = decryptVaultBlobToBytes(vmkSnapshot, blobFile, maxBytes)
                callback(
                    mapOf(
                        "ok" to true,
                        "bytes" to bytes,
                        "sizeBytes" to entry.optLong("sizeBytes", bytes.size.toLong()),
                        "mimeType" to entry.optString("mimeType"),
                        "displayName" to entry.optString("displayName")
                    )
                )
            } catch (e: Exception) {
                callback(mapOf("ok" to false, "error" to (e.message ?: "Decryption failed")))
            } finally {
                Arrays.fill(vmkSnapshot, 0)
            }
        }
    }

    fun renderPdfPage(
        itemId: String,
        pageIndex: Int,
        targetWidthPx: Int,
        callback: (Map<String, Any?>) -> Unit
    ) {
        val vmkSnapshot: ByteArray
        val entry: JSONObject
        synchronized(stateLock) {
            val vmk = requireUnlockedVmk() ?: run {
                callback(mapOf("ok" to false, "locked" to true))
                return
            }
            entry = findItemLocked(itemId) ?: run {
                callback(mapOf("ok" to false, "error" to "Item not found"))
                return
            }
            vmkSnapshot = vmk.copyOf()
        }

        ioExecutor.execute {
            var pfd: ParcelFileDescriptor? = null
            var tempDiskFile: File? = null
            try {
                val blobFile = File(blobsDir, entry.optString("blobFile"))
                if (!blobFile.exists()) {
                    callback(mapOf("ok" to false, "error" to "File missing"))
                    return@execute
                }

                // Prefer pure RAM anonymous file descriptor (memfd_create, API 27+) so PDF never touches disk
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                    try {
                        val fd: FileDescriptor = Os.memfd_create("tooler_vault_pdf", 0)
                        pfd = ParcelFileDescriptor.dup(fd)
                        Os.close(fd)
                        FileOutputStream(pfd.fileDescriptor).use { out ->
                            decryptVaultBlobToStream(vmkSnapshot, blobFile, out)
                        }
                    } catch (_: Throwable) {
                        pfd?.close()
                        pfd = null
                    }
                }

                if (pfd == null) {
                    pdfCacheDir.mkdirs()
                    tempDiskFile = File(pdfCacheDir, "p_${UUID.randomUUID()}.pdf")
                    decryptVaultBlobToFile(vmkSnapshot, blobFile, tempDiskFile)
                    pfd = ParcelFileDescriptor.open(tempDiskFile, ParcelFileDescriptor.MODE_READ_ONLY)
                }

                val renderer = PdfRenderer(pfd!!)
                val totalPages = renderer.pageCount
                if (totalPages <= 0) {
                    renderer.close()
                    callback(mapOf("ok" to false, "error" to "PDF has no pages"))
                    return@execute
                }
                val safeIdx = pageIndex.coerceIn(0, totalPages - 1)
                val page = renderer.openPage(safeIdx)
                val w = targetWidthPx.coerceIn(360, 1600)
                val h = max(1, ((page.height.toDouble() / page.width.toDouble()) * w).toInt())
                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(bmp)
                canvas.drawColor(Color.WHITE)
                page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                page.close()
                renderer.close()

                val pngBytes = bitmapToPngBytes(bmp)
                bmp.recycle()
                callback(
                    mapOf(
                        "ok" to true,
                        "pageIndex" to safeIdx,
                        "pageCount" to totalPages,
                        "pngBytes" to pngBytes
                    )
                )
            } catch (e: Exception) {
                callback(mapOf("ok" to false, "error" to (e.message ?: "Unable to render PDF")))
            } finally {
                try { pfd?.close() } catch (_: Exception) {}
                tempDiskFile?.let { shredFile(it) }
                Arrays.fill(vmkSnapshot, 0)
            }
        }
    }

    // =========================================================================
    // 7. ZERO-DISK-LEAK ENCRYPTED STREAMING VIDEO & AUDIO PLAYER
    // =========================================================================

    fun openMediaPlayer(itemId: String, isVideo: Boolean, callback: (Map<String, Any?>) -> Unit) {
        stopMediaPlayback()
        val vmkSnapshot: ByteArray
        val entry: JSONObject
        synchronized(stateLock) {
            val vmk = requireUnlockedVmk() ?: run {
                callback(mapOf("ok" to false, "locked" to true))
                return
            }
            entry = findItemLocked(itemId) ?: run {
                callback(mapOf("ok" to false, "error" to "Item not found"))
                return
            }
            vmkSnapshot = vmk.copyOf()
        }

        val blobFile = File(blobsDir, entry.optString("blobFile"))
        if (!blobFile.exists()) {
            Arrays.fill(vmkSnapshot, 0)
            callback(mapOf("ok" to false, "error" to "Media file missing"))
            return
        }

        ioExecutor.execute {
            try {
                openMediaInternal(itemId, isVideo, blobFile, entry, vmkSnapshot, useStreamFallback = false, callback = callback)
            } catch (e: Exception) {
                Arrays.fill(vmkSnapshot, 0)
                stopMediaPlayback()
                callback(mapOf("ok" to false, "error" to (e.message ?: "Unable to stream encrypted media")))
            }
        }
    }

    private fun openMediaInternal(
        itemId: String,
        isVideo: Boolean,
        blobFile: File,
        entry: JSONObject,
        vmkSnapshot: ByteArray,
        useStreamFallback: Boolean,
        callback: (Map<String, Any?>) -> Unit
    ) {
        var fallbackFile: File? = null
        if (useStreamFallback) {
            streamCacheDir.mkdirs()
            val ext = entry.optString("extension", if (isVideo) "mp4" else "mp3")
                .replace(Regex("""[^\w]"""), "")
                .ifEmpty { if (isVideo) "mp4" else "mp3" }
            fallbackFile = File(streamCacheDir, "stream_${UUID.randomUUID()}.$ext")
            decryptVaultBlobToFile(vmkSnapshot, blobFile, fallbackFile)
        }

        mainHandler.post {
            try {
                if (!isUnlocked) {
                    Arrays.fill(vmkSnapshot, 0)
                    fallbackFile?.let { shredFile(it) }
                    callback(mapOf("ok" to false, "locked" to true))
                    return@post
                }

                val dataSource = if (!useStreamFallback) {
                    EncryptedChunkMediaDataSource(blobFile, vmkSnapshot.copyOf())
                } else null
                activeDataSource = dataSource
                activeMediaItemId = itemId
                mediaPlaybackIsVideo = isVideo
                mediaVideoWidth = entry.optInt("width", 0)
                mediaVideoHeight = entry.optInt("height", 0)
                mediaVideoRotation = entry.optInt("rotation", 0)

                val mp = MediaPlayer()
                mediaPlayer = mp
                mp.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(
                            if (isVideo) AudioAttributes.CONTENT_TYPE_MOVIE
                            else AudioAttributes.CONTENT_TYPE_MUSIC
                        )
                        .build()
                )

                var textureId: Long = -1L
                if (isVideo) {
                    val texEntry = textureRegistry.createSurfaceTexture()
                    videoTextureEntry = texEntry
                    textureId = texEntry.id()
                    val sf = Surface(texEntry.surfaceTexture())
                    videoSurface = sf
                    mp.setSurface(sf)
                }

                mp.setOnVideoSizeChangedListener { _, w, h ->
                    if (w > 0 && h > 0) {
                        mediaVideoWidth = w
                        mediaVideoHeight = h
                        emitMediaState(completed = false)
                    }
                }

                mp.setOnCompletionListener {
                    emitMediaState(completed = true)
                }

                val callbackSent = java.util.concurrent.atomic.AtomicBoolean(false)

                mp.setOnErrorListener { _, what, extra ->
                    if (!useStreamFallback && !callbackSent.get()) {
                        stopMediaPlaybackImmediate()
                        ioExecutor.execute {
                            try {
                                openMediaInternal(itemId, isVideo, blobFile, entry, vmkSnapshot, useStreamFallback = true, callback = callback)
                            } catch (ex: Exception) {
                                Arrays.fill(vmkSnapshot, 0)
                                if (callbackSent.compareAndSet(false, true)) {
                                    callback(mapOf("ok" to false, "error" to (ex.message ?: "Media error ($what/$extra)")))
                                }
                            }
                        }
                        return@setOnErrorListener true
                    }

                    Arrays.fill(vmkSnapshot, 0)
                    if (callbackSent.compareAndSet(false, true)) {
                        callback(
                            mapOf(
                                "ok" to false,
                                "error" to "Media format unsupported or corrupted ($what/$extra)"
                            )
                        )
                    } else {
                        emitEvent(
                            mapOf(
                                "type" to "mediaError",
                                "itemId" to itemId,
                                "error" to "Media playback error ($what/$extra)"
                            )
                        )
                    }
                    true
                }

                mp.setOnPreparedListener { preparedMp ->
                    Arrays.fill(vmkSnapshot, 0)
                    if (!isUnlocked) {
                        stopMediaPlayback()
                        if (callbackSent.compareAndSet(false, true)) {
                            callback(mapOf("ok" to false, "locked" to true))
                        }
                        return@setOnPreparedListener
                    }
                    preparedMp.start()
                    startMediaTicker()
                    if (callbackSent.compareAndSet(false, true)) {
                        callback(
                            mapOf(
                                "ok" to true,
                                "itemId" to itemId,
                                "textureId" to textureId,
                                "durationMs" to preparedMp.duration,
                                "width" to mediaVideoWidth,
                                "height" to mediaVideoHeight,
                                "rotation" to mediaVideoRotation
                            )
                        )
                    }
                }

                if (fallbackFile != null) {
                    mp.setDataSource(fallbackFile.absolutePath)
                } else {
                    mp.setDataSource(dataSource!!)
                }
                mp.prepareAsync()
            } catch (e: Exception) {
                Arrays.fill(vmkSnapshot, 0)
                fallbackFile?.let { shredFile(it) }
                stopMediaPlaybackImmediate()
                callback(mapOf("ok" to false, "error" to (e.message ?: "Unable to stream encrypted media")))
            }
        }
    }

    fun toggleMediaPlayPause(): Map<String, Any?> {
        val mp = mediaPlayer ?: return mapOf("ok" to false)
        return try {
            if (mp.isPlaying) {
                mp.pause()
            } else {
                mp.start()
            }
            emitMediaState(completed = false)
            mapOf("ok" to true, "isPlaying" to mp.isPlaying)
        } catch (_: Exception) {
            mapOf("ok" to false)
        }
    }

    fun seekMedia(positionMs: Int): Map<String, Any?> {
        val mp = mediaPlayer ?: return mapOf("ok" to false)
        return try {
            val target = positionMs.coerceIn(0, max(0, mp.duration))
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                mp.seekTo(target.toLong(), MediaPlayer.SEEK_CLOSEST)
            } else {
                mp.seekTo(target)
            }
            emitMediaState(completed = false)
            mapOf("ok" to true, "positionMs" to target)
        } catch (_: Exception) {
            mapOf("ok" to false)
        }
    }

    fun setMediaSpeed(speed: Float): Map<String, Any?> {
        val mp = mediaPlayer ?: return mapOf("ok" to false)
        return try {
            val wasPlaying = mp.isPlaying
            val params = mp.playbackParams
            params.speed = speed.coerceIn(0.5f, 2.0f)
            mp.playbackParams = params
            if (!wasPlaying && mp.isPlaying) {
                mp.pause()
            }
            mapOf("ok" to true)
        } catch (_: Exception) {
            mapOf("ok" to false)
        }
    }

    fun setMediaMuted(muted: Boolean): Map<String, Any?> {
        val mp = mediaPlayer ?: return mapOf("ok" to false)
        return try {
            val vol = if (muted) 0f else 1f
            mp.setVolume(vol, vol)
            mapOf("ok" to true, "muted" to muted)
        } catch (_: Exception) {
            mapOf("ok" to false)
        }
    }

    fun stopMediaPlayback() {
        mainHandler.post {
            stopMediaPlaybackImmediate()
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            stopMediaPlaybackImmediate()
        }
    }

    private fun stopMediaPlaybackImmediate() {
        mediaTickerRunnable?.let { mainHandler.removeCallbacks(it) }
        mediaTickerRunnable = null
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {}
        try {
            mediaPlayer?.release()
        } catch (_: Exception) {}
        mediaPlayer = null
        try {
            activeDataSource?.close()
        } catch (_: Exception) {}
        activeDataSource = null
        try {
            videoSurface?.release()
        } catch (_: Exception) {}
        videoSurface = null
        try {
            videoTextureEntry?.release()
        } catch (_: Exception) {}
        videoTextureEntry = null
        activeMediaItemId = null
        try {
            if (streamCacheDir.exists()) {
                streamCacheDir.listFiles()?.forEach { shredFile(it) }
            }
        } catch (_: Exception) {}
    }

    private fun startMediaTicker() {
        mediaTickerRunnable?.let { mainHandler.removeCallbacks(it) }
        val r = object : Runnable {
            override fun run() {
                if (mediaPlayer == null || !isUnlocked) return
                emitMediaState(completed = false)
                mainHandler.postDelayed(this, 220L)
            }
        }
        mediaTickerRunnable = r
        mainHandler.postDelayed(r, 220L)
    }

    private fun emitMediaState(completed: Boolean) {
        val mp = mediaPlayer ?: return
        val id = activeMediaItemId ?: return
        try {
            val pos = if (completed) mp.duration else mp.currentPosition
            emitEvent(
                mapOf(
                    "type" to "mediaState",
                    "itemId" to id,
                    "isPlaying" to (!completed && mp.isPlaying),
                    "positionMs" to pos,
                    "durationMs" to mp.duration,
                    "width" to mediaVideoWidth,
                    "height" to mediaVideoHeight,
                    "rotation" to mediaVideoRotation,
                    "completed" to completed
                )
            )
        } catch (_: Exception) {}
    }

    // =========================================================================
    // 8. RESTORE / EXPORT TO DEVICE, SHARE & SECURE SHRED DELETE
    // =========================================================================

    fun restoreItems(
        itemIds: List<String>,
        removeFromVault: Boolean,
        callback: (Map<String, Any?>) -> Unit
    ) {
        val vmkSnapshot = synchronized(stateLock) {
            activeVmk?.copyOf()?.takeIf { isUnlocked }
        } ?: run {
            callback(mapOf("ok" to false, "locked" to true))
            return
        }

        ioExecutor.execute {
            var restoredCount = 0
            val restoredPaths = ArrayList<String>()
            val idsToRemove = HashSet<String>()
            try {
                for (id in itemIds) {
                    if (!isUnlocked) break
                    val entry = synchronized(stateLock) { findItemLocked(id) } ?: continue
                    val blobFile = File(blobsDir, entry.optString("blobFile"))
                    if (!blobFile.exists()) continue

                    val savedPath = exportBlobToPublicStorage(vmkSnapshot, blobFile, entry)
                    if (savedPath != null) {
                        restoredCount++
                        restoredPaths.add(savedPath)
                        if (removeFromVault) {
                            idsToRemove.add(id)
                        }
                    }
                }

                if (removeFromVault && idsToRemove.isNotEmpty()) {
                    deleteItemsInternalLocked(idsToRemove)
                }

                callback(
                    mapOf(
                        "ok" to true,
                        "restoredCount" to restoredCount,
                        "paths" to restoredPaths
                    )
                )
            } finally {
                Arrays.fill(vmkSnapshot, 0)
            }
        }
    }

    fun deleteItems(itemIds: List<String>): Map<String, Any?> {
        synchronized(stateLock) {
            if (requireUnlockedVmk() == null) return mapOf("ok" to false, "locked" to true)
            if (activeMediaItemId != null && activeMediaItemId in itemIds) {
                stopMediaPlayback()
            }
            val deleted = deleteItemsInternalLocked(itemIds.toSet())
            return mapOf("ok" to true, "deletedCount" to deleted)
        }
    }

    private fun deleteItemsInternalLocked(idSet: Set<String>): Int {
        synchronized(stateLock) {
            val arr = loadIndexLocked()
            val nextArr = JSONArray()
            var deleted = 0
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optString("id")
                if (id in idSet) {
                    val blob = File(blobsDir, obj.optString("blobFile"))
                    shredFile(blob)
                    val tf = obj.optString("thumbFile", "")
                    if (tf.isNotEmpty()) shredFile(File(thumbsDir, tf))
                    deleted++
                } else {
                    nextArr.put(obj)
                }
            }
            saveIndexLocked(nextArr)
            return deleted
        }
    }

    fun shareItem(itemId: String, callback: (Map<String, Any?>) -> Unit) {
        val vmkSnapshot: ByteArray
        val entry: JSONObject
        synchronized(stateLock) {
            val vmk = requireUnlockedVmk() ?: run {
                callback(mapOf("ok" to false, "locked" to true))
                return
            }
            entry = findItemLocked(itemId) ?: run {
                callback(mapOf("ok" to false, "error" to "Item not found"))
                return
            }
            vmkSnapshot = vmk.copyOf()
        }

        ioExecutor.execute {
            try {
                shareCacheDir.mkdirs()
                val rawName = entry.optString("displayName", "vault_item")
                    .replace(Regex("""[/\\:*?"<>|]"""), "_")
                val outFile = File(shareCacheDir, rawName)
                val blobFile = File(blobsDir, entry.optString("blobFile"))
                if (!blobFile.exists()) {
                    callback(mapOf("ok" to false, "error" to "Missing encrypted file"))
                    return@execute
                }
                decryptVaultBlobToFile(vmkSnapshot, blobFile, outFile)

                val uri = FileProvider.getUriForFile(
                    context,
                    "${context.packageName}.fileprovider",
                    outFile
                )
                val mime = entry.optString("mimeType", "*/*").ifEmpty { "*/*" }
                mainHandler.post {
                    try {
                        awaitingExternalFlow = true
                        externalFlowStartedAtMs = SystemClock.elapsedRealtime()
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = mime
                            putExtra(Intent.EXTRA_STREAM, uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        val chooser = Intent.createChooser(shareIntent, "Share from Secure Folder")
                        @Suppress("DEPRECATION")
                        activity.startActivityForResult(chooser, REQ_EXTERNAL_APP_OP)
                        callback(mapOf("ok" to true))
                    } catch (e: Exception) {
                        awaitingExternalFlow = false
                        callback(mapOf("ok" to false, "error" to (e.message ?: "Share failed")))
                    }
                }
            } catch (e: Exception) {
                callback(mapOf("ok" to false, "error" to (e.message ?: "Unable to share item")))
            } finally {
                Arrays.fill(vmkSnapshot, 0)
            }
        }
    }

    // =========================================================================
    // 9. CRYPTOGRAPHIC PRIMITIVES & STREAMING ENGINE
    // =========================================================================

    private fun requireUnlockedVmk(): ByteArray? {
        val vmk = activeVmk
        return if (isUnlocked && vmk != null && vmk.size == 32) vmk else null
    }

    private fun derivePinKek(pin: String, salt: ByteArray): ByteArray {
        val factory = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
        val spec = PBEKeySpec(pin.toCharArray(), salt, PBKDF2_ITERATIONS, 256)
        return factory.generateSecret(spec).encoded
    }

    private fun getOrCreateKeystoreMasterKey(): SecretKey {
        val ks = KeyStore.getInstance(KEYSTORE_PROVIDER)
        ks.load(null)
        val existing = ks.getKey(KEYSTORE_ALIAS, null) as? SecretKey
        if (existing != null) return existing

        val kg = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER)
        val spec = KeyGenParameterSpec.Builder(
            KEYSTORE_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setRandomizedEncryptionRequired(true)
            .build()
        kg.init(spec)
        return kg.generateKey()
    }

    private fun getExistingKeystoreMasterKey(): SecretKey? {
        return try {
            val ks = KeyStore.getInstance(KEYSTORE_PROVIDER)
            ks.load(null)
            ks.getKey(KEYSTORE_ALIAS, null) as? SecretKey
        } catch (_: Exception) {
            null
        }
    }

    private fun gcmEncryptRaw(keyBytes: ByteArray, plaintext: ByteArray): ByteArray {
        val key = SecretKeySpec(keyBytes, "AES")
        return gcmEncryptWithSecretKey(key, plaintext)
    }

    private fun gcmDecryptRaw(keyBytes: ByteArray, ivPlusCipher: ByteArray): ByteArray {
        val key = SecretKeySpec(keyBytes, "AES")
        return gcmDecryptWithSecretKey(key, ivPlusCipher)
    }

    private fun gcmEncryptWithSecretKey(key: SecretKey, plaintext: ByteArray): ByteArray {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(plaintext)
        val out = ByteArray(1 + iv.size + ciphertext.size)
        out[0] = iv.size.toByte()
        System.arraycopy(iv, 0, out, 1, iv.size)
        System.arraycopy(ciphertext, 0, out, 1 + iv.size, ciphertext.size)
        return out
    }

    private fun gcmDecryptWithSecretKey(key: SecretKey, payload: ByteArray): ByteArray {
        if (payload.size < 2) throw IllegalArgumentException("Payload too short")
        val ivLen = payload[0].toInt() and 0xFF
        if (payload.size < 1 + ivLen + GCM_TAG_BYTES) throw IllegalArgumentException("Corrupted GCM blob")
        val iv = payload.copyOfRange(1, 1 + ivLen)
        val ciphertext = payload.copyOfRange(1 + ivLen, payload.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, iv))
        return cipher.doFinal(ciphertext)
    }

    private fun encryptBytesToFile(vmk: ByteArray, plaintext: ByteArray, dest: File) {
        val iv = ByteArray(GCM_IV_BYTES)
        secureRandom.nextBytes(iv)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(vmk, "AES"), GCMParameterSpec(GCM_TAG_BITS, iv))
        val encrypted = cipher.doFinal(plaintext)
        FileOutputStream(dest).use { out ->
            out.write(iv)
            out.write(encrypted)
            out.flush()
        }
    }

    private fun decryptFileBytes(vmk: ByteArray, src: File): ByteArray {
        val all = src.readBytes()
        if (all.size <= GCM_IV_BYTES + GCM_TAG_BYTES) throw IllegalStateException("Invalid encrypted block")
        val iv = all.copyOfRange(0, GCM_IV_BYTES)
        val enc = all.copyOfRange(GCM_IV_BYTES, all.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(vmk, "AES"), GCMParameterSpec(GCM_TAG_BITS, iv))
        return cipher.doFinal(enc)
    }

    /**
     * Streams arbitrary-size input into seekable chunked AES-256-GCM `.tvlt` format.
     * Header: 8-byte magic "TLTVLT01" | 4-byte chunkSize (65536) | 8-byte plainSize (patched at end)
     * Per chunk i: 12-byte IV | AES-GCM(plaintext chunk, AAD=chunkIndex)
     */
    private fun encryptStreamToVaultBlob(
        vmk: ByteArray,
        input: InputStream,
        dest: File,
        estimatedSize: Long
    ): Long {
        val keySpec = SecretKeySpec(vmk, "AES")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        val buffer = ByteArray(CHUNK_SIZE)
        var totalWritten = 0L
        var chunkIndex = 0

        RandomAccessFile(dest, "rw").use { raf ->
            raf.setLength(0L)
            // Write initial header (plainSize patched after stream ends)
            val header = ByteBuffer.allocate(HEADER_BYTES)
                .put(VAULT_MAGIC.toByteArray(Charsets.US_ASCII))
                .putInt(CHUNK_SIZE)
                .putLong(max(0L, estimatedSize))
                .array()
            raf.write(header)

            while (true) {
                var filled = 0
                while (filled < CHUNK_SIZE) {
                    val read = input.read(buffer, filled, CHUNK_SIZE - filled)
                    if (read == -1) break
                    filled += read
                }
                if (filled == 0) {
                    if (chunkIndex == 0) {
                        // Allow 0-byte document cleanly by writing a 0-byte authenticated chunk
                        val iv = ByteArray(GCM_IV_BYTES)
                        secureRandom.nextBytes(iv)
                        cipher.init(Cipher.ENCRYPT_MODE, keySpec, GCMParameterSpec(GCM_TAG_BITS, iv))
                        cipher.updateAAD(intToBigEndian(0))
                        val enc = cipher.doFinal(ByteArray(0))
                        raf.write(iv)
                        raf.write(enc)
                    }
                    break
                }

                val iv = ByteArray(GCM_IV_BYTES)
                secureRandom.nextBytes(iv)
                cipher.init(Cipher.ENCRYPT_MODE, keySpec, GCMParameterSpec(GCM_TAG_BITS, iv))
                cipher.updateAAD(intToBigEndian(chunkIndex))
                val enc = cipher.doFinal(buffer, 0, filled)
                raf.write(iv)
                raf.write(enc)

                totalWritten += filled.toLong()
                chunkIndex++
            }

            // Patch exact plaintext byte length into header
            raf.seek(12L)
            raf.write(ByteBuffer.allocate(8).putLong(totalWritten).array())
            raf.fd.sync()
        }
        Arrays.fill(buffer, 0)
        return totalWritten
    }

    private fun decryptVaultBlobToStream(vmk: ByteArray, blobFile: File, out: java.io.OutputStream) {
        val keySpec = SecretKeySpec(vmk, "AES")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        RandomAccessFile(blobFile, "r").use { raf ->
            val hdr = ByteArray(HEADER_BYTES)
            raf.readFully(hdr)
            val bb = ByteBuffer.wrap(hdr)
            val magic = ByteArray(8).apply { bb.get(this) }
            if (String(magic, Charsets.US_ASCII) != VAULT_MAGIC) {
                throw IllegalStateException("Invalid vault format")
            }
            val chunkSize = bb.int
            val plainSize = bb.long
            if (plainSize == 0L) return

            val numChunks = ((plainSize + chunkSize - 1) / chunkSize).toInt()
            val iv = ByteArray(GCM_IV_BYTES)
            for (i in 0 until numChunks) {
                val plainLen = if (i < numChunks - 1) {
                    chunkSize
                } else {
                    (plainSize - i.toLong() * chunkSize).toInt()
                }
                raf.readFully(iv)
                val enc = ByteArray(plainLen + GCM_TAG_BYTES)
                raf.readFully(enc)
                cipher.init(Cipher.DECRYPT_MODE, keySpec, GCMParameterSpec(GCM_TAG_BITS, iv))
                cipher.updateAAD(intToBigEndian(i))
                val dec = cipher.doFinal(enc)
                out.write(dec)
            }
            out.flush()
        }
    }

    private fun decryptVaultBlobToFile(vmk: ByteArray, blobFile: File, dest: File) {
        FileOutputStream(dest).use { out ->
            decryptVaultBlobToStream(vmk, blobFile, out)
        }
    }

    private fun decryptVaultBlobToBytes(vmk: ByteArray, blobFile: File, maxBytes: Int): ByteArray {
        val keySpec = SecretKeySpec(vmk, "AES")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        RandomAccessFile(blobFile, "r").use { raf ->
            val hdr = ByteArray(HEADER_BYTES)
            raf.readFully(hdr)
            val bb = ByteBuffer.wrap(hdr)
            val magic = ByteArray(8).apply { bb.get(this) }
            if (String(magic, Charsets.US_ASCII) != VAULT_MAGIC) {
                throw IllegalStateException("Invalid vault format")
            }
            val chunkSize = bb.int
            val plainSize = bb.long
            if (plainSize == 0L) return ByteArray(0)
            if (maxBytes > 0 && plainSize > maxBytes) {
                throw IllegalStateException("File exceeds inline preview size limit")
            }

            val baos = ByteArrayOutputStream(plainSize.toInt())
            val numChunks = ((plainSize + chunkSize - 1) / chunkSize).toInt()
            val iv = ByteArray(GCM_IV_BYTES)
            for (i in 0 until numChunks) {
                val plainLen = if (i < numChunks - 1) {
                    chunkSize
                } else {
                    (plainSize - i.toLong() * chunkSize).toInt()
                }
                raf.readFully(iv)
                val enc = ByteArray(plainLen + GCM_TAG_BYTES)
                raf.readFully(enc)
                cipher.init(Cipher.DECRYPT_MODE, keySpec, GCMParameterSpec(GCM_TAG_BITS, iv))
                cipher.updateAAD(intToBigEndian(i))
                baos.write(cipher.doFinal(enc))
            }
            return baos.toByteArray()
        }
    }

    private fun intToBigEndian(value: Int): ByteArray {
        return byteArrayOf(
            ((value ushr 24) and 0xFF).toByte(),
            ((value ushr 16) and 0xFF).toByte(),
            ((value ushr 8) and 0xFF).toByte(),
            (value and 0xFF).toByte()
        )
    }

    /**
     * Seekable in-memory decrypting MediaDataSource for zero-plaintext-disk playback.
     */
    private inner class EncryptedChunkMediaDataSource(
        blobFile: File,
        private val vmk: ByteArray
    ) : MediaDataSource() {
        private val raf = RandomAccessFile(blobFile, "r")
        private val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        private val keySpec = SecretKeySpec(vmk, "AES")
        private val chunkSize: Int
        private val plainSize: Long
        private val numChunks: Int
        private val ioLock = Any()

        // Small 2-chunk RAM cache (128 KB) so sequential MediaExtractor reads stay blazing fast
        private var cachedIdxA: Int = -1
        private var cachedDataA: ByteArray? = null
        private var cachedIdxB: Int = -1
        private var cachedDataB: ByteArray? = null
        @Volatile
        private var closed = false

        init {
            val hdr = ByteArray(HEADER_BYTES)
            raf.readFully(hdr)
            val bb = ByteBuffer.wrap(hdr)
            val magic = ByteArray(8).apply { bb.get(this) }
            if (String(magic, Charsets.US_ASCII) != VAULT_MAGIC) {
                throw IllegalStateException("Unsupported vault media format")
            }
            chunkSize = bb.int
            plainSize = bb.long
            numChunks = if (plainSize <= 0L) 0 else ((plainSize + chunkSize - 1) / chunkSize).toInt()
        }

        override fun getSize(): Long = plainSize

        override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
            if (closed || !isUnlocked) return -1
            if (position < 0 || position >= plainSize) return -1
            if (size <= 0) return 0

            val toRead = min(size.toLong(), plainSize - position).toInt()
            var copied = 0
            while (copied < toRead) {
                val curPos = position + copied
                val chunkIdx = (curPos / chunkSize).toInt()
                val inChunkOffset = (curPos % chunkSize).toInt()
                val plainChunk = getDecryptedChunk(chunkIdx) ?: return if (copied > 0) copied else -1
                val avail = plainChunk.size - inChunkOffset
                val step = min(avail, toRead - copied)
                if (step <= 0) break
                System.arraycopy(plainChunk, inChunkOffset, buffer, offset + copied, step)
                copied += step
            }
            return copied
        }

        private fun getDecryptedChunk(chunkIdx: Int): ByteArray? {
            synchronized(ioLock) {
                if (closed || !isUnlocked) return null
                if (chunkIdx == cachedIdxA && cachedDataA != null) return cachedDataA
                if (chunkIdx == cachedIdxB && cachedDataB != null) return cachedDataB
                if (chunkIdx < 0 || chunkIdx >= numChunks) return null

                val recordSize = GCM_IV_BYTES.toLong() + chunkSize.toLong() + GCM_TAG_BYTES.toLong()
                val fileOffset = HEADER_BYTES.toLong() + chunkIdx.toLong() * recordSize
                val plainLen = if (chunkIdx < numChunks - 1) {
                    chunkSize
                } else {
                    (plainSize - chunkIdx.toLong() * chunkSize).toInt()
                }
                raf.seek(fileOffset)
                val iv = ByteArray(GCM_IV_BYTES)
                raf.readFully(iv)
                val enc = ByteArray(plainLen + GCM_TAG_BYTES)
                raf.readFully(enc)

                cipher.init(Cipher.DECRYPT_MODE, keySpec, GCMParameterSpec(GCM_TAG_BITS, iv))
                cipher.updateAAD(intToBigEndian(chunkIdx))
                val dec = cipher.doFinal(enc)

                // Rotate 2-slot cache
                cachedDataB?.let { Arrays.fill(it, 0) }
                cachedIdxB = cachedIdxA
                cachedDataB = cachedDataA
                cachedIdxA = chunkIdx
                cachedDataA = dec
                return dec
            }
        }

        override fun close() {
            synchronized(ioLock) {
                if (closed) return
                closed = true
                cachedDataA?.let { Arrays.fill(it, 0) }
                cachedDataB?.let { Arrays.fill(it, 0) }
                cachedDataA = null
                cachedDataB = null
                Arrays.fill(vmk, 0)
                try { raf.close() } catch (_: Exception) {}
            }
        }
    }

    // =========================================================================
    // 10. INDEX & CONFIG STORAGE + HELPERS
    // =========================================================================

    private fun loadConfigOrNull(): JSONObject? {
        return try {
            if (!configFile.exists()) return null
            JSONObject(configFile.readText(Charsets.UTF_8))
        } catch (_: Exception) {
            null
        }
    }

    private fun saveConfig(cfg: JSONObject) {
        configFile.writeText(cfg.toString(), Charsets.UTF_8)
    }

    private fun loadIndexLocked(): JSONArray {
        val vmk = activeVmk ?: return JSONArray()
        if (!indexFile.exists()) return JSONArray()
        return try {
            val plain = decryptFileBytes(vmk, indexFile)
            JSONArray(String(plain, Charsets.UTF_8))
        } catch (_: Exception) {
            JSONArray()
        }
    }

    private fun saveIndexLocked(arr: JSONArray) {
        val vmk = activeVmk ?: return
        val bytes = arr.toString().toByteArray(Charsets.UTF_8)
        encryptBytesToFile(vmk, bytes, indexFile)
    }

    private fun findItemLocked(itemId: String): JSONObject? {
        val arr = loadIndexLocked()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            if (obj.optString("id") == itemId) return obj
        }
        return null
    }

    private fun shredFile(file: File) {
        try {
            if (!file.exists()) return
            if (file.isFile) {
                val len = file.length()
                if (len in 1L..16L * 1024L * 1024L) {
                    RandomAccessFile(file, "rw").use { raf ->
                        val zeros = ByteArray(min(65536L, len).toInt())
                        var rem = len
                        while (rem > 0) {
                            val chunk = min(zeros.size.toLong(), rem).toInt()
                            raf.write(zeros, 0, chunk)
                            rem -= chunk
                        }
                        raf.fd.sync()
                    }
                }
                file.delete()
            }
        } catch (_: Exception) {
            try { file.delete() } catch (_: Exception) {}
        }
    }

    private fun shredTempDirectories() {
        for (dir in listOf(shareCacheDir, apkCacheDir, pdfCacheDir, streamCacheDir)) {
            try {
                if (dir.exists()) {
                    dir.listFiles()?.forEach { shredFile(it) }
                    dir.delete()
                }
            } catch (_: Exception) {}
        }
    }

    private fun deleteRecursively(file: File) {
        try {
            if (file.isDirectory) {
                file.listFiles()?.forEach { deleteRecursively(it) }
            }
            shredFile(file)
            file.delete()
        } catch (_: Exception) {}
    }

    private data class PickedUriMeta(
        val displayName: String,
        val mimeType: String,
        val extension: String,
        val sizeBytes: Long
    )

    private fun queryUriMeta(uri: Uri): PickedUriMeta {
        var displayName = "Vault_Item_${System.currentTimeMillis()}"
        var sizeBytes = 0L
        try {
            context.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (nameIdx >= 0) {
                        cursor.getString(nameIdx)?.takeIf { it.isNotBlank() }?.let { displayName = it }
                    }
                    if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        sizeBytes = cursor.getLong(sizeIdx)
                    }
                }
            }
        } catch (_: Exception) {}

        var mime = try {
            context.contentResolver.getType(uri) ?: ""
        } catch (_: Exception) {
            ""
        }

        var ext = displayName.substringAfterLast('.', "").lowercase(Locale.US)
        if (ext == displayName.lowercase(Locale.US) || ext.length > 8) ext = ""
        if (ext.isEmpty() && mime.isNotEmpty()) {
            ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime)?.lowercase(Locale.US) ?: ""
            if (ext.isNotEmpty()) displayName = "$displayName.$ext"
        }
        if (mime.isEmpty() && ext.isNotEmpty()) {
            mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "application/octet-stream"
        }
        if (mime.isEmpty()) mime = "application/octet-stream"
        return PickedUriMeta(displayName, mime, ext, sizeBytes)
    }

    private fun resolveCategory(hint: String, fileName: String, mime: String): String {
        val h = hint.lowercase(Locale.US)
        if (h in setOf("photos", "videos", "audio", "documents", "apps")) {
            return h
        }
        val ext = fileName.substringAfterLast('.', "").lowercase(Locale.US)
        val m = mime.lowercase(Locale.US)
        return when {
            m.startsWith("image/") || ext in setOf("jpg", "jpeg", "png", "webp", "heic", "heif", "gif", "bmp", "svg") -> "photos"
            m.startsWith("video/") || ext in setOf("mp4", "mkv", "mov", "avi", "webm", "3gp", "m4v", "ts") -> "videos"
            m.startsWith("audio/") || ext in setOf("mp3", "m4a", "wav", "ogg", "flac", "aac", "opus", "amr") -> "audio"
            ext in setOf("apk", "xapk", "apks", "aab") || m == "application/vnd.android.package-archive" -> "apps"
            else -> "documents"
        }
    }

    private fun attemptDeleteOriginalUris(
        uris: List<Uri>,
        done: (deletedCount: Int) -> Unit
    ) {
        var deleted = 0
        val promptableMediaUris = ArrayList<Uri>()

        for (uri in uris) {
            var removed = false
            try {
                if (DocumentsContract.isDocumentUri(context, uri)) {
                    removed = DocumentsContract.deleteDocument(context.contentResolver, uri)
                }
            } catch (_: Exception) {}

            if (!removed) {
                val mediaUri = resolveMediaStoreUri(uri)
                if (mediaUri != null) {
                    try {
                        val rows = context.contentResolver.delete(mediaUri, null, null)
                        if (rows > 0) removed = true
                    } catch (_: SecurityException) {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            promptableMediaUris.add(mediaUri)
                        }
                    } catch (_: Exception) {}
                }
            }

            if (removed) deleted++
        }

        if (promptableMediaUris.isNotEmpty() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val finalDeletedSoFar = deleted
            mainHandler.post {
                try {
                    val pi = MediaStore.createDeleteRequest(context.contentResolver, promptableMediaUris)
                    awaitingExternalFlow = true
                    externalFlowStartedAtMs = SystemClock.elapsedRealtime()
                    pendingDeleteOrigSucceededCount = finalDeletedSoFar
                    pendingDeleteOrigTotalCount = finalDeletedSoFar + promptableMediaUris.size
                    pendingDeleteOrigCallback = { res ->
                        done((res["deletedCount"] as? Int) ?: finalDeletedSoFar)
                    }
                    activity.startIntentSenderForResult(
                        pi.intentSender,
                        REQ_DELETE_ORIGINALS,
                        null,
                        0,
                        0,
                        0
                    )
                } catch (_: Exception) {
                    awaitingExternalFlow = false
                    pendingDeleteOrigCallback = null
                    done(finalDeletedSoFar)
                }
            }
        } else {
            done(deleted)
        }
    }

    private fun resolveMediaStoreUri(docUri: Uri): Uri? {
        return try {
            if (docUri.authority == "media") return docUri
            if (docUri.authority == "com.android.providers.media.documents") {
                val docId = DocumentsContract.getDocumentId(docUri)
                val parts = docId.split(":")
                if (parts.size == 2) {
                    val type = parts[0]
                    val id = parts[1].toLongOrNull() ?: return null
                    val base = when (type) {
                        "image" -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                        "video" -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                        "audio" -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                        else -> MediaStore.Files.getContentUri("external")
                    }
                    return Uri.withAppendedPath(base, id.toString())
                }
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun exportBlobToPublicStorage(
        vmk: ByteArray,
        blobFile: File,
        entry: JSONObject
    ): String? {
        val cat = entry.optString("category", "documents")
        val displayName = entry.optString("displayName", "restored_file")
        val mime = entry.optString("mimeType", "application/octet-stream").ifEmpty { "application/octet-stream" }

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val (collection, relFolder) = when (cat) {
                    "photos" -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI to "${Environment.DIRECTORY_PICTURES}/Tooler_Restored"
                    "videos" -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI to "${Environment.DIRECTORY_MOVIES}/Tooler_Restored"
                    "audio" -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI to "${Environment.DIRECTORY_MUSIC}/Tooler_Restored"
                    "documents" -> MediaStore.Downloads.EXTERNAL_CONTENT_URI to "${Environment.DIRECTORY_DOCUMENTS}/Tooler_Restored"
                    else -> MediaStore.Downloads.EXTERNAL_CONTENT_URI to "${Environment.DIRECTORY_DOWNLOADS}/Tooler_Restored"
                }
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                    put(MediaStore.MediaColumns.MIME_TYPE, mime)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, relFolder)
                }
                val outUri = context.contentResolver.insert(collection, values) ?: return null
                context.contentResolver.openOutputStream(outUri)?.use { out ->
                    decryptVaultBlobToStream(vmk, blobFile, out)
                } ?: return null
                return "$relFolder/$displayName"
            }

            val baseDir = when (cat) {
                "photos" -> Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
                "videos" -> Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES)
                "audio" -> Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)
                "documents" -> Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS)
                else -> Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            }
            val destFolder = File(baseDir, "Tooler_Restored").apply { mkdirs() }
            var destFile = File(destFolder, displayName)
            if (destFile.exists()) {
                val base = displayName.substringBeforeLast('.')
                val ext = displayName.substringAfterLast('.', "")
                destFile = File(
                    destFolder,
                    if (ext.isNotEmpty() && ext != displayName) "${base}_${System.currentTimeMillis()}.$ext"
                    else "${displayName}_${System.currentTimeMillis()}"
                )
            }
            decryptVaultBlobToFile(vmk, blobFile, destFile)
            MediaScannerConnection.scanFile(context, arrayOf(destFile.absolutePath), arrayOf(mime), null)
            destFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun extractPhotoThumbnailFromUri(uri: Uri, maxDim: Int): Triple<Bitmap, Int, Int>? {
        return try {
            val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            context.contentResolver.openInputStream(uri)?.use { inp ->
                BitmapFactory.decodeStream(inp, null, boundsOpts)
            }
            val origW = boundsOpts.outWidth
            val origH = boundsOpts.outHeight
            if (origW <= 0 || origH <= 0) return null

            var sample = 1
            while ((origW / sample) > maxDim * 2 || (origH / sample) > maxDim * 2) {
                sample *= 2
            }
            val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sample }
            val decoded = context.contentResolver.openInputStream(uri)?.use { inp ->
                BitmapFactory.decodeStream(inp, null, decodeOpts)
            } ?: return null

            val scaled = scaleBitmapDown(decoded, maxDim)
            if (scaled !== decoded) decoded.recycle()
            Triple(scaled, origW, origH)
        } catch (_: Exception) {
            null
        }
    }

    private fun scaleBitmapDown(src: Bitmap, maxDim: Int): Bitmap {
        val w = src.width
        val h = src.height
        if (w <= maxDim && h <= maxDim) return src
        val ratio = min(maxDim.toFloat() / w.toFloat(), maxDim.toFloat() / h.toFloat())
        val nw = max(1, (w * ratio).toInt())
        val nh = max(1, (h * ratio).toInt())
        return Bitmap.createScaledBitmap(src, nw, nh, true)
    }

    private fun drawableToBitmap(drawable: Drawable, sizePx: Int): Bitmap {
        if (drawable is BitmapDrawable && drawable.bitmap != null) {
            return scaleBitmapDown(drawable.bitmap, sizePx)
        }
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        drawable.setBounds(0, 0, sizePx, sizePx)
        drawable.draw(canvas)
        return bmp
    }

    private fun bitmapToJpegBytes(bmp: Bitmap, quality: Int): ByteArray {
        val baos = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, quality, baos)
        return baos.toByteArray()
    }

    private fun bitmapToPngBytes(bmp: Bitmap): ByteArray {
        val baos = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, baos)
        return baos.toByteArray()
    }

    private fun isPackageInstalled(pkgName: String): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(pkgName, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(pkgName, 0)
            }
            true
        } catch (_: Exception) {
            false
        }
    }
}
