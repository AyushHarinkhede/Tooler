package com.tooler.tooler

import android.content.ActivityNotFoundException
import android.content.SharedPreferences
import android.provider.Settings
import com.tooler.tooler.OverlayPermissionGuide.FallbackKind
import com.tooler.tooler.OverlayPermissionGuide.IntentSpec
import com.tooler.tooler.OverlayPermissionGuide.LaunchResult
import com.tooler.tooler.OverlayPermissionGuide.Step
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OverlayPermissionGuideTest {

    private class FakeSharedPreferences : SharedPreferences {
        private val data = mutableMapOf<String, Any?>()

        override fun getAll(): MutableMap<String, *> = data.toMutableMap()
        override fun getString(key: String?, defValue: String?): String? =
            data[key] as? String ?: defValue
        @Suppress("UNCHECKED_CAST")
        override fun getStringSet(key: String?, defValues: MutableSet<String>?): MutableSet<String>? =
            data[key] as? MutableSet<String> ?: defValues
        override fun getInt(key: String?, defValue: Int): Int =
            data[key] as? Int ?: defValue
        override fun getLong(key: String?, defValue: Long): Long =
            data[key] as? Long ?: defValue
        override fun getFloat(key: String?, defValue: Float): Float =
            data[key] as? Float ?: defValue
        override fun getBoolean(key: String?, defValue: Boolean): Boolean =
            data[key] as? Boolean ?: defValue
        override fun contains(key: String?): Boolean = data.containsKey(key)
        override fun edit(): SharedPreferences.Editor = EditorImpl(data)
        override fun registerOnSharedPreferenceChangeListener(
            listener: SharedPreferences.OnSharedPreferenceChangeListener?
        ) = Unit
        override fun unregisterOnSharedPreferenceChangeListener(
            listener: SharedPreferences.OnSharedPreferenceChangeListener?
        ) = Unit

        private class EditorImpl(private val target: MutableMap<String, Any?>) :
            SharedPreferences.Editor {
            private val pending = mutableMapOf<String, Any?>()
            private val removals = mutableSetOf<String>()
            private var clearAll = false

            override fun putString(key: String?, value: String?) = apply { pending[key!!] = value }
            override fun putStringSet(key: String?, values: MutableSet<String>?) =
                apply { pending[key!!] = values }
            override fun putInt(key: String?, value: Int) = apply { pending[key!!] = value }
            override fun putLong(key: String?, value: Long) = apply { pending[key!!] = value }
            override fun putFloat(key: String?, value: Float) = apply { pending[key!!] = value }
            override fun putBoolean(key: String?, value: Boolean) = apply { pending[key!!] = value }
            override fun remove(key: String?) = apply { removals.add(key!!) }
            override fun clear() = apply { clearAll = true }

            override fun commit(): Boolean {
                apply()
                return true
            }

            override fun apply() {
                if (clearAll) target.clear()
                removals.forEach { target.remove(it) }
                target.putAll(pending)
            }
        }
    }

    @Test
    fun skipsGuideWhenPermissionAlreadyGranted() {
        assertFalse(
            OverlayPermissionGuide.shouldAutoShowOnLaunch(
                hasPermission = true,
                firstLaunchShown = false,
                guideInProgress = true
            )
        )
    }

    @Test
    fun showsGuideOnFirstLaunchOrAfterMidGuideProcessKill() {
        assertTrue(
            OverlayPermissionGuide.shouldAutoShowOnLaunch(
                hasPermission = false,
                firstLaunchShown = false,
                guideInProgress = false
            )
        )
        assertTrue(
            OverlayPermissionGuide.shouldAutoShowOnLaunch(
                hasPermission = false,
                firstLaunchShown = true,
                guideInProgress = true
            )
        )
        assertFalse(
            OverlayPermissionGuide.shouldAutoShowOnLaunch(
                hasPermission = false,
                firstLaunchShown = true,
                guideInProgress = false
            )
        )
    }

    @Test
    fun step2OnlyAppearsOnAndroid13Plus() {
        // Android 13 (API 33) & 14 (API 34) & 15 (API 35)
        assertEquals(3, OverlayPermissionGuide.totalSteps(33))
        assertEquals(Step.STEP_2_RESTRICTED_MENU, OverlayPermissionGuide.nextStepAfterAppInfo(33))
        assertEquals(2, OverlayPermissionGuide.displayStepNumber(Step.STEP_2_RESTRICTED_MENU, 33))
        assertEquals(3, OverlayPermissionGuide.displayStepNumber(Step.STEP_3_OVERLAY_TOGGLE, 35))
        assertEquals(Step.STEP_2_RESTRICTED_MENU, OverlayPermissionGuide.previousStep(Step.STEP_3_OVERLAY_TOGGLE, 34))

        // Android 12 (API 31) skips Step 2 completely
        assertEquals(2, OverlayPermissionGuide.totalSteps(31))
        assertEquals(Step.STEP_3_OVERLAY_TOGGLE, OverlayPermissionGuide.nextStepAfterAppInfo(31))
        assertEquals(
            Step.STEP_3_OVERLAY_TOGGLE,
            OverlayPermissionGuide.normalizeStepForSdk(Step.STEP_2_RESTRICTED_MENU, 31)
        )
        assertEquals(2, OverlayPermissionGuide.displayStepNumber(Step.STEP_3_OVERLAY_TOGGLE, 31))
        assertEquals(Step.STEP_1_APP_INFO, OverlayPermissionGuide.previousStep(Step.STEP_3_OVERLAY_TOGGLE, 31))
        assertNull(OverlayPermissionGuide.previousStep(Step.INTRO, 33))
    }

    @Test
    fun preservesStepOnBackAndRestoresAfterKillOrRevocation() {
        val prefs = FakeSharedPreferences()

        // Fresh user starts Step 1 and leaves for App info -> stays on Step 1
        OverlayPermissionGuide.saveStep(prefs, Step.STEP_1_APP_INFO, commitImmediately = true)
        val afterStep1Return = OverlayPermissionGuide.reconcileWhenPermissionOff(prefs, 34)
        assertEquals(Step.STEP_1_APP_INFO, afterStep1Return.lastStep)
        assertFalse(afterStep1Return.showFallback)
        assertTrue(afterStep1Return.guideInProgress)

        // User reaches Step 2 -> taps "I don't see this option" -> goes to Step 3 with fallback
        OverlayPermissionGuide.saveStep(
            prefs,
            Step.STEP_3_OVERLAY_TOGGLE,
            showFallback = true,
            fallbackKind = FallbackKind.RESTRICTED_MISSING,
            commitImmediately = true
        )
        val afterKill = OverlayPermissionGuide.reconcileWhenPermissionOff(prefs, 34)
        assertEquals(Step.STEP_3_OVERLAY_TOGGLE, afterKill.lastStep)
        assertTrue(afterKill.showFallback)
        assertEquals(FallbackKind.RESTRICTED_MISSING, afterKill.fallbackKind)

        // User launches Overlay Settings, presses Back without turning it ON -> STILL_OFF banner
        OverlayPermissionGuide.markAwaitingOverlayReturn(prefs)
        val stillOff = OverlayPermissionGuide.reconcileWhenPermissionOff(prefs, 34)
        assertEquals(Step.STEP_3_OVERLAY_TOGGLE, stillOff.lastStep)
        assertTrue(stillOff.showFallback)
        assertEquals(FallbackKind.STILL_OFF, stillOff.fallbackKind)
        assertFalse(stillOff.awaitingOverlayReturn)

        // Permission granted -> marks setupDone = true, clears in-progress & fallback
        OverlayPermissionGuide.markPermissionGranted(prefs)
        val grantedSnap = OverlayPermissionGuide.readSnapshot(prefs, 34)
        assertTrue(grantedSnap.setupDone)
        assertFalse(grantedSnap.guideInProgress)
        assertFalse(grantedSnap.showFallback)
        assertTrue(grantedSnap.firstLaunchShown)

        // User later revokes permission in OS Settings -> live check wins, resets to INTRO
        val revoked = OverlayPermissionGuide.reconcileWhenPermissionOff(prefs, 34)
        assertFalse(revoked.setupDone)
        assertEquals(Step.INTRO, revoked.lastStep)
        assertFalse(revoked.showFallback)
        assertTrue(revoked.guideInProgress)
    }

    @Test
    fun intentFallbackChainHandlesActivityNotFoundExceptions() {
        val pkg = "com.tooler.tooler"
        val triedOverlay = mutableListOf<IntentSpec>()

        // 1. Overlay succeeds on first try
        val okOverlay = OverlayPermissionGuide.launchFirstWorking(
            OverlayPermissionGuide.overlayPermissionIntents(pkg)
        ) { spec -> triedOverlay.add(spec) }
        assertEquals(LaunchResult.OPENED_OVERLAY_SETTINGS, okOverlay)
        assertEquals(listOf(Settings.ACTION_MANAGE_OVERLAY_PERMISSION), triedOverlay.map { it.action })
        assertEquals("package:$pkg", triedOverlay.first().dataUri)

        // 2. Overlay missing -> falls back to App info
        val triedAppFallback = mutableListOf<IntentSpec>()
        val fallbackToApp = OverlayPermissionGuide.launchFirstWorking(
            OverlayPermissionGuide.overlayPermissionIntents(pkg)
        ) { spec ->
            triedAppFallback.add(spec)
            if (spec.action == Settings.ACTION_MANAGE_OVERLAY_PERMISSION) {
                throw ActivityNotFoundException("no overlay screen")
            }
        }
        assertEquals(LaunchResult.OPENED_APP_INFO_FALLBACK, fallbackToApp)
        assertEquals(
            listOf(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS
            ),
            triedAppFallback.map { it.action }
        )

        // 3. Overlay + App info missing -> falls back to Settings
        val triedSettingsFallback = mutableListOf<IntentSpec>()
        val fallbackToSettings = OverlayPermissionGuide.launchFirstWorking(
            OverlayPermissionGuide.overlayPermissionIntents(pkg)
        ) { spec ->
            triedSettingsFallback.add(spec)
            if (spec.action != Settings.ACTION_SETTINGS) {
                throw ActivityNotFoundException("missing")
            }
        }
        assertEquals(LaunchResult.OPENED_SETTINGS_FALLBACK, fallbackToSettings)
        assertEquals(
            listOf(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Settings.ACTION_SETTINGS
            ),
            triedSettingsFallback.map { it.action }
        )

        // 4. All intents fail -> returns FAILED without crashing
        val allFailed = OverlayPermissionGuide.launchFirstWorking(
            OverlayPermissionGuide.appInfoIntents(pkg)
        ) { _ ->
            throw ActivityNotFoundException("none available")
        }
        assertEquals(LaunchResult.FAILED, allFailed)
    }
}
