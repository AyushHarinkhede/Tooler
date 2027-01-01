package com.tooler.tooler

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.provider.Settings
import android.view.View
import android.view.WindowManager
import java.security.MessageDigest

/**
 * Centralized native privacy & anti-tamper window shield for Tooler.
 *
 * When enabled (synced with Settings -> "App Data Tamper Protection", default ON):
 *  - Sets `FLAG_SECURE` to block screenshots, screen recording, casting/MediaProjection,
 *    and pixel-based software-lens / OCR captures (e.g. Google Lens, Circle to Search).
 *  - Disables Android 13+ Recents thumbnail screenshots (`setRecentsScreenshotEnabled(false)`).
 *  - Excludes window hierarchy from OS Content Capture / Live Text & third-party Autofill
 *    scraping while leaving Tooler's explicit in-app Copy/Paste buttons fully working.
 *  - Coordinates cleanly with [ToolerSecureVaultEngine] so closing Secure Folder never
 *    strips `FLAG_SECURE` while Tamper Protection remains enabled.
 *  - Enables `filterTouchesWhenObscured` (tapjacking protection) while Secure Folder is active.
 *  - Propagates `FLAG_SECURE` live to [ToolerFloatingCalcService] overlay windows.
 */
object ToolerAppShield {
    private const val PREFS_NAME = "tooler_app_shield_prefs"
    private const val KEY_SHIELD_ENABLED = "shield_enabled"

    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var vaultSecureOverride: Boolean = false

    fun isEnabled(context: Context): Boolean {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_SHIELD_ENABLED, true)
    }

    fun isEffectiveSecure(context: Context): Boolean {
        return isEnabled(context) || vaultSecureOverride
    }

    fun setEnabled(activity: Activity, enabled: Boolean) {
        val prefs = activity.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putBoolean(KEY_SHIELD_ENABLED, enabled).apply()
        applyToActivity(activity)
        ToolerFloatingCalcService.refreshShieldFlags(activity.applicationContext)
    }

    fun setVaultSecureOverride(activity: Activity, enabled: Boolean) {
        vaultSecureOverride = enabled
        applyToActivity(activity)
        ToolerFloatingCalcService.refreshShieldFlags(activity.applicationContext)
    }

    fun applyToActivity(activity: Activity) {
        val secure = isEffectiveSecure(activity)
        val tapjackGuard = vaultSecureOverride
        val run = Runnable {
            try {
                if (secure) {
                    activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    activity.setRecentsScreenshotEnabled(!secure)
                }

                val decor = activity.window?.decorView
                if (decor != null) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        decor.importantForContentCapture = if (secure) {
                            View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
                        } else {
                            View.IMPORTANT_FOR_CONTENT_CAPTURE_AUTO
                        }
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        decor.importantForAutofill = if (secure) {
                            View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
                        } else {
                            View.IMPORTANT_FOR_AUTOFILL_AUTO
                        }
                    }
                    decor.filterTouchesWhenObscured = tapjackGuard
                }
            } catch (_: Throwable) {}
        }

        if (Looper.myLooper() == Looper.getMainLooper()) {
            run.run()
        } else {
            mainHandler.post(run)
        }
    }

    /**
     * Copies text explicitly requested by the user while marking it sensitive on
     * Android 13+ so OS clipboard preview chips and keyboard suggestions hide it.
     */
    fun copySensitiveText(context: Context, label: String, text: String): Boolean {
        return try {
            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                ?: return false
            val clip = ClipData.newPlainText(label, text)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                clip.description.extras = PersistableBundle().apply {
                    putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
                }
            }
            cm.setPrimaryClip(clip)
            true
        } catch (_: Throwable) {
            false
        }
    }

    /**
     * Computes a factual runtime security snapshot for diagnostics and integrity UI.
     */
    fun getRuntimeHardeningStatus(context: Context): Map<String, Any?> {
        val shieldOn = isEnabled(context)
        val effectiveSecure = isEffectiveSecure(context)
        val adbEnabled = try {
            Settings.Global.getInt(context.contentResolver, Settings.Global.ADB_ENABLED, 0) != 0
        } catch (_: Throwable) {
            false
        }
        val isDebuggable = (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        val installerSource = resolveInstallerPackage(context)
        val certSha256 = resolveSigningCertSha256(context)

        return mapOf(
            "shieldEnabled" to shieldOn,
            "flagSecureActive" to effectiveSecure,
            "vaultOverrideActive" to vaultSecureOverride,
            "recentsCaptureBlocked" to (effectiveSecure && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU),
            "contentCaptureBlocked" to (effectiveSecure && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q),
            "autofillBlocked" to (effectiveSecure && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O),
            "adbDebuggingEnabled" to adbEnabled,
            "isDebuggableBuild" to isDebuggable,
            "isEmulator" to isProbablyEmulator(),
            "installerSource" to installerSource,
            "signingCertSha256" to certSha256
        )
    }

    private fun resolveInstallerPackage(context: Context): String {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val info = context.packageManager.getInstallSourceInfo(context.packageName)
                info.installingPackageName ?: info.initiatingPackageName ?: "sideloaded"
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getInstallerPackageName(context.packageName) ?: "sideloaded"
            }
        } catch (_: Throwable) {
            "unknown"
        }
    }

    private fun resolveSigningCertSha256(context: Context): String {
        return try {
            val pm = context.packageManager
            val rawBytes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val pkg = pm.getPackageInfo(
                    context.packageName,
                    PackageManager.GET_SIGNING_CERTIFICATES
                )
                val info = pkg.signingInfo ?: return ""
                val sigs = if (info.hasMultipleSigners()) info.apkContentsSigners else info.signingCertificateHistory
                sigs?.firstOrNull()?.toByteArray() ?: return ""
            } else {
                @Suppress("DEPRECATION")
                val pkg = pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNATURES)
                @Suppress("DEPRECATION")
                pkg.signatures?.firstOrNull()?.toByteArray() ?: return ""
            }
            val digest = MessageDigest.getInstance("SHA-256").digest(rawBytes)
            digest.joinToString("") { "%02X".format(it) }
        } catch (_: Throwable) {
            ""
        }
    }

    private fun isProbablyEmulator(): Boolean {
        val fp = Build.FINGERPRINT.lowercase()
        val model = Build.MODEL.lowercase()
        val brand = Build.BRAND.lowercase()
        val device = Build.DEVICE.lowercase()
        return fp.startsWith("generic") ||
            fp.contains("vbox") ||
            fp.contains("emulator") ||
            model.contains("emulator") ||
            model.contains("android sdk built for") ||
            (brand.startsWith("generic") && device.startsWith("generic"))
    }
}
