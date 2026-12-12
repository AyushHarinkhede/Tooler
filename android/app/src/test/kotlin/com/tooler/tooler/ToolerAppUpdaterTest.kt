package com.tooler.tooler

import org.junit.Assert.assertEquals
import org.junit.Test

class ToolerAppUpdaterTest {
    @Test
    fun readsNotesOnlyForAdvertisedBuild() {
        val result = ToolerAppUpdater.parseUpdateMetadata(
            """
            version: 1.0.66+43005
            tooler_release_notes_43004: Old notes
            tooler_release_notes_43005: Update badge and release notes
            """.trimIndent()
        )
        assertEquals("1.0.66", result.name)
        assertEquals(43005L, result.code)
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
}
