package com.tooler.tooler

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.NotificationCompat
import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * True interactive floating PiP Basic Calculator overlay window drawn over other apps
 * using WindowManager (TYPE_APPLICATION_OVERLAY).
 *
 * Strictly minimal UI:
 *  - NO title bar, NO back button, NO history button, NO Basic/Sci/Prog toggle
 *  - Top hover-sheet-style drag handle pill:
 *      * Hold & drag to move anywhere on screen
 *      * Single tap to expand back into Tooler's Calculator hover sheet
 *      * Shows bottom-center X dismiss target while dragging; release on X to close
 *  - Compact display bar (previous equation, main expression/answer, live preview)
 *  - Basic 5x4 calculator keypad synced to Tooler's active theme
 *  - Bottom-left & bottom-right corner resize grips (hold & drag to shrink/enlarge)
 *  - Two-finger pinch-out gesture expands back into Tooler's Calculator hover sheet
 */
class ToolerFloatingCalcService : Service() {

    companion object {
        const val CHANNEL_ID = "tooler_floating_calc_channel"
        const val NOTIF_ID = 7742
        const val PREFS_NAME = "tooler_pip_calc_prefs"

        const val ACTION_START = "com.tooler.tooler.ACTION_PIP_CALC_START"
        const val ACTION_STOP = "com.tooler.tooler.ACTION_PIP_CALC_STOP"
        const val ACTION_EXPAND = "com.tooler.tooler.ACTION_PIP_CALC_EXPAND"

        const val EXTRA_EXPRESSION = "expression"
        const val EXTRA_LAST_EQUATION = "lastEquation"
        const val EXTRA_PREVIEW_RESULT = "previewResult"
        const val EXTRA_IS_SHOWING_ANSWER = "isShowingAnswer"
        const val EXTRA_IS_DARK = "isDark"
        const val EXTRA_BG = "bgColor"
        const val EXTRA_CARD_BG = "cardBgColor"
        const val EXTRA_PRIMARY = "primaryColor"
        const val EXTRA_TEXT = "textColor"
        const val EXTRA_TEXT_SECONDARY = "textSecondaryColor"
        const val EXTRA_BORDER = "borderColor"
        const val EXTRA_HAPTICS_ENABLED = "hapticsEnabled"

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        private var activeInstance: java.lang.ref.WeakReference<ToolerFloatingCalcService>? = null

        fun refreshShieldFlags(context: Context) {
            val svc = activeInstance?.get() ?: return
            svc.mainHandler.post { svc.applyShieldFlag(ToolerAppShield.isEffectiveSecure(context)) }
        }

        fun consumePendingState(context: Context): Map<String, Any?>? {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!prefs.getBoolean("dirty", false)) return null
            val result = hashMapOf<String, Any?>(
                "expression" to (prefs.getString("expression", "0") ?: "0"),
                "lastEquation" to (prefs.getString("lastEquation", "") ?: ""),
                "previewResult" to (prefs.getString("previewResult", "") ?: ""),
                "isShowingAnswer" to prefs.getBoolean("isShowingAnswer", false),
                "updatedAtMs" to prefs.getLong("updatedAtMs", 0L)
            )
            prefs.edit().putBoolean("dirty", false).apply()
            return result
        }

        /**
         * Pure-Kotlin evaluator matching Google/Samsung/iOS percentage semantics:
         *  - `1900-50%` => `950` (`1900 - 1900 * 0.5`)
         *  - `1900+50%` => `2850` (`1900 + 1900 * 0.5`)
         *  - `2000-10%-10%` => `1620` (sequential chained discount)
         *  - `50%` => `0.5`, `200×50%` => `100`, `200÷50%` => `400`
         *  - `100+2×50%` => `101`, `100+10%×2` => `100.2`
         */
        internal fun evaluateBasicExpression(raw: String): String? {
            val expr = raw
                .replace(" ", "")
                .replace(",", "")
                .replace('×', '*')
                .replace('÷', '/')
                .replace('−', '-')
            if (expr.isEmpty()) return null
            val last = expr.last()
            if (last == '+' || last == '-' || last == '*' || last == '/') return null

            return try {
                val parser = BasicExpressionParser(expr)
                val value = parser.parse()
                if (value == null || value.isNaN()) {
                    "Error"
                } else if (value.isInfinite()) {
                    "Cannot divide by 0"
                } else {
                    formatBasicNumber(value)
                }
            } catch (_: ArithmeticException) {
                "Cannot divide by 0"
            } catch (_: Exception) {
                null
            }
        }

