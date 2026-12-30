package com.tooler.tooler

import android.os.Build
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ToolerAppUpdaterTest {
    @Test
    fun readsNotesAndPublishedOnlyForAdvertisedBuild() {
        val result = ToolerAppUpdater.parseUpdateMetadata(
            """
            version: 1.0.70+43009
            tooler_published_43008: 13 Dec 2026, 02:47 PM IST
            tooler_published_43009: 25 Dec 2026, 04:22 AM IST
            tooler_release_notes_43008: Old notes
            tooler_release_notes_43009: Published date and Wi-Fi toggle
            """.trimIndent()
        )
        assertEquals("1.0.70", result.name)
        assertEquals(43009L, result.code)
        assertEquals("Published date and Wi-Fi toggle", result.notes)
        assertEquals("25 Dec 2026, 04:22 AM IST", result.publishedAt)
    }

    @Test
    fun acceptsOlderManifestsAndIgnoresStaleNotes() {
        val result = ToolerAppUpdater.parseUpdateMetadata(
            "version: 1.0.67+43006\ntooler_published_43005: Old date\ntooler_release_notes_43005: Stale"
        )
        assertEquals(43006L, result.code)
        assertEquals("", result.notes)
        assertEquals("", result.publishedAt)
        assertEquals("1.0.1", ToolerAppUpdater.parseUpdateMetadata("version: 1.0.1").name)
        assertEquals(0L, ToolerAppUpdater.parseUpdateMetadata("name: tooler").code)
    }

    @Test
    fun formatsIsoTimestampSafely() {
        val formatted = ToolerAppUpdater.formatIsoPublishedDate("2026-12-21T04:17:00Z")
        assertTrue(formatted.contains("2026"))
        assertTrue(formatted.contains("Dec"))
        assertEquals("", ToolerAppUpdater.formatIsoPublishedDate(""))
    }

    @Test
    fun prefersMediaStoreDownloadsOnAndroid10Plus() {
        assertFalse(ToolerAppUpdater.shouldUseMediaStoreDownloads(Build.VERSION_CODES.P))
        assertTrue(ToolerAppUpdater.shouldUseMediaStoreDownloads(Build.VERSION_CODES.Q))
        assertTrue(ToolerAppUpdater.shouldUseMediaStoreDownloads(Build.VERSION_CODES.UPSIDE_DOWN_CAKE))
    }

    @Test
    fun parsesReleaseVersionCodeAndBodyNotes() {
        assertEquals(
            43012L,
            ToolerAppUpdater.parseReleaseVersionCode("Tooler v1.0.73 (build 43012)", "")
        )
        val body = """
            ### What's New in Tooler v1.0.73 (build `43012`)

            Floating PiP Basic Calculator and live Published timestamp from backend.

            ### Installation & Verification
            - Download `Tooler.apk`
        """.trimIndent()
        assertEquals(43012L, ToolerAppUpdater.parseReleaseVersionCode("Tooler v1.0.73", body))
        assertEquals(
            "Floating PiP Basic Calculator and live Published timestamp from backend.",
            ToolerAppUpdater.parseReleaseNotesFromBody(body)
        )
    }

    @Test
    fun parsesUpdateManifestJsonSafely() {
        val json = """
            {
              "versionName": "1.0.73",
              "versionCode": 43012,
              "publishedAt": "2026-12-26T07:45:00Z",
              "releaseNotes": "Fixed \"stale\" updater & PiP calculator",
              "apkUrl": "https://github.com/AyushHarinkhede/Tooler/releases/download/v1.0.73/Tooler.apk",
              "apkSize": 31234567
            }
        """.trimIndent()
        val parsed = ToolerAppUpdater.parseUpdateManifestJson(json)
        assertTrue(parsed != null)
        assertEquals("1.0.73", parsed?.versionName)
        assertEquals(43012L, parsed?.versionCode)
        assertEquals("2026-12-26T07:45:00Z", parsed?.publishedAtIso)
        assertEquals("Fixed \"stale\" updater & PiP calculator", parsed?.releaseNotes)
        assertEquals(31234567L, parsed?.apkSize)
        assertTrue(ToolerAppUpdater.parseUpdateManifestJson("<html>error</html>") == null)
    }

    @Test
    fun prefersReleaseWhenMainApkIsStaleOrBehind() {
        val dec13 = ToolerAppUpdater.parseIsoEpochMs("2026-12-13T09:17:46Z")
        val dec25 = ToolerAppUpdater.parseIsoEpochMs("2026-12-25T09:09:31Z")
        val dec26 = ToolerAppUpdater.parseIsoEpochMs("2026-12-26T08:00:00Z")

        // pubspec bumped to 43011, CI failed (release=43010), main/Tooler.apk still Dec 13 -> MUST pick release
        assertTrue(
            ToolerAppUpdater.shouldPreferReleaseOverMain(
                releaseVersionCode = 43010L,
                pubVersionCode = 43011L,
                apkCommitEpochMs = dec13,
                releasePublishedEpochMs = dec25
            )
        )
        // Release matches pubspec -> prefer Release Channel (real backend published_at + sha256)
        assertTrue(
            ToolerAppUpdater.shouldPreferReleaseOverMain(
                releaseVersionCode = 43012L,
                pubVersionCode = 43012L,
                apkCommitEpochMs = dec26,
                releasePublishedEpochMs = dec26
            )
        )
        // Local main/Tooler.apk freshly committed AFTER latest release for higher versionCode -> allow main
        assertFalse(
            ToolerAppUpdater.shouldPreferReleaseOverMain(
                releaseVersionCode = 43010L,
                pubVersionCode = 43012L,
                apkCommitEpochMs = dec26,
                releasePublishedEpochMs = dec25
            )
        )
        // Unknown main/Tooler.apk commit timestamp (API rate limit) -> prefer release
        assertTrue(
            ToolerAppUpdater.shouldPreferReleaseOverMain(
                releaseVersionCode = 43010L,
                pubVersionCode = 43012L,
                apkCommitEpochMs = -1L,
                releasePublishedEpochMs = dec25
            )
        )
    }

    @Test
    fun comparesVersionNamesAndDeterminesRemoteNewerSafely() {
        assertTrue(ToolerAppUpdater.compareVersionNames("1.0.77", "1.0.70") > 0)
        assertTrue(ToolerAppUpdater.compareVersionNames("v1.0.71", "1.0.77") < 0)
        assertEquals(0, ToolerAppUpdater.compareVersionNames("1.0.77", "v1.0.77+43016"))
        assertTrue(ToolerAppUpdater.compareVersionNames("1.1.0", "1.0.99") > 0)

        // Build code always wins when positive
        assertTrue(
            ToolerAppUpdater.isRemoteVersionNewer(
                remoteCode = 43016L,
                currentCode = 43009L,
                remoteName = "1.0.77",
                currentName = "1.0.70"
            )
        )
        // Missing remote versionCode falls back to semver ordering, never string inequality
        assertFalse(
            ToolerAppUpdater.isRemoteVersionNewer(
                remoteCode = 0L,
                currentCode = 43016L,
                remoteName = "1.0.76",
                currentName = "1.0.77"
            )
        )
        assertTrue(
            ToolerAppUpdater.isRemoteVersionNewer(
                remoteCode = 0L,
                currentCode = 43009L,
                remoteName = "1.0.77",
                currentName = "1.0.70"
            )
        )
    }

    @Test
    fun rejectsStaleDownloadedApkBeforeReinstallLoop() {
        // Older than installed -> stale
        assertTrue(ToolerAppUpdater.isDownloadedBuildStaleForTarget(43016L, 43017L, 43018L))
        // Matches installed (43017) when expecting upgrade (43018) -> stale (prevents repeat loop!)
        assertTrue(ToolerAppUpdater.isDownloadedBuildStaleForTarget(43017L, 43017L, 43018L))
        // Matches expected target (43018) -> valid
        assertFalse(ToolerAppUpdater.isDownloadedBuildStaleForTarget(43018L, 43017L, 43018L))
        // Newer than expected target -> valid
        assertFalse(ToolerAppUpdater.isDownloadedBuildStaleForTarget(43019L, 43017L, 43018L))
        // No target version specified and equals installed -> allowed for local verification
        assertFalse(ToolerAppUpdater.isDownloadedBuildStaleForTarget(43017L, 43017L, 0L))
    }
}
