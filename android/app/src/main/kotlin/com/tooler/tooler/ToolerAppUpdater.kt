package com.tooler.tooler

import android.app.Activity
import android.content.ClipData
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.lang.ref.WeakReference
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/**
 * TOOLER IN-APP GITHUB APK SELF-UPDATER
 * ---------------------------------------------------------------------------
 * - Fetches live remote metadata (version from main pubspec.yaml + exact APK
 *   size, commit SHA, and URL) directly from github.com/AyushHarinkhede/Tooler
 *   (main branch raw blob first with cache-busting, falling back to Releases)
 * - Streams APK with `Accept-Encoding: identity` so exact Content-Length,
 *   percentage (0-100%), downloaded/total APK size, live speed & ETA match reality
 * - Verifies byte completeness (received == totalBytes when known), ZIP magic,
 *   and Android PackageManager manifest (`com.tooler.tooler`) before cleanup
 * - Replaces old cached/Downloads Tooler*.apk copies, mirrors fresh Tooler.apk,
 *   and handles runtime unknown-app install permission + auto-resume install
 */
class ToolerAppUpdater(
    private val context: Context,
    activity: Activity? = null
) {

    companion object {
        private const val REPO_OWNER = "AyushHarinkhede"
        private const val REPO_NAME = "Tooler"
        private const val APK_FILE_NAME = "Tooler.apk"
        private const val PUBSPEC_RAW_URL =
            "https://raw.githubusercontent.com/$REPO_OWNER/$REPO_NAME/main/pubspec.yaml"
        private const val TREE_API_URL =
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/git/trees/main"
        private const val COMMITS_API_URL =
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/commits?path=$APK_FILE_NAME&per_page=1"
        private const val LATEST_RELEASE_API =
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/releases/latest"
        private val MAIN_BRANCH_RAW_URLS = listOf(
            "https://raw.githubusercontent.com/$REPO_OWNER/$REPO_NAME/main/$APK_FILE_NAME",
            "https://github.com/$REPO_OWNER/$REPO_NAME/raw/main/$APK_FILE_NAME"
        )
        private const val RELEASE_DIRECT_FALLBACK_URL =
            "https://github.com/$REPO_OWNER/$REPO_NAME/releases/latest/download/$APK_FILE_NAME"
    }

    private data class ApkSource(
        val url: String,
        val totalBytes: Long,
        val versionName: String,
        val versionCode: Long,
        val commitSha: String,
        val sourceLabel: String
    )

    private var activityRef: WeakReference<Activity>? = activity?.let { WeakReference(it) }
    private val mainHandler = Handler(Looper.getMainLooper())
    private val isBusy = AtomicBoolean(false)
    private val isCheckingMeta = AtomicBoolean(false)
    private val cancelRequested = AtomicBoolean(false)

    @Volatile
    private var activeConnection: HttpURLConnection? = null

    @Volatile
    private var awaitingInstallPermission = false

    @Volatile
    private var cachedSource: ApkSource? = null

    @Volatile
    var progressSink: EventChannel.EventSink? = null

    @Volatile
    var pendingInstallApkPath: String? = null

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
            (pkgInfo.versionName ?: "1.0.46") to code
        } catch (_: Exception) {
            "1.0.46" to 36002L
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
        source: ApkSource? = cachedSource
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
            "sourceLabel" to (source?.sourceLabel ?: "main/Tooler.apk"),
            "message" to message,
            "apkPath" to apkPath
        )
        mainHandler.post {
            try {
                sink.success(payload)
            } catch (_: Exception) {
            }
        }
    }

    fun getCurrentVersionInfo(): Map<String, Any> {
        val (name, code) = currentPkgVersion()
        val cached = cachedSource
        return hashMapOf(
            "versionName" to name,
            "versionCode" to code,
            "canInstallPackages" to canInstallUnknownPackages(),
            "remoteVersionName" to (cached?.versionName ?: ""),
            "remoteVersionCode" to (cached?.versionCode ?: 0L),
            "remoteTotalBytes" to (cached?.totalBytes ?: -1L),
            "commitSha" to (cached?.commitSha ?: "")
        )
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
                }
                val (curName, curCode) = currentPkgVersion()
                val res = buildMetaMap(
                    src = src,
                    curName = curName,
                    curCode = curCode,
                    ok = src != null,
                    error = if (src == null) "Could not locate Tooler.apk on GitHub" else ""
                )
                mainHandler.post { onComplete(res) }
            } catch (e: Exception) {
                val (curName, curCode) = currentPkgVersion()
                val res = buildMetaMap(
                    src = null,
                    curName = curName,
                    curCode = curCode,
                    ok = false,
                    error = e.message ?: "Unable to reach GitHub"
                )
                mainHandler.post { onComplete(res) }
            } finally {
                isCheckingMeta.set(false)
            }
        }
    }

    private fun buildMetaMap(
        src: ApkSource?,
        curName: String,
        curCode: Long,
        ok: Boolean,
        error: String
    ): Map<String, Any> {
        val updateAvailable = src != null && (
            (src.versionCode > 0L && src.versionCode > curCode) ||
                (src.versionName.isNotBlank() && src.versionName != curName)
            )
        return hashMapOf(
            "ok" to ok,
            "currentVersionName" to curName,
            "currentVersionCode" to curCode,
            "remoteVersionName" to (src?.versionName ?: ""),
            "remoteVersionCode" to (src?.versionCode ?: 0L),
            "totalBytes" to (src?.totalBytes ?: -1L),
            "commitSha" to (src?.commitSha ?: ""),
            "sourceLabel" to (src?.sourceLabel ?: "main/Tooler.apk"),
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
                emitState(
                    status = "checking",
                    progress = 0.0,
                    message = "Checking GitHub repo ($REPO_OWNER/$REPO_NAME)..."
                )

                val source = resolveLatestApkSource()
                    ?: throw IllegalStateException(
                        "Tooler.apk was not found in github.com/$REPO_OWNER/$REPO_NAME (main branch or Releases)."
                    )
                cachedSource = source

                if (cancelRequested.get()) {
                    emitState(status = "idle", progress = 0.0, message = "Update canceled.")
                    return@thread
                }

                val totalExpected = source.totalBytes
                emitState(
                    status = "downloading",
                    progress = 0.0,
                    receivedBytes = 0L,
                    totalBytes = totalExpected,
                    message = "Starting download from ${source.sourceLabel}...",
                    source = source
                )

                val updatesDir = getUpdatesDirectory()
                tempFile = File(updatesDir, "Tooler.apk.part")
                if (tempFile.exists()) tempFile.delete()

                val bustedUrl = appendCacheBuster(source.url)
                val conn = openWithRedirects(bustedUrl, "GET")
                activeConnection = conn

                val code = conn.responseCode
                if (code !in 200..299) {
                    conn.disconnect()
                    throw IllegalStateException("GitHub download returned HTTP $code")
                }

                val mime = conn.contentType?.lowercase(Locale.ROOT) ?: ""
                if (mime.contains("text/html")) {
                    conn.disconnect()
                    throw IllegalStateException("GitHub returned a web page instead of Tooler.apk")
                }

                val streamLength = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    conn.contentLengthLong
                } else {
                    conn.contentLength.toLong()
                }
                val totalBytes = if (streamLength > 0L) streamLength else totalExpected

                emitState(
                    status = "downloading",
                    progress = 0.0,
                    receivedBytes = 0L,
                    totalBytes = totalBytes,
                    message = "Downloading Tooler.apk from GitHub...",
                    source = source
                )

                var received = 0L
                var lastEmitNs = System.nanoTime()
                var lastEmitBytes = 0L
                var smoothedSpeedBps = 0.0

                try {
                    BufferedInputStream(conn.inputStream, 65536).use { input ->
                        FileOutputStream(tempFile).use { output ->
                            val buf = ByteArray(32768)
                            var n: Int
                            while (input.read(buf).also { n = it } != -1) {
                                if (cancelRequested.get()) {
                                    throw InterruptedException("Canceled by user")
                                }
                                output.write(buf, 0, n)
                                received += n

                                val nowNs = System.nanoTime()
                                val deltaNs = nowNs - lastEmitNs
                                if (deltaNs >= 100_000_000L) {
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
                                        (received.toDouble() / (52.0 * 1024.0 * 1024.0)).coerceIn(0.0, 0.95)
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
                                        message = "Downloading Tooler.apk...",
                                        source = source
                                    )
                                }
                            }
                            output.flush()
                        }
                    }
                } finally {
                    try { conn.disconnect() } catch (_: Exception) {}
                    activeConnection = null
                }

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
                    message = "Verifying APK signature & package manifest...",
                    source = source
                )

                val verifiedMeta = verifyDownloadedApk(tempFile)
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
                    message = "Preparing clean installation package...",
                    source = updatedSource
                )

                deleteOldApkFiles(updatesDir, excludeFile = tempFile)

                val finalApk = File(updatesDir, APK_FILE_NAME)
                if (finalApk.exists()) finalApk.delete()
                if (!tempFile.renameTo(finalApk)) {
                    tempFile.copyTo(finalApk, overwrite = true)
                    tempFile.delete()
                }

                val mirroredLoc = mirrorToDownloadsFolder(finalApk)

                pendingInstallApkPath = finalApk.absolutePath

                emitState(
                    status = "ready",
                    progress = 1.0,
                    receivedBytes = received,
                    totalBytes = received,
                    message = if (mirroredLoc.isNotEmpty()) {
                        "Verified v${updatedSource.versionName} • Saved to $mirroredLoc • Launching Installer..."
                    } else {
                        "Verified v${updatedSource.versionName} • Launching Android Installer..."
                    },
                    apkPath = finalApk.absolutePath,
                    source = updatedSource
                )

                mainHandler.post {
                    triggerSystemInstallInternal(finalApk, received, updatedSource)
                }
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
                    message = e.message ?: "Update failed"
                )
            } finally {
                activeConnection = null
                isBusy.set(false)
            }
        }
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
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                putExtra(Intent.EXTRA_RETURN_RESULT, false)
            },
            @Suppress("DEPRECATION")
            Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                data = uri
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
            }
        )

        var lastError: Exception? = null
        for (intent in intentsToTry) {
            try {
                launchActivitySafely(intent)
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

    private fun resolveLatestApkSource(): ApkSource? {
        val (pubName, pubCode) = fetchRemotePubspecVersion()
        var commitSha = fetchTreeOrCommitSha()

        // 1. Probe main branch raw URLs first so fresh pushes to main/Tooler.apk work immediately
        for (candidate in MAIN_BRANCH_RAW_URLS) {
            val probedSize = probeApkUrlSize(appendCacheBuster(candidate))
            if (probedSize != null) {
                val resolvedSize = if (probedSize > 0L) probedSize else fetchTreeBlobSize()
                if (commitSha.isBlank()) {
                    commitSha = fetchTreeOrCommitSha()
                }
                return ApkSource(
                    url = candidate,
                    totalBytes = resolvedSize,
                    versionName = pubName,
                    versionCode = pubCode,
                    commitSha = commitSha,
                    sourceLabel = "main/Tooler.apk"
                )
            }
        }

        // 2. Fallback to GitHub Releases API for Tooler.apk or any .apk asset
        try {
            val apiConn = openWithRedirects(
                LATEST_RELEASE_API,
                "GET",
                accept = "application/vnd.github+json",
                timeoutMs = 10000
            )
            try {
                if (apiConn.responseCode in 200..299) {
                    val body = apiConn.inputStream.bufferedReader().use { it.readText() }
                    val json = JSONObject(body)
                    val tag = json.optString("tag_name", "").removePrefix("v")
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
                                    versionName = if (tag.isNotBlank()) tag else pubName,
                                    versionCode = pubCode,
                                    commitSha = "",
                                    sourceLabel = "GitHub Release"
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
                                versionName = if (tag.isNotBlank()) tag else pubName,
                                versionCode = pubCode,
                                commitSha = "",
                                sourceLabel = "GitHub Release"
                            )
                        }
                    }
                }
            } finally {
                apiConn.disconnect()
            }
        } catch (_: Exception) {
        }

        // 3. Final fallback release redirect URL
        val releaseSize = probeApkUrlSize(appendCacheBuster(RELEASE_DIRECT_FALLBACK_URL))
        if (releaseSize != null) {
            return ApkSource(
                url = RELEASE_DIRECT_FALLBACK_URL,
                totalBytes = releaseSize,
                versionName = pubName,
                versionCode = pubCode,
                commitSha = "",
                sourceLabel = "GitHub Release"
            )
        }
        return null
    }

    private fun fetchRemotePubspecVersion(): Pair<String, Long> {
        try {
            val conn = openWithRedirects(
                appendCacheBuster(PUBSPEC_RAW_URL),
                "GET",
                timeoutMs = 8000
            )
            try {
                if (conn.responseCode in 200..299) {
                    val txt = conn.inputStream.bufferedReader().use { it.readText() }
                    val regex = Regex("""(?m)^version:\s*([^\s+]+)(?:\+(\d+))?""")
                    val m = regex.find(txt)
                    if (m != null) {
                        val vName = m.groupValues[1].trim()
                        val vCode = m.groupValues.getOrNull(2)?.toLongOrNull() ?: 0L
                        return vName to vCode
                    }
                }
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
        }
        return "" to 0L
    }

    private fun fetchTreeBlobSize(): Long {
        try {
            val conn = openWithRedirects(
                TREE_API_URL,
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

    private fun fetchTreeOrCommitSha(): String {
        try {
            val conn = openWithRedirects(
                COMMITS_API_URL,
                "GET",
                accept = "application/vnd.github+json",
                timeoutMs = 6000
            )
            try {
                if (conn.responseCode in 200..299) {
                    val arr = JSONArray(conn.inputStream.bufferedReader().use { it.readText() })
                    if (arr.length() > 0) {
                        val sha = arr.getJSONObject(0).optString("sha", "")
                        if (sha.length >= 7) return sha.substring(0, 7)
                    }
                }
            } finally {
                conn.disconnect()
            }
        } catch (_: Exception) {
        }
        return ""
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
        var redirects = 0
        while (redirects < 8) {
            val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                requestMethod = method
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
                current = URI(current).resolve(loc).toString()
                redirects++
            } else {
                return conn
            }
        }
        throw IllegalStateException("Too many redirects while contacting GitHub")
    }

    private fun getUpdatesDirectory(): File {
        val base = context.getExternalFilesDir("updates") ?: File(context.filesDir, "updates")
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

    /**
     * Validates both ZIP PK magic bytes and Android's PackageManager APK parser
     * so corrupted or mismatched APKs are rejected before installation.
     */
    private fun verifyDownloadedApk(file: File): Pair<String?, Long?> {
        if (!isZipApkMagic(file)) {
            throw IllegalStateException("Downloaded file is not a valid Android APK archive")
        }
        val archiveInfo = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageArchiveInfo(
                    file.absolutePath,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageArchiveInfo(file.absolutePath, 0)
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
            @Suppress("DEPRECATION")
            archiveInfo.versionCode.toLong()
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
            val internalUpdates = File(context.filesDir, "updates")
            if (internalUpdates.exists() && internalUpdates != updatesDir) {
                internalUpdates.listFiles()?.forEach { f ->
                    if (f != excludeFile && f.name.endsWith(".apk", ignoreCase = true)) {
                        f.delete()
                    }
                }
            }
        } catch (_: Exception) {
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val resolver = context.contentResolver
                val projection = arrayOf(MediaStore.MediaColumns._ID)
                val selection = "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?"
                val args = arrayOf("Tooler%.apk")
                resolver.query(MediaStore.Downloads.EXTERNAL_CONTENT_URI, projection, selection, args, null)?.use { cursor ->
                    val idCol = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
                    while (cursor.moveToNext()) {
                        val id = cursor.getLong(idCol)
                        val rowUri = ContentUris.withAppendedId(MediaStore.Downloads.EXTERNAL_CONTENT_URI, id)
                        try {
                            resolver.delete(rowUri, null, null)
                        } catch (_: Exception) {
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }

        try {
            val dlDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val toolerDl = File(dlDir, "Tooler")
            listOf(toolerDl, dlDir).forEach { dir ->
                if (dir.exists() && dir.isDirectory) {
                    dir.listFiles()?.forEach { f ->
                        if (f.isFile && f.name.startsWith("Tooler", ignoreCase = true) && f.name.endsWith(".apk", ignoreCase = true)) {
                            try { f.delete() } catch (_: Exception) {}
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun mirrorToDownloadsFolder(apkFile: File): String {
        val resolver = context.contentResolver
        val apkMime = "application/vnd.android.package-archive"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val candidates = listOf(APK_FILE_NAME, "Tooler_${System.currentTimeMillis() / 1000L}.apk")
            for (displayName in candidates) {
                try {
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                        put(MediaStore.MediaColumns.MIME_TYPE, apkMime)
                        put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                        put(MediaStore.MediaColumns.IS_PENDING, 1)
                    }
                    val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: continue
                    try {
                        resolver.openOutputStream(uri)?.use { out ->
                            FileInputStream(apkFile).use { input ->
                                input.copyTo(out)
                                out.flush()
                            }
                        } ?: throw IllegalStateException("Cannot open Downloads stream")

                        val done = ContentValues().apply {
                            put(MediaStore.MediaColumns.IS_PENDING, 0)
                            put(MediaStore.MediaColumns.MIME_TYPE, apkMime)
                        }
                        resolver.update(uri, done, null, null)

                        val resolvedPath = resolvePhysicalPath(uri)
                            ?: "/storage/emulated/0/${Environment.DIRECTORY_DOWNLOADS}/$displayName"
                        MediaScannerConnection.scanFile(
                            context,
                            arrayOf(resolvedPath),
                            arrayOf(apkMime),
                            null
                        )
                        return "Downloads/$displayName"
                    } catch (_: Exception) {
                        try { resolver.delete(uri, null, null) } catch (_: Exception) {}
                    }
                } catch (_: Exception) {
                }
            }
        }

        return try {
            val dlDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            if (!dlDir.exists()) dlDir.mkdirs()
            val dest = File(dlDir, APK_FILE_NAME)
            if (dest.exists()) dest.delete()
            apkFile.copyTo(dest, overwrite = true)
            MediaScannerConnection.scanFile(
                context,
                arrayOf(dest.absolutePath),
                arrayOf(apkMime),
                null
            )
            "Downloads/$APK_FILE_NAME"
        } catch (_: Exception) {
            ""
        }
    }

    private fun resolvePhysicalPath(uri: Uri): String? {
        return try {
            context.contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns.DATA),
                null,
                null,
                null
            )?.use { cursor ->
                val idx = cursor.getColumnIndex(MediaStore.MediaColumns.DATA)
                if (idx >= 0 && cursor.moveToFirst()) cursor.getString(idx) else null
            }
        } catch (_: Exception) {
            null
        }
    }
}
