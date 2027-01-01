package com.tooler.tooler

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowInsets
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import com.tooler.tooler.OverlayPermissionGuide.FallbackKind
import com.tooler.tooler.OverlayPermissionGuide.LaunchResult
import com.tooler.tooler.OverlayPermissionGuide.Step

/**
 * Guided setup screen that walks a non-technical user through turning on
 * "Display over other apps" on sideloaded APK installs (including Android 13+
 * Restricted Settings unlock in App info).
 *
 * Strictly user-driven: Settings opens only from button taps, never automatically.
 * Permission status is always re-checked live in onResume() via Settings.canDrawOverlays(this).
 */
class OverlayPermissionGuideActivity : Activity() {

    private lateinit var rootLayout: LinearLayout
    private lateinit var topBar: LinearLayout
    private lateinit var backBtn: ImageButton
    private lateinit var closeBtn: ImageButton
    private lateinit var progressSection: LinearLayout
    private lateinit var progressLabel: TextView
    private lateinit var progressBar: ProgressBar
    private lateinit var scrollView: ScrollView

    private lateinit var heroBadge: FrameLayout
    private lateinit var heroIcon: ImageView
    private lateinit var titleText: TextView
    private lateinit var permissionChip: TextView
    private lateinit var bodyText: TextView
    private lateinit var imageContainer: LinearLayout
    private lateinit var stepImage: ImageView
    private lateinit var brandNoteInline: TextView
    private lateinit var fallbackCard: LinearLayout
    private lateinit var fallbackTitle: TextView
    private lateinit var fallbackBody: TextView
    private lateinit var oemTipText: TextView
    private lateinit var introNoteText: TextView

    private lateinit var primaryBtn: Button
    private lateinit var secondaryBtn: Button

    private var currentStep: Step = Step.INTRO
    private var isShowingSuccess: Boolean = false
    private var showFallback: Boolean = false
    private var fallbackKind: FallbackKind = FallbackKind.NONE

    private val prefs by lazy { OverlayPermissionGuide.prefs(this) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ToolerAppShield.applyToActivity(this)
        setContentView(R.layout.activity_overlay_permission_guide)
        bindViews()
        applyEdgeToEdgeInsets()
        bindChromeActions()
        refreshPermissionAndRender()
    }

    override fun onResume() {
        super.onResume()
        ToolerAppShield.applyToActivity(this)
        // Always re-check live OS state when returning from Settings or after idle time.
        refreshPermissionAndRender()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (isShowingSuccess) {
            closeGuide()
            return
        }
        val prev = OverlayPermissionGuide.previousStep(currentStep)
        if (prev != null) {
            moveToStep(prev, showFallback = false, fallbackKind = FallbackKind.NONE)
        } else {
            closeGuide()
        }
    }

    private fun bindViews() {
        rootLayout = findViewById(R.id.overlay_guide_root)
        topBar = findViewById(R.id.overlay_guide_top_bar)
        backBtn = findViewById(R.id.overlay_guide_back_btn)
        closeBtn = findViewById(R.id.overlay_guide_close_btn)
        progressSection = findViewById(R.id.overlay_guide_progress_section)
        progressLabel = findViewById(R.id.overlay_guide_progress_label)
        progressBar = findViewById(R.id.overlay_guide_progress_bar)
        scrollView = findViewById(R.id.overlay_guide_scroll)

        heroBadge = findViewById(R.id.overlay_guide_hero_badge)
        heroIcon = findViewById(R.id.overlay_guide_hero_icon)
        titleText = findViewById(R.id.overlay_guide_title)
        permissionChip = findViewById(R.id.overlay_guide_permission_chip)
        bodyText = findViewById(R.id.overlay_guide_body)
        imageContainer = findViewById(R.id.overlay_guide_image_container)
        stepImage = findViewById(R.id.overlay_guide_step_image)
        brandNoteInline = findViewById(R.id.overlay_guide_brand_note_inline)
        fallbackCard = findViewById(R.id.overlay_guide_fallback_card)
        fallbackTitle = findViewById(R.id.overlay_guide_fallback_title)
        fallbackBody = findViewById(R.id.overlay_guide_fallback_body)
        oemTipText = findViewById(R.id.overlay_guide_oem_tip)
        introNoteText = findViewById(R.id.overlay_guide_intro_note)

        primaryBtn = findViewById(R.id.overlay_guide_primary_btn)
        secondaryBtn = findViewById(R.id.overlay_guide_secondary_btn)
    }