        internal fun formatBasicNumber(value: Double): String {
            if (value == 0.0 || abs(value) < 1e-12) return "0"
            val absVal = abs(value)
            if (absVal >= 1e14 || absVal < 1e-9) {
                return String.format(java.util.Locale.US, "%.6e", value)
                    .replace(Regex("""(\.\d*?[1-9])0+e"""), "$1e")
                    .replace(Regex("""\.0+e"""), "e")
            }
            val bd = BigDecimal.valueOf(value)
                .setScale(10, RoundingMode.HALF_UP)
                .stripTrailingZeros()
            val plain = bd.toPlainString()
            return if (plain == "-0") "0" else plain
        }
    }

    private lateinit var windowManager: WindowManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private var rootFrame: PinchRootFrameLayout? = null
    private var cardContainer: FrameLayout? = null
    private var cardBgDrawable: GradientDrawable? = null
    private var layoutParams: WindowManager.LayoutParams? = null

    private var handlePillView: View? = null
    private var handlePillDrawable: GradientDrawable? = null
    private var prevEqView: TextView? = null
    private var displayScroll: HorizontalScrollView? = null
    private var displayView: TextView? = null
    private var previewView: TextView? = null
    private var leftResizeGrip: CornerResizeGripView? = null
    private var rightResizeGrip: CornerResizeGripView? = null
    private val keyViews = mutableListOf<KeyViewHolder>()

    private var dismissTargetView: DismissTargetView? = null
    private var dismissParams: WindowManager.LayoutParams? = null
    private var isOverDismissTarget = false
    private var isDraggingWindow = false
    private var isClosing = false

    // Active Calculator State
    private var expression: String = "0"
    private var lastEquation: String = ""
    private var previewResult: String = ""
    private var isShowingAnswer: Boolean = false

    // Theme Palette (synced from Flutter StationeryTheme)
    private var isDark: Boolean = true
    private var bgColor: Int = Color.parseColor("#111113")
    private var cardBgColor: Int = Color.parseColor("#1A1A1F")
    private var primaryColor: Int = Color.parseColor("#FF6B8A")
    private var textColor: Int = Color.parseColor("#F5F5F7")
    private var textSecondaryColor: Int = Color.parseColor("#A1A1AA")
    private var borderColor: Int = Color.parseColor("#2A2A32")
    private var hapticsEnabled: Boolean = true

    // Geometry
    private var winWidthPx: Int = 0
    private var winHeightPx: Int = 0
    private var minWidthPx: Int = 0
    private var minHeightPx: Int = 0
    private var maxWidthPx: Int = 0
    private var maxHeightPx: Int = 0
    private var screenWidthPx: Int = 0
    private var screenHeightPx: Int = 0
    private var touchSlopPx: Int = 12

    // Pinch-out expansion state
    private var cumulativePinchScale = 1.0f
    private var isPinching = false

    private data class KeyViewHolder(
        val key: String,
        val view: TextView,
        val drawable: GradientDrawable,
        val isOp: Boolean,
        val isEquals: Boolean,
        val isClear: Boolean,
        val isSpecial: Boolean
    )

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        touchSlopPx = ViewConfiguration.get(this).scaledTouchSlop
        ensureNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                closeOverlayAndStop()
                return START_NOT_STICKY
            }
            ACTION_EXPAND -> {
                expandBackToHoverPage()
                return START_NOT_STICKY
            }
        }

        if (!ToolerAlertEngine.canDrawOverlaysCompat(this)) {
            stopSelf()
            return START_NOT_STICKY
        }

        startForegroundSafely()
        readExtrasAndTheme(intent)
        computeScreenBounds()

        if (rootFrame == null) {
            buildAndAttachOverlay()
            isRunning = true
            activeInstance = java.lang.ref.WeakReference(this)
        } else {
            applyShieldFlag(ToolerAppShield.isEffectiveSecure(this))
            applyThemeToExistingViews()
            updateDisplayViews()
            clampAndUpdateWindowLayout()
        }

        return START_NOT_STICKY
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (rootFrame == null) return
        computeScreenBounds()
        winWidthPx = winWidthPx.coerceIn(minWidthPx, maxWidthPx)
        winHeightPx = winHeightPx.coerceIn(minHeightPx, maxHeightPx)
        clampAndUpdateWindowLayout()
        updateResponsiveSizes()
        if (dismissTargetView != null) {
            hideDismissTarget(immediate = true)
        }
    }

    override fun onDestroy() {
        isRunning = false
        activeInstance = null
        removeOverlayViewsImmediate()
        super.onDestroy()
    }

    private fun applyShieldFlag(secure: Boolean) {
        val lp = layoutParams ?: return
        val newFlags = if (secure) {
            lp.flags or WindowManager.LayoutParams.FLAG_SECURE
        } else {
            lp.flags and WindowManager.LayoutParams.FLAG_SECURE.inv()
        }
        if (newFlags != lp.flags) {
            lp.flags = newFlags
            safeUpdateLayout()
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Floating Calculator",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Keeps the floating calculator window active over other apps"
                    setShowBadge(false)
                    enableVibration(false)
                    setSound(null, null)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun startForegroundSafely() {
        val openIntent = Intent(this, ToolerFloatingCalcService::class.java).apply {
            action = ACTION_EXPAND
        }
        val openPending = PendingIntent.getService(
            this,
            7743,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val closeIntent = Intent(this, ToolerFloatingCalcService::class.java).apply {
            action = ACTION_STOP
        }
        val closePending = PendingIntent.getService(
            this,
            7744,
            closeIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notif: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Floating Calculator active")
            .setContentText("Tap to reopen in Tooler")
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(openPending)
            .addAction(0, "Close", closePending)
            .build()

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NOTIF_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(NOTIF_ID, notif)
            }
        } catch (_: Exception) {
            try {
                startForeground(NOTIF_ID, notif)
            } catch (_: Exception) {}
        }
    }

    private fun readExtrasAndTheme(intent: Intent?) {
        if (intent == null) return
        expression = intent.getStringExtra(EXTRA_EXPRESSION)?.takeIf { it.isNotEmpty() } ?: "0"
        lastEquation = intent.getStringExtra(EXTRA_LAST_EQUATION) ?: ""
        previewResult = intent.getStringExtra(EXTRA_PREVIEW_RESULT) ?: ""
        isShowingAnswer = intent.getBooleanExtra(EXTRA_IS_SHOWING_ANSWER, false)
        isDark = intent.getBooleanExtra(EXTRA_IS_DARK, true)
        bgColor = intent.getIntExtra(EXTRA_BG, bgColor)
        cardBgColor = intent.getIntExtra(EXTRA_CARD_BG, cardBgColor)
        primaryColor = intent.getIntExtra(EXTRA_PRIMARY, primaryColor)
        textColor = intent.getIntExtra(EXTRA_TEXT, textColor)
        textSecondaryColor = intent.getIntExtra(EXTRA_TEXT_SECONDARY, textSecondaryColor)
        borderColor = intent.getIntExtra(EXTRA_BORDER, borderColor)
        hapticsEnabled = intent.getBooleanExtra(EXTRA_HAPTICS_ENABLED, true)

        if (!isShowingAnswer) {
            computePreview()
        }
    }

    private fun computeScreenBounds() {
        val dm = resources.displayMetrics
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val bounds = windowManager.currentWindowMetrics.bounds
                screenWidthPx = bounds.width()
                screenHeightPx = bounds.height()
            } catch (_: Exception) {
                screenWidthPx = dm.widthPixels
                screenHeightPx = dm.heightPixels
            }
        } else {
            screenWidthPx = dm.widthPixels
            screenHeightPx = dm.heightPixels
        }

        minWidthPx = dp(200f)
        minHeightPx = dp(286f)
        maxWidthPx = max(minWidthPx, (screenWidthPx * 0.92f).roundToInt())
        maxHeightPx = max(minHeightPx, (screenHeightPx * 0.74f).roundToInt())

        if (winWidthPx == 0 || winHeightPx == 0) {
            val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val savedW = prefs.getInt("winW", 0)
            val savedH = prefs.getInt("winH", 0)
            winWidthPx = if (savedW > 0) savedW.coerceIn(minWidthPx, maxWidthPx)
            else dp(256f).coerceIn(minWidthPx, maxWidthPx)
            winHeightPx = if (savedH > 0) savedH.coerceIn(minHeightPx, maxHeightPx)
            else dp(364f).coerceIn(minHeightPx, maxHeightPx)
        }
    }

    private fun overlayWindowType(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
    }

    private fun statusBarInsetPx(): Int {
        val resId = resources.getIdentifier("status_bar_height", "dimen", "android")
        return if (resId > 0) resources.getDimensionPixelSize(resId) else dp(28f)
    }

    private fun navBarInsetPx(): Int {
        val resId = resources.getIdentifier("navigation_bar_height", "dimen", "android")
        return if (resId > 0) resources.getDimensionPixelSize(resId) else dp(24f)
    }

    private fun buildAndAttachOverlay() {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val defaultX = (screenWidthPx - winWidthPx) / 2
        val defaultY = max(statusBarInsetPx() + dp(32f), (screenHeightPx - winHeightPx) / 3)
        val initX = if (prefs.contains("winX")) prefs.getInt("winX", defaultX) else defaultX
        val initY = if (prefs.contains("winY")) prefs.getInt("winY", defaultY) else defaultY

        val baseFlags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
        val windowFlags = if (ToolerAppShield.isEffectiveSecure(this)) {
            baseFlags or WindowManager.LayoutParams.FLAG_SECURE
        } else {
            baseFlags
        }
        val params = WindowManager.LayoutParams(
            winWidthPx,
            winHeightPx,
            overlayWindowType(),
            windowFlags,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = initX.coerceIn(dp(6f), max(dp(6f), screenWidthPx - winWidthPx - dp(6f)))
            y = initY.coerceIn(statusBarInsetPx() + dp(6f), max(statusBarInsetPx() + dp(6f), screenHeightPx - winHeightPx - navBarInsetPx() - dp(6f)))
        }
        layoutParams = params

        val scaleDetector = ScaleGestureDetector(
            this,
            object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
                override fun onScaleBegin(detector: ScaleGestureDetector): Boolean {
                    if (isClosing) return false
                    isPinching = true
                    cumulativePinchScale = 1.0f
                    return true
                }

                override fun onScale(detector: ScaleGestureDetector): Boolean {
                    if (!isPinching || isClosing) return false
                    cumulativePinchScale = (cumulativePinchScale * detector.scaleFactor).coerceIn(0.85f, 1.55f)
                    val visualScale = if (cumulativePinchScale >= 1.0f) {
                        1.0f + min(0.14f, (cumulativePinchScale - 1.0f) * 0.45f)
                    } else {
                        1.0f
                    }
                    cardContainer?.scaleX = visualScale
                    cardContainer?.scaleY = visualScale
                    if (cumulativePinchScale >= 1.32f) {
                        isPinching = false
                        triggerHapticTick()
                        expandBackToHoverPage()
                        return true
                    }
                    return true
                }

                override fun onScaleEnd(detector: ScaleGestureDetector) {
                    isPinching = false
                    cumulativePinchScale = 1.0f
                    if (!isClosing) {
                        cardContainer?.animate()
                            ?.scaleX(1.0f)
                            ?.scaleY(1.0f)
                            ?.setDuration(140)
                            ?.setInterpolator(DecelerateInterpolator())
                            ?.start()
                    }
                }
            }
        )

        val root = PinchRootFrameLayout(this, scaleDetector).apply {
            clipChildren = false
            clipToPadding = false
        }
        rootFrame = root

        val card = FrameLayout(this).apply {
            elevation = dp(12f).toFloat()
            clipToOutline = true
        }
        val bgDraw = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(24f).toFloat()
            setColor(bgColor)
            setStroke(max(2, dp(1.2f)), borderColor)
        }
        card.background = bgDraw
        cardBgDrawable = bgDraw
        cardContainer = card

        val mainCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }

        // 1. Top hover-sheet control bar (move by drag, tap to reopen hover sheet)
        mainCol.addView(buildTopDragBar())

        // 2. Compact Display Bar (NO title, NO back button, NO history, NO mode switch)
        mainCol.addView(buildDisplayArea())

        // 3. Minimal Basic 5x4 Keypad
        mainCol.addView(buildKeypad())

        card.addView(mainCol)

        // 4. Side/Bottom Corner Resize Grips (both left & right bottom corners)
        val rightGrip = CornerResizeGripView(this, isLeftCorner = false, color = textSecondaryColor, activeColor = primaryColor)
        val rightGripLp = FrameLayout.LayoutParams(dp(34f), dp(34f)).apply {
            gravity = Gravity.BOTTOM or Gravity.END
        }
        rightGrip.setOnTouchListener(CornerResizeTouchListener(isLeftCorner = false, grip = rightGrip))
        rightResizeGrip = rightGrip

        val leftGrip = CornerResizeGripView(this, isLeftCorner = true, color = textSecondaryColor, activeColor = primaryColor)
        val leftGripLp = FrameLayout.LayoutParams(dp(34f), dp(34f)).apply {
            gravity = Gravity.BOTTOM or Gravity.START
        }
        leftGrip.setOnTouchListener(CornerResizeTouchListener(isLeftCorner = true, grip = leftGrip))
        leftResizeGrip = leftGrip

        card.addView(leftGrip, leftGripLp)
        card.addView(rightGrip, rightGripLp)

        root.addView(
            card,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        card.scaleX = 0.86f
        card.scaleY = 0.86f
        card.alpha = 0f

        windowManager.addView(root, params)
        updateDisplayViews()
        updateResponsiveSizes()

        card.animate()
            .scaleX(1f)
            .scaleY(1f)
            .alpha(1f)
            .setDuration(200)
            .setInterpolator(OvershootInterpolator(1.08f))
            .start()
    }

    private fun buildTopDragBar(): View {
        val barContainer = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                dp(30f)
            )
            contentDescription = "Move calculator window or tap to expand"
        }

        val pillDraw = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(3f).toFloat()
            setColor(defaultPillColor())
        }
        handlePillDrawable = pillDraw

        val pill = View(this).apply {
            background = pillDraw
            layoutParams = FrameLayout.LayoutParams(dp(50f), dp(4.8f)).apply {
                gravity = Gravity.CENTER
            }
        }
        handlePillView = pill
        barContainer.addView(pill)

        var downRawX = 0f
        var downRawY = 0f
        var startWinX = 0
        var startWinY = 0
        var moved = false

        barContainer.setOnTouchListener { _, event ->
            val lp = layoutParams ?: return@setOnTouchListener false
            if (isClosing || isPinching) return@setOnTouchListener false

            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downRawX = event.rawX
                    downRawY = event.rawY
                    startWinX = lp.x
                    startWinY = lp.y
                    moved = false
                    setPillActive(true)
                    if (hapticsEnabled) {
                        barContainer.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    }
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downRawX
                    val dy = event.rawY - downRawY
                    if (!moved && hypot(dx.toDouble(), dy.toDouble()) >= touchSlopPx) {
                        moved = true
                        isDraggingWindow = true
                        showDismissTarget()
                    }
                    if (moved) {
                        val minX = -dp(12f)
                        val maxX = screenWidthPx - winWidthPx + dp(12f)
                        val minY = statusBarInsetPx()
                        val maxY = screenHeightPx - winHeightPx + dp(12f)
                        lp.x = (startWinX + dx.roundToInt()).coerceIn(minX, max(minX, maxX))
                        lp.y = (startWinY + dy.roundToInt()).coerceIn(minY, max(minY, maxY))
                        safeUpdateLayout()
                        updateDismissHoverState(event.rawX, event.rawY, lp)
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    setPillActive(false)
                    if (!moved) {
                        // Single tap on top bar reopens Tooler's Calculator hover sheet!
                        triggerHapticTick()
                        expandBackToHoverPage()
                    } else {
                        val shouldClose = isOverDismissTarget
                        isDraggingWindow = false
                        isOverDismissTarget = false
                        hideDismissTarget(immediate = false)
                        if (shouldClose) {
                            triggerHapticTick()
                            closeOverlayAndStop()
                        } else {
                            // Clamp safely back inside visible margins after drop
                            lp.x = lp.x.coerceIn(dp(6f), max(dp(6f), screenWidthPx - winWidthPx - dp(6f)))
                            lp.y = lp.y.coerceIn(
                                statusBarInsetPx() + dp(6f),
                                max(statusBarInsetPx() + dp(6f), screenHeightPx - winHeightPx - navBarInsetPx() - dp(6f))
                            )
                            safeUpdateLayout()
                            persistWindowGeometry(lp)
                            cardContainer?.animate()?.alpha(1f)?.setDuration(120)?.start()
                        }
                    }
                    true
                }
                MotionEvent.ACTION_CANCEL -> {
                    setPillActive(false)
                    isDraggingWindow = false
                    isOverDismissTarget = false
                    hideDismissTarget(immediate = true)
                    cardContainer?.animate()?.alpha(1f)?.setDuration(120)?.start()
                    true
                }
                else -> false
            }
        }
        return barContainer
    }

    private fun buildDisplayArea(): View {
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            setPadding(dp(12f), dp(2f), dp(12f), dp(6f))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                0.24f
            )
        }

        val prevTv = TextView(this).apply {
            gravity = Gravity.END
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.START
            setTextColor(textSecondaryColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            visibility = View.GONE
        }
        prevEqView = prevTv
        box.addView(prevTv, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ))

        val scroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            isFillViewport = true
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }
        displayScroll = scroll

        val mainTv = TextView(this).apply {
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            maxLines = 1
            setTextColor(textColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 28f)
            typeface = Typeface.create("sans-serif", Typeface.BOLD)
            text = expression
        }
        displayView = mainTv
        scroll.addView(mainTv, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT,
            FrameLayout.LayoutParams.WRAP_CONTENT,
            Gravity.END or Gravity.CENTER_VERTICAL
        ))
        box.addView(scroll)

        val preTv = TextView(this).apply {
            gravity = Gravity.END
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setTextColor(primaryColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            visibility = View.GONE
        }
        previewView = preTv
        box.addView(preTv, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ))

        return box
    }

    private fun buildKeypad(): View {
        keyViews.clear()
        val pad = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(8f), dp(2f), dp(8f), dp(10f))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                0.76f
            )
        }

        val rows = listOf(
            listOf("C", "±", "%", "÷"),
            listOf("7", "8", "9", "×"),
            listOf("4", "5", "6", "-"),
            listOf("1", "2", "3", "+"),
            listOf("0", ".", "⌫", "=")
        )

        for (rowKeys in rows) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    0,
                    1f
                )
            }
            for (k in rowKeys) {
                val isOp = k == "+" || k == "-" || k == "×" || k == "÷"
                val isEquals = k == "="
                val isClear = k == "C"
                val isSpecial = k == "±" || k == "%" || k == "⌫"

                val bgDraw = GradientDrawable().apply {
                    shape = GradientDrawable.RECTANGLE
                    cornerRadius = dp(12f).toFloat()
                }
                val btn = TextView(this).apply {
                    text = k
                    gravity = Gravity.CENTER
                    typeface = Typeface.create("sans-serif", Typeface.BOLD)
                    background = bgDraw
                    includeFontPadding = false
                }
                val holder = KeyViewHolder(k, btn, bgDraw, isOp, isEquals, isClear, isSpecial)
                applyKeyTheme(holder)
                keyViews.add(holder)

                val lp = LinearLayout.LayoutParams(
                    0,
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    1f
                ).apply {
                    val m = dp(3f)
                    setMargins(m, m, m, m)
                }

                btn.setOnTouchListener { v, event ->
                    when (event.actionMasked) {
                        MotionEvent.ACTION_DOWN -> {
                            v.animate().scaleX(0.92f).scaleY(0.92f).setDuration(70).start()
                            false
                        }
                        MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                            v.animate().scaleX(1f).scaleY(1f).setDuration(90).start()
                            false
                        }
                        else -> false
                    }
                }
                btn.setOnClickListener {
                    triggerHapticTick()
                    onKeyPressed(k)
                }
                if (k == "⌫") {
                    btn.setOnLongClickListener {
                        triggerHapticTick()
                        clearAll()
                        true
                    }
                }

                row.addView(btn, lp)
            }
            pad.addView(row)
        }
        return pad
    }

    private fun applyKeyTheme(h: KeyViewHolder) {
        when {
            h.isEquals -> {
                h.drawable.setColor(primaryColor)
                h.drawable.setStroke(max(1, dp(1.2f)), primaryColor)
                h.view.setTextColor(Color.WHITE)
            }
            h.isClear -> {
                h.drawable.setColor(Color.parseColor("#EF4444"))
                h.drawable.setStroke(max(1, dp(1.2f)), Color.parseColor("#DC2626"))
                h.view.setTextColor(Color.WHITE)
            }
            h.isOp -> {
                h.drawable.setColor(withAlpha(primaryColor, 0.16f))
                h.drawable.setStroke(max(1, dp(1.2f)), withAlpha(primaryColor, 0.42f))
                h.view.setTextColor(primaryColor)
            }
            h.isSpecial -> {
                h.drawable.setColor(withAlpha(borderColor, 0.55f))
                h.drawable.setStroke(max(1, dp(1.2f)), borderColor)
                h.view.setTextColor(textColor)
            }
            else -> {
                h.drawable.setColor(cardBgColor)
                h.drawable.setStroke(max(1, dp(1.2f)), borderColor)
                h.view.setTextColor(textColor)
            }
        }
    }

    private fun applyThemeToExistingViews() {
        cardBgDrawable?.apply {
            setColor(bgColor)
            setStroke(max(2, dp(1.2f)), borderColor)
        }
        handlePillDrawable?.setColor(defaultPillColor())
        prevEqView?.setTextColor(textSecondaryColor)
        previewView?.setTextColor(primaryColor)
        leftResizeGrip?.updateColors(textSecondaryColor, primaryColor)
        rightResizeGrip?.updateColors(textSecondaryColor, primaryColor)
        for (h in keyViews) applyKeyTheme(h)
    }

    private fun defaultPillColor(): Int {
        return if (isDark) withAlpha(Color.WHITE, 0.34f) else withAlpha(borderColor, 0.96f)
    }

    private fun setPillActive(active: Boolean) {
        val pill = handlePillView ?: return
        val draw = handlePillDrawable ?: return
        val lp = pill.layoutParams as? FrameLayout.LayoutParams ?: return
        lp.width = dp(if (active) 72f else 50f)
        lp.height = dp(if (active) 6.0f else 4.8f)
        pill.layoutParams = lp
        draw.setColor(if (active) primaryColor else defaultPillColor())
    }

    private fun updateResponsiveSizes() {
        val scale = (winWidthPx.toFloat() / dp(256f).toFloat()).coerceIn(0.76f, 1.48f)
        val btnSp = (16.5f * scale).coerceIn(13f, 25f)
        val cornerPx = dp(12f * scale).toFloat()
        val keyMargin = dp((3f * scale).coerceIn(2f, 5f))

        for (h in keyViews) {
            h.view.setTextSize(TypedValue.COMPLEX_UNIT_SP, btnSp)
            h.drawable.cornerRadius = cornerPx
            val lp = h.view.layoutParams as? LinearLayout.LayoutParams
            if (lp != null) {
                lp.setMargins(keyMargin, keyMargin, keyMargin, keyMargin)
                h.view.layoutParams = lp
            }
        }
        prevEqView?.setTextSize(TypedValue.COMPLEX_UNIT_SP, (11f * scale).coerceIn(9f, 15f))
        previewView?.setTextSize(TypedValue.COMPLEX_UNIT_SP, (13f * scale).coerceIn(10.5f, 18f))
        updateDisplayTextSize()
        cardBgDrawable?.cornerRadius = dp((24f * scale).coerceIn(18f, 30f)).toFloat()
    }

    private fun updateDisplayTextSize() {
        val tv = displayView ?: return
        val scale = (winWidthPx.toFloat() / dp(256f).toFloat()).coerceIn(0.76f, 1.48f)
        val len = expression.length
        val baseSp = when {
            len > 14 -> 18f
            len > 10 -> 21f
            len > 7 -> 24f
            else -> 28f
        }
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, (baseSp * scale).coerceIn(14f, 40f))
    }

    private fun updateDisplayViews() {
        prevEqView?.apply {
            text = lastEquation
            visibility = if (lastEquation.isNotEmpty()) View.VISIBLE else View.GONE
        }
        displayView?.apply {
            text = expression
            setTextColor(if (isShowingAnswer) primaryColor else textColor)
        }
        previewView?.apply {
            text = previewResult
            visibility = if (!isShowingAnswer && previewResult.isNotEmpty()) View.VISIBLE else View.GONE
        }
        updateDisplayTextSize()
        displayScroll?.post {
            displayScroll?.fullScroll(HorizontalScrollView.FOCUS_RIGHT)
        }
    }

    private fun onKeyPressed(key: String) {
        if (expression == "Error" || expression.startsWith("Cannot") || expression == "Ask your ChatBot") {
            if (key != "C" && key != "⌫") {
                expression = "0"
                lastEquation = ""
                isShowingAnswer = false
            }
        }

        when (key) {
            "C" -> clearAll()
            "⌫" -> {
                if (isShowingAnswer || expression.length <= 1 || expression == "Error" || expression.startsWith("Cannot") || expression == "Ask your ChatBot") {
                    expression = "0"
                    isShowingAnswer = false
                } else {
                    expression = expression.dropLast(1)
                    if (expression.isEmpty() || expression == "-") expression = "0"
                }
                computePreview()
            }
            "=" -> evaluateFinal()
            "±" -> toggleSign()
            "%" -> {
                if (expression != "0") {
                    val last = expression.last()
                    if (last.isDigit()) {
                        expression += "%"
                        isShowingAnswer = false
                        computePreview()
                    }
                }
            }
            "+", "-", "×", "÷" -> {
                isShowingAnswer = false
                val last = expression.lastOrNull()
                if (last == '+' || last == '-' || last == '×' || last == '÷') {
                    expression = expression.dropLast(1) + key
                } else {
                    expression += key
                }
                computePreview()
            }
            "." -> {
                if (isShowingAnswer) {
                    expression = "0."
                    isShowingAnswer = false
                } else {
                    val lastSeg = expression.split('+', '-', '×', '÷').lastOrNull() ?: ""
                    if (!lastSeg.contains('.')) {
                        val last = expression.lastOrNull()
                        if (last == '+' || last == '-' || last == '×' || last == '÷') {
                            expression += "0."
                        } else if (!lastSeg.endsWith('%')) {
                            expression += "."
                        }
                    }
                }
                computePreview()
            }
            else -> {
                if (isShowingAnswer || expression == "0") {
                    expression = key
                    isShowingAnswer = false
                } else {
                    val last = expression.lastOrNull()
                    if (last == '%') {
                        expression += "×$key"
                    } else {
                        expression += key
                    }
                }
                computePreview()
            }
        }

        updateDisplayViews()
        persistCalcState()
    }

    private fun clearAll() {
        expression = "0"
        lastEquation = ""
        previewResult = ""
        isShowingAnswer = false
    }

    private fun toggleSign() {
        val trimmed = expression.trim()
        if (trimmed == "0" || trimmed.isEmpty()) return
        val opIdx = trimmed.indexOfLast { it == '+' || it == '×' || it == '÷' || it == '-' }
        if (opIdx <= 0) {
            expression = if (trimmed.startsWith("-")) trimmed.drop(1) else "-$trimmed"
        } else {
            val ch = trimmed[opIdx]
            if (ch == '-') {
                val prev = trimmed[opIdx - 1]
                expression = if (prev == '+' || prev == '×' || prev == '÷') {
                    trimmed.removeRange(opIdx, opIdx + 1)
                } else {
                    trimmed.substring(0, opIdx) + "+" + trimmed.substring(opIdx + 1)
                }
            } else if (ch == '+') {
                expression = trimmed.substring(0, opIdx) + "-" + trimmed.substring(opIdx + 1)
            } else {
                expression = trimmed.substring(0, opIdx + 1) + "-" + trimmed.substring(opIdx + 1)
            }
        }
        isShowingAnswer = false
        computePreview()
    }

    private fun computePreview() {
        val clean = expression.trim()
        val noSpaces = clean.replace(" ", "")
        if (noSpaces.isEmpty() || noSpaces == "0" || noSpaces == "0÷0" || noSpaces == "0/0" || noSpaces == "1+") {
            previewResult = ""
            return
        }
        val res = evaluateBasicExpression(clean)
        previewResult = if (res != null && res != "Error" && !res.startsWith("Cannot") && res != clean) {
            "= $res"
        } else {
            ""
        }
    }

    private fun evaluateFinal() {
        val clean = expression.trim()
        val noSpaces = clean.replace(" ", "")
        if (noSpaces == "0÷0" || noSpaces == "0/0") {
            lastEquation = "0 ÷ 0 ="
            expression = "Ask your ChatBot"
            previewResult = ""
            isShowingAnswer = true
            return
        }
        if (noSpaces == "1+" || noSpaces == "1+0") {
            lastEquation = "1+ ="
            expression = "1"
            previewResult = ""
            isShowingAnswer = true
            return
        }
        val res = evaluateBasicExpression(clean)
        if (res == null) {
            lastEquation = "$clean ="
            expression = "Error"
            previewResult = ""
            isShowingAnswer = false
        } else if (res.startsWith("Cannot") || res == "Error") {
            lastEquation = "$clean ="
            expression = res
            previewResult = ""
            isShowingAnswer = false
        } else {
            lastEquation = "$clean ="
            expression = res
            previewResult = ""
            isShowingAnswer = true
        }
    }

    private fun evaluateBasicExpression(raw: String): String? =
        Companion.evaluateBasicExpression(raw)

    private data class EvalAtom(val value: Double, val isPurePercent: Boolean = false)

    private class BasicExpressionParser(private val src: String) {
        private var pos = 0

        fun parse(): Double? {
            val result = parseAddSub()
            return if (pos == src.length) result else null
        }

        private fun parseAddSub(): Double {
            var left = parseMulDiv().value
            while (pos < src.length) {
                val op = src[pos]
                if (op == '+' || op == '-') {
                    pos++
                    val rhs = parseMulDiv()
                    val delta = if (rhs.isPurePercent) left * rhs.value else rhs.value
                    left = if (op == '+') left + delta else left - delta
                } else {
                    break
                }
            }
            return left
        }

        private fun parseMulDiv(): EvalAtom {
            var left = parseUnary()
            while (pos < src.length) {
                val op = src[pos]
                if (op == '*' || op == '/') {
                    pos++
                    val right = parseUnary().value
                    left = if (op == '/') {
                        if (right == 0.0) throw ArithmeticException("Divide by zero")
                        EvalAtom(left.value / right, isPurePercent = false)
                    } else {
                        EvalAtom(left.value * right, isPurePercent = false)
                    }
                } else {
                    break
                }
            }
            return left
        }

        private fun parseUnary(): EvalAtom {
            if (pos < src.length && src[pos] == '+') {
                pos++
                return EvalAtom(parseUnary().value, isPurePercent = false)
            }
            if (pos < src.length && src[pos] == '-') {
                pos++
                return EvalAtom(-parseUnary().value, isPurePercent = false)
            }
            return parsePrimary()
        }

        private fun parsePrimary(): EvalAtom {
            val start = pos
            var hasDot = false
            while (pos < src.length && (src[pos].isDigit() || src[pos] == '.')) {
                if (src[pos] == '.') {
                    if (hasDot) throw IllegalArgumentException("Multiple decimals")
                    hasDot = true
                }
                pos++
            }
            // Optional scientific notation exponent (e.g. `1.5e-7`, `2E+10`)
            if (pos < src.length && (src[pos] == 'e' || src[pos] == 'E')) {
                val savedPos = pos
                pos++
                if (pos < src.length && (src[pos] == '+' || src[pos] == '-')) pos++
                if (pos < src.length && src[pos].isDigit()) {
                    while (pos < src.length && src[pos].isDigit()) pos++
                } else {
                    pos = savedPos
                }
            }
            if (start == pos) throw IllegalArgumentException("Unexpected token")
            val token = src.substring(start, pos)
            if (token == ".") throw IllegalArgumentException("Standalone decimal")
            var num = token.toDouble()
            var isPurePercent = false
            while (pos < src.length && src[pos] == '%') {
                pos++
                num /= 100.0
                isPurePercent = true
            }
            return EvalAtom(num, isPurePercent = isPurePercent)
        }
    }

    private inner class CornerResizeTouchListener(
        private val isLeftCorner: Boolean,
        private val grip: CornerResizeGripView
    ) : View.OnTouchListener {
        private var startRawX = 0f
        private var startRawY = 0f
        private var startW = 0
        private var startH = 0
        private var startX = 0

        override fun onTouch(v: View, event: MotionEvent): Boolean {
            val lp = layoutParams ?: return false
            if (isClosing || isPinching) return false

            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    startRawX = event.rawX
                    startRawY = event.rawY
                    startW = winWidthPx
                    startH = winHeightPx
                    startX = lp.x
                    grip.setActive(true)
                    triggerHapticTick()
                    return true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (event.rawX - startRawX).roundToInt()
                    val dy = (event.rawY - startRawY).roundToInt()
                    val rawW = if (isLeftCorner) startW - dx else startW + dx
                    val rawH = startH + dy
                    val newW = rawW.coerceIn(minWidthPx, maxWidthPx)
                    val newH = rawH.coerceIn(minHeightPx, maxHeightPx)
                    if (isLeftCorner) {
                        val rightEdge = startX + startW
                        lp.x = (rightEdge - newW).coerceIn(dp(4f), max(dp(4f), screenWidthPx - newW - dp(4f)))
                    }
                    winWidthPx = newW
                    winHeightPx = newH
                    lp.width = newW
                    lp.height = newH
                    lp.y = lp.y.coerceIn(
                        statusBarInsetPx() + dp(4f),
                        max(statusBarInsetPx() + dp(4f), screenHeightPx - newH - navBarInsetPx() - dp(4f))
                    )
                    safeUpdateLayout()
                    updateResponsiveSizes()
                    return true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    grip.setActive(false)
                    persistWindowGeometry(lp)
                    return true
                }
                else -> return false
            }
        }
    }

    private fun showDismissTarget() {
        if (dismissTargetView != null) return
        val size = dp(76f)
        val view = DismissTargetView(this, isDark)
        val lp = WindowManager.LayoutParams(
            size,
            size,
            overlayWindowType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            y = navBarInsetPx() + dp(24f)
        }
        dismissTargetView = view
        dismissParams = lp
        view.alpha = 0f
        view.translationY = dp(24f).toFloat()
        try {
            windowManager.addView(view, lp)
            view.animate()
                .alpha(1f)
                .translationY(0f)
                .setDuration(180)
                .setInterpolator(OvershootInterpolator(1.1f))
                .start()
        } catch (_: Exception) {
            dismissTargetView = null
            dismissParams = null
        }
    }

    private fun updateDismissHoverState(rawX: Float, rawY: Float, winLp: WindowManager.LayoutParams) {
        val target = dismissTargetView ?: return
        val targetLp = dismissParams ?: return
        val targetCenterX = screenWidthPx / 2f
        val targetCenterY = screenHeightPx - targetLp.y - (targetLp.height / 2f)

        val fingerDist = hypot((rawX - targetCenterX).toDouble(), (rawY - targetCenterY).toDouble())
        val winBottomCenterX = winLp.x + (winWidthPx / 2f)
        val winBottomCenterY = winLp.y + winHeightPx.toFloat()
        val windowDist = hypot(
            (winBottomCenterX - targetCenterX).toDouble(),
            (winBottomCenterY - targetCenterY).toDouble()
        )
        val nowOver = min(fingerDist, windowDist) <= dp(74f).toDouble()
        if (nowOver != isOverDismissTarget) {
            isOverDismissTarget = nowOver
            target.setTargetHovered(nowOver)
            if (nowOver) triggerHapticTick()
            cardContainer?.animate()?.alpha(if (nowOver) 0.78f else 1f)?.setDuration(110)?.start()
        }
    }

    private fun hideDismissTarget(immediate: Boolean) {
        val target = dismissTargetView ?: return
        dismissTargetView = null
        dismissParams = null
        if (immediate) {
            try {
                windowManager.removeView(target)
            } catch (_: Exception) {}
            return
        }
        target.animate()
            .alpha(0f)
            .translationY(dp(24f).toFloat())
            .setDuration(150)
            .setListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    try {
                        windowManager.removeView(target)
                    } catch (_: Exception) {}
                }
            })
            .start()
    }

    private fun expandBackToHoverPage() {
        if (isClosing) return
        isClosing = true
        persistCalcState()
        layoutParams?.let { persistWindowGeometry(it) }
        hideDismissTarget(immediate = true)

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            putExtra(ToolerWidgetRenderer.EXTRA_WIDGET_TOOL_ID, "calc")
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            )
        }

        val card = cardContainer
        if (card != null) {
            card.animate()
                .scaleX(1.18f)
                .scaleY(1.18f)
                .alpha(0f)
                .setDuration(150)
                .setListener(object : AnimatorListenerAdapter() {
                    override fun onAnimationEnd(animation: Animator) {
                        try {
                            startActivity(launchIntent)
                        } catch (_: Exception) {}
                        stopSelf()
                    }
                })
                .start()
        } else {
            try {
                startActivity(launchIntent)
            } catch (_: Exception) {}
            stopSelf()
        }
    }

    private fun closeOverlayAndStop() {
        if (isClosing) return
        isClosing = true
        persistCalcState()
        layoutParams?.let { persistWindowGeometry(it) }
        hideDismissTarget(immediate = true)

        val card = cardContainer
        if (card != null) {
            card.animate()
                .scaleX(0.75f)
                .scaleY(0.75f)
                .alpha(0f)
                .setDuration(160)
                .setListener(object : AnimatorListenerAdapter() {
                    override fun onAnimationEnd(animation: Animator) {
                        stopSelf()
                    }
                })
                .start()
        } else {
            stopSelf()
        }
    }

    private fun removeOverlayViewsImmediate() {
        mainHandler.removeCallbacksAndMessages(null)
        hideDismissTarget(immediate = true)
        val root = rootFrame
        rootFrame = null
        if (root != null) {
            try {
                windowManager.removeView(root)
            } catch (_: Exception) {}
        }
    }

    private fun clampAndUpdateWindowLayout() {
        val lp = layoutParams ?: return
        lp.width = winWidthPx
        lp.height = winHeightPx
        lp.x = lp.x.coerceIn(dp(6f), max(dp(6f), screenWidthPx - winWidthPx - dp(6f)))
        lp.y = lp.y.coerceIn(
            statusBarInsetPx() + dp(6f),
            max(statusBarInsetPx() + dp(6f), screenHeightPx - winHeightPx - navBarInsetPx() - dp(6f))
        )
        safeUpdateLayout()
    }

    private fun safeUpdateLayout() {
        val root = rootFrame ?: return
        val lp = layoutParams ?: return
        try {
            windowManager.updateViewLayout(root, lp)
        } catch (_: Exception) {}
    }

    private fun persistCalcState() {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putString("expression", expression)
            .putString("lastEquation", lastEquation)
            .putString("previewResult", previewResult)
            .putBoolean("isShowingAnswer", isShowingAnswer)
            .putBoolean("dirty", true)
            .putLong("updatedAtMs", System.currentTimeMillis())
            .apply()
    }

    private fun persistWindowGeometry(lp: WindowManager.LayoutParams) {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putInt("winX", lp.x)
            .putInt("winY", lp.y)
            .putInt("winW", winWidthPx)
            .putInt("winH", winHeightPx)
            .apply()
    }

    private fun triggerHapticTick() {
        if (!hapticsEnabled) return
        try {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
            if (vibrator?.hasVibrator() == true) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vibrator.vibrate(VibrationEffect.createOneShot(18L, VibrationEffect.DEFAULT_AMPLITUDE))
                } else {
                    @Suppress("DEPRECATION")
                    vibrator.vibrate(18L)
                }
            }
        } catch (_: Exception) {}
    }

    private fun dp(value: Float): Int {
        return TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value,
            resources.displayMetrics
        ).roundToInt()
    }

    private fun withAlpha(color: Int, alpha: Float): Int {
        val a = (alpha.coerceIn(0f, 1f) * 255f).roundToInt()
        return Color.argb(a, Color.red(color), Color.green(color), Color.blue(color))
    }

    /**
     * Root FrameLayout that lets 2-finger pinch-out events feed ScaleGestureDetector
     * without interfering with normal single-finger button taps, bar drags, or corner resizing.
     */
    private class PinchRootFrameLayout(
        context: Context,
        private val scaleDetector: ScaleGestureDetector
    ) : FrameLayout(context) {
        private var canceledForPinch = false

        override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
            scaleDetector.onTouchEvent(ev)
            if (ev.actionMasked == MotionEvent.ACTION_DOWN) {
                canceledForPinch = false
            }
            if (ev.pointerCount >= 2 || scaleDetector.isInProgress) {
                if (!canceledForPinch) {
                    canceledForPinch = true
                    val cancel = MotionEvent.obtain(ev).apply {
                        action = MotionEvent.ACTION_CANCEL
                    }
                    super.dispatchTouchEvent(cancel)
                    cancel.recycle()
                }
                return true
            }
            if (canceledForPinch) {
                if (ev.actionMasked == MotionEvent.ACTION_UP || ev.actionMasked == MotionEvent.ACTION_CANCEL) {
                    canceledForPinch = false
                }
                return true
            }
            return super.dispatchTouchEvent(ev)
        }
    }

    /**
     * Subtle curved corner arc drawn on bottom-left / bottom-right corners as a resize grip.
     */
    private class CornerResizeGripView(
        context: Context,
        private val isLeftCorner: Boolean,
        private var color: Int,
        private var activeColor: Int
    ) : View(context) {
        private var isActive = false
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }
        private val rect = RectF()

        fun updateColors(normal: Int, active: Int) {
            color = normal
            activeColor = active
            invalidate()
        }

        fun setActive(active: Boolean) {
            if (isActive == active) return
            isActive = active
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val d = resources.displayMetrics.density
            paint.strokeWidth = (if (isActive) 3.0f else 2.2f) * d
            paint.color = if (isActive) activeColor else Color.argb(
                140,
                Color.red(color),
                Color.green(color),
                Color.blue(color)
            )
            val pad = 5f * d
            val arcSize = 20f * d
            if (isLeftCorner) {
                rect.set(pad, height - pad - arcSize, pad + arcSize, height - pad)
                canvas.drawArc(rect, 90f, 90f, false, paint)
            } else {
                rect.set(width - pad - arcSize, height - pad - arcSize, width - pad, height - pad)
                canvas.drawArc(rect, 0f, 90f, false, paint)
            }
        }
    }

    /**
     * Circular bottom-center X close target shown while dragging the floating window.
     */
    private class DismissTargetView(
        context: Context,
        private val isDark: Boolean
    ) : View(context) {
        private var hovered = false
        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
        private val crossPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            color = Color.WHITE
        }

        fun setTargetHovered(value: Boolean) {
            if (hovered == value) return
            hovered = value
            animate()
                .scaleX(if (hovered) 1.22f else 1.0f)
                .scaleY(if (hovered) 1.22f else 1.0f)
                .setDuration(130)
                .start()
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val d = resources.displayMetrics.density
            val cx = width / 2f
            val cy = height / 2f
            val radius = 26f * d

            bgPaint.color = if (hovered) {
                Color.parseColor("#EF4444")
            } else if (isDark) {
                Color.argb(225, 24, 24, 28)
            } else {
                Color.argb(225, 42, 42, 48)
            }
            canvas.drawCircle(cx, cy, radius, bgPaint)

            strokePaint.strokeWidth = 1.6f * d
            strokePaint.color = if (hovered) {
                Color.parseColor("#FCA5A5")
            } else {
                Color.argb(140, 255, 255, 255)
            }
            canvas.drawCircle(cx, cy, radius, strokePaint)

            crossPaint.strokeWidth = 2.4f * d
            val arm = 8f * d
            canvas.drawLine(cx - arm, cy - arm, cx + arm, cy + arm, crossPaint)
            canvas.drawLine(cx + arm, cy - arm, cx - arm, cy + arm, crossPaint)
        }
    }
}
