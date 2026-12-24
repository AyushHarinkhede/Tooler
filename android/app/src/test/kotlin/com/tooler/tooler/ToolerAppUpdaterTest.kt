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
}
