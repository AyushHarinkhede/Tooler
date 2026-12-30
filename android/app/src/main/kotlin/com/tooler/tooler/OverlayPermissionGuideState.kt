package com.tooler.tooler

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.provider.Settings

/**
 * Pure state definitions, SharedPreferences persistence, and safe Settings Intent
 * fallback logic for the guided "Display over other apps" permission setup flow.
 *
 * Strictly uses public Android APIs:
 * - Settings.canDrawOverlays(context) as the single source of truth for permission state.
 * - Standard ACTION_APPLICATION_DETAILS_SETTINGS, ACTION_MANAGE_OVERLAY_PERMISSION, and
 *   ACTION_SETTINGS intents wrapped in try/catch.
 *
 * No AccessibilityService automation, no root, no reflection, no hidden APIs.
 */
object OverlayPermissionGuide {
    const val PREFS_NAME = "tooler_overlay_guide_prefs"
    const val KEY_SETUP_DONE = "setup_done"
    const val KEY_LAST_STEP = "last_step"
    const val KEY_SHOW_FALLBACK = "show_fallback"
    const val KEY_FALLBACK_KIND = "fallback_kind"
    const val KEY_AWAITING_OVERLAY_RETURN = "awaiting_overlay_return"
    const val KEY_FIRST_LAUNCH_SHOWN = "first_launch_shown"
    const val KEY_GUIDE_IN_PROGRESS = "guide_in_progress"

    const val IMAGE_STEP_1 = "guide_1_app_info"
    const val IMAGE_STEP_2 = "guide_2_restricted_menu"
    const val IMAGE_STEP_3 = "guide_3_overlay_toggle"

    enum class Step(val code: Int) {
        INTRO(0),
        STEP_1_APP_INFO(1),
        STEP_2_RESTRICTED_MENU(2),
        STEP_3_OVERLAY_TOGGLE(3);

        companion object {
            fun fromCode(code: Int): Step = values().firstOrNull { it.code == code } ?: INTRO
        }
    }

    enum class FallbackKind(val code: String) {
        NONE(""),
        RESTRICTED_MISSING("restricted_missing"),
        STILL_OFF("still_off"),
        APP_INFO_FALLBACK("app_info_fallback"),
        SETTINGS_FALLBACK("settings_fallback"),
        LAUNCH_FAILED("launch_failed");

        companion object {
            fun fromCode(code: String?): FallbackKind =
                values().firstOrNull { it.code == code } ?: NONE
        }
    }

    enum class LaunchResult {
        OPENED_APP_INFO,
        OPENED_OVERLAY_SETTINGS,
        OPENED_APP_INFO_FALLBACK,
        OPENED_SETTINGS_FALLBACK,
        FAILED
    }

    data class IntentSpec(
        val action: String,
        val dataUri: String? = null
    )

    data class GuideSnapshot(
        val setupDone: Boolean,
        val lastStep: Step,
        val showFallback: Boolean,
        val fallbackKind: FallbackKind,
        val awaitingOverlayReturn: Boolean,
        val firstLaunchShown: Boolean,
        val guideInProgress: Boolean
    )