    private fun applyEdgeToEdgeInsets() {
        val baseTopPad = topBar.paddingTop
        val baseLeftPad = rootLayout.paddingLeft
        val baseRightPad = rootLayout.paddingRight
        val baseScrollBottom = scrollView.paddingBottom

        rootLayout.setOnApplyWindowInsetsListener { _, insets ->
            val topInset: Int
            val bottomInset: Int
            val leftInset: Int
            val rightInset: Int
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val sys = insets.getInsets(
                    WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
                )
                topInset = sys.top
                bottomInset = sys.bottom
                leftInset = sys.left
                rightInset = sys.right
            } else {
                @Suppress("DEPRECATION")
                topInset = insets.systemWindowInsetTop
                @Suppress("DEPRECATION")
                bottomInset = insets.systemWindowInsetBottom
                @Suppress("DEPRECATION")
                leftInset = insets.systemWindowInsetLeft
                @Suppress("DEPRECATION")
                rightInset = insets.systemWindowInsetRight
            }

            topBar.setPadding(
                topBar.paddingLeft,
                baseTopPad + topInset,
                topBar.paddingRight,
                topBar.paddingBottom
            )
            rootLayout.setPadding(
                baseLeftPad + leftInset,
                0,
                baseRightPad + rightInset,
                0
            )
            scrollView.setPadding(
                scrollView.paddingLeft,
                scrollView.paddingTop,
                scrollView.paddingRight,
                baseScrollBottom + bottomInset
            )
            insets
        }
        rootLayout.requestApplyInsets()
    }

    private fun bindChromeActions() {
        backBtn.setOnClickListener {
            val prev = OverlayPermissionGuide.previousStep(currentStep)
            if (prev != null) {
                moveToStep(prev, showFallback = false, fallbackKind = FallbackKind.NONE)
            } else {
                closeGuide()
            }
        }
        closeBtn.setOnClickListener {
            closeGuide()
        }
    }

    private fun refreshPermissionAndRender() {
        if (OverlayPermissionGuide.canDrawOverlays(this)) {
            isShowingSuccess = true
            OverlayPermissionGuide.markPermissionGranted(prefs)
            renderSuccess()
            return
        }

        isShowingSuccess = false
        val state = OverlayPermissionGuide.reconcileWhenPermissionOff(prefs)
        currentStep = state.lastStep
        showFallback = state.showFallback
        fallbackKind = state.fallbackKind
        renderCurrentStep()
    }

    private fun moveToStep(
        step: Step,
        showFallback: Boolean? = null,
        fallbackKind: FallbackKind? = null
    ) {
        val normalized = OverlayPermissionGuide.normalizeStepForSdk(step)
        currentStep = normalized
        if (showFallback != null) {
            this.showFallback = showFallback
        }
        if (fallbackKind != null) {
            this.fallbackKind = fallbackKind
        }
        OverlayPermissionGuide.saveStep(
            prefs = prefs,
            step = normalized,
            showFallback = showFallback,
            fallbackKind = fallbackKind
        )
        renderCurrentStep()
        scrollView.smoothScrollTo(0, 0)
    }

    private fun renderCurrentStep() {
        when (currentStep) {
            Step.INTRO -> renderIntro()
            Step.STEP_1_APP_INFO -> renderStep1()
            Step.STEP_2_RESTRICTED_MENU -> renderStep2()
            Step.STEP_3_OVERLAY_TOGGLE -> renderStep3()
        }
    }

    private fun renderIntro() {
        val totalSteps = OverlayPermissionGuide.totalSteps()
        backBtn.visibility = View.INVISIBLE
        progressSection.visibility = View.GONE

        heroBadge.visibility = View.VISIBLE
        heroBadge.setBackgroundResource(R.drawable.bg_overlay_guide_badge)
        heroIcon.setImageResource(R.drawable.ic_overlay_guide_window)

        titleText.text = getString(R.string.overlay_guide_intro_title)
        permissionChip.visibility = View.VISIBLE
        bodyText.text = getString(
            R.string.overlay_guide_intro_body,
            getString(R.string.overlay_guide_permission_label),
            totalSteps
        )

        hideStepImage()
        brandNoteInline.visibility = View.GONE
        fallbackCard.visibility = View.GONE
        introNoteText.visibility = View.VISIBLE

        primaryBtn.text = getString(R.string.overlay_guide_intro_cta)
        primaryBtn.setOnClickListener {
            moveToStep(
                step = Step.STEP_1_APP_INFO,
                showFallback = false,
                fallbackKind = FallbackKind.NONE
            )
        }

        secondaryBtn.visibility = View.VISIBLE
        secondaryBtn.text = getString(R.string.overlay_guide_not_now)
        secondaryBtn.setOnClickListener {
            closeGuide()
        }
    }

    private fun renderStep1() {
        val is13Plus = OverlayPermissionGuide.isAndroid13Plus()
        configureProgressBar(Step.STEP_1_APP_INFO)
        backBtn.visibility = View.VISIBLE
        heroBadge.visibility = View.GONE
        permissionChip.visibility = View.GONE
        introNoteText.visibility = View.GONE

        titleText.text = getString(R.string.overlay_guide_step1_title)
        bodyText.text = getString(
            if (is13Plus) R.string.overlay_guide_step1_body_13plus
            else R.string.overlay_guide_step1_body_legacy
        )
        bindOptionalStepImage(OverlayPermissionGuide.IMAGE_STEP_1)
        renderFallbackCardIfNeeded()

        primaryBtn.text = getString(R.string.overlay_guide_step1_cta)
        primaryBtn.setOnClickListener {
            // Persist current step before opening Settings so Back or process kill stays on Step 1.
            OverlayPermissionGuide.saveStep(
                prefs = prefs,
                step = Step.STEP_1_APP_INFO,
                commitImmediately = true
            )
            when (OverlayPermissionGuide.openAppInfoSettings(this)) {
                LaunchResult.OPENED_APP_INFO -> Unit
                LaunchResult.OPENED_SETTINGS_FALLBACK -> {
                    showFallback = true
                    fallbackKind = FallbackKind.SETTINGS_FALLBACK
                    OverlayPermissionGuide.recordLaunchFallback(prefs, fallbackKind)
                    renderFallbackCardIfNeeded()
                }
                else -> {
                    showFallback = true
                    fallbackKind = FallbackKind.LAUNCH_FAILED
                    OverlayPermissionGuide.recordLaunchFallback(prefs, fallbackKind)
                    renderFallbackCardIfNeeded()
                }
            }
        }

        secondaryBtn.visibility = View.VISIBLE
        secondaryBtn.text = getString(
            if (is13Plus) R.string.overlay_guide_step1_next_13plus
            else R.string.overlay_guide_step1_next_legacy
        )
        secondaryBtn.setOnClickListener {
            moveToStep(
                step = OverlayPermissionGuide.nextStepAfterAppInfo(),
                showFallback = false,
                fallbackKind = FallbackKind.NONE
            )
        }
    }

    private fun renderStep2() {
        configureProgressBar(Step.STEP_2_RESTRICTED_MENU)
        backBtn.visibility = View.VISIBLE
        heroBadge.visibility = View.GONE
        permissionChip.visibility = View.GONE
        introNoteText.visibility = View.GONE

        titleText.text = getString(R.string.overlay_guide_step2_title)
        bodyText.text = getString(R.string.overlay_guide_step2_body)
        bindOptionalStepImage(OverlayPermissionGuide.IMAGE_STEP_2)
        renderFallbackCardIfNeeded()

        primaryBtn.text = getString(R.string.overlay_guide_step2_done_cta)
        primaryBtn.setOnClickListener {
            moveToStep(
                step = Step.STEP_3_OVERLAY_TOGGLE,
                showFallback = false,
                fallbackKind = FallbackKind.NONE
            )
        }

        secondaryBtn.visibility = View.VISIBLE
        secondaryBtn.text = getString(R.string.overlay_guide_step2_missing_cta)
        secondaryBtn.setOnClickListener {
            moveToStep(
                step = Step.STEP_3_OVERLAY_TOGGLE,
                showFallback = true,
                fallbackKind = FallbackKind.RESTRICTED_MISSING
            )
        }
    }

    private fun renderStep3() {
        configureProgressBar(Step.STEP_3_OVERLAY_TOGGLE)
        backBtn.visibility = View.VISIBLE
        heroBadge.visibility = View.GONE
        permissionChip.visibility = View.GONE
        introNoteText.visibility = View.GONE

        titleText.text = getString(R.string.overlay_guide_step3_title)
        bodyText.text = getString(R.string.overlay_guide_step3_body)
        bindOptionalStepImage(OverlayPermissionGuide.IMAGE_STEP_3)
        renderFallbackCardIfNeeded()

        primaryBtn.text = getString(R.string.overlay_guide_step3_cta)
        primaryBtn.setOnClickListener {
            // Persist Step 3 + awaiting flag synchronously before leaving for Settings.
            OverlayPermissionGuide.markAwaitingOverlayReturn(prefs)
            when (OverlayPermissionGuide.openOverlayPermissionSettings(this)) {
                LaunchResult.OPENED_OVERLAY_SETTINGS -> Unit
                LaunchResult.OPENED_APP_INFO_FALLBACK -> {
                    showFallback = true
                    fallbackKind = FallbackKind.APP_INFO_FALLBACK
                    OverlayPermissionGuide.recordLaunchFallback(prefs, fallbackKind)
                    renderFallbackCardIfNeeded()
                }
                LaunchResult.OPENED_SETTINGS_FALLBACK -> {
                    showFallback = true
                    fallbackKind = FallbackKind.SETTINGS_FALLBACK
                    OverlayPermissionGuide.recordLaunchFallback(prefs, fallbackKind)
                    renderFallbackCardIfNeeded()
                }
                else -> {
                    OverlayPermissionGuide.clearAwaitingOverlayReturn(prefs)
                    showFallback = true
                    fallbackKind = FallbackKind.LAUNCH_FAILED
                    OverlayPermissionGuide.recordLaunchFallback(prefs, fallbackKind)
                    renderFallbackCardIfNeeded()
                }
            }
        }

        secondaryBtn.visibility = View.GONE
        secondaryBtn.setOnClickListener(null)
    }

    private fun renderSuccess() {
        backBtn.visibility = View.INVISIBLE
        progressSection.visibility = View.GONE

        heroBadge.visibility = View.VISIBLE
        heroBadge.setBackgroundResource(R.drawable.bg_overlay_guide_success_badge)
        heroIcon.setImageResource(R.drawable.ic_overlay_guide_check)

        titleText.text = getString(R.string.overlay_guide_success_title)
        permissionChip.visibility = View.GONE
        bodyText.text = getString(R.string.overlay_guide_success_body)

        hideStepImage()
        brandNoteInline.visibility = View.GONE
        fallbackCard.visibility = View.GONE
        introNoteText.visibility = View.GONE

        primaryBtn.text = getString(R.string.overlay_guide_success_cta)
        primaryBtn.setOnClickListener {
            onStartFloatingWindowClicked()
        }

        secondaryBtn.visibility = View.GONE
        secondaryBtn.setOnClickListener(null)
    }

    /**
     * TODO hook for launching the separate floating window service once built.
     * For now, confirms permission is ready and returns cleanly to Tooler.
     */
    private fun onStartFloatingWindowClicked() {
        // TODO: Start the dedicated floating window service here once it is integrated.
        Toast.makeText(
            this,
            R.string.overlay_guide_success_todo_toast,
            Toast.LENGTH_SHORT
        ).show()
        setResult(RESULT_OK)
        finish()
    }

    private fun configureProgressBar(step: Step) {
        val total = OverlayPermissionGuide.totalSteps()
        val current = OverlayPermissionGuide.displayStepNumber(step)
        progressSection.visibility = View.VISIBLE
        progressBar.max = total
        progressBar.progress = current
        progressLabel.text = getString(R.string.overlay_guide_step_progress, current, total)
    }

    private fun bindOptionalStepImage(imageName: String) {
        val resId = resources.getIdentifier(imageName, "drawable", packageName)
        if (resId == 0) {
            hideStepImage()
            brandNoteInline.visibility = View.VISIBLE
            return
        }
        try {
            stepImage.setImageResource(resId)
            imageContainer.visibility = View.VISIBLE
            brandNoteInline.visibility = View.GONE
        } catch (_: Throwable) {
            hideStepImage()
            brandNoteInline.visibility = View.VISIBLE
        }
    }

    private fun hideStepImage() {
        stepImage.setImageDrawable(null)
        imageContainer.visibility = View.GONE
    }

    private fun renderFallbackCardIfNeeded() {
        if (!showFallback || fallbackKind == FallbackKind.NONE) {
            fallbackCard.visibility = View.GONE
            return
        }

        fallbackCard.visibility = View.VISIBLE
        oemTipText.visibility = View.VISIBLE

        when (fallbackKind) {
            FallbackKind.STILL_OFF -> {
                fallbackTitle.text = getString(R.string.overlay_guide_still_off_title)
                fallbackBody.text = getString(R.string.overlay_guide_fallback_steps)
            }
            FallbackKind.RESTRICTED_MISSING -> {
                fallbackTitle.text = getString(R.string.overlay_guide_step2_missing_cta)
                fallbackBody.text = buildString {
                    append(getString(R.string.overlay_guide_fallback_restricted_missing))
                    append("\n\n")
                    append(getString(R.string.overlay_guide_fallback_steps))
                }
            }
            FallbackKind.APP_INFO_FALLBACK -> {
                fallbackTitle.text = getString(R.string.overlay_guide_still_off_title)
                fallbackBody.text = buildString {
                    append(getString(R.string.overlay_guide_fallback_app_info))
                    append("\n\n")
                    append(getString(R.string.overlay_guide_fallback_steps))
                }
            }
            FallbackKind.SETTINGS_FALLBACK -> {
                fallbackTitle.text = getString(R.string.overlay_guide_still_off_title)
                fallbackBody.text = buildString {
                    append(getString(R.string.overlay_guide_fallback_settings))
                    append("\n\n")
                    append(getString(R.string.overlay_guide_fallback_steps))
                }
            }
            FallbackKind.LAUNCH_FAILED -> {
                fallbackTitle.text = getString(R.string.overlay_guide_still_off_title)
                fallbackBody.text = buildString {
                    append(getString(R.string.overlay_guide_fallback_failed))
                    append("\n\n")
                    append(getString(R.string.overlay_guide_fallback_steps))
                }
            }
            FallbackKind.NONE -> {
                fallbackCard.visibility = View.GONE
            }
        }
    }

    private fun closeGuide() {
        OverlayPermissionGuide.markGuideDismissed(prefs)
        setResult(RESULT_CANCELED)
        finish()
    }

    companion object {
        fun createIntent(context: android.content.Context): Intent {
            return Intent(context, OverlayPermissionGuideActivity::class.java)
        }
    }
}
