package com.tooler.tooler

import android.os.Build
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ToolerAppUpdaterTest {
    @Test
    fun readsNotesOnlyForAdvertisedBuild() {
        val result = ToolerAppUpdater.parseUpdateMetadata(
            """
            version: 1.0.68+43007
            tooler_release_notes_43006: Old notes
            tooler_release_notes_43007: Update badge and release notes
            """.trimIndent()
        )
        assertEquals("1.0.68", result.name)
        assertEquals(43007L, result.code)
        assertEquals("Update badge and release notes", result.notes)
    }

    @Test
    fun acceptsOlderManifestsAndIgnoresStaleNotes() {
        val result = ToolerAppUpdater.parseUpdateMetadata(
            "version: 1.0.67+43006\ntooler_release_notes_43005: Stale"
        )
        assertEquals(43006L, result.code)
        assertEquals("", result.notes)
        assertEquals("1.0.1", ToolerAppUpdater.parseUpdateMetadata("version: 1.0.1").name)
        assertEquals(0L, ToolerAppUpdater.parseUpdateMetadata("name: tooler").code)
    }

    @Test
    fun prefersMediaStoreDownloadsOnAndroid10Plus() {
        assertFalse(ToolerAppUpdater.shouldUseMediaStoreDownloads(Build.VERSION_CODES.P))
        assertTrue(ToolerAppUpdater.shouldUseMediaStoreDownloads(Build.VERSION_CODES.Q))
        assertTrue(ToolerAppUpdater.shouldUseMediaStoreDownloads(Build.VERSION_CODES.UPSIDE_DOWN_CAKE))
    }
}