    /**
     * Source of truth for "Display over other apps" permission.
     * Always queries the OS directly and never trusts a saved flag alone.
     */
    fun canDrawOverlays(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(context.applicationContext)
        } else {
            true
        }
    }

    /**
     * Step 2 ("Allow restricted settings" via the three-dot menu) is shown on Android 13+ only.
     */
    fun isAndroid13Plus(sdkInt: Int = Build.VERSION.SDK_INT): Boolean {
        return sdkInt >= Build.VERSION_CODES.TIRAMISU
    }

    fun totalSteps(sdkInt: Int = Build.VERSION.SDK_INT): Int {
        return if (isAndroid13Plus(sdkInt)) 3 else 2
    }

    fun normalizeStepForSdk(step: Step, sdkInt: Int = Build.VERSION.SDK_INT): Step {
        return if (!isAndroid13Plus(sdkInt) && step == Step.STEP_2_RESTRICTED_MENU) {
            Step.STEP_3_OVERLAY_TOGGLE
        } else {
            step
        }
    }

    fun displayStepNumber(step: Step, sdkInt: Int = Build.VERSION.SDK_INT): Int {
        val normalized = normalizeStepForSdk(step, sdkInt)
        return when (normalized) {
            Step.INTRO -> 0
            Step.STEP_1_APP_INFO -> 1
            Step.STEP_2_RESTRICTED_MENU -> 2
            Step.STEP_3_OVERLAY_TOGGLE -> if (isAndroid13Plus(sdkInt)) 3 else 2
        }
    }

    fun nextStepAfterAppInfo(sdkInt: Int = Build.VERSION.SDK_INT): Step {
        return if (isAndroid13Plus(sdkInt)) {
            Step.STEP_2_RESTRICTED_MENU
        } else {
            Step.STEP_3_OVERLAY_TOGGLE
        }
    }

    fun previousStep(step: Step, sdkInt: Int = Build.VERSION.SDK_INT): Step? {
        return when (normalizeStepForSdk(step, sdkInt)) {
            Step.INTRO -> null
            Step.STEP_1_APP_INFO -> Step.INTRO
            Step.STEP_2_RESTRICTED_MENU -> Step.STEP_1_APP_INFO
            Step.STEP_3_OVERLAY_TOGGLE -> if (isAndroid13Plus(sdkInt)) {
                Step.STEP_2_RESTRICTED_MENU
            } else {
                Step.STEP_1_APP_INFO
            }
        }
    }

    /**
     * Decides whether Tooler should open the guided setup automatically on app launch.
     * - Skips when permission is already ON.
     * - Opens on first launch when permission is OFF.
     * - Also resumes if the user was mid-guide and the process was killed by Android.
     */
    fun shouldAutoShowOnLaunch(
        hasPermission: Boolean,
        firstLaunchShown: Boolean,
        guideInProgress: Boolean
    ): Boolean {
        if (hasPermission) return false
        return !firstLaunchShown || guideInProgress
    }

    fun shouldAutoShowOnLaunch(context: Context): Boolean {
        val hasPerm = canDrawOverlays(context)
        val prefs = prefs(context)
        if (hasPerm) {
            markPermissionGranted(prefs)
            return false
        }
        return shouldAutoShowOnLaunch(
            hasPermission = false,
            firstLaunchShown = prefs.getBoolean(KEY_FIRST_LAUNCH_SHOWN, false),
            guideInProgress = prefs.getBoolean(KEY_GUIDE_IN_PROGRESS, false)
        )
    }

    fun prefs(context: Context): SharedPreferences {
        return context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    }

    fun readSnapshot(prefs: SharedPreferences, sdkInt: Int = Build.VERSION.SDK_INT): GuideSnapshot {
        val rawStep = Step.fromCode(prefs.getInt(KEY_LAST_STEP, Step.INTRO.code))
        return GuideSnapshot(
            setupDone = prefs.getBoolean(KEY_SETUP_DONE, false),
            lastStep = normalizeStepForSdk(rawStep, sdkInt),
            showFallback = prefs.getBoolean(KEY_SHOW_FALLBACK, false),
            fallbackKind = FallbackKind.fromCode(prefs.getString(KEY_FALLBACK_KIND, "")),
            awaitingOverlayReturn = prefs.getBoolean(KEY_AWAITING_OVERLAY_RETURN, false),
            firstLaunchShown = prefs.getBoolean(KEY_FIRST_LAUNCH_SHOWN, false),
            guideInProgress = prefs.getBoolean(KEY_GUIDE_IN_PROGRESS, false)
        )
    }

    fun markPermissionGranted(prefs: SharedPreferences) {
        prefs.edit()
            .putBoolean(KEY_SETUP_DONE, true)
            .putBoolean(KEY_GUIDE_IN_PROGRESS, false)
            .putBoolean(KEY_AWAITING_OVERLAY_RETURN, false)
            .putBoolean(KEY_SHOW_FALLBACK, false)
            .putString(KEY_FALLBACK_KIND, FallbackKind.NONE.code)
            .putBoolean(KEY_FIRST_LAUNCH_SHOWN, true)
            .apply()
    }

    /**
     * Reconciles saved prefs when permission is currently OFF.
     * - If setupDone was previously true (user revoked permission later), resets to INTRO.
     * - If returning from Step 3 Settings while permission is still OFF, keeps STEP_3 and
     *   activates the "still off" fallback guidance.
     */
    fun reconcileWhenPermissionOff(
        prefs: SharedPreferences,
        sdkInt: Int = Build.VERSION.SDK_INT
    ): GuideSnapshot {
        val current = readSnapshot(prefs, sdkInt)
        val editor = prefs.edit()
        var nextStep = current.lastStep
        var showFallback = current.showFallback
        var fallbackKind = current.fallbackKind
        var awaiting = current.awaitingOverlayReturn

        if (current.setupDone) {
            // Permission was revoked after an earlier completed setup.
            nextStep = Step.INTRO
            showFallback = false
            fallbackKind = FallbackKind.NONE
            awaiting = false
            editor.putBoolean(KEY_SETUP_DONE, false)
                .putInt(KEY_LAST_STEP, nextStep.code)
                .putBoolean(KEY_SHOW_FALLBACK, false)
                .putString(KEY_FALLBACK_KIND, FallbackKind.NONE.code)
                .putBoolean(KEY_AWAITING_OVERLAY_RETURN, false)
        } else if (current.awaitingOverlayReturn) {
            // User returned from overlay Settings and permission is still OFF.
            nextStep = Step.STEP_3_OVERLAY_TOGGLE
            showFallback = true
            fallbackKind = FallbackKind.STILL_OFF
            awaiting = false
            editor.putInt(KEY_LAST_STEP, nextStep.code)
                .putBoolean(KEY_SHOW_FALLBACK, true)
                .putString(KEY_FALLBACK_KIND, FallbackKind.STILL_OFF.code)
                .putBoolean(KEY_AWAITING_OVERLAY_RETURN, false)
        }

        editor.putBoolean(KEY_GUIDE_IN_PROGRESS, true).commit()

        return GuideSnapshot(
            setupDone = false,
            lastStep = nextStep,
            showFallback = showFallback,
            fallbackKind = fallbackKind,
            awaitingOverlayReturn = awaiting,
            firstLaunchShown = current.firstLaunchShown,
            guideInProgress = true
        )
    }

    fun saveStep(
        prefs: SharedPreferences,
        step: Step,
        showFallback: Boolean? = null,
        fallbackKind: FallbackKind? = null,
        commitImmediately: Boolean = false
    ) {
        val editor = prefs.edit()
            .putBoolean(KEY_SETUP_DONE, false)
            .putInt(KEY_LAST_STEP, step.code)
            .putBoolean(KEY_GUIDE_IN_PROGRESS, true)
        if (showFallback != null) {
            editor.putBoolean(KEY_SHOW_FALLBACK, showFallback)
        }
        if (fallbackKind != null) {
            editor.putString(KEY_FALLBACK_KIND, fallbackKind.code)
        }
        if (commitImmediately) {
            editor.commit()
        } else {
            editor.apply()
        }
    }

    fun markGuideDismissed(prefs: SharedPreferences) {
        prefs.edit()
            .putBoolean(KEY_FIRST_LAUNCH_SHOWN, true)
            .putBoolean(KEY_GUIDE_IN_PROGRESS, false)
            .putBoolean(KEY_AWAITING_OVERLAY_RETURN, false)
            .commit()
    }

    fun markAwaitingOverlayReturn(prefs: SharedPreferences) {
        prefs.edit()
            .putBoolean(KEY_SETUP_DONE, false)
            .putInt(KEY_LAST_STEP, Step.STEP_3_OVERLAY_TOGGLE.code)
            .putBoolean(KEY_GUIDE_IN_PROGRESS, true)
            .putBoolean(KEY_AWAITING_OVERLAY_RETURN, true)
            .commit()
    }

    fun clearAwaitingOverlayReturn(prefs: SharedPreferences) {
        prefs.edit()
            .putBoolean(KEY_AWAITING_OVERLAY_RETURN, false)
            .commit()
    }

    fun recordLaunchFallback(prefs: SharedPreferences, fallbackKind: FallbackKind) {
        prefs.edit()
            .putBoolean(KEY_SHOW_FALLBACK, true)
            .putString(KEY_FALLBACK_KIND, fallbackKind.code)
            .commit()
    }

    fun appInfoIntents(packageName: String): List<Pair<IntentSpec, LaunchResult>> {
        val pkgUri = "package:$packageName"
        return listOf(
            IntentSpec(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri) to LaunchResult.OPENED_APP_INFO,
            IntentSpec(Settings.ACTION_SETTINGS) to LaunchResult.OPENED_SETTINGS_FALLBACK
        )
    }

    fun overlayPermissionIntents(packageName: String): List<Pair<IntentSpec, LaunchResult>> {
        val pkgUri = "package:$packageName"
        return listOf(
            IntentSpec(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, pkgUri) to LaunchResult.OPENED_OVERLAY_SETTINGS,
            IntentSpec(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri) to LaunchResult.OPENED_APP_INFO_FALLBACK,
            IntentSpec(Settings.ACTION_SETTINGS) to LaunchResult.OPENED_SETTINGS_FALLBACK
        )
    }

    /**
     * Pure fallback runner that tries each intent in order and falls back on
     * ActivityNotFoundException (or SecurityException). Unit-testable without Robolectric.
     */
    fun launchFirstWorking(
        candidates: List<Pair<IntentSpec, LaunchResult>>,
        launcher: (IntentSpec) -> Unit
    ): LaunchResult {
        for ((spec, successResult) in candidates) {
            try {
                launcher(spec)
                return successResult
            } catch (_: ActivityNotFoundException) {
                // Try the next safer fallback destination.
            } catch (_: SecurityException) {
                // Some OEM ROMs throw SecurityException for restricted settings screens.
            }
        }
        return LaunchResult.FAILED
    }

    fun openAppInfoSettings(context: Context): LaunchResult {
        return launchFirstWorking(appInfoIntents(context.packageName)) { spec ->
            context.startActivity(spec.toAndroidIntent())
        }
    }

    fun openOverlayPermissionSettings(context: Context): LaunchResult {
        return launchFirstWorking(overlayPermissionIntents(context.packageName)) { spec ->
            context.startActivity(spec.toAndroidIntent())
        }
    }

    private fun IntentSpec.toAndroidIntent(): Intent {
        return if (dataUri != null) {
            Intent(action, Uri.parse(dataUri))
        } else {
            Intent(action)
        }
    }
}
