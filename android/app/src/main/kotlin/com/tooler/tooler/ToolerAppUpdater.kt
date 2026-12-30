package com.tooler.tooler

import android.app.Activity
import android.app.DownloadManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.lang.ref.WeakReference
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread

/**
 * TOOLER IN-APP GITHUB APK SELF-UPDATER
 * ---------------------------------------------------------------------------
 * - Locks remote lookup to the exact latest commit SHA on `main` so Fastly CDN
 *   branch lag never reports a stale/smaller APK size or mismatched version
 * - Verifies byte completeness, ZIP magic, package name, AND signing-cert SHA-256
 *   match with the installed app before prompting Android installation
 * - Installs via Android `PackageInstaller.Session` with live status callbacks
 *   (supports self-update without prompt on API 31+ when Tooler is the installer,
 *   catches cancel/conflict errors accurately, and falls back to internal
 *   `FileProvider` `startActivityForResult` when needed)
 */
class ToolerAppUpdater(
    private val context: Context,
    activity: Activity? = null
) {

    companion object {
        const val REQ_CODE_INSTALL_APK = 9049
        private const val ACTION_INSTALL_SESSION_STATUS =
            "com.tooler.tooler.ACTION_APP_UPDATE_INSTALL_STATUS"
        private const val REPO_OWNER = "AyushHarinkhede"
        private const val REPO_NAME = "Tooler"
        private const val APK_FILE_NAME = "Tooler.apk"
        private const val PUBSPEC_MAIN_RAW_URL =
            "https://raw.githubusercontent.com/$REPO_OWNER/$REPO_NAME/main/pubspec.yaml"
        private const val TREE_API_URL =
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/git/trees/main"
        private const val MAIN_COMMIT_API_URL =
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/commits/main?per_page=1"
        private const val APK_COMMITS_API_URL =
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/commits?path=$APK_FILE_NAME&per_page=1"
        private const val LATEST_RELEASE_API =
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/releases/latest"
        private const val LATEST_MANIFEST_URL =
            "https://github.com/$REPO_OWNER/$REPO_NAME/releases/latest/download/update.json"
        private val MAIN_BRANCH_RAW_URLS = listOf(
            "https://raw.githubusercontent.com/$REPO_OWNER/$REPO_NAME/main/$APK_FILE_NAME",
            "https://github.com/$REPO_OWNER/$REPO_NAME/raw/main/$APK_FILE_NAME"
        )
        private const val RELEASE_DIRECT_FALLBACK_URL =
            "https://github.com/$REPO_OWNER/$REPO_NAME/releases/latest/download/$APK_FILE_NAME"
        internal const val ERROR_CODE_SIGNATURE_MISMATCH = "signature_mismatch"

        internal fun shouldUseMediaStoreDownloads(sdkInt: Int): Boolean =
            sdkInt >= Build.VERSION_CODES.Q

        internal fun compareVersionNames(left: String, right: String): Int {
            fun parse(raw: String): List<Int> =
                raw.trim()
                    .removePrefix("v")
                    .removePrefix("V")
                    .substringBefore('-')
                    .substringBefore('+')
                    .split('.')
                    .mapNotNull { part -> part.filter { it.isDigit() }.toIntOrNull() }

            val a = parse(left)
            val b = parse(right)
            if (a.isEmpty() && b.isEmpty()) return 0
            val maxLen = maxOf(a.size, b.size)
            for (i in 0 until maxLen) {
                val av = a.getOrElse(i) { 0 }
                val bv = b.getOrElse(i) { 0 }
                if (av != bv) return av.compareTo(bv)
            }
            return 0
        }

        internal fun isRemoteVersionNewer(
            remoteCode: Long,
            currentCode: Long,
            remoteName: String,
            currentName: String
        ): Boolean {
            if (remoteCode > 0L) return remoteCode > currentCode
            val cleanRemote = remoteName.trim()
            if (cleanRemote.isEmpty()) return false
            if (currentName.trim().isEmpty()) return true
            return compareVersionNames(cleanRemote, currentName) > 0
        }

        internal fun isDownloadedBuildStaleForTarget(
            downloadedCode: Long,
            installedCode: Long,
            expectedRemoteCode: Long
        ): Boolean {
            if (downloadedCode in 1 until installedCode) return true
            if (expectedRemoteCode > installedCode && downloadedCode in 1 until expectedRemoteCode) {
                return true
            }
            return false
        }

        internal fun parseIsoEpochMs(iso: String): Long {
            val trimmed = iso.trim()
            if (trimmed.isEmpty()) return -1L
            val patterns = listOf(
                "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
                "yyyy-MM-dd'T'HH:mm:ss'Z'",
                "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
                "yyyy-MM-dd'T'HH:mm:ssXXX"
            )
            for (pattern in patterns) {
                try {
                    val parser = SimpleDateFormat(pattern, Locale.US).apply {
                        isLenient = false
                        if (pattern.endsWith("'Z'")) {
                            timeZone = TimeZone.getTimeZone("UTC")
                        }
                    }
                    val parsed: Date = parser.parse(trimmed) ?: continue
                    return parsed.time
                } catch (_: Exception) {
                }
            }
            return -1L
        }

        internal fun formatIsoPublishedDate(iso: String): String {
            val trimmed = iso.trim()
            if (trimmed.isEmpty()) return ""
            val epochMs = parseIsoEpochMs(trimmed)
            if (epochMs > 0L) {
                return try {
                    val out = SimpleDateFormat("dd MMM yyyy, hh:mm a z", Locale.ENGLISH).apply {
                        timeZone = TimeZone.getDefault()
                    }
                    out.format(Date(epochMs))
                } catch (_: Exception) {
                    trimmed
                }
            }
            return trimmed
        }

        internal fun parseReleaseVersionCode(name: String, body: String): Long {
            val regex = Regex("""(?i)\bbuild\s*`?(\d{3,})`?""")
            val fromName = regex.find(name)?.groupValues?.getOrNull(1)?.toLongOrNull()
            if (fromName != null && fromName > 0L) return fromName
            val fromBody = regex.find(body)?.groupValues?.getOrNull(1)?.toLongOrNull()
            if (fromBody != null && fromBody > 0L) return fromBody
            return 0L
        }

        internal fun parseReleaseNotesFromBody(body: String): String {
            val trimmed = body.trim()
            if (trimmed.isEmpty()) return ""
            val lines = trimmed.replace("\r\n", "\n").lines()
            val collected = mutableListOf<String>()
            var startedWhatsNew = false
            for (rawLine in lines) {
                val line = rawLine.trim()
                if (line.isEmpty()) {
                    if (startedWhatsNew && collected.isNotEmpty()) continue
                    continue
                }
                if (line.startsWith("### ") || line.startsWith("## ")) {
                    val lower = line.lowercase(Locale.ROOT)
                    if (lower.contains("what's new") || lower.contains("whats new")) {
                        startedWhatsNew = true
                        continue
                    }
                    if (startedWhatsNew || collected.isNotEmpty()) {
                        break
                    }
                    continue
                }
                val lower = line.lowercase(Locale.ROOT)
                if (lower.startsWith("**full changelog**") ||
                    lower.startsWith("full changelog:") ||
                    line == "---"
                ) {
                    break
                }
                val cleaned = line
                    .replace(Regex("""^[-*•]\s*"""), "")
                    .replace(Regex("""\[([^\]]+)]\([^)]+\)"""), "$1")
                    .replace("`", "")
                    .replace("**", "")
                    .trim()
                if (cleaned.isNotEmpty()) {
                    collected.add(cleaned)
                }
            }
            return collected.joinToString(" ").trim().take(500)
        }

        private fun unescapeJsonString(raw: String): String {
            val sb = StringBuilder(raw.length)
            var i = 0
            while (i < raw.length) {
                val ch = raw[i]
                if (ch == '\\' && i + 1 < raw.length) {
                    when (val next = raw[i + 1]) {
                        '"' -> sb.append('"')
                        '\\' -> sb.append('\\')
                        '/' -> sb.append('/')
                        'n' -> sb.append('\n')
                        'r' -> sb.append('\r')
                        't' -> sb.append('\t')
                        'b' -> sb.append('\b')
                        'u' -> {
                            if (i + 5 < raw.length) {
                                val code = raw.substring(i + 2, i + 6).toIntOrNull(16)
                                if (code != null) {
                                    sb.append(code.toChar())
                                    i += 6
                                    continue
                                }
                            }
                            sb.append(next)
                        }
                        else -> sb.append(next)
                    }
                    i += 2
                } else {
                    sb.append(ch)
                    i++
                }
            }
            return sb.toString()
        }

        private fun extractJsonString(json: String, key: String): String {
            val pattern = Regex("\"${Regex.escape(key)}\"\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"")
            val raw = pattern.find(json)?.groupValues?.getOrNull(1) ?: return ""
            return unescapeJsonString(raw).trim()
        }

        private fun extractJsonLong(json: String, key: String): Long {
            val pattern = Regex("\"${Regex.escape(key)}\"\\s*:\\s*(\\d+)")
            return pattern.find(json)?.groupValues?.getOrNull(1)?.toLongOrNull() ?: -1L
        }

        internal fun parseUpdateManifestJson(jsonText: String): ReleaseManifest? {
            val trimmed = jsonText.trim()
            if (!trimmed.startsWith("{")) return null
            val versionName = extractJsonString(trimmed, "versionName").removePrefix("v")
            val versionCode = extractJsonLong(trimmed, "versionCode").coerceAtLeast(0L)
            val publishedAtIso = extractJsonString(trimmed, "publishedAt")
            val releaseNotes = extractJsonString(trimmed, "releaseNotes").take(500)
            val apkUrl = extractJsonString(trimmed, "apkUrl")
            val apkSize = extractJsonLong(trimmed, "apkSize")
            if (versionName.isEmpty() && versionCode <= 0L && apkUrl.isEmpty()) {
                return null
            }
            return ReleaseManifest(
                versionName = versionName,
                versionCode = versionCode,
                publishedAtIso = publishedAtIso,
                releaseNotes = releaseNotes,
                apkUrl = apkUrl,
                apkSize = apkSize
            )
        }

        internal fun shouldPreferReleaseOverMain(
            releaseVersionCode: Long,
            pubVersionCode: Long,
            apkCommitEpochMs: Long,
            releasePublishedEpochMs: Long
        ): Boolean {
            if (releaseVersionCode > 0L && pubVersionCode > 0L && releaseVersionCode >= pubVersionCode) {
                return true
            }
            if (releaseVersionCode > 0L && pubVersionCode > releaseVersionCode) {
                // Only serve main/Tooler.apk when we can verify it was actually updated
                // at or after the latest GitHub Release; otherwise main/Tooler.apk is stale.
                return apkCommitEpochMs <= 0L ||
                    (releasePublishedEpochMs > 0L && apkCommitEpochMs < releasePublishedEpochMs)
            }
            if (apkCommitEpochMs > 0L && releasePublishedEpochMs > 0L && apkCommitEpochMs < releasePublishedEpochMs) {
                return true
            }
            return apkCommitEpochMs <= 0L
        }

        internal fun parseUpdateMetadata(text: String): UpdateMetadata {
            val version = Regex("""(?m)^version:[ \t]*([^\s+]+)(?:\+(\d+))?""").find(text)
                ?: return UpdateMetadata()
            val code = version.groupValues[2].toLongOrNull() ?: 0L
            val notes = if (code > 0) {
                text.lineSequence().firstOrNull { it.startsWith("tooler_release_notes_$code:") }
                    ?.substringAfter(':')?.trim()?.take(500).orEmpty()
            } else ""
            val publishedAt = if (code > 0) {
                text.lineSequence().firstOrNull { it.startsWith("tooler_published_$code:") }
                    ?.substringAfter(':')?.trim()?.take(120).orEmpty()
            } else ""
            return UpdateMetadata(version.groupValues[1], code, notes, publishedAt)
        }
    }

    internal data class ReleaseManifest(
        val versionName: String = "",
        val versionCode: Long = 0L,
        val publishedAtIso: String = "",
        val releaseNotes: String = "",
        val apkUrl: String = "",
        val apkSize: Long = -1L
    )

    internal data class UpdateMetadata(
        val name: String = "",
        val code: Long = 0,
        val notes: String = "",
        val publishedAt: String = ""
    )

    private data class ApkSource(
        val url: String,
        val totalBytes: Long,
        val versionName: String,
        val versionCode: Long,
        val commitSha: String,
        val sourceLabel: String,
        val candidateUrls: List<String> = emptyList(),
        val releaseNotes: String = "",
        val publishedAt: String = "",
        val publishedEpochMs: Long = -1L
    )

    private class SignatureMismatchException(
        message: String,
        val versionName: String,
        val versionCode: Long
    ) : IllegalStateException(message)

    private var activityRef: WeakReference<Activity>? = activity?.let { WeakReference(it) }
    private val mainHandler = Handler(Looper.getMainLooper())
    private val isBusy = AtomicBoolean(false)
    private val isCheckingMeta = AtomicBoolean(false)
    private val cancelRequested = AtomicBoolean(false)
    private val receiverRegistered = AtomicBoolean(false)

    @Volatile
    private var activeConnection: HttpURLConnection? = null

    @Volatile
    private var awaitingInstallPermission = false

    @Volatile
    private var cachedSource: ApkSource? = null

    @Volatile
    private var lastSourceResolvedAtMs: Long = 0L

    @Volatile
    var progressSink: EventChannel.EventSink? = null

    @Volatile
    var pendingInstallApkPath: String? = null

    @Volatile
    private var lastSavedFilesLocation: String = ""

    private val installStatusReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            if (intent == null || intent.action != ACTION_INSTALL_SESSION_STATUS) return
            val statusCode = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -999)
            val legacyStatus = intent.getIntExtra("android.content.pm.extra.LEGACY_STATUS", 0)
            val statusMsg = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: ""
            val currentApkPath = pendingInstallApkPath ?: ""
            val apkFile = currentApkPath.takeIf { it.isNotBlank() }?.let { File(it) }
            val sizeBytes = apkFile?.length() ?: -1L

            when (statusCode) {
                PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    val confirmIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(Intent.EXTRA_INTENT)
                    }
                    if (confirmIntent != null) {
                        try {
                            launchActivitySafely(confirmIntent)
                            emitState(
                                status = "installing",
                                progress = 1.0,
                                receivedBytes = sizeBytes,
                                totalBytes = sizeBytes,
                                message = "Tap Update in Android prompt to install — Tooler will restart.",
                                apkPath = currentApkPath
                            )
                            return
                        } catch (_: Exception) {
                        }
                    }
                    if (apkFile != null && apkFile.exists() && isZipApkMagic(apkFile)) {
                        launchFileProviderInstallerFallback(apkFile, sizeBytes, cachedSource)
                    } else {
                        emitState(
                            status = "error",
                            progress = 0.0,
                            receivedBytes = sizeBytes,
                            totalBytes = sizeBytes,
                            message = "Unable to show Android installer prompt.",
                            apkPath = currentApkPath
                        )
                    }
                }
                PackageInstaller.STATUS_SUCCESS -> {
                    emitState(
                        status = "installing",
                        progress = 1.0,
                        receivedBytes = sizeBytes,
                        totalBytes = sizeBytes,
                        message = "Update installed cleanly!",
                        apkPath = currentApkPath
                    )
                }
                PackageInstaller.STATUS_FAILURE_ABORTED -> {
                    emitState(
                        status = "ready",
                        progress = 1.0,
                        receivedBytes = sizeBytes,
                        totalBytes = sizeBytes,
                        message = "Installation canceled — tap Install Update to retry.",
                        apkPath = currentApkPath
                    )
                }
                PackageInstaller.STATUS_FAILURE_CONFLICT -> {
                    val isDowngrade = legacyStatus == -25 ||
                        statusMsg.contains("DOWNGRADE", ignoreCase = true)
                    val isSignatureConflict = !isDowngrade && (
                        legacyStatus == -7 ||
                            statusMsg.contains("INCOMPATIBLE", ignoreCase = true) ||
                            statusMsg.contains("SIGNATURE", ignoreCase = true)
                        )
                    val conflictPrefix = when {
                        isDowngrade ->
                            "Downgrade blocked: installed Tooler has a newer build code than this APK"
                        isSignatureConflict ->
                            "This older build uses a different signing key. Back up your data, uninstall Tooler, then install the new Tooler.apk from Downloads"
                        else ->
                            "Signature or version conflict with existing app. Back up your data, uninstall old build first, then install Tooler.apk"
                    }
                    emitState(
                        status = "error",
                        progress = 0.0,
                        receivedBytes = sizeBytes,
                        totalBytes = sizeBytes,
                        message = formatInstallerFailure(conflictPrefix, statusMsg),
                        apkPath = currentApkPath,
                        errorCode = if (isSignatureConflict) ERROR_CODE_SIGNATURE_MISMATCH else ""
                    )
                }
                PackageInstaller.STATUS_FAILURE_STORAGE -> {
                    emitState(
                        status = "error",
                        progress = 0.0,
                        receivedBytes = sizeBytes,
                        totalBytes = sizeBytes,
                        message = "Not enough device storage to install Tooler update.",
                        apkPath = currentApkPath
                    )
                }
                PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> {
                    emitState(
                        status = "error",
                        progress = 0.0,
                        receivedBytes = sizeBytes,
                        totalBytes = sizeBytes,
                        message = formatInstallerFailure("APK ABI/OS incompatible with device", statusMsg),
                        apkPath = currentApkPath
                    )
                }
                else -> {
                    val isDowngrade = legacyStatus == -25 ||
                        statusMsg.contains("DOWNGRADE", ignoreCase = true)
                    val msg = if (isDowngrade) {
                        formatInstallerFailure(
                            "Downgrade blocked: installed Tooler has a newer build code than this APK",
                            statusMsg
                        )
                    } else {
                        formatInstallerFailure("Android PackageInstaller rejected update", statusMsg)
                    }
                    emitState(
                        status = "error",
                        progress = 0.0,
                        receivedBytes = sizeBytes,
                        totalBytes = sizeBytes,
                        message = msg,
                        apkPath = currentApkPath
                    )
                }
            }
        }
    }

    private fun ensureInstallReceiverRegistered() {
        if (receiverRegistered.compareAndSet(false, true)) {
            try {
                ContextCompat.registerReceiver(
                    context.applicationContext,
                    installStatusReceiver,
                    IntentFilter(ACTION_INSTALL_SESSION_STATUS),
                    ContextCompat.RECEIVER_NOT_EXPORTED
                )
            } catch (_: Exception) {
                receiverRegistered.set(false)
            }
        }
    }

    fun dispose() {
        if (receiverRegistered.compareAndSet(true, false)) {
            try {
                context.applicationContext.unregisterReceiver(installStatusReceiver)
            } catch (_: Exception) {
            }
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_CODE_INSTALL_APK) return false
        val currentApkPath = pendingInstallApkPath ?: ""
        val sizeBytes = currentApkPath.takeIf { it.isNotBlank() }?.let { File(it).length() } ?: -1L
        if (resultCode == Activity.RESULT_CANCELED) {
            emitState(
                status = "ready",
                progress = 1.0,
                receivedBytes = sizeBytes,
                totalBytes = sizeBytes,
                message = "Installation canceled — tap Install Update to retry.",
                apkPath = currentApkPath
            )
        } else if (resultCode != Activity.RESULT_OK) {
            val extraErr = data?.getIntExtra("android.intent.extra.INSTALL_RESULT", -1) ?: -1
            emitState(
                status = "error",
                progress = 0.0,
                receivedBytes = sizeBytes,
                totalBytes = sizeBytes,
                message = "Android installer did not complete (code $extraErr). Try tapping Install Update again.",
                apkPath = currentApkPath
            )
        }
        return true
    }

    fun attachActivity(activity: Activity?) {
        activityRef = activity?.let { WeakReference(it) }
    }

    private fun launchActivitySafely(intent: Intent) {
        val act = activityRef?.get()
        if (act != null && !act.isFinishing && !act.isDestroyed) {
            act.startActivity(intent)
        } else {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
        }
    }

    private fun currentPkgVersion(): Pair<String, Long> {
        return try {
            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    context.packageName,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(context.packageName, 0)
            }
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pkgInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pkgInfo.versionCode.toLong()
            }
            (pkgInfo.versionName ?: BuildConfig.VERSION_NAME) to code
        } catch (_: Exception) {
            BuildConfig.VERSION_NAME to BuildConfig.VERSION_CODE.toLong()
        }
    }

    private fun emitState(
        status: String,
        progress: Double = 0.0,
        receivedBytes: Long = 0L,
        totalBytes: Long = -1L,
        speedBytesPerSec: Long = 0L,
        etaSeconds: Int = -1,
        message: String = "",
        apkPath: String = "",
        source: ApkSource? = cachedSource,
        savedFilesLocation: String = lastSavedFilesLocation,
        errorCode: String = ""
    ) {
        val sink = progressSink ?: return
        val (curName, curCode) = currentPkgVersion()
        val effectiveTotal = if (totalBytes > 0L) totalBytes else (source?.totalBytes ?: -1L)
        val payload = hashMapOf<String, Any>(
            "status" to status,
            "progress" to progress.coerceIn(0.0, 1.0),
            "receivedBytes" to receivedBytes,
            "totalBytes" to effectiveTotal,
            "speedBytesPerSec" to speedBytesPerSec,
            "etaSeconds" to etaSeconds,
            "currentVersionName" to curName,
            "currentVersionCode" to curCode,
            "remoteVersionName" to (source?.versionName ?: ""),
            "remoteVersionCode" to (source?.versionCode ?: 0L),
            "commitSha" to (source?.commitSha ?: ""),
            "publishedAt" to (source?.publishedAt ?: ""),
            "publishedEpochMs" to (source?.publishedEpochMs ?: -1L),
            "sourceLabel" to (source?.sourceLabel ?: "Official Build"),
            "savedFilesLocation" to savedFilesLocation,
            "message" to sanitizeUserError(message, message),
            "apkPath" to apkPath,
            "errorCode" to errorCode
        )
        mainHandler.post {
            try {
                sink.success(payload)
            } catch (_: Exception) {
            }
        }
    }

    fun isOnUnmeteredWifi(): Boolean {
        return try {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return false
            val activeNetwork = cm.activeNetwork ?: return false
            val caps = cm.getNetworkCapabilities(activeNetwork) ?: return false
            val isWifi = caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
            val hasInternet = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            val notMetered = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) ||
                !cm.isActiveNetworkMetered
            isWifi && hasInternet && notMetered
        } catch (_: Exception) {
            false
        }
    }

    fun getCurrentVersionInfo(): Map<String, Any> {
        val (name, code) = currentPkgVersion()
        val cached = cachedSource
        val (localBytes, localSource) = resolveLocalApkSizeAndLabel()
        val readyLocal = findVerifiedLocalUpgradeApk(code)
        val savedLoc = lastSavedFilesLocation.ifBlank {
            if (localSource.startsWith("Downloads")) localSource else ""
        }
        return hashMapOf(
            "versionName" to name,
            "versionCode" to code,
            "canInstallPackages" to canInstallUnknownPackages(),
            "remoteVersionName" to (cached?.versionName ?: (readyLocal?.versionName ?: "")),
            "remoteVersionCode" to (cached?.versionCode ?: (readyLocal?.versionCode ?: 0L)),
            "remoteTotalBytes" to (cached?.totalBytes ?: (readyLocal?.file?.length() ?: -1L)),
            "publishedAt" to (cached?.publishedAt ?: ""),
            "publishedEpochMs" to (cached?.publishedEpochMs ?: -1L),
            "localApkBytes" to localBytes,
            "localApkSource" to localSource,
            "savedFilesLocation" to savedLoc,
            "localUpgradeReady" to (readyLocal != null),
            "commitSha" to (cached?.commitSha ?: "")
        )
    }

    private data class VerifiedLocalApk(
        val file: File,
        val versionName: String,
        val versionCode: Long,
        val label: String
    )

    private fun verifyApkNonThrowing(file: File): Pair<String, Long>? {
        return try {
            val pair = verifyDownloadedApk(file)
            (pair.first ?: "") to (pair.second ?: 0L)
        } catch (_: Exception) {
            null
        }
    }

    private fun findVerifiedLocalUpgradeApk(curCode: Long): VerifiedLocalApk? {
        val candidateFiles = linkedMapOf<String, Pair<File, String>>()
        try {
            val cached = File(getUpdatesDirectory(), APK_FILE_NAME)
            if (cached.exists() && cached.length() > 65536L) {
                candidateFiles[cached.absolutePath] = cached to "App Cache ($APK_FILE_NAME)"
            }
        } catch (_: Exception) {
        }
        try {
            val dlDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val toolerDir = File(dlDir, "Tooler")
            listOf(dlDir, toolerDir).forEach { dir ->
                if (dir.exists() && dir.isDirectory) {
                    dir.listFiles()
                        ?.filter {
                            it.isFile &&
                                it.name.startsWith("Tooler", ignoreCase = true) &&
                                it.name.endsWith(".apk", ignoreCase = true) &&
                                it.length() > 65536L
                        }
                        ?.forEach { f ->
                            val label = if (dir == toolerDir) {
                                "Downloads/Tooler/${f.name}"
                            } else {
                                "Downloads/${f.name}"
                            }
                            candidateFiles.putIfAbsent(f.absolutePath, f to label)
                        }
                }
            }
        } catch (_: Exception) {
        }

        var best: VerifiedLocalApk? = null
        candidateFiles.values.forEach { (file, label) ->
            val meta = verifyApkNonThrowing(file)
            if (meta != null && meta.second > curCode) {
                val bestCode = best?.versionCode ?: -1L
                if (best == null || meta.second > bestCode) {
                    best = VerifiedLocalApk(file, meta.first, meta.second, label)
                }
            }
        }
        return best
    }

    /**
     * Copies any verified pending update APK or the active installed APK directly
     * to public Downloads so `Tooler_vX.Y.Z.apk` always appears in Android Files.
     */
    fun saveCurrentApkToFiles(onComplete: (Map<String, Any>) -> Unit) {
        thread(name = "ToolerSaveApkToFiles", isDaemon = true) {
            try {
                val (verName, curCode) = currentPkgVersion()
                val cachedUpdate = File(getUpdatesDirectory(), APK_FILE_NAME)
                val cachedMeta = if (cachedUpdate.exists() && cachedUpdate.length() > 65536L) {
                    verifyApkNonThrowing(cachedUpdate)
                } else {
                    null
                }
                val sourceFile: File
                val exportVersion: String
                if (cachedMeta != null && cachedMeta.second > curCode) {
                    sourceFile = cachedUpdate
                    exportVersion = cachedMeta.first.ifBlank { verName }
                } else {
                    val srcDir = context.applicationInfo?.sourceDir
                        ?: throw IllegalStateException("Installed app APK unavailable")
                    val installedFile = File(srcDir)
                    if (!installedFile.exists() || !isZipApkMagic(installedFile)) {
                        throw IllegalStateException("App base APK cannot be read")
                    }
                    sourceFile = installedFile
                    exportVersion = verName
                }

                val savedLoc = mirrorToDownloadsFolder(sourceFile, exportVersion)
                if (savedLoc.isBlank()) {
                    throw IllegalStateException("Could not write APK to Downloads")
                }
                val (localBytes, localSource) = resolveLocalApkSizeAndLabel()
                mainHandler.post {
                    onComplete(
                        hashMapOf(
                            "ok" to true,
                            "savedLocation" to savedLoc,
                            "localApkBytes" to if (localBytes > 0L) localBytes else sourceFile.length(),
                            "localApkSource" to localSource.ifBlank { savedLoc }
                        )
                    )
                }
            } catch (e: Exception) {
                mainHandler.post {
                    onComplete(
                        hashMapOf(
                            "ok" to false,
                            "error" to (e.message ?: "Failed to save APK to Files")
                        )
                    )
                }
            }
        }
    }

    /**
     * Installs from a verified newer APK file in phone Downloads / cache if available,
     * falling back to MediaStore Downloads URI copy into internal cache if scoped-only.
     */
    fun syncAndInstallFromFiles(): Boolean {
        val (_, curCode) = currentPkgVersion()
        val directBest = findVerifiedLocalUpgradeApk(curCode)
        if (directBest != null) {
            val updatesDir = getUpdatesDirectory()
            val staged = File(updatesDir, APK_FILE_NAME)
            if (directBest.file.absolutePath != staged.absolutePath) {
                directBest.file.copyTo(staged, overwrite = true)
            }
            pendingInstallApkPath = staged.absolutePath
            val savedLoc = ensureDownloadsMirror(staged, directBest.versionName, directBest.label.startsWith("Downloads"))
            val effectiveLabel = savedLoc.ifBlank { directBest.label }
            val src = ApkSource(
                url = "",
                totalBytes = staged.length(),
                versionName = directBest.versionName,
                versionCode = directBest.versionCode,
                commitSha = "",
                sourceLabel = effectiveLabel
            )
            cachedSource = src
            emitState(
                status = "ready",
                progress = 1.0,
                receivedBytes = staged.length(),
                totalBytes = staged.length(),
                message = "Synced $effectiveLabel • Launching Installer...",
                apkPath = staged.absolutePath,
                source = src,
                savedFilesLocation = lastSavedFilesLocation
            )
            mainHandler.post {
                triggerSystemInstallInternal(staged, staged.length(), src)
            }
            return true
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val resolver = context.contentResolver
                resolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME),
                    "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?",
                    arrayOf("Tooler%.apk"),
                    "${MediaStore.MediaColumns.DATE_MODIFIED} DESC"
                )?.use { cursor ->
                    val idCol = cursor.getColumnIndex(MediaStore.MediaColumns._ID)
                    val nameCol = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
                    while (cursor.moveToNext()) {
                        if (idCol < 0) continue
                        val uri = ContentUris.withAppendedId(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cursor.getLong(idCol))
                        val disp = if (nameCol >= 0) cursor.getString(nameCol) else APK_FILE_NAME
                        val tmp = File(getUpdatesDirectory(), "Tooler.files.part")
                        try {
                            resolver.openInputStream(uri)?.use { input ->
                                FileOutputStream(tmp).use { out ->
                                    input.copyTo(out)
                                    out.flush()
                                }
                            }
                            val meta = verifyApkNonThrowing(tmp)
                            if (meta != null && meta.second > curCode) {
                                val staged = File(getUpdatesDirectory(), APK_FILE_NAME)
                                tmp.copyTo(staged, overwrite = true)
                                tmp.delete()
                                pendingInstallApkPath = staged.absolutePath
                                val src = ApkSource(
                                    url = "",
                                    totalBytes = staged.length(),
                                    versionName = meta.first,
                                    versionCode = meta.second,
                                    commitSha = "",
                                    sourceLabel = "Downloads/$disp"
                                )
                                cachedSource = src
                                emitState(
                                    status = "ready",
                                    progress = 1.0,
                                    receivedBytes = staged.length(),
                                    totalBytes = staged.length(),
                                    message = "Synced Downloads/$disp • Launching Installer...",
                                    apkPath = staged.absolutePath,
                                    source = src
                                )
                                mainHandler.post {
                                    triggerSystemInstallInternal(staged, staged.length(), src)
                                }
                                return true
                            }
                        } catch (_: Exception) {
                        } finally {
                            if (tmp.exists()) tmp.delete()
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }
        return false
    }

    fun canInstallUnknownPackages(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                context.packageManager.canRequestPackageInstalls()
            } catch (_: Exception) {
                false
            }
        } else {
            true
        }
    }

    fun openInstallPermissionSettings(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                awaitingInstallPermission = true
                val intent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${context.packageName}")
                )
                launchActivitySafely(intent)
                true
            } else {
                true
            }
        } catch (_: Exception) {
            awaitingInstallPermission = false
            false
        }
    }

    /**
     * Called when MainActivity resumes so returning from Settings -> Install unknown apps
     * automatically continues into Android's package installer if pending.
     */
    fun onActivityResumed() {
        if (awaitingInstallPermission && canInstallUnknownPackages()) {
            awaitingInstallPermission = false
            launchPendingInstall()
        }
    }

    /**
     * Lightweight remote metadata check (version + exact APK byte size + commit SHA)
     * without downloading the full 50MB binary.
     */
    fun checkForUpdate(onComplete: (Map<String, Any>) -> Unit) {
        if (!isCheckingMeta.compareAndSet(false, true)) {
            val cached = cachedSource
            val (curName, curCode) = currentPkgVersion()
            onComplete(
                buildMetaMap(cached, curName, curCode, ok = cached != null, error = "")
            )
            return
        }

        thread(name = "ToolerUpdateCheck", isDaemon = true) {
            try {
                val src = resolveLatestApkSource()
                if (src != null) {
                    cachedSource = src
                    lastSourceResolvedAtMs = System.currentTimeMillis()
                }
                val (curName, curCode) = currentPkgVersion()
                val res = buildMetaMap(
                    src = src,
                    curName = curName,
                    curCode = curCode,
                    ok = src != null,
                    error = if (src == null) "Could not locate latest update package" else ""
                )
                mainHandler.post { onComplete(res) }
            } catch (e: Exception) {
                val (curName, curCode) = currentPkgVersion()
                val res = buildMetaMap(
                    src = null,
                    curName = curName,
                    curCode = curCode,
                    ok = false,
                    error = sanitizeUserError(e.message, "Unable to check for updates")
                )
                mainHandler.post { onComplete(res) }
            } finally {
                isCheckingMeta.set(false)
            }
        }
    }

    private fun sanitizeUserError(raw: String?, fallback: String): String {
        val text = raw?.trim().orEmpty()
        if (text.isEmpty()) return fallback
        val lower = text.lowercase(Locale.ROOT)
        if (lower.contains("github") ||
            lower.contains("githubusercontent") ||
            lower.contains("ayushharinkhede") ||
            lower.contains("http://") ||
            lower.contains("https://")
        ) {
            return when {
                lower.contains("unable to resolve host") ||
                    lower.contains("unknownhost") ||
                    lower.contains("failed to connect") ||
                    lower.contains("timeout") ->
                    "Network connection unavailable. Check internet and try again."
                else -> fallback
            }
        }
        return text
    }

    private fun buildMetaMap(
        src: ApkSource?,
        curName: String,
        curCode: Long,
        ok: Boolean,
        error: String
    ): Map<String, Any> {
        val (localBytes, localSource) = resolveLocalApkSizeAndLabel()
        val savedLoc = lastSavedFilesLocation.ifBlank {
            if (localSource.startsWith("Downloads")) localSource else ""
        }
        val updateAvailable = src != null && isRemoteVersionNewer(
            remoteCode = src.versionCode,
            currentCode = curCode,
            remoteName = src.versionName,
            currentName = curName
        )
        return hashMapOf(
            "ok" to ok,
            "currentVersionName" to curName,
            "currentVersionCode" to curCode,
            "remoteVersionName" to (src?.versionName ?: ""),
            "remoteVersionCode" to (src?.versionCode ?: 0L),
            "releaseNotes" to (src?.releaseNotes ?: ""),
            "publishedAt" to (src?.publishedAt ?: ""),
            "publishedEpochMs" to (src?.publishedEpochMs ?: -1L),
            "totalBytes" to (src?.totalBytes ?: -1L),
            "localApkBytes" to localBytes,
            "localApkSource" to localSource,
            "savedFilesLocation" to savedLoc,
            "commitSha" to (src?.commitSha ?: ""),
            "sourceLabel" to (src?.sourceLabel ?: "Official Build"),
            "updateAvailable" to updateAvailable,
            "error" to error
        )
    }

    fun cancelUpdate(): Boolean {
        if (!isBusy.get()) return false
        cancelRequested.set(true)
        try {
            activeConnection?.disconnect()
        } catch (_: Exception) {
        }
        return true
    }

    fun startUpdateFromGithub() {
        if (!isBusy.compareAndSet(false, true)) return
        cancelRequested.set(false)
        awaitingInstallPermission = false

        thread(name = "ToolerAppUpdater", isDaemon = true) {
            var tempFile: File? = null
            try {
                val recentCached = cachedSource
                val useFreshCache = recentCached != null &&
                    (System.currentTimeMillis() - lastSourceResolvedAtMs) in 0L..35_000L

                val resolvedSource = if (useFreshCache) {
                    recentCached
                } else {
                    emitState(
                        status = "checking",
                        progress = 0.0,
                        message = "Checking latest update..."
                    )
                    resolveLatestApkSource()?.also {
                        cachedSource = it
                        lastSourceResolvedAtMs = System.currentTimeMillis()
                    }
                }

                if (cancelRequested.get()) {
                    emitState(status = "idle", progress = 0.0, message = "Update canceled.")
                    return@thread
                }

                val (_, curCode) = currentPkgVersion()
                val localUpgrade = findVerifiedLocalUpgradeApk(curCode)
                if (localUpgrade != null &&
                    (resolvedSource == null || localUpgrade.versionCode >= resolvedSource.versionCode)
                ) {
                    val updatesDir = getUpdatesDirectory()
                    val staged = File(updatesDir, APK_FILE_NAME)
                    if (localUpgrade.file.absolutePath != staged.absolutePath) {
                        localUpgrade.file.copyTo(staged, overwrite = true)
                    }
                    val resolvedVer = localUpgrade.versionName.ifBlank { resolvedSource?.versionName ?: "" }
                    val savedLoc = ensureDownloadsMirror(staged, resolvedVer, localUpgrade.label.startsWith("Downloads"))
                    val src = ApkSource(
                        url = resolvedSource?.url ?: "",
                        totalBytes = staged.length(),
                        versionName = resolvedVer,
                        versionCode = localUpgrade.versionCode,
                        commitSha = resolvedSource?.commitSha ?: "",
                        sourceLabel = savedLoc.ifBlank { localUpgrade.label },
                        releaseNotes = resolvedSource?.releaseNotes ?: "",
                        publishedAt = resolvedSource?.publishedAt ?: "",
                        publishedEpochMs = resolvedSource?.publishedEpochMs ?: -1L
                    )
                    cachedSource = src
                    pendingInstallApkPath = staged.absolutePath
                    emitState(
                        status = "ready",
                        progress = 1.0,
                        receivedBytes = staged.length(),
                        totalBytes = staged.length(),
                        message = if (savedLoc.isNotBlank()) {
                            "Saved to $savedLoc • Launching Installer..."
                        } else {
                            "Package verified • Launching Installer..."
                        },
                        apkPath = staged.absolutePath,
                        source = src,
                        savedFilesLocation = lastSavedFilesLocation
                    )
                    mainHandler.post {
                        triggerSystemInstallInternal(staged, staged.length(), src)
                    }
                    return@thread
                }

                val source = resolvedSource
                    ?: throw IllegalStateException(
                        "Update package is unavailable right now. Please check internet and retry."
                    )

                val totalExpected = source.totalBytes
                emitState(
                    status = "downloading",
                    progress = 0.0,
                    receivedBytes = 0L,
                    totalBytes = totalExpected,
                    message = "Starting package download...",
                    source = source
                )

                val updatesDir = getUpdatesDirectory()
                deleteOldApkFiles(updatesDir, excludeFile = null)
                tempFile = File(updatesDir, "Tooler.apk.part")
                if (tempFile.exists()) tempFile.delete()

                val urlsToTry = (listOf(source.url) + source.candidateUrls)
                    .filter { it.isNotBlank() }
                    .distinct()

                val (received, totalBytes) = downloadWithResumeAndFallback(
                    urls = urlsToTry,
                    tempFile = tempFile,
                    expectedTotalBytes = totalExpected,
                    source = source
                )

                if (cancelRequested.get()) {
                    throw InterruptedException("Canceled by user")
                }

                val finalExpectedBytes = if (totalBytes > 0L) totalBytes else received
                if (totalBytes > 0L && received != totalBytes) {
                    throw IllegalStateException(
                        "Incomplete download ($received / $totalBytes bytes). Check internet and retry."
                    )
                }

                emitState(
                    status = "verifying",
                    progress = 1.0,
                    receivedBytes = received,
                    totalBytes = finalExpectedBytes,
                    message = "Verifying APK integrity...",
                    source = source
                )

                val verifiedMeta = verifyDownloadedApk(
                    file = tempFile,
                    expectedVersionCode = source.versionCode
                )
                val updatedSource = source.copy(
                    totalBytes = received,
                    versionName = verifiedMeta.first ?: source.versionName,
                    versionCode = verifiedMeta.second ?: source.versionCode
                )
                cachedSource = updatedSource

                emitState(
                    status = "replacing",
                    progress = 1.0,
                    receivedBytes = received,
                    totalBytes = received,
                    message = "Replacing previous package file...",
                    source = updatedSource
                )

                deleteOldApkFiles(updatesDir, excludeFile = tempFile)

                val finalApk = File(updatesDir, APK_FILE_NAME)
                if (finalApk.exists()) finalApk.delete()
                if (!tempFile.renameTo(finalApk)) {
                    BufferedInputStream(FileInputStream(tempFile), 131072).use { inp ->
                        FileOutputStream(finalApk).use { out ->
                            val copyBuf = ByteArray(131072)
                            var r: Int
                            while (inp.read(copyBuf).also { r = it } != -1) {
                                out.write(copyBuf, 0, r)
                            }
                            out.flush()
                        }
                    }
                    tempFile.delete()
                }

                pendingInstallApkPath = finalApk.absolutePath

                // Finish exporting & finalizing (fd.sync + IS_PENDING = 0 + synchronous MediaScanner) before
                // launching PackageInstaller so OS process replacement never leaves an unindexed APK in Files.
                val savedLoc = ensureDownloadsMirror(finalApk, updatedSource.versionName)

                emitState(
                    status = "ready",
                    progress = 1.0,
                    receivedBytes = received,
                    totalBytes = received,
                    message = if (savedLoc.isNotBlank()) {
                        "Saved to $savedLoc • Launching Installer..."
                    } else {
                        "Verified v${updatedSource.versionName} • Launching Installer..."
                    },
                    apkPath = finalApk.absolutePath,
                    source = updatedSource,
                    savedFilesLocation = lastSavedFilesLocation
                )

                mainHandler.post {
                    triggerSystemInstallInternal(finalApk, received, updatedSource)
                }
            } catch (sme: SignatureMismatchException) {
                var savedLoc = ""
                if (tempFile != null && tempFile.exists()) {
                    savedLoc = try {
                        ensureDownloadsMirror(tempFile, sme.versionName)
                    } catch (_: Exception) {
                        ""
                    }
                    try { tempFile.delete() } catch (_: Exception) {}
                }
                emitState(
                    status = "error",
                    progress = 0.0,
                    message = sme.message ?: "This older build uses a different signing key. Back up your data, uninstall Tooler, then install the new Tooler.apk from Downloads.",
                    savedFilesLocation = savedLoc.ifBlank { lastSavedFilesLocation },
                    errorCode = ERROR_CODE_SIGNATURE_MISMATCH
                )
            } catch (_: InterruptedException) {
                if (tempFile != null && tempFile.exists()) {
                    try { tempFile.delete() } catch (_: Exception) {}
                }
                emitState(
                    status = "idle",
                    progress = 0.0,
                    receivedBytes = 0L,
                    message = "Download canceled."
                )
            } catch (e: Exception) {
                if (tempFile != null && tempFile.exists()) {
                    try { tempFile.delete() } catch (_: Exception) {}
                }
                emitState(
                    status = "error",
                    progress = 0.0,
                    message = sanitizeUserError(e.message, "Update failed. Check connection and retry.")
                )
            } finally {
                activeConnection = null
                isBusy.set(false)
            }
        }
    }

    private fun downloadWithResumeAndFallback(
        urls: List<String>,
        tempFile: File,
        expectedTotalBytes: Long,
        source: ApkSource
    ): Pair<Long, Long> {
        var totalBytes = expectedTotalBytes
        var received = 0L
        var lastError: Exception? = null
        var lastEmitNs = System.nanoTime()
        var lastEmitBytes = 0L
        var smoothedSpeedBps = 0.0

        val activeList = urls.ifEmpty { MAIN_BRANCH_RAW_URLS }
        for (urlIdx in activeList.indices) {
            val baseUrl = activeList[urlIdx]
            var retriesOnUrl = 0
            while (retriesOnUrl < 2) {
                if (cancelRequested.get()) {
                    throw InterruptedException("Canceled by user")
                }
                val tryResume = retriesOnUrl > 0 && received > 0L
                val bustedUrl = appendCacheBuster(baseUrl)
                var conn: HttpURLConnection? = null
                try {
                    conn = openWithRedirects(
                        startUrl = bustedUrl,
                        method = "GET",
                        rangeHeader = if (tryResume) "bytes=$received-" else null,
                        timeoutMs = 15000
                    )
                    activeConnection = conn

                    val code = conn.responseCode
                    if (tryResume && code == 416) {
                        received = 0L
                        lastEmitBytes = 0L
                        if (tempFile.exists()) tempFile.delete()
                        retriesOnUrl++
                        continue
                    }
                    if (code !in 200..299) {
                        throw IllegalStateException("Update download returned HTTP $code")
                    }

                    val mime = conn.contentType?.lowercase(Locale.ROOT) ?: ""
                    if (mime.contains("text/html")) {
                        throw IllegalStateException("Invalid update response received.")
                    }

                    val isPartial = tryResume && code == HttpURLConnection.HTTP_PARTIAL
                    if (!isPartial) {
                        received = 0L
                        lastEmitBytes = 0L
                        val streamLength = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            conn.contentLengthLong
                        } else {
                            conn.contentLength.toLong()
                        }
                        if (streamLength > 0L) {
                            totalBytes = streamLength
                        }
                    }

                    emitState(
                        status = "downloading",
                        progress = if (totalBytes > 0L) (received.toDouble() / totalBytes.toDouble()).coerceIn(0.0, 1.0) else 0.0,
                        receivedBytes = received,
                        totalBytes = totalBytes,
                        message = "Downloading update package...",
                        source = source
                    )

                    BufferedInputStream(conn.inputStream, 262144).use { input ->
                        FileOutputStream(tempFile, isPartial).use { output ->
                            val buf = ByteArray(131072)
                            var n: Int
                            while (input.read(buf).also { n = it } != -1) {
                                if (cancelRequested.get()) {
                                    throw InterruptedException("Canceled by user")
                                }
                                output.write(buf, 0, n)
                                received += n

                                val nowNs = System.nanoTime()
                                val deltaNs = nowNs - lastEmitNs
                                if (deltaNs >= 90_000_000L) {
                                    val secs = deltaNs / 1_000_000_000.0
                                    val instantBps = if (secs > 0.0) {
                                        (received - lastEmitBytes) / secs
                                    } else {
                                        0.0
                                    }
                                    smoothedSpeedBps = if (smoothedSpeedBps <= 0.0) {
                                        instantBps
                                    } else {
                                        smoothedSpeedBps * 0.65 + instantBps * 0.35
                                    }
                                    lastEmitNs = nowNs
                                    lastEmitBytes = received

                                    val prog = if (totalBytes > 0L) {
                                        (received.toDouble() / totalBytes.toDouble()).coerceIn(0.0, 1.0)
                                    } else {
                                        (received.toDouble() / (53.0 * 1000.0 * 1000.0)).coerceIn(0.0, 0.95)
                                    }

                                    val speedLong = smoothedSpeedBps.toLong().coerceAtLeast(0L)
                                    val eta = if (totalBytes > received && speedLong > 1024L) {
                                        ((totalBytes - received) / speedLong).toInt().coerceAtLeast(1)
                                    } else {
                                        -1
                                    }

                                    emitState(
                                        status = "downloading",
                                        progress = prog,
                                        receivedBytes = received,
                                        totalBytes = totalBytes,
                                        speedBytesPerSec = speedLong,
                                        etaSeconds = eta,
                                        message = "Downloading update package...",
                                        source = source
                                    )
                                }
                            }
                            output.flush()
                            try { output.fd.sync() } catch (_: Exception) {}
                        }
                    }

                    if (totalBytes <= 0L || received == totalBytes) {
                        return received to totalBytes
                    }
                    throw IOException("Interrupted at $received / $totalBytes bytes")
                } catch (ie: InterruptedException) {
                    throw ie
                } catch (e: Exception) {
                    lastError = e
                    retriesOnUrl++
                    if (retriesOnUrl >= 2 && urlIdx + 1 < activeList.size) {
                        // Clean partial file before switching mirror URL
                        received = 0L
                        lastEmitBytes = 0L
                        if (tempFile.exists()) tempFile.delete()
                    }
                } finally {
                    try { conn?.disconnect() } catch (_: Exception) {}
                    activeConnection = null
                }
            }
        }
        throw (lastError ?: IllegalStateException("Update download failed. Please retry."))
    }

    fun launchPendingInstall(): Boolean {
        val path = pendingInstallApkPath
        val file = if (!path.isNullOrBlank()) {
            File(path)
        } else {
            File(getUpdatesDirectory(), APK_FILE_NAME)
        }
        if (!file.exists() || !isZipApkMagic(file)) return false
        return triggerSystemInstallInternal(file, file.length(), cachedSource)
    }

    private fun formatInstallerFailure(prefix: String, statusMsg: String): String {
        val cleaned = statusMsg.trim()
        return if (cleaned.isNotEmpty() && cleaned.length <= 160) {
            "$prefix ($cleaned)."
        } else {
            "$prefix."
        }
    }

    private fun triggerSystemInstallInternal(
        apkFile: File,
        sizeBytes: Long,
        source: ApkSource?
    ): Boolean {
        if (!canInstallUnknownPackages()) {
            emitState(
                status = "needs_permission",
                progress = 1.0,
                receivedBytes = sizeBytes,
                totalBytes = sizeBytes,
                message = "Allow 'Install unknown apps' for Tooler, then return to auto-install.",
                apkPath = apkFile.absolutePath,
                source = source
            )
            openInstallPermissionSettings()
            return false
        }

        awaitingInstallPermission = false
        ensureInstallReceiverRegistered()

        emitState(
            status = "installing",
            progress = 1.0,
            receivedBytes = sizeBytes,
            totalBytes = sizeBytes,
            message = "Preparing Android update session...",
            apkPath = apkFile.absolutePath,
            source = source
        )

        thread(name = "ToolerPackageSession", isDaemon = true) {
            val sessionStarted = installViaPackageInstallerSession(apkFile, sizeBytes, source)
            if (!sessionStarted) {
                mainHandler.post {
                    launchFileProviderInstallerFallback(apkFile, sizeBytes, source)
                }
            }
        }
        return true
    }

    private fun installViaPackageInstallerSession(
        apkFile: File,
        sizeBytes: Long,
        source: ApkSource?
    ): Boolean {
        return try {
            val installer = context.packageManager.packageInstaller
            try {
                installer.mySessions.forEach { info ->
                    try {
                        installer.abandonSession(info.sessionId)
                    } catch (_: Exception) {
                    }
                }
            } catch (_: Exception) {
            }

            val params = PackageInstaller.SessionParams(
                PackageInstaller.SessionParams.MODE_FULL_INSTALL
            ).apply {
                setAppPackageName(context.packageName)
                setSize(sizeBytes)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    setInstallReason(PackageManager.INSTALL_REASON_USER)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    setRequireUserAction(
                        PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED
                    )
                }
            }

            val sessionId = installer.createSession(params)
            installer.openSession(sessionId).use { session ->
                session.openWrite("tooler_base.apk", 0L, sizeBytes).use { out ->
                    BufferedInputStream(FileInputStream(apkFile), 262144).use { input ->
                        val buffer = ByteArray(131072)
                        var read: Int
                        while (input.read(buffer).also { read = it } != -1) {
                            out.write(buffer, 0, read)
                        }
                        out.flush()
                        session.fsync(out)
                    }
                }

                val statusIntent = Intent(ACTION_INSTALL_SESSION_STATUS).apply {
                    setPackage(context.packageName)
                }
                val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        PendingIntent.FLAG_MUTABLE
                    } else {
                        0
                    }
                val pendingIntent = PendingIntent.getBroadcast(
                    context.applicationContext,
                    sessionId and 0x7FFFFFFF,
                    statusIntent,
                    piFlags
                )
                session.commit(pendingIntent.intentSender)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun launchFileProviderInstallerFallback(
        apkFile: File,
        sizeBytes: Long,
        source: ApkSource?
    ): Boolean {
        val uri = try {
            FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                apkFile
            )
        } catch (e: Exception) {
            emitState(
                status = "error",
                progress = 0.0,
                message = "FileProvider error: ${e.message ?: "Unable to share APK"}",
                source = source
            )
            return false
        }

        val intentsToTry = listOf(
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                clipData = ClipData.newRawUri("Tooler Update", uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                putExtra(Intent.EXTRA_RETURN_RESULT, true)
            },
            @Suppress("DEPRECATION")
            Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                data = uri
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                putExtra(Intent.EXTRA_RETURN_RESULT, true)
            }
        )

        val act = activityRef?.get()?.takeIf { !it.isFinishing && !it.isDestroyed }
        var lastError: Exception? = null
        for (intent in intentsToTry) {
            try {
                if (act != null) {
                    @Suppress("DEPRECATION")
                    act.startActivityForResult(intent, REQ_CODE_INSTALL_APK)
                } else {
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(intent)
                }
                emitState(
                    status = "installing",
                    progress = 1.0,
                    receivedBytes = sizeBytes,
                    totalBytes = sizeBytes,
                    message = "Android installer opened — confirm Update to finish.",
                    apkPath = apkFile.absolutePath,
                    source = source
                )
                return true
            } catch (e: Exception) {
                lastError = e
            }
        }

        emitState(
            status = "error",
            progress = 0.0,
            message = "Unable to open Android package installer: ${lastError?.message ?: "No handler"}",
            source = source
        )
        return false
    }

    private fun fetchLatestReleaseApkSource(): ApkSource? {
        try {
            val apiConn = openWithRedirects(
                appendCacheBuster(LATEST_RELEASE_API),
                "GET",
                accept = "application/vnd.github+json",
                timeoutMs = 7000
            )
            try {
                if (apiConn.responseCode in 200..299) {
                    val body = apiConn.inputStream.bufferedReader().use { it.readText() }
                    val json = JSONObject(body)
                    val tag = json.optString("tag_name", "").removePrefix("v").trim()
                    val releaseName = json.optString("name", "").trim()
                    val releaseBody = json.optString("body", "")
                    val rawPublishedAt = json.optString("published_at", "").trim()
                    val publishedEpochMs = parseIsoEpochMs(rawPublishedAt)
                    val publishedDisplay = formatIsoPublishedDate(rawPublishedAt)
                    val parsedCode = parseReleaseVersionCode(releaseName, releaseBody)
                    val parsedNotes = parseReleaseNotesFromBody(releaseBody)
                    val assets = json.optJSONArray("assets")
                    if (assets != null) {
                        var fallbackUrl: String? = null
                        var fallbackSize = -1L
                        for (i in 0 until assets.length()) {
                            val item = assets.optJSONObject(i) ?: continue
                            val name = item.optString("name", "")
                            val dlUrl = item.optString("browser_download_url", "")
                            val assetSize = item.optLong("size", -1L)
                            if (name.equals(APK_FILE_NAME, ignoreCase = true) && dlUrl.isNotBlank()) {
                                return ApkSource(
                                    url = dlUrl,
                                    totalBytes = assetSize,
                                    versionName = tag,
                                    versionCode = parsedCode,
                                    commitSha = "",
                                    sourceLabel = "Release Channel",
                                    candidateUrls = listOf(dlUrl, RELEASE_DIRECT_FALLBACK_URL),
                                    releaseNotes = parsedNotes,
                                    publishedAt = publishedDisplay,
                                    publishedEpochMs = publishedEpochMs
                                )
                            }
                            if (name.endsWith(".apk", ignoreCase = true) && dlUrl.isNotBlank() && fallbackUrl == null) {
                                fallbackUrl = dlUrl
                                fallbackSize = assetSize
                            }
                        }
                        if (fallbackUrl != null) {
                            return ApkSource(
                                url = fallbackUrl,
                                totalBytes = fallbackSize,
                                versionName = tag,
                                versionCode = parsedCode,
                                commitSha = "",
                                sourceLabel = "Release Channel",
                                candidateUrls = listOf(fallbackUrl, RELEASE_DIRECT_FALLBACK_URL),
                                releaseNotes = parsedNotes,
                                publishedAt = publishedDisplay,
                                publishedEpochMs = publishedEpochMs
                            )
                        }
                    }
                }
            } finally {
                apiConn.disconnect()
            }
        } catch (_: Exception) {
        }
        return null
    }

    private fun fetchLatestManifestApkSource(): ApkSource? {
        try {
            val conn = openWithRedirects(
                appendCacheBuster(LATEST_MANIFEST_URL),
                "GET",
                accept = "application/json",
                timeoutMs = 7000
            )
            try {
                if (conn.responseCode in 200..299) {
                    val mime = conn.contentType?.lowercase(Locale.ROOT) ?: ""
                    if (mime.contains("text/html")) return null
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    val manifest = parseUpdateManifestJson(body) ?: return null
                    val dlUrl = manifest.apkUrl.ifBlank { RELEASE_DIRECT_FALLBACK_URL }
                    val epochMs = parseIsoEpochMs(manifest.publishedAtIso)
                    val publishedDisplay = formatIsoPublishedDate(manifest.publishedAtIso)
                    return ApkSource(
                        url = dlUrl,
                        totalBytes = manifest.apkSize,
                        versionName = manifest.versionName,
                        versionCode = manifest.versionCode,
                        commitSha = "",
                        sourceLabel = "Release Channel",
                        candidateUrls = listOf(dlUrl, RELEASE_DIRECT_FALLBACK_URL).distinct(),
                        releaseNotes = manifest.releaseNotes,
                        publishedAt = publishedDisplay,
                        publishedEpochMs = epochMs
                    )
                }
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
        }
        return null
    }

    private fun resolveLatestApkSource(): ApkSource? {
        // Phase 1 (Parallel): Fetch main commit SHA + GitHub Releases API + release update.json manifest
        val fullShaRef = AtomicReference("")
        val shortShaFromMainRef = AtomicReference("")
        val commitPublishedAtRef = AtomicReference("")
        val apiReleaseRef = AtomicReference<ApkSource?>(null)
        val manifestRef = AtomicReference<ApkSource?>(null)
        val phase1 = CountDownLatch(3)

        thread(name = "ToolerCheckCommit", isDaemon = true) {
            try {
                val triple = fetchLatestMainCommitSha()
                fullShaRef.set(triple.first)
                shortShaFromMainRef.set(triple.second)
                commitPublishedAtRef.set(triple.third)
            } finally {
                phase1.countDown()
            }
        }
        thread(name = "ToolerCheckRelease", isDaemon = true) {
            try {
                apiReleaseRef.set(fetchLatestReleaseApkSource())
            } finally {
                phase1.countDown()
            }
        }
        thread(name = "ToolerCheckManifest", isDaemon = true) {
            try {
                manifestRef.set(fetchLatestManifestApkSource())
            } finally {
                phase1.countDown()
            }
        }
        try { phase1.await(12, TimeUnit.SECONDS) } catch (_: Exception) {}

        val fullSha = fullShaRef.get()
        val shortShaFromMain = shortShaFromMainRef.get()
        val commitPublishedAt = commitPublishedAtRef.get()
        val apiReleaseCandidate = apiReleaseRef.get()
        val manifestCandidate = manifestRef.get()

        val releaseCandidate: ApkSource? = when {
            apiReleaseCandidate != null && manifestCandidate != null -> {
                val sameVersion = (apiReleaseCandidate.versionCode > 0L && apiReleaseCandidate.versionCode == manifestCandidate.versionCode) ||
                    (apiReleaseCandidate.versionName.isNotBlank() && apiReleaseCandidate.versionName == manifestCandidate.versionName)
                if (sameVersion) {
                    apiReleaseCandidate.copy(
                        totalBytes = if (apiReleaseCandidate.totalBytes > 65536L) apiReleaseCandidate.totalBytes else manifestCandidate.totalBytes,
                        versionCode = if (apiReleaseCandidate.versionCode > 0L) apiReleaseCandidate.versionCode else manifestCandidate.versionCode,
                        releaseNotes = manifestCandidate.releaseNotes.ifBlank { apiReleaseCandidate.releaseNotes },
                        publishedAt = apiReleaseCandidate.publishedAt.ifBlank { manifestCandidate.publishedAt },
                        publishedEpochMs = if (apiReleaseCandidate.publishedEpochMs > 0L) apiReleaseCandidate.publishedEpochMs else manifestCandidate.publishedEpochMs
                    )
                } else if (manifestCandidate.versionCode > apiReleaseCandidate.versionCode || manifestCandidate.publishedEpochMs > apiReleaseCandidate.publishedEpochMs) {
                    manifestCandidate
                } else {
                    apiReleaseCandidate
                }
            }
            else -> apiReleaseCandidate ?: manifestCandidate
        }

        // Phase 2 (Parallel): Fetch commit-locked pubspec version + tree APK size + Tooler.apk commit freshness + probe raw main APK
        val metadataRef = AtomicReference(UpdateMetadata())
        val treeBlobSizeRef = AtomicReference(-1L)
        val contentsSizeRef = AtomicReference(-1L)
        val apkShortShaRef = AtomicReference("")
        val apkCommitEpochMsRef = AtomicReference(-1L)
        val apkCommitPublishedAtRef = AtomicReference("")
        val probedMainUrlRef = AtomicReference<String?>(null)
        val probedMainSizeRef = AtomicReference<Long?>(null)

        val commitRawUrl = if (fullSha.isNotBlank()) {
            "https://raw.githubusercontent.com/$REPO_OWNER/$REPO_NAME/$fullSha/$APK_FILE_NAME"
        } else {
            null
        }
        val orderedMainCandidates = buildList {
            if (commitRawUrl != null) add(commitRawUrl)
            addAll(MAIN_BRANCH_RAW_URLS)
        }

        val phase2 = CountDownLatch(4)
        thread(name = "ToolerCheckPubspec", isDaemon = true) {
            try {
                metadataRef.set(fetchRemotePubspecVersion(fullSha))
            } finally {
                phase2.countDown()
            }
        }
        thread(name = "ToolerCheckTree", isDaemon = true) {
            try {
                val treeSize = fetchTreeBlobSize(fullSha)
                treeBlobSizeRef.set(treeSize)
                if (treeSize <= 65536L) {
                    contentsSizeRef.set(fetchContentsApkSize(fullSha))
                }
            } finally {
                phase2.countDown()
            }
        }
        thread(name = "ToolerCheckApkCommit", isDaemon = true) {
            try {
                val apkMeta = fetchLatestApkCommitMeta()
                apkShortShaRef.set(apkMeta.first)
                apkCommitEpochMsRef.set(apkMeta.second)
                apkCommitPublishedAtRef.set(apkMeta.third)
            } finally {
                phase2.countDown()
            }
        }
        thread(name = "ToolerProbeRaw", isDaemon = true) {
            try {
                for (candidate in orderedMainCandidates) {
                    val sz = probeApkUrlSize(appendCacheBuster(candidate))
                    if (sz != null) {
                        probedMainUrlRef.set(candidate)
                        probedMainSizeRef.set(sz)
                        break
                    }
                }
            } finally {
                phase2.countDown()
            }
        }
        try { phase2.await(12, TimeUnit.SECONDS) } catch (_: Exception) {}

        val (pubName, pubCode, notes, pubPublishedAt) = metadataRef.get()
        val treeBlobSize = treeBlobSizeRef.get()
        val contentsSize = contentsSizeRef.get()
        val apkShortSha = apkShortShaRef.get()
        val apkCommitEpochMs = apkCommitEpochMsRef.get()
        val apkCommitPublishedAt = apkCommitPublishedAtRef.get()
        val probedMainUrl = probedMainUrlRef.get()
        val probedMainSize = probedMainSizeRef.get()
        val authoritativeSize = when {
            treeBlobSize > 65536L -> treeBlobSize
            contentsSize > 65536L -> contentsSize
            else -> -1L
        }
        val commitSha = apkShortSha.ifBlank { shortShaFromMain }

        val rel = releaseCandidate
        if (rel != null) {
            val effectiveRelCode = when {
                rel.versionCode > 0L -> rel.versionCode
                rel.versionName.isNotBlank() && rel.versionName == pubName -> pubCode
                else -> 0L
            }
            val matchesPubspec = effectiveRelCode > 0L && effectiveRelCode == pubCode
            val enrichedRel = rel.copy(
                versionName = rel.versionName.ifBlank { if (matchesPubspec) pubName else "" },
                versionCode = effectiveRelCode,
                releaseNotes = rel.releaseNotes.ifBlank { if (matchesPubspec) notes else "" },
                publishedAt = rel.publishedAt.ifBlank { if (matchesPubspec) pubPublishedAt else "" },
                candidateUrls = buildList {
                    add(rel.url)
                    rel.candidateUrls.forEach { if (it.isNotBlank() && it != rel.url) add(it) }
                    val mainIsFreshEnough = apkCommitEpochMs > 0L &&
                        (rel.publishedEpochMs <= 0L || apkCommitEpochMs >= rel.publishedEpochMs)
                    if (mainIsFreshEnough) {
                        probedMainUrl?.let { if (it.isNotBlank() && it !in this) add(it) }
                    }
                }
            )
            if (shouldPreferReleaseOverMain(effectiveRelCode, pubCode, apkCommitEpochMs, rel.publishedEpochMs) ||
                probedMainUrl == null
            ) {
                return enrichedRel
            }
        }

        val mainUrl = probedMainUrl
        if (mainUrl != null) {
            val exactSize = if (authoritativeSize > 65536L) {
                authoritativeSize
            } else {
                probedMainSize ?: -1L
            }
            val resolvedPublishedAt = pubPublishedAt
                .ifBlank { apkCommitPublishedAt }
                .ifBlank { commitPublishedAt }
            val fallbackList = buildList {
                add(mainUrl)
                orderedMainCandidates.forEach { if (it != mainUrl) add(it) }
                releaseCandidate?.url?.let { if (it.isNotBlank()) add(it) }
            }
            return ApkSource(
                url = mainUrl,
                totalBytes = exactSize,
                versionName = pubName,
                versionCode = pubCode,
                releaseNotes = notes,
                publishedAt = resolvedPublishedAt,
                publishedEpochMs = apkCommitEpochMs,
                commitSha = commitSha,
                sourceLabel = "Official Build",
                candidateUrls = fallbackList
            )
        }

        // Final fallback release redirect URL — do NOT label it with pubspec.yaml's
        // version because the release asset may still be an older build when API lookup fails.
        val releaseSize = probeApkUrlSize(appendCacheBuster(RELEASE_DIRECT_FALLBACK_URL))
        if (releaseSize != null) {
            return ApkSource(
                url = RELEASE_DIRECT_FALLBACK_URL,
                totalBytes = releaseSize,
                versionName = "",
                versionCode = 0L,
                releaseNotes = "",
                publishedAt = "",
                commitSha = "",
                sourceLabel = "Release Channel",
                candidateUrls = listOf(RELEASE_DIRECT_FALLBACK_URL)
            )
        }
        return null
    }

    private fun fetchLatestMainCommitSha(): Triple<String, String, String> {
        return try {
            val conn = openWithRedirects(
                appendCacheBuster(MAIN_COMMIT_API_URL),
                "GET",
                accept = "application/vnd.github+json",
                timeoutMs = 7000
            )
            try {
                if (conn.responseCode in 200..299) {
                    val obj = JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
                    val fullSha = obj.optString("sha", "").trim()
                    val shortSha = if (fullSha.length >= 7) fullSha.substring(0, 7) else ""
                    val rawDate = obj.optJSONObject("commit")
                        ?.optJSONObject("committer")
                        ?.optString("date", "")
                        .orEmpty()
                    Triple(fullSha, shortSha, formatIsoPublishedDate(rawDate))
                } else {
                    Triple("", "", "")
                }
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
            Triple("", "", "")
        }
    }

    private fun fetchRemotePubspecVersion(commitSha: String): UpdateMetadata {
        val rawUrl = if (commitSha.isNotBlank()) {
            "https://raw.githubusercontent.com/$REPO_OWNER/$REPO_NAME/$commitSha/pubspec.yaml"
        } else {
            PUBSPEC_MAIN_RAW_URL
        }
        try {
            val conn = openWithRedirects(
                appendCacheBuster(rawUrl),
                "GET",
                timeoutMs = 8000
            )
            try {
                if (conn.responseCode in 200..299) {
                    val txt = conn.inputStream.bufferedReader().use { it.readText() }
                    return parseUpdateMetadata(txt)
                }
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
        }
        return UpdateMetadata()
    }

    private fun fetchTreeBlobSize(commitSha: String): Long {
        val treeUrl = if (commitSha.isNotBlank()) {
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/git/trees/$commitSha"
        } else {
            TREE_API_URL
        }
        try {
            val conn = openWithRedirects(
                appendCacheBuster(treeUrl),
                "GET",
                accept = "application/vnd.github+json",
                timeoutMs = 7000
            )
            try {
                if (conn.responseCode in 200..299) {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    val tree = JSONObject(body).optJSONArray("tree") ?: return -1L
                    for (i in 0 until tree.length()) {
                        val obj = tree.optJSONObject(i) ?: continue
                        if (obj.optString("path") == APK_FILE_NAME) {
                            return obj.optLong("size", -1L)
                        }
                    }
                }
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
        }
        return -1L
    }

    private fun fetchContentsApkSize(commitSha: String): Long {
        val contentsUrl = if (commitSha.isNotBlank()) {
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/contents/$APK_FILE_NAME?ref=$commitSha"
        } else {
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/contents/$APK_FILE_NAME"
        }
        try {
            val conn = openWithRedirects(
                appendCacheBuster(contentsUrl),
                "GET",
                accept = "application/vnd.github+json",
                timeoutMs = 7000
            )
            try {
                if (conn.responseCode in 200..299) {
                    val obj = JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
                    val sz = obj.optLong("size", -1L)
                    if (sz > 0L) return sz
                }
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
        }
        return -1L
    }

    private fun resolveLocalApkSizeAndLabel(): Pair<Long, String> {
        // 1. Public Downloads / Files APK synced via MediaStore (excluding pending rows) or filesystem
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val resolver = context.contentResolver
                val proj = arrayOf(
                    MediaStore.MediaColumns.DISPLAY_NAME,
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    MediaStore.MediaColumns.DATA,
                    MediaStore.MediaColumns.SIZE
                )
                resolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    proj,
                    "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ? AND ${MediaStore.MediaColumns.IS_PENDING} = 0",
                    arrayOf("Tooler%.apk"),
                    "${MediaStore.MediaColumns.DATE_MODIFIED} DESC"
                )?.use { cursor ->
                    val nameIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
                    val relIdx = cursor.getColumnIndex(MediaStore.MediaColumns.RELATIVE_PATH)
                    val dataIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATA)
                    val sizeIdx = cursor.getColumnIndex(MediaStore.MediaColumns.SIZE)
                    while (cursor.moveToNext()) {
                        val disp = if (nameIdx >= 0) cursor.getString(nameIdx) else APK_FILE_NAME
                        val rel = if (relIdx >= 0) (cursor.getString(relIdx) ?: "") else ""
                        val dataPath = if (dataIdx >= 0) (cursor.getString(dataIdx) ?: "") else ""
                        val sz = if (sizeIdx >= 0) cursor.getLong(sizeIdx) else -1L
                        if (dataPath.isNotBlank()) {
                            val diskFile = File(dataPath)
                            if (diskFile.parentFile?.canRead() == true && !diskFile.exists()) {
                                continue
                            }
                        }
                        if (sz > 65536L) {
                            val prefix = if (rel.contains("/Tooler")) "Downloads/Tooler" else "Downloads"
                            return sz to "$prefix/$disp"
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }

        try {
            val dlDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val toolerDir = File(dlDir, "Tooler")
            val candidates = listOf(dlDir to "Downloads", toolerDir to "Downloads/Tooler")
                .flatMap { (dir, prefix) ->
                    if (dir.exists()) {
                        dir.listFiles()
                            ?.filter { it.isFile && it.name.startsWith("Tooler", ignoreCase = true) && it.name.endsWith(".apk", ignoreCase = true) && it.length() > 65536L }
                            ?.map { it to "$prefix/${it.name}" }
                            ?: emptyList()
                    } else {
                        emptyList()
                    }
                }
            val best = candidates.maxByOrNull { it.first.lastModified() }
            if (best != null) {
                return best.first.length() to best.second
            }
        } catch (_: Exception) {
        }

        // 2. Pending downloaded update APK in private app cache
        try {
            val cachedFile = File(getUpdatesDirectory(), APK_FILE_NAME)
            if (cachedFile.exists() && cachedFile.length() > 65536L && isZipApkMagic(cachedFile)) {
                return cachedFile.length() to "App Cache ($APK_FILE_NAME)"
            }
        } catch (_: Exception) {
        }

        // 3. Installed Tooler APK on device
        try {
            val srcDir = context.applicationInfo?.sourceDir
            if (!srcDir.isNullOrBlank()) {
                val installed = File(srcDir)
                if (installed.exists() && installed.length() > 65536L) {
                    return installed.length() to "Installed APK"
                }
            }
        } catch (_: Exception) {
        }
        return -1L to ""
    }

    private fun fetchLatestApkCommitMeta(): Triple<String, Long, String> {
        try {
            val conn = openWithRedirects(
                appendCacheBuster(APK_COMMITS_API_URL),
                "GET",
                accept = "application/vnd.github+json",
                timeoutMs = 6000
            )
            try {
                if (conn.responseCode in 200..299) {
                    val arr = JSONArray(conn.inputStream.bufferedReader().use { it.readText() })
                    if (arr.length() > 0) {
                        val first = arr.getJSONObject(0)
                        val sha = first.optString("sha", "")
                        val shortSha = if (sha.length >= 7) sha.substring(0, 7) else ""
                        val rawDate = first.optJSONObject("commit")
                            ?.optJSONObject("committer")
                            ?.optString("date", "")
                            .orEmpty()
                        return Triple(
                            shortSha,
                            parseIsoEpochMs(rawDate),
                            formatIsoPublishedDate(rawDate)
                        )
                    }
                }
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
        }
        return Triple("", -1L, "")
    }

    private fun appendCacheBuster(urlStr: String): String {
        val sep = if (urlStr.contains("?")) "&" else "?"
        return "${urlStr}${sep}ts=${System.currentTimeMillis()}"
    }

    /**
     * Probes an APK URL via HEAD and/or Byte-Range GET (bytes=0-3).
     * Returns >= 0L total byte size if reachable and not an HTML error page,
     * or -1L if reachable with unknown size, or null if unreachable/invalid.
     */
    private fun probeApkUrlSize(urlStr: String): Long? {
        try {
            val conn = openWithRedirects(urlStr, "HEAD", timeoutMs = 10000)
            try {
                val code = conn.responseCode
                val mime = conn.contentType?.lowercase(Locale.ROOT) ?: ""
                if (code in 200..299 && !mime.contains("text/html")) {
                    val len = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        conn.contentLengthLong
                    } else {
                        conn.contentLength.toLong()
                    }
                    if (len > 65536L) return len
                    // Even if Content-Length was omitted on HEAD, probe magic bytes below
                }
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
        }

        // Byte-range fallback also validates PK ZIP magic header and reads exact total from Content-Range
        return try {
            val conn = openWithRedirects(urlStr, "GET", rangeHeader = "bytes=0-3", timeoutMs = 10000)
            try {
                val code = conn.responseCode
                val mime = conn.contentType?.lowercase(Locale.ROOT) ?: ""
                if (code !in 200..299 || mime.contains("text/html")) {
                    return null
                }
                val header = ByteArray(4)
                val read = conn.inputStream.read(header)
                val validPk = read >= 2 && header[0] == 0x50.toByte() && header[1] == 0x4B.toByte()
                if (!validPk) return null

                val contentRange = conn.getHeaderField("Content-Range") ?: ""
                val slashIdx = contentRange.lastIndexOf('/')
                val rangeTotal = if (slashIdx >= 0 && slashIdx + 1 < contentRange.length) {
                    contentRange.substring(slashIdx + 1).trim().toLongOrNull() ?: -1L
                } else {
                    -1L
                }
                if (rangeTotal > 0L) rangeTotal else -1L
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun openWithRedirects(
        startUrl: String,
        method: String,
        accept: String = "*/*",
        rangeHeader: String? = null,
        timeoutMs: Int = 20000
    ): HttpURLConnection {
        var current = startUrl
        var currentMethod = method
        var redirects = 0
        while (redirects < 8) {
            val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                requestMethod = currentMethod
                instanceFollowRedirects = false
                useCaches = false
                connectTimeout = timeoutMs
                readTimeout = 45000
                setRequestProperty("User-Agent", "Tooler-App-Updater/2.0")
                setRequestProperty("Accept", accept)
                setRequestProperty("Accept-Encoding", "identity")
                setRequestProperty("Cache-Control", "no-cache")
                if (!rangeHeader.isNullOrBlank()) {
                    setRequestProperty("Range", rangeHeader)
                }
            }
            val code = conn.responseCode
            if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank()) throw IllegalStateException("Redirect missing Location header")
                if (code == 303 && currentMethod != "GET" && currentMethod != "HEAD") {
                    currentMethod = "GET"
                }
                current = URI(current).resolve(loc).toString()
                redirects++
            } else {
                return conn
            }
        }
        throw IllegalStateException("Too many redirects while fetching update")
    }

    private fun getUpdatesDirectory(): File {
        val base = File(context.filesDir, "updates")
        if (!base.exists()) base.mkdirs()
        return base
    }

    private fun isZipApkMagic(file: File): Boolean {
        if (!file.exists() || file.length() < 65536L) return false
        return try {
            FileInputStream(file).use { fis ->
                val magic = ByteArray(4)
                val read = fis.read(magic)
                read == 4 && magic[0] == 0x50.toByte() && magic[1] == 0x4B.toByte()
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun sha256Hex(bytes: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
        return digest.joinToString("") { "%02x".format(it) }
    }

    @Suppress("DEPRECATION")
    private fun extractCertSha256Set(info: PackageInfo?): Set<String> {
        if (info == null) return emptySet()
        val out = linkedSetOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo
            if (signingInfo != null) {
                signingInfo.apkContentsSigners?.forEach { sig ->
                    out.add(sha256Hex(sig.toByteArray()))
                }
                signingInfo.signingCertificateHistory?.forEach { sig ->
                    out.add(sha256Hex(sig.toByteArray()))
                }
            }
        }
        if (out.isEmpty()) {
            info.signatures?.forEach { sig ->
                out.add(sha256Hex(sig.toByteArray()))
            }
        }
        return out
    }

    @Suppress("DEPRECATION")
    private fun getInstalledCertSha256Set(): Set<String> {
        return try {
            val flag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                PackageManager.GET_SIGNING_CERTIFICATES
            } else {
                PackageManager.GET_SIGNATURES
            }
            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    context.packageName,
                    PackageManager.PackageInfoFlags.of(flag.toLong())
                )
            } else {
                context.packageManager.getPackageInfo(context.packageName, flag)
            }
            extractCertSha256Set(pkgInfo)
        } catch (_: Exception) {
            emptySet()
        }
    }

    /**
     * Validates ZIP magic bytes, Android PackageManager manifest, signing
     * certificate match, and version upgrade ordering before installation.
     */
    @Suppress("DEPRECATION")
    private fun verifyDownloadedApk(
        file: File,
        expectedVersionCode: Long = 0L
    ): Pair<String?, Long?> {
        if (!isZipApkMagic(file)) {
            throw IllegalStateException("Downloaded file is not a valid Android APK archive")
        }
        val signFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        val archiveInfo = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageArchiveInfo(
                    file.absolutePath,
                    PackageManager.PackageInfoFlags.of(signFlag.toLong())
                )
            } else {
                context.packageManager.getPackageArchiveInfo(file.absolutePath, signFlag)
            }
        } catch (_: Exception) {
            null
        } ?: throw IllegalStateException("Downloaded APK manifest could not be verified")

        if (archiveInfo.packageName != context.packageName) {
            throw IllegalStateException(
                "APK package mismatch (${archiveInfo.packageName}); aborted for safety."
            )
        }

        val verCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            archiveInfo.longVersionCode
        } else {
            archiveInfo.versionCode.toLong()
        }
        val (_, curCode) = currentPkgVersion()
        if (verCode in 1 until curCode) {
            throw IllegalStateException(
                "APK versionCode ($verCode) is older than installed ($curCode); update aborted."
            )
        }
        if (isDownloadedBuildStaleForTarget(verCode, curCode, expectedVersionCode)) {
            throw IllegalStateException(
                "Downloaded APK is still build $verCode (expected $expectedVersionCode). New release build is not published yet; please retry shortly."
            )
        }

        val installedCerts = getInstalledCertSha256Set()
        val archiveCerts = extractCertSha256Set(archiveInfo)
        if (installedCerts.isNotEmpty() &&
            archiveCerts.isNotEmpty() &&
            installedCerts.intersect(archiveCerts).isEmpty()
        ) {
            throw SignatureMismatchException(
                message = "This older build uses a different signing key. Back up your data, uninstall Tooler, then install the new Tooler.apk from Downloads.",
                versionName = archiveInfo.versionName ?: "",
                versionCode = verCode
            )
        }

        return archiveInfo.versionName to verCode
    }

    private fun deleteOldApkFiles(updatesDir: File, excludeFile: File?) {
        try {
            updatesDir.listFiles()?.forEach { f ->
                if (f != excludeFile && f.name.endsWith(".apk", ignoreCase = true)) {
                    f.delete()
                }
            }
        } catch (_: Exception) {
        }

        try {
            val legacyExternalUpdates = context.getExternalFilesDir("updates")
            if (legacyExternalUpdates != null &&
                legacyExternalUpdates.exists() &&
                legacyExternalUpdates != updatesDir
            ) {
                legacyExternalUpdates.listFiles()?.forEach { f ->
                    if (f != excludeFile && f.name.endsWith(".apk", ignoreCase = true)) {
                        f.delete()
                    }
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun removeOwnedMediaStoreApk(displayName: String, relPath: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        try {
            val resolver = context.contentResolver
            val selection =
                "(${MediaStore.MediaColumns.DISPLAY_NAME} = ? OR ${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?) AND (${MediaStore.MediaColumns.RELATIVE_PATH} = ? OR ${MediaStore.MediaColumns.RELATIVE_PATH} = ? OR ${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?)"
            val args = arrayOf(displayName, "Tooler%.apk", "$relPath/", relPath, "$relPath%")
            val cursor = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val queryArgs = Bundle().apply {
                    putString(ContentResolver.QUERY_ARG_SQL_SELECTION, selection)
                    putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, args)
                    putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE)
                }
                resolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    arrayOf(MediaStore.MediaColumns._ID),
                    queryArgs,
                    null
                )
            } else {
                resolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    arrayOf(MediaStore.MediaColumns._ID),
                    selection,
                    args,
                    null
                )
            }
            cursor?.use { c ->
                val idCol = c.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
                while (c.moveToNext()) {
                    val rowUri = ContentUris.withAppendedId(
                        MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                        c.getLong(idCol)
                    )
                    try {
                        resolver.delete(rowUri, null, null)
                    } catch (_: Exception) {
                    }
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun hasMediaStoreDownloadsApk(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        return try {
            context.contentResolver.query(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.SIZE),
                "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ? AND ${MediaStore.MediaColumns.IS_PENDING} = 0",
                arrayOf("Tooler%.apk"),
                "${MediaStore.MediaColumns.DATE_MODIFIED} DESC"
            )?.use { cursor ->
                val sizeIdx = cursor.getColumnIndex(MediaStore.MediaColumns.SIZE)
                while (cursor.moveToNext()) {
                    val sz = if (sizeIdx >= 0) cursor.getLong(sizeIdx) else -1L
                    if (sz > 65536L) return true
                }
                false
            } ?: false
        } catch (_: Exception) {
            false
        }
    }

    private fun ensureDownloadsMirror(
        apkFile: File,
        versionName: String,
        alreadyInDownloads: Boolean = false
    ): String {
        if (alreadyInDownloads && hasMediaStoreDownloadsApk()) {
            val (_, existingLabel) = resolveLocalApkSizeAndLabel()
            if (existingLabel.startsWith("Downloads")) {
                lastSavedFilesLocation = existingLabel
                return existingLabel
            }
        }
        return try {
            val saved = mirrorToDownloadsFolder(apkFile, versionName)
            if (saved.isNotBlank()) {
                lastSavedFilesLocation = saved
            }
            saved
        } catch (_: Exception) {
            ""
        }
    }

    private fun scanFileAndAwait(path: String, mime: String, timeoutMs: Long = 1500L) {
        try {
            val latch = CountDownLatch(1)
            MediaScannerConnection.scanFile(
                context,
                arrayOf(path),
                arrayOf(mime)
            ) { _, _ ->
                latch.countDown()
            }
            latch.await(timeoutMs, TimeUnit.MILLISECONDS)
        } catch (_: Exception) {
        }
    }

    private fun pruneStaleDirectDownloads(keepFile: File?): List<String> {
        val removedPaths = mutableListOf<String>()
        try {
            val dlDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val toolerDir = File(dlDir, "Tooler")
            listOf(dlDir, toolerDir).forEach { dir ->
                if (dir.exists() && dir.isDirectory) {
                    dir.listFiles()
                        ?.filter {
                            it.isFile &&
                                (keepFile == null || it.absolutePath != keepFile.absolutePath) &&
                                it.name.startsWith("Tooler", ignoreCase = true) &&
                                it.name.endsWith(".apk", ignoreCase = true)
                        }
                        ?.forEach { stale ->
                            try {
                                val path = stale.absolutePath
                                if (stale.delete()) {
                                    removedPaths.add(path)
                                }
                            } catch (_: Exception) {
                            }
                        }
                }
            }
        } catch (_: Exception) {
        }
        return removedPaths
    }

    private fun writeDirectDownloadsApk(
        apkFile: File,
        candidates: List<String>,
        apkMime: String,
        apkSize: Long
    ): String {
        return try {
            val dlDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            if (!dlDir.exists()) dlDir.mkdirs()
            for (name in candidates) {
                val dest = File(dlDir, name)
                val tmp = File(dlDir, ".$name.part")
                try {
                    if (tmp.exists()) tmp.delete()
                    BufferedInputStream(FileInputStream(apkFile), 262144).use { input ->
                        FileOutputStream(tmp).use { out ->
                            val buf = ByteArray(131072)
                            var read: Int
                            while (input.read(buf).also { read = it } != -1) {
                                out.write(buf, 0, read)
                            }
                            out.flush()
                            try { out.fd.sync() } catch (_: Exception) {}
                        }
                    }
                    if (dest.exists()) dest.delete()
                    if (!tmp.renameTo(dest)) {
                        tmp.copyTo(dest, overwrite = true)
                        tmp.delete()
                    }
                    if (dest.exists() && dest.length() > 65536L &&
                        (apkSize <= 0L || dest.length() == apkSize) &&
                        isZipApkMagic(dest)
                    ) {
                        val removedPaths = pruneStaleDirectDownloads(dest)
                        if (removedPaths.isNotEmpty()) {
                            try {
                                MediaScannerConnection.scanFile(
                                    context,
                                    removedPaths.toTypedArray(),
                                    null,
                                    null
                                )
                            } catch (_: Exception) {
                            }
                        }
                        scanFileAndAwait(dest.absolutePath, apkMime)
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            try {
                                @Suppress("DEPRECATION")
                                (context.getSystemService(Context.DOWNLOAD_SERVICE) as? DownloadManager)
                                    ?.addCompletedDownload(
                                        dest.name,
                                        "Tooler APK Package",
                                        true,
                                        apkMime,
                                        dest.absolutePath,
                                        dest.length(),
                                        false
                                    )
                            } catch (_: Exception) {
                            }
                        }
                        return "Downloads/${dest.name}"
                    }
                } catch (_: Exception) {
                    try { if (tmp.exists()) tmp.delete() } catch (_: Exception) {}
                }
            }
            ""
        } catch (_: Exception) {
            ""
        }
    }

    private fun measureWrittenMediaBytes(
        resolver: ContentResolver,
        uri: Uri,
        queriedSize: Long,
        effectivePath: String
    ): Long {
        if (queriedSize > 0L) return queriedSize
        try {
            resolver.openAssetFileDescriptor(uri, "r")?.use { afd ->
                if (afd.length > 0L) return afd.length
            }
        } catch (_: Exception) {
        }
        try {
            val f = File(effectivePath)
            if (f.exists() && f.length() > 0L) return f.length()
        } catch (_: Exception) {
        }
        return -1L
    }

    private fun mirrorToDownloadsFolder(apkFile: File, versionName: String = ""): String {
        val resolver = context.contentResolver
        val apkMime = "application/vnd.android.package-archive"
        val cleanVer = versionName.trim().replace(Regex("[^A-Za-z0-9._-]"), "")
        val versionedName = if (cleanVer.isNotEmpty()) {
            "Tooler_v$cleanVer.apk"
        } else {
            "Tooler_${System.currentTimeMillis() / 1000L}.apk"
        }
        val tsFallbackName = "Tooler_${cleanVer.ifEmpty { "update" }}_${System.currentTimeMillis() / 1000L}.apk"
        val apkSize = apkFile.length().coerceAtLeast(0L)
        val nameCandidates = listOf(versionedName, APK_FILE_NAME, tsFallbackName).distinct()

        val canDirectFileWrite = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && Environment.isExternalStorageManager())

        // On Android 10+ (API 29+), always register APKs through MediaStore.Downloads so
        // Google Files / system Files apps immediately index and display the exported package
        // even when MANAGE_EXTERNAL_STORAGE is granted. When All Files Access is granted,
        // prune any pre-existing unowned Tooler*.apk files first to avoid duplicate "(1)" names.
        if (shouldUseMediaStoreDownloads(Build.VERSION.SDK_INT)) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && Environment.isExternalStorageManager()) {
                val removedPaths = pruneStaleDirectDownloads(null)
                if (removedPaths.isNotEmpty()) {
                    try {
                        MediaScannerConnection.scanFile(
                            context,
                            removedPaths.toTypedArray(),
                            null,
                            null
                        )
                    } catch (_: Exception) {
                    }
                }
            }

            val relPaths = listOf(
                Environment.DIRECTORY_DOWNLOADS,
                "${Environment.DIRECTORY_DOWNLOADS}/Tooler"
            )

            for (relPath in relPaths) {
                removeOwnedMediaStoreApk(versionedName, relPath)
                for (displayName in nameCandidates) {
                    var uri: Uri? = null
                    try {
                        val values = ContentValues().apply {
                            put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                            put(MediaStore.MediaColumns.MIME_TYPE, apkMime)
                            put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
                            put(MediaStore.MediaColumns.IS_PENDING, 1)
                        }
                        uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                            ?: continue

                        var bytesCopied = 0L
                        val pfd = try {
                            resolver.openFileDescriptor(uri, "w")
                        } catch (_: Exception) {
                            null
                        }
                        if (pfd != null) {
                            android.os.ParcelFileDescriptor.AutoCloseOutputStream(pfd).use { out ->
                                BufferedInputStream(FileInputStream(apkFile), 262144).use { input ->
                                    val buf = ByteArray(131072)
                                    var read: Int
                                    while (input.read(buf).also { read = it } != -1) {
                                        out.write(buf, 0, read)
                                        bytesCopied += read
                                    }
                                    out.flush()
                                    try { out.fd.sync() } catch (_: Exception) {}
                                }
                            }
                        } else {
                            val outStream = try {
                                resolver.openOutputStream(uri, "w") ?: resolver.openOutputStream(uri)
                            } catch (_: Exception) {
                                resolver.openOutputStream(uri)
                            } ?: throw IllegalStateException("Cannot open Downloads stream")

                            outStream.use { out ->
                                BufferedInputStream(FileInputStream(apkFile), 262144).use { input ->
                                    val buf = ByteArray(131072)
                                    var read: Int
                                    while (input.read(buf).also { read = it } != -1) {
                                        out.write(buf, 0, read)
                                        bytesCopied += read
                                    }
                                    out.flush()
                                }
                            }
                        }

                        if ((apkSize > 0L && bytesCopied != apkSize) ||
                            (bytesCopied <= 65536L && apkSize > 65536L)
                        ) {
                            throw IllegalStateException("MediaStore copied incomplete APK")
                        }

                        val done = ContentValues().apply {
                            put(MediaStore.MediaColumns.IS_PENDING, 0)
                            put(MediaStore.MediaColumns.DATE_MODIFIED, System.currentTimeMillis() / 1000L)
                        }
                        resolver.update(uri, done, null, null)

                        val (queriedName, resolvedPath, queriedSize) = resolveInsertedInfo(uri)
                        val effectivePath = resolvedPath?.takeIf { it.isNotBlank() }
                            ?: "/storage/emulated/0/$relPath/${queriedName ?: displayName}"
                        val verifiedBytes = measureWrittenMediaBytes(resolver, uri, queriedSize, effectivePath)
                        if (verifiedBytes == 0L && apkSize > 0L) {
                            throw IllegalStateException("MediaStore wrote empty APK")
                        }

                        val actualName = queriedName?.takeIf { it.isNotBlank() }
                            ?: File(effectivePath).name.ifBlank { displayName }
                        scanFileAndAwait(effectivePath, apkMime)
                        val prefix = if (relPath.contains("/Tooler")) "Downloads/Tooler" else "Downloads"
                        val loc = "$prefix/$actualName"
                        lastSavedFilesLocation = loc
                        return loc
                    } catch (_: Exception) {
                        if (uri != null) {
                            try { resolver.delete(uri, null, null) } catch (_: Exception) {}
                        }
                    }
                }
            }
        }

        if (canDirectFileWrite) {
            val directLoc = writeDirectDownloadsApk(apkFile, nameCandidates, apkMime, apkSize)
            if (directLoc.isNotBlank()) {
                lastSavedFilesLocation = directLoc
                return directLoc
            }
        }
        return ""
    }

    private fun resolveInsertedInfo(uri: Uri): Triple<String?, String?, Long> {
        return try {
            context.contentResolver.query(
                uri,
                arrayOf(
                    MediaStore.MediaColumns.DISPLAY_NAME,
                    MediaStore.MediaColumns.DATA,
                    MediaStore.MediaColumns.SIZE
                ),
                null,
                null,
                null
            )?.use { cursor ->
                if (!cursor.moveToFirst()) return Triple(null, null, -1L)
                val nameIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
                val dataIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATA)
                val sizeIdx = cursor.getColumnIndex(MediaStore.MediaColumns.SIZE)
                val name = if (nameIdx >= 0) cursor.getString(nameIdx) else null
                val data = if (dataIdx >= 0) cursor.getString(dataIdx) else null
                val sz = if (sizeIdx >= 0) cursor.getLong(sizeIdx) else -1L
                Triple(name, data, sz)
            } ?: Triple(null, null, -1L)
        } catch (_: Exception) {
            Triple(null, null, -1L)
        }
    }
}
