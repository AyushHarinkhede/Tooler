package com.tooler.tooler

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.SweepGradient
import android.os.Build
import kotlin.math.cos
import kotlin.math.sin

data class WidgetPalette(
    val cardBg: Int,
    val bubbleBg: Int,
    val primary: Int,
    val ink: Int,
    val border: Int,
    val isDark: Boolean
)

object ToolerWidgetRenderer {
    const val PREFS_NAME = "tooler_widget_prefs"
    const val KEY_COLOR_MODE = "color_mode"       // "app" or "system"
    const val KEY_FAV_TOOL_ID = "fav_tool_id"     // e.g. "calc", "compass", "recorder", etc.
    const val KEY_APP_CARD_BG = "app_card_bg"
    const val KEY_APP_BUBBLE = "app_bubble"
    const val KEY_APP_PRIMARY = "app_primary"
    const val KEY_APP_TEXT = "app_text"
    const val KEY_APP_BORDER = "app_border"
    const val KEY_APP_IS_DARK = "app_is_dark"

    const val KEY_COUNTER_ID = "counter_id"
    const val KEY_COUNTER_NAME = "counter_name"
    const val KEY_COUNTER_VALUE = "counter_value"
    const val KEY_COUNTER_STEP = "counter_step"

    const val KEY_CLOCK_STYLE = "clock_style"
    const val KEY_CLOCK_SHOW_DATE = "clock_show_date"
    const val KEY_CLOCK_SHOW_WEATHER = "clock_show_weather"
    const val KEY_CLOCK_SHOW_STEPS = "clock_show_steps"
    const val KEY_CLOCK_SHOW_CURRENCY = "clock_show_currency"
    const val KEY_CLOCK_DIAL_MARKERS = "clock_dial_markers"
    const val KEY_CLOCK_SHOW_DAY_WINDOW = "clock_show_day_window"
    const val KEY_CLOCK_SHOW_DATE_WINDOW = "clock_show_date_window"
    const val KEY_CLOCK_WINDOW_POSITION = "clock_window_position"
    const val KEY_CLOCK_SHOW_DAY_NIGHT_PHASE = "clock_show_day_night_phase"

    const val KEY_POWER_SHOW_TEMP = "power_show_temp"
    const val KEY_POWER_SHOW_VOLTAGE = "power_show_voltage"
    const val KEY_POWER_SHOW_STATUS = "power_show_status"

    const val EXTRA_WIDGET_TOOL_ID = "widget_tool_id"

    fun colorModeKeyFor(widgetRatio: String): String =
        if (widgetRatio.isBlank()) KEY_COLOR_MODE else "${KEY_COLOR_MODE}_$widgetRatio"

    fun getColorMode(context: Context, widgetRatio: String = ""): String {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (widgetRatio.isNotBlank()) {
            val perWidget = prefs.getString(colorModeKeyFor(widgetRatio), null)
            if (perWidget == "app" || perWidget == "system") return perWidget
        }
        val legacy = prefs.getString(KEY_COLOR_MODE, "app") ?: "app"
        return if (legacy == "system") "system" else "app"
    }

    fun getPowerShowTemp(context: Context): Boolean =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_POWER_SHOW_TEMP, true)

    fun getPowerShowVoltage(context: Context): Boolean =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_POWER_SHOW_VOLTAGE, true)

    fun getPowerShowStatus(context: Context): Boolean =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_POWER_SHOW_STATUS, true)

    fun toCrispPngIcon(bitmap: Bitmap): android.graphics.drawable.Icon {
        val out = java.io.ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
        val bytes = out.toByteArray()
        return android.graphics.drawable.Icon.createWithData(bytes, 0, bytes.size)
    }

    fun setCrispImageViewBitmap(
        views: android.widget.RemoteViews,
        viewId: Int,
        bitmap: Bitmap
    ) {
        try {
            views.setImageViewIcon(viewId, toCrispPngIcon(bitmap))
            bitmap.recycle()
        } catch (_: Throwable) {
            views.setImageViewBitmap(viewId, bitmap)
        }
    }

    fun getClockStyle(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_CLOCK_STYLE, "circular") ?: "circular"
        return if (raw == "digital") "digital" else "circular"
    }

    fun getClockShowDate(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_CLOCK_SHOW_DATE, true)
    }

    fun getClockShowWeather(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_CLOCK_SHOW_WEATHER, true)
    }

    fun getClockShowSteps(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_CLOCK_SHOW_STEPS, true)
    }

    fun getClockShowCurrency(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_CLOCK_SHOW_CURRENCY, true)
    }

    fun getClockDialMarkers(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_CLOCK_DIAL_MARKERS, "ticks") ?: "ticks"
        return if (raw in setOf("ticks", "dots", "numbers", "roman")) raw else "ticks"
    }

    fun getClockShowDayWindow(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_CLOCK_SHOW_DAY_WINDOW, false)
    }

    fun getClockShowDateWindow(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_CLOCK_SHOW_DATE_WINDOW, false)
    }

    fun getClockWindowPosition(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_CLOCK_WINDOW_POSITION, "3oclock") ?: "3oclock"
        return if (raw == "12_6") "12_6" else "3oclock"
    }

    fun getClockShowDayNightPhase(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_CLOCK_SHOW_DAY_NIGHT_PHASE, false)
    }

    fun getCounterId(context: Context): Int {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getInt(KEY_COUNTER_ID, 0)
    }

    fun getCounterName(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getString(KEY_COUNTER_NAME, "Tally Counter") ?: "Tally Counter"
    }

    fun getCounterValue(context: Context): Int {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getInt(KEY_COUNTER_VALUE, 0)
    }

    fun getCounterStep(context: Context): Int {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getInt(KEY_COUNTER_STEP, 1).coerceAtLeast(1)
    }

    fun getSystemPalette(context: Context): WidgetPalette {
        val isNight = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return try {
                if (isNight) {
                    WidgetPalette(
                        cardBg = context.getColor(android.R.color.system_neutral1_900),
                        bubbleBg = context.getColor(android.R.color.system_accent2_800),
                        primary = context.getColor(android.R.color.system_accent1_200),
                        ink = context.getColor(android.R.color.system_neutral1_100),
                        border = context.getColor(android.R.color.system_neutral2_700),
                        isDark = true
                    )
                } else {
                    WidgetPalette(
                        cardBg = context.getColor(android.R.color.system_neutral1_50),
                        bubbleBg = context.getColor(android.R.color.system_accent1_100),
                        primary = context.getColor(android.R.color.system_accent1_600),
                        ink = context.getColor(android.R.color.system_neutral1_900),
                        border = context.getColor(android.R.color.system_neutral2_200),
                        isDark = false
                    )
                }
            } catch (_: Exception) {
                fallbackSystemPalette(isNight)
            }
        }
        return fallbackSystemPalette(isNight)
    }

    fun getMaterialYouAppPalette(context: Context, isDark: Boolean): Map<String, Any> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                if (isDark) {
                    val n1000 = context.getColor(android.R.color.system_neutral1_1000)
                    val n900 = context.getColor(android.R.color.system_neutral1_900)
                    val n100 = context.getColor(android.R.color.system_neutral1_100)
                    val n2_400 = context.getColor(android.R.color.system_neutral2_400)
                    val n2_800 = context.getColor(android.R.color.system_neutral2_800)
                    val a1_400 = context.getColor(android.R.color.system_accent1_400)
                    val a1_300 = context.getColor(android.R.color.system_accent1_300)
                    val a1_200 = context.getColor(android.R.color.system_accent1_200)
                    val a1_100 = context.getColor(android.R.color.system_accent1_100)
                    val a2_800 = context.getColor(android.R.color.system_accent2_800)
                    val a2_300 = context.getColor(android.R.color.system_accent2_300)

                    val primary = blendArgb(a1_400, a1_300, 0.35f)
                    val bg = blendArgb(n1000, n900, 0.42f)
                    val tintedCard = blendArgb(n900, a2_800, 0.35f)
                    val bubble = Color.argb(
                        52,
                        Color.red(primary),
                        Color.green(primary),
                        Color.blue(primary)
                    )
                    return mapOf(
                        "bg" to bg,
                        "cardBg" to n900,
                        "border" to n2_800,
                        "text" to n100,
                        "textSecondary" to n2_400,
                        "primary" to primary,
                        "primaryDark" to a1_200,
                        "secondary" to a2_300,
                        "accent" to a1_100,
                        "swatch" to primary,
                        "lavenderCard" to tintedCard,
                        "lavenderBubble" to bubble,
                        "characterBg" to tintedCard,
                        "isNativeSupported" to true
                    )
                } else {
                    val n1_10 = context.getColor(android.R.color.system_neutral1_10)
                    val n1_50 = context.getColor(android.R.color.system_neutral1_50)
                    val n1_0 = context.getColor(android.R.color.system_neutral1_0)
                    val n1_900 = context.getColor(android.R.color.system_neutral1_900)
                    val n2_600 = context.getColor(android.R.color.system_neutral2_600)
                    val n2_200 = context.getColor(android.R.color.system_neutral2_200)
                    val a1_700 = context.getColor(android.R.color.system_accent1_700)
                    val a1_600 = context.getColor(android.R.color.system_accent1_600)
                    val a1_300 = context.getColor(android.R.color.system_accent1_300)
                    val a1_100 = context.getColor(android.R.color.system_accent1_100)
                    val a1_50 = context.getColor(android.R.color.system_accent1_50)
                    val a2_400 = context.getColor(android.R.color.system_accent2_400)

                    val bg = blendArgb(n1_10, n1_50, 0.35f)
                    return mapOf(
                        "bg" to bg,
                        "cardBg" to n1_0,
                        "border" to n2_200,
                        "text" to n1_900,
                        "textSecondary" to n2_600,
                        "primary" to a1_600,
                        "primaryDark" to a1_700,
                        "secondary" to a2_400,
                        "accent" to a1_300,
                        "swatch" to a1_600,
                        "lavenderCard" to a1_50,
                        "lavenderBubble" to a1_100,
                        "characterBg" to a1_50,
                        "isNativeSupported" to true
                    )
                }
            } catch (_: Exception) {}
        }

        val fallback = fallbackSystemPalette(isDark)
        return mapOf(
            "bg" to if (isDark) Color.parseColor("#0B0A0E") else Color.parseColor("#FAF8FC"),
            "cardBg" to fallback.cardBg,
            "border" to fallback.border,
            "text" to fallback.ink,
            "textSecondary" to if (isDark) Color.parseColor("#A8A2B4") else Color.parseColor("#6B6478"),
            "primary" to fallback.primary,
            "primaryDark" to if (isDark) Color.parseColor("#D0BCFF") else Color.parseColor("#4F378B"),
            "secondary" to if (isDark) Color.parseColor("#CCC2DC") else Color.parseColor("#7D5260"),
            "accent" to if (isDark) Color.parseColor("#EADDFF") else Color.parseColor("#9A82DB"),
            "swatch" to fallback.primary,
            "lavenderCard" to if (isDark) Color.parseColor("#241F2E") else Color.parseColor("#F5F0FF"),
            "lavenderBubble" to fallback.bubbleBg,
            "characterBg" to if (isDark) Color.parseColor("#241F2E") else Color.parseColor("#F5F0FF"),
            "isNativeSupported" to false
        )
    }

    private fun blendArgb(from: Int, to: Int, ratio: Float): Int {
        val t = ratio.coerceIn(0f, 1f)
        val inv = 1f - t
        val a = (Color.alpha(from) * inv + Color.alpha(to) * t).toInt().coerceIn(0, 255)
        val r = (Color.red(from) * inv + Color.red(to) * t).toInt().coerceIn(0, 255)
        val g = (Color.green(from) * inv + Color.green(to) * t).toInt().coerceIn(0, 255)
        val b = (Color.blue(from) * inv + Color.blue(to) * t).toInt().coerceIn(0, 255)
        return Color.argb(a, r, g, b)
    }

    private fun fallbackSystemPalette(isNight: Boolean): WidgetPalette {
        return if (isNight) {
            WidgetPalette(
                cardBg = Color.parseColor("#1C1B1F"),
                bubbleBg = Color.parseColor("#2E2C36"),
                primary = Color.parseColor("#D0BCFF"),
                ink = Color.parseColor("#F4EFF4"),
                border = Color.parseColor("#3B3845"),
                isDark = true
            )
        } else {
            WidgetPalette(
                cardBg = Color.parseColor("#FFFBFE"),
                bubbleBg = Color.parseColor("#EDE7F6"),
                primary = Color.parseColor("#6750A4"),
                ink = Color.parseColor("#1C1B1F"),
                border = Color.parseColor("#E3DCE8"),
                isDark = false
            )
        }
    }

    fun resolvePalette(context: Context, widgetRatio: String = ""): WidgetPalette {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val colorMode = getColorMode(context, widgetRatio)
        if (colorMode == "system") {
            return getSystemPalette(context)
        }
        val isDark = prefs.getBoolean(KEY_APP_IS_DARK, false)
        val defaultCard = if (isDark) Color.parseColor("#1B1D24") else Color.parseColor("#FFFFFF")
        val defaultBubble = if (isDark) Color.parseColor("#2A2438") else Color.parseColor("#F3EAFF")
        val defaultPrimary = Color.parseColor("#7C4DFF")
        val defaultText = if (isDark) Color.parseColor("#F5F6FA") else Color.parseColor("#1E2028")
        val defaultBorder = if (isDark) Color.parseColor("#333745") else Color.parseColor("#E7E2F0")

        return WidgetPalette(
            cardBg = prefs.getInt(KEY_APP_CARD_BG, defaultCard),
            bubbleBg = prefs.getInt(KEY_APP_BUBBLE, defaultBubble),
            primary = prefs.getInt(KEY_APP_PRIMARY, defaultPrimary),
            ink = prefs.getInt(KEY_APP_TEXT, defaultText),
            border = prefs.getInt(KEY_APP_BORDER, defaultBorder),
            isDark = isDark
        )
    }

    fun getFavoriteToolId(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getString(KEY_FAV_TOOL_ID, "calc") ?: "calc"
    }

    fun withAlpha(color: Int, alpha: Int): Int {
        return Color.argb(
            alpha.coerceIn(0, 255),
            Color.red(color),
            Color.green(color),
            Color.blue(color)
        )
    }

    fun onColorFor(bgColor: Int): Int {
        val luminance = (0.299 * Color.red(bgColor)) +
            (0.587 * Color.green(bgColor)) +
            (0.114 * Color.blue(bgColor))
        return if (luminance > 186.0) Color.parseColor("#181920") else Color.WHITE
    }

    fun applyShapeTint(views: android.widget.RemoteViews, viewId: Int, color: Int) {
        val opaque = Color.rgb(Color.red(color), Color.green(color), Color.blue(color))
        views.setInt(viewId, "setColorFilter", opaque)
        views.setInt(viewId, "setImageAlpha", Color.alpha(color))
    }

    fun applyCardStyle(
        views: android.widget.RemoteViews,
        fillId: Int,
        borderId: Int,
        palette: WidgetPalette
    ) {
        views.setImageViewResource(fillId, R.drawable.widget_card_fill)
        applyShapeTint(views, fillId, palette.cardBg)
        views.setImageViewResource(borderId, R.drawable.widget_card_stroke)
        applyShapeTint(views, borderId, palette.border)
    }

    fun applyInnerBoxStyle(
        views: android.widget.RemoteViews,
        fillId: Int,
        borderId: Int?,
        fillColor: Int,
        borderColor: Int?
    ) {
        views.setImageViewResource(fillId, R.drawable.widget_inner_fill)
        applyShapeTint(views, fillId, fillColor)
        if (borderId != null && borderColor != null) {
            views.setImageViewResource(borderId, R.drawable.widget_inner_stroke)
            applyShapeTint(views, borderId, borderColor)
        }
    }

    fun applyPillStyle(
        views: android.widget.RemoteViews,
        fillId: Int,
        borderId: Int?,
        fillColor: Int,
        borderColor: Int?
    ) {
        views.setImageViewResource(fillId, R.drawable.widget_pill_fill)
        applyShapeTint(views, fillId, fillColor)
        if (borderId != null && borderColor != null) {
            views.setImageViewResource(borderId, R.drawable.widget_pill_stroke)
            applyShapeTint(views, borderId, borderColor)
        }
    }

    fun applyBadgeStyle(
        views: android.widget.RemoteViews,
        fillId: Int,
        primaryColor: Int,
        isDark: Boolean
    ) {
        views.setImageViewResource(fillId, R.drawable.widget_badge_fill)
        applyShapeTint(views, fillId, withAlpha(primaryColor, if (isDark) 58 else 32))
    }

    private fun shiftLuminance(color: Int, factor: Float): Int {
        val a = Color.alpha(color)
        val r = (Color.red(color) * factor).toInt().coerceIn(0, 255)
        val g = (Color.green(color) * factor).toInt().coerceIn(0, 255)
        val b = (Color.blue(color) * factor).toInt().coerceIn(0, 255)
        return Color.argb(a, r, g, b)
    }

    fun buildLaunchPendingIntent(context: Context, toolId: String, requestCode: Int): PendingIntent {
        // "all" switches cleanly into full Tooler Home Screen (MainActivity).
        // Every tool shortcut launches directly into WidgetPopupActivity — a true transparent
        // floating Hover Sheet right over the user's phone Home Screen wallpaper!
        val targetClass = if (toolId == "all") {
            MainActivity::class.java
        } else {
            WidgetPopupActivity::class.java
        }
        val intent = Intent(context, targetClass).apply {
            action = "com.tooler.tooler.OPEN_WIDGET_TOOL_$toolId"
            putExtra(EXTRA_WIDGET_TOOL_ID, toolId)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun renderRoundedCardBackground(widthPx: Int, heightPx: Int, radiusPx: Float, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val pad = 6f
        val rect = RectF(pad, pad, widthPx - pad, heightPx - pad)

        // Subtle flagship vertical surface sheen
        val topShade = if (palette.isDark) shiftLuminance(palette.cardBg, 1.12f) else palette.cardBg
        val bottomShade = if (palette.isDark) palette.cardBg else shiftLuminance(palette.cardBg, 0.96f)
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(0f, rect.top, 0f, rect.bottom, topShade, bottomShade, Shader.TileMode.CLAMP)
            style = Paint.Style.FILL
        }
        canvas.drawRoundRect(rect, radiusPx, radiusPx, bgPaint)

        // Subtle inner top specular rim for tactile depth
        val innerRect = RectF(pad + 2.5f, pad + 2.5f, widthPx - pad - 2.5f, heightPx - pad - 2.5f)
        val rimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (palette.isDark) Color.argb(26, 255, 255, 255) else Color.argb(140, 255, 255, 255)
            style = Paint.Style.STROKE
            strokeWidth = 2.5f
        }
        canvas.drawRoundRect(innerRect, (radiusPx - 2.5f).coerceAtLeast(8f), (radiusPx - 2.5f).coerceAtLeast(8f), rimPaint)

        // Crisp outer hairline border
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.border
            style = Paint.Style.STROKE
            strokeWidth = 3.5f
        }
        canvas.drawRoundRect(rect, radiusPx, radiusPx, borderPaint)
        return bmp
    }

    fun renderToolButtonBitmap(
        toolId: String,
        sizePx: Int,
        palette: WidgetPalette,
        isStandalone1x1: Boolean
    ): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()

        if (isStandalone1x1) {
            // Supersampled flagship squircle card for 1x1 Home Screen Widget (Pure Icon Only - Zero Text)
            val pad = s * 0.025f
            val cardRect = RectF(pad, pad, s - pad, s - pad)
            val radius = s * 0.26f

            val topShade = if (palette.isDark) shiftLuminance(palette.cardBg, 1.12f) else palette.cardBg
            val bottomShade = if (palette.isDark) palette.cardBg else shiftLuminance(palette.cardBg, 0.97f)
            val cardPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, cardRect.top, 0f, cardRect.bottom, topShade, bottomShade, Shader.TileMode.CLAMP)
                style = Paint.Style.FILL
            }
            canvas.drawRoundRect(cardRect, radius, radius, cardPaint)

            // Subtle inner highlight rim
            val rimRect = RectF(pad + s * 0.010f, pad + s * 0.010f, s - pad - s * 0.010f, s - pad - s * 0.010f)
            val rimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = if (palette.isDark) Color.argb(26, 255, 255, 255) else Color.argb(145, 255, 255, 255)
                style = Paint.Style.STROKE
                strokeWidth = s * 0.011f
            }
            canvas.drawRoundRect(rimRect, radius - s * 0.01f, radius - s * 0.01f, rimPaint)

            val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = palette.border
                style = Paint.Style.STROKE
                strokeWidth = s * 0.018f
            }
            canvas.drawRoundRect(cardRect, radius, radius, borderPaint)

            // Soft centered pastel ambient circle behind the icon
            val bubblePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = palette.bubbleBg
                style = Paint.Style.FILL
            }
            canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.34f, bubblePaint)
        } else {
            // Flagship rounded icon tile inside the 4x1 Quick Bar
            val pad = s * 0.04f
            val tileRect = RectF(pad, pad, s - pad, s - pad)
            val tileRadius = s * 0.26f
            val tilePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                if (toolId == "all") {
                    shader = LinearGradient(
                        0f, tileRect.top, 0f, tileRect.bottom,
                        palette.primary,
                        shiftLuminance(palette.primary, 0.86f),
                        Shader.TileMode.CLAMP
                    )
                } else {
                    color = palette.bubbleBg
                }
            }
            canvas.drawRoundRect(tileRect, tileRadius, tileRadius, tilePaint)

            if (toolId != "all") {
                val tileStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = if (palette.isDark) Color.argb(34, 255, 255, 255) else Color.argb(26, 0, 0, 0)
                    style = Paint.Style.STROKE
                    strokeWidth = s * 0.018f
                }
                canvas.drawRoundRect(tileRect, tileRadius, tileRadius, tileStroke)
            }
        }

        val onPrimary = onColorFor(palette.primary)
        val iconInk = if (!isStandalone1x1 && toolId == "all") onPrimary else palette.ink
        val iconAccent = if (!isStandalone1x1 && toolId == "all") onPrimary else palette.primary

        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = iconInk
            style = Paint.Style.STROKE
            strokeWidth = s * 0.046f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }

        val accentStroke = Paint(strokePaint).apply {
            color = iconAccent
        }

        val accentFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = iconAccent
            style = Paint.Style.FILL
        }

        val inkFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = iconInk
            style = Paint.Style.FILL
        }

        drawToolArtwork(canvas, toolId, s, strokePaint, accentStroke, accentFill, inkFill)
        return bmp
    }

    private fun drawToolArtwork(
        canvas: Canvas,
        toolId: String,
        s: Float,
        stroke: Paint,
        accentStroke: Paint,
        accentFill: Paint,
        inkFill: Paint
    ) {
        when (toolId) {
            "calc" -> {
                // Calculator body
                canvas.drawRoundRect(RectF(s * 0.28f, s * 0.22f, s * 0.72f, s * 0.78f), s * 0.09f, s * 0.09f, stroke)
                // Top LCD screen
                canvas.drawRoundRect(RectF(s * 0.35f, s * 0.30f, s * 0.65f, s * 0.42f), s * 0.035f, s * 0.035f, accentFill)
                // Buttons 2x2
                val r = s * 0.035f
                canvas.drawCircle(s * 0.40f, s * 0.54f, r, inkFill)
                canvas.drawCircle(s * 0.50f, s * 0.54f, r, inkFill)
                canvas.drawCircle(s * 0.60f, s * 0.54f, r, accentFill)
                canvas.drawCircle(s * 0.40f, s * 0.66f, r, inkFill)
                canvas.drawCircle(s * 0.50f, s * 0.66f, r, inkFill)
                canvas.drawCircle(s * 0.60f, s * 0.66f, r, accentFill)
            }
            "calendar" -> {
                // Calendar body
                canvas.drawRoundRect(RectF(s * 0.24f, s * 0.28f, s * 0.76f, s * 0.76f), s * 0.09f, s * 0.09f, stroke)
                // Header divider
                canvas.drawLine(s * 0.25f, s * 0.42f, s * 0.75f, s * 0.42f, stroke)
                // Top binder rings
                canvas.drawLine(s * 0.38f, s * 0.21f, s * 0.38f, s * 0.32f, accentStroke)
                canvas.drawLine(s * 0.62f, s * 0.21f, s * 0.62f, s * 0.32f, accentStroke)
                // Date dots + highlighted today
                val r = s * 0.033f
                canvas.drawCircle(s * 0.37f, s * 0.53f, r, inkFill)
                canvas.drawCircle(s * 0.50f, s * 0.53f, r, inkFill)
                canvas.drawCircle(s * 0.63f, s * 0.53f, r * 1.25f, accentFill)
                canvas.drawCircle(s * 0.37f, s * 0.65f, r, inkFill)
                canvas.drawCircle(s * 0.50f, s * 0.65f, r, inkFill)
            }
            "weather" -> {
                // Crisp 64x64 SVG-proportioned minimal line-art:
                // Sun with 7 radiating rays + clean halo gap behind smooth cubic-Bezier cloud + 3 light raindrops
                val u = s / 64f
                val accentCol = accentFill.color

                val weatherCloudStroke = Paint(stroke).apply {
                    strokeWidth = (s * 0.036f).coerceAtLeast(1.6f)
                }
                val weatherSunStroke = Paint(accentStroke).apply {
                    strokeWidth = (s * 0.034f).coerceAtLeast(1.5f)
                }
                val weatherRainStroke = Paint(accentStroke).apply {
                    strokeWidth = (s * 0.033f).coerceAtLeast(1.4f)
                }
                val sunTintFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(46, Color.red(accentCol), Color.green(accentCol), Color.blue(accentCol))
                    style = Paint.Style.FILL
                }

                // Unified smooth 3-lobe cloud silhouette matching app icon
                val cloud = Path().apply {
                    moveTo(16.5f * u, 43.0f * u)
                    lineTo(42.0f * u, 43.0f * u)
                    cubicTo(45.75f * u, 43.0f * u, 48.8f * u, 39.95f * u, 48.8f * u, 36.2f * u)
                    cubicTo(48.8f * u, 32.45f * u, 45.75f * u, 29.4f * u, 42.0f * u, 29.4f * u)
                    cubicTo(39.4f * u, 29.4f * u, 37.1f * u, 30.6f * u, 36.0f * u, 32.2f * u)
                    cubicTo(35.4f * u, 25.3f * u, 31.3f * u, 20.6f * u, 26.2f * u, 20.6f * u)
                    cubicTo(20.9f * u, 20.6f * u, 16.8f * u, 25.1f * u, 16.6f * u, 31.2f * u)
                    cubicTo(13.3f * u, 31.2f * u, 10.8f * u, 33.7f * u, 10.8f * u, 37.0f * u)
                    cubicTo(10.8f * u, 40.3f * u, 13.5f * u, 43.0f * u, 16.5f * u, 43.0f * u)
                    close()
                }

                // 1. Isolated layer for Sun + Rays so halo gap punches cleanly without erasing widget tile background
                val layer = canvas.saveLayer(0f, 0f, s, s, null)

                val sunX = 42.5f * u
                val sunY = 22.0f * u
                val rSun = 8.0f * u

                val rayAngles = floatArrayOf(150f, 120f, 90f, 60f, 30f, 0f, -30f)
                val rInner = rSun + 2.6f * u
                val rOuter = rSun + 5.6f * u
                for (deg in rayAngles) {
                    val rad = Math.toRadians(deg.toDouble())
                    val x1 = sunX + Math.cos(rad).toFloat() * rInner
                    val y1 = sunY - Math.sin(rad).toFloat() * rInner
                    val x2 = sunX + Math.cos(rad).toFloat() * rOuter
                    val y2 = sunY - Math.sin(rad).toFloat() * rOuter
                    canvas.drawLine(x1, y1, x2, y2, weatherSunStroke)
                }

                canvas.drawCircle(sunX, sunY, rSun, sunTintFill)
                canvas.drawCircle(sunX, sunY, rSun, weatherSunStroke)

                val clearFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    xfermode = android.graphics.PorterDuffXfermode(android.graphics.PorterDuff.Mode.CLEAR)
                    style = Paint.Style.FILL
                }
                val clearHalo = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    xfermode = android.graphics.PorterDuffXfermode(android.graphics.PorterDuff.Mode.CLEAR)
                    style = Paint.Style.STROKE
                    strokeWidth = 4.2f * u
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                }
                canvas.drawPath(cloud, clearFill)
                canvas.drawPath(cloud, clearHalo)

                canvas.restoreToCount(layer)

                // 2. Cloud crisp line-art contour
                canvas.drawPath(cloud, weatherCloudStroke)

                // 3. Three staggered light slanted raindrops beneath the cloud
                canvas.drawLine(21.0f * u, 48.0f * u, 19.0f * u, 53.5f * u, weatherRainStroke)
                canvas.drawLine(29.5f * u, 49.5f * u, 27.5f * u, 55.0f * u, weatherRainStroke)
                canvas.drawLine(38.0f * u, 48.0f * u, 36.0f * u, 53.5f * u, weatherRainStroke)
            }
            "games" -> {
                // Modern rounded gamepad
                canvas.drawRoundRect(RectF(s * 0.20f, s * 0.32f, s * 0.80f, s * 0.68f), s * 0.16f, s * 0.16f, stroke)
                // D-pad left
                canvas.drawLine(s * 0.31f, s * 0.50f, s * 0.43f, s * 0.50f, stroke)
                canvas.drawLine(s * 0.37f, s * 0.44f, s * 0.37f, s * 0.56f, stroke)
                // Action buttons right
                canvas.drawCircle(s * 0.62f, s * 0.45f, s * 0.036f, accentFill)
                canvas.drawCircle(s * 0.68f, s * 0.53f, s * 0.036f, accentFill)
                canvas.drawCircle(s * 0.58f, s * 0.55f, s * 0.032f, inkFill)
            }
            "all" -> {
                // 4-tile All Tools bento grid
                val gap = s * 0.06f
                val box = s * 0.19f
                val x1 = s * 0.50f - gap / 2f - box
                val x2 = s * 0.50f + gap / 2f
                val y1 = s * 0.50f - gap / 2f - box
                val y2 = s * 0.50f + gap / 2f
                val cr = s * 0.055f
                canvas.drawRoundRect(RectF(x1, y1, x1 + box, y1 + box), cr, cr, stroke)
                canvas.drawRoundRect(RectF(x2, y1, x2 + box, y1 + box), cr, cr, accentFill)
                canvas.drawRoundRect(RectF(x1, y2, x1 + box, y2 + box), cr, cr, stroke)
                canvas.drawRoundRect(RectF(x2, y2, x2 + box, y2 + box), cr, cr, stroke)
            }
            "compass" -> {
                // Outer compass ring
                canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.28f, stroke)
                // Needle pointing NE
                val pNorth = Path().apply {
                    moveTo(s * 0.62f, s * 0.36f)
                    lineTo(s * 0.46f, s * 0.46f)
                    lineTo(s * 0.54f, s * 0.54f)
                    close()
                }
                canvas.drawPath(pNorth, accentFill)
                val pSouth = Path().apply {
                    moveTo(s * 0.38f, s * 0.64f)
                    lineTo(s * 0.46f, s * 0.46f)
                    lineTo(s * 0.54f, s * 0.54f)
                    close()
                }
                canvas.drawPath(pSouth, stroke)
            }
            "power" -> {
                // Battery shell + terminal
                canvas.drawRoundRect(RectF(s * 0.32f, s * 0.26f, s * 0.68f, s * 0.78f), s * 0.08f, s * 0.08f, stroke)
                canvas.drawRoundRect(RectF(s * 0.43f, s * 0.20f, s * 0.57f, s * 0.26f), s * 0.02f, s * 0.02f, inkFill)
                // Lightning bolt
                val bolt = Path().apply {
                    moveTo(s * 0.52f, s * 0.36f)
                    lineTo(s * 0.41f, s * 0.54f)
                    lineTo(s * 0.50f, s * 0.54f)
                    lineTo(s * 0.48f, s * 0.68f)
                    lineTo(s * 0.59f, s * 0.50f)
                    lineTo(s * 0.50f, s * 0.50f)
                    close()
                }
                canvas.drawPath(bolt, accentFill)
            }
            "recorder" -> {
                // Mic capsule
                canvas.drawRoundRect(RectF(s * 0.40f, s * 0.24f, s * 0.60f, s * 0.55f), s * 0.10f, s * 0.10f, accentFill)
                // Mic U-cradle
                canvas.drawArc(RectF(s * 0.32f, s * 0.35f, s * 0.68f, s * 0.65f), 0f, 180f, false, stroke)
                // Stand
                canvas.drawLine(s * 0.50f, s * 0.65f, s * 0.50f, s * 0.76f, stroke)
                canvas.drawLine(s * 0.38f, s * 0.76f, s * 0.62f, s * 0.76f, stroke)
            }
            "converters" -> {
                // Top right arrow
                canvas.drawLine(s * 0.28f, s * 0.40f, s * 0.72f, s * 0.40f, accentStroke)
                canvas.drawLine(s * 0.62f, s * 0.31f, s * 0.72f, s * 0.40f, accentStroke)
                canvas.drawLine(s * 0.62f, s * 0.49f, s * 0.72f, s * 0.40f, accentStroke)
                // Bottom left arrow
                canvas.drawLine(s * 0.72f, s * 0.60f, s * 0.28f, s * 0.60f, stroke)
                canvas.drawLine(s * 0.38f, s * 0.51f, s * 0.28f, s * 0.60f, stroke)
                canvas.drawLine(s * 0.38f, s * 0.69f, s * 0.28f, s * 0.60f, stroke)
            }
            "alarm" -> {
                canvas.drawCircle(s * 0.50f, s * 0.54f, s * 0.23f, stroke)
                canvas.drawLine(s * 0.50f, s * 0.54f, s * 0.50f, s * 0.41f, accentStroke)
                canvas.drawLine(s * 0.50f, s * 0.54f, s * 0.60f, s * 0.54f, accentStroke)
                // Twin bells
                canvas.drawLine(s * 0.27f, s * 0.35f, s * 0.37f, s * 0.25f, stroke)
                canvas.drawLine(s * 0.73f, s * 0.35f, s * 0.63f, s * 0.25f, stroke)
            }
            "stopwatch" -> {
                canvas.drawCircle(s * 0.50f, s * 0.55f, s * 0.23f, stroke)
                canvas.drawLine(s * 0.42f, s * 0.24f, s * 0.58f, s * 0.24f, accentStroke)
                canvas.drawLine(s * 0.50f, s * 0.24f, s * 0.50f, s * 0.32f, accentStroke)
                canvas.drawLine(s * 0.50f, s * 0.55f, s * 0.60f, s * 0.44f, accentStroke)
            }
            "timer" -> {
                // Hourglass
                canvas.drawLine(s * 0.32f, s * 0.24f, s * 0.68f, s * 0.24f, stroke)
                canvas.drawLine(s * 0.32f, s * 0.76f, s * 0.68f, s * 0.76f, stroke)
                val hg = Path().apply {
                    moveTo(s * 0.35f, s * 0.25f)
                    lineTo(s * 0.65f, s * 0.25f)
                    lineTo(s * 0.50f, s * 0.50f)
                    lineTo(s * 0.65f, s * 0.75f)
                    lineTo(s * 0.35f, s * 0.75f)
                    lineTo(s * 0.50f, s * 0.50f)
                    close()
                }
                canvas.drawPath(hg, stroke)
                canvas.drawCircle(s * 0.50f, s * 0.66f, s * 0.045f, accentFill)
            }
            "security" -> {
                val shield = Path().apply {
                    moveTo(s * 0.50f, s * 0.22f)
                    lineTo(s * 0.74f, s * 0.32f)
                    lineTo(s * 0.72f, s * 0.54f)
                    quadTo(s * 0.66f, s * 0.71f, s * 0.50f, s * 0.78f)
                    quadTo(s * 0.34f, s * 0.71f, s * 0.28f, s * 0.54f)
                    lineTo(s * 0.26f, s * 0.32f)
                    close()
                }
                canvas.drawPath(shield, stroke)
                canvas.drawLine(s * 0.40f, s * 0.50f, s * 0.47f, s * 0.58f, accentStroke)
                canvas.drawLine(s * 0.47f, s * 0.58f, s * 0.61f, s * 0.42f, accentStroke)
            }
            "sizer" -> {
                // Ruler bar
                canvas.drawRoundRect(RectF(s * 0.22f, s * 0.38f, s * 0.78f, s * 0.62f), s * 0.06f, s * 0.06f, stroke)
                canvas.drawLine(s * 0.34f, s * 0.39f, s * 0.34f, s * 0.50f, accentStroke)
                canvas.drawLine(s * 0.45f, s * 0.39f, s * 0.45f, s * 0.47f, stroke)
                canvas.drawLine(s * 0.55f, s * 0.39f, s * 0.55f, s * 0.50f, accentStroke)
                canvas.drawLine(s * 0.66f, s * 0.39f, s * 0.66f, s * 0.47f, stroke)
            }
            "counters" -> {
                canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.27f, stroke)
                canvas.drawLine(s * 0.38f, s * 0.50f, s * 0.62f, s * 0.50f, accentStroke)
                canvas.drawLine(s * 0.50f, s * 0.38f, s * 0.50f, s * 0.62f, accentStroke)
            }
            "tasks" -> {
                canvas.drawRoundRect(RectF(s * 0.28f, s * 0.23f, s * 0.72f, s * 0.77f), s * 0.08f, s * 0.08f, stroke)
                canvas.drawLine(s * 0.37f, s * 0.40f, s * 0.42f, s * 0.45f, accentStroke)
                canvas.drawLine(s * 0.42f, s * 0.45f, s * 0.48f, s * 0.37f, accentStroke)
                canvas.drawLine(s * 0.54f, s * 0.41f, s * 0.64f, s * 0.41f, stroke)
                canvas.drawLine(s * 0.38f, s * 0.58f, s * 0.64f, s * 0.58f, stroke)
            }
            "currency" -> {
                canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.27f, stroke)
                canvas.drawLine(s * 0.41f, s * 0.39f, s * 0.60f, s * 0.39f, accentStroke)
                canvas.drawLine(s * 0.41f, s * 0.48f, s * 0.58f, s * 0.48f, accentStroke)
                canvas.drawLine(s * 0.49f, s * 0.39f, s * 0.49f, s * 0.63f, accentStroke)
            }
            "password" -> {
                canvas.drawRoundRect(RectF(s * 0.29f, s * 0.45f, s * 0.71f, s * 0.76f), s * 0.08f, s * 0.08f, stroke)
                canvas.drawArc(RectF(s * 0.36f, s * 0.24f, s * 0.64f, s * 0.56f), 180f, 180f, false, stroke)
                canvas.drawCircle(s * 0.50f, s * 0.59f, s * 0.048f, accentFill)
            }
            "browser" -> {
                canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.27f, stroke)
                canvas.drawOval(RectF(s * 0.38f, s * 0.23f, s * 0.62f, s * 0.77f), accentStroke)
                canvas.drawLine(s * 0.24f, s * 0.50f, s * 0.76f, s * 0.50f, stroke)
            }
            "radio" -> {
                // Telescopic antenna + retro radio body + speaker grille + tuning dial
                canvas.drawLine(s * 0.34f, s * 0.39f, s * 0.68f, s * 0.22f, stroke)
                canvas.drawCircle(s * 0.68f, s * 0.22f, s * 0.038f, accentFill)
                canvas.drawRoundRect(RectF(s * 0.22f, s * 0.39f, s * 0.78f, s * 0.76f), s * 0.08f, s * 0.08f, stroke)
                canvas.drawCircle(s * 0.39f, s * 0.58f, s * 0.105f, stroke)
                canvas.drawCircle(s * 0.39f, s * 0.58f, s * 0.032f, accentFill)
                canvas.drawLine(s * 0.56f, s * 0.50f, s * 0.71f, s * 0.50f, accentStroke)
                canvas.drawCircle(s * 0.64f, s * 0.64f, s * 0.048f, accentFill)
            }
            "age" -> {
                // Birthday cake + candle flame
                canvas.drawRoundRect(RectF(s * 0.26f, s * 0.48f, s * 0.74f, s * 0.75f), s * 0.07f, s * 0.07f, stroke)
                canvas.drawLine(s * 0.50f, s * 0.36f, s * 0.50f, s * 0.48f, stroke)
                canvas.drawCircle(s * 0.50f, s * 0.30f, s * 0.052f, accentFill)
            }
            "illustrations" -> {
                // Spark star / studio badge
                val star = Path()
                for (i in 0 until 8) {
                    val angle = (i * 45.0) * Math.PI / 180.0
                    val rad = if (i % 2 == 0) s * 0.28f else s * 0.11f
                    val px = s * 0.50f + (rad * cos(angle)).toFloat()
                    val py = s * 0.50f + (rad * sin(angle)).toFloat()
                    if (i == 0) star.moveTo(px, py) else star.lineTo(px, py)
                }
                star.close()
                canvas.drawPath(star, accentFill)
            }
            "number" -> {
                canvas.drawLine(s * 0.40f, s * 0.25f, s * 0.34f, s * 0.75f, stroke)
                canvas.drawLine(s * 0.64f, s * 0.25f, s * 0.58f, s * 0.75f, accentStroke)
                canvas.drawLine(s * 0.24f, s * 0.41f, s * 0.76f, s * 0.41f, stroke)
                canvas.drawLine(s * 0.22f, s * 0.59f, s * 0.74f, s * 0.59f, stroke)
            }
            "nfc" -> {
                canvas.drawRoundRect(RectF(s * 0.20f, s * 0.28f, s * 0.80f, s * 0.72f), s * 0.08f, s * 0.08f, stroke)
                canvas.drawCircle(s * 0.34f, s * 0.50f, s * 0.05f, accentFill)
                canvas.drawArc(RectF(s * 0.24f, s * 0.36f, s * 0.52f, s * 0.64f), -45f, 90f, false, accentStroke)
                canvas.drawArc(RectF(s * 0.28f, s * 0.30f, s * 0.66f, s * 0.70f), -45f, 90f, false, stroke)
            }
            "ir_remote" -> {
                canvas.drawRoundRect(RectF(s * 0.32f, s * 0.34f, s * 0.68f, s * 0.84f), s * 0.09f, s * 0.09f, stroke)
                canvas.drawCircle(s * 0.50f, s * 0.34f, s * 0.042f, accentFill)
                canvas.drawArc(RectF(s * 0.36f, s * 0.18f, s * 0.64f, s * 0.44f), -135f, 90f, false, accentStroke)
                canvas.drawArc(RectF(s * 0.28f, s * 0.11f, s * 0.72f, s * 0.51f), -135f, 90f, false, stroke)
                canvas.drawCircle(s * 0.50f, s * 0.58f, s * 0.09f, stroke)
                canvas.drawCircle(s * 0.50f, s * 0.58f, s * 0.032f, accentFill)
            }
            "device_test" -> {
                canvas.drawRoundRect(RectF(s * 0.28f, s * 0.18f, s * 0.72f, s * 0.82f), s * 0.08f, s * 0.08f, stroke)
                val pulse = Path().apply {
                    moveTo(s * 0.33f, s * 0.50f)
                    lineTo(s * 0.41f, s * 0.50f)
                    lineTo(s * 0.47f, s * 0.38f)
                    lineTo(s * 0.54f, s * 0.61f)
                    lineTo(s * 0.59f, s * 0.50f)
                    lineTo(s * 0.67f, s * 0.50f)
                }
                canvas.drawPath(pulse, accentStroke)
                canvas.drawCircle(s * 0.50f, s * 0.72f, s * 0.038f, accentFill)
            }
            "sos" -> {
                canvas.drawRoundRect(RectF(s * 0.26f, s * 0.62f, s * 0.74f, s * 0.76f), s * 0.05f, s * 0.05f, stroke)
                canvas.drawArc(RectF(s * 0.32f, s * 0.34f, s * 0.68f, s * 0.90f), 180f, 180f, false, stroke)
                canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.075f, accentFill)
                canvas.drawLine(s * 0.50f, s * 0.18f, s * 0.50f, s * 0.27f, accentStroke)
                canvas.drawLine(s * 0.24f, s * 0.28f, s * 0.31f, s * 0.35f, accentStroke)
                canvas.drawLine(s * 0.76f, s * 0.28f, s * 0.69f, s * 0.35f, accentStroke)
            }
            "table" -> {
                canvas.drawRoundRect(RectF(s * 0.20f, s * 0.24f, s * 0.80f, s * 0.76f), s * 0.08f, s * 0.08f, stroke)
                canvas.drawRoundRect(RectF(s * 0.21f, s * 0.25f, s * 0.79f, s * 0.39f), s * 0.05f, s * 0.05f, accentFill)
                canvas.drawLine(s * 0.20f, s * 0.40f, s * 0.80f, s * 0.40f, stroke)
                canvas.drawLine(s * 0.20f, s * 0.58f, s * 0.80f, s * 0.58f, stroke)
                canvas.drawLine(s * 0.43f, s * 0.24f, s * 0.43f, s * 0.76f, stroke)
                canvas.drawLine(s * 0.63f, s * 0.24f, s * 0.63f, s * 0.76f, stroke)
            }
            "qr_scan" -> {
                canvas.drawRoundRect(RectF(s * 0.22f, s * 0.22f, s * 0.44f, s * 0.44f), s * 0.05f, s * 0.05f, stroke)
                canvas.drawRoundRect(RectF(s * 0.56f, s * 0.22f, s * 0.78f, s * 0.44f), s * 0.05f, s * 0.05f, stroke)
                canvas.drawRoundRect(RectF(s * 0.22f, s * 0.56f, s * 0.44f, s * 0.78f), s * 0.05f, s * 0.05f, stroke)
                canvas.drawRect(RectF(s * 0.58f, s * 0.58f, s * 0.67f, s * 0.67f), accentFill)
                canvas.drawRect(RectF(s * 0.69f, s * 0.69f, s * 0.78f, s * 0.78f), stroke)
                canvas.drawLine(s * 0.16f, s * 0.50f, s * 0.84f, s * 0.50f, accentStroke)
            }
            "clone" -> {
                canvas.drawRoundRect(RectF(s * 0.20f, s * 0.22f, s * 0.58f, s * 0.68f), s * 0.08f, s * 0.08f, stroke)
                canvas.drawRoundRect(RectF(s * 0.42f, s * 0.32f, s * 0.80f, s * 0.78f), s * 0.08f, s * 0.08f, accentFill)
                canvas.drawRoundRect(RectF(s * 0.42f, s * 0.32f, s * 0.80f, s * 0.78f), s * 0.08f, s * 0.08f, stroke)
                canvas.drawCircle(s * 0.61f, s * 0.49f, s * 0.07f, stroke)
                canvas.drawArc(RectF(s * 0.49f, s * 0.59f, s * 0.73f, s * 0.76f), 180f, 180f, false, stroke)
            }
            "secure_folder" -> {
                // Armored folder outline + padlock shackle & keyhole dot
                val folderPath = Path().apply {
                    moveTo(s * 0.18f, s * 0.30f)
                    lineTo(s * 0.42f, s * 0.30f)
                    lineTo(s * 0.48f, s * 0.37f)
                    lineTo(s * 0.82f, s * 0.37f)
                    lineTo(s * 0.82f, s * 0.74f)
                    lineTo(s * 0.18f, s * 0.74f)
                    close()
                }
                canvas.drawPath(folderPath, stroke)
                canvas.drawArc(RectF(s * 0.42f, s * 0.42f, s * 0.58f, s * 0.58f), 180f, 180f, false, accentStroke)
                canvas.drawRoundRect(RectF(s * 0.38f, s * 0.50f, s * 0.62f, s * 0.67f), s * 0.04f, s * 0.04f, accentFill)
                canvas.drawRoundRect(RectF(s * 0.38f, s * 0.50f, s * 0.62f, s * 0.67f), s * 0.04f, s * 0.04f, stroke)
            }
            else -> {
                canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.24f, accentFill)
            }
        }
    }

    fun renderCounterButtonBitmap(isPlus: Boolean, widthPx: Int, heightPx: Int, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val pad = 4f
        val rect = RectF(pad, pad, widthPx - pad, heightPx - pad)
        val radius = heightPx * 0.30f

        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (isPlus) palette.primary else palette.bubbleBg
            style = Paint.Style.FILL
        }
        canvas.drawRoundRect(rect, radius, radius, fillPaint)

        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (isPlus) shiftLuminance(palette.primary, 1.15f) else palette.border
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        canvas.drawRoundRect(rect, radius, radius, borderPaint)

        val symPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (isPlus) Color.WHITE else palette.primary
            style = Paint.Style.STROKE
            strokeWidth = (heightPx * 0.12f).coerceAtLeast(6f)
            strokeCap = Paint.Cap.ROUND
        }

        val cx = widthPx / 2f
        val cy = heightPx / 2f
        val arm = heightPx * 0.22f

        canvas.drawLine(cx - arm, cy, cx + arm, cy, symPaint)
        if (isPlus) {
            canvas.drawLine(cx, cy - arm, cx, cy + arm, symPaint)
        }
        return bmp
    }

    fun renderSmallCounterIconBitmap(sizePx: Int, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()

        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.STROKE
            strokeWidth = s * 0.10f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.bubbleBg
            style = Paint.Style.FILL
        }

        val rect = RectF(s * 0.10f, s * 0.10f, s * 0.90f, s * 0.90f)
        canvas.drawRoundRect(rect, s * 0.24f, s * 0.24f, fill)
        canvas.drawRoundRect(rect, s * 0.24f, s * 0.24f, stroke)

        val tickStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.STROKE
            strokeWidth = s * 0.09f
            strokeCap = Paint.Cap.ROUND
        }
        canvas.drawLine(s * 0.36f, s * 0.32f, s * 0.36f, s * 0.68f, tickStroke)
        canvas.drawLine(s * 0.50f, s * 0.32f, s * 0.50f, s * 0.68f, tickStroke)
        canvas.drawLine(s * 0.64f, s * 0.32f, s * 0.64f, s * 0.68f, tickStroke)

        return bmp
    }

    fun renderStepShoeIconBitmap(sizePx: Int, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()

        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.STROKE
            strokeWidth = s * 0.09f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.bubbleBg
            style = Paint.Style.FILL
        }

        // Background squircle bubble
        canvas.drawRoundRect(RectF(s * 0.08f, s * 0.08f, s * 0.92f, s * 0.92f), s * 0.26f, s * 0.26f, fill)

        // Shoe outline: sole and upper
        val shoePath = Path().apply {
            moveTo(s * 0.24f, s * 0.68f)
            lineTo(s * 0.78f, s * 0.68f)
            quadTo(s * 0.84f, s * 0.68f, s * 0.80f, s * 0.56f)
            lineTo(s * 0.62f, s * 0.44f)
            lineTo(s * 0.48f, s * 0.32f)
            lineTo(s * 0.34f, s * 0.38f)
            lineTo(s * 0.24f, s * 0.56f)
            close()
        }
        canvas.drawPath(shoePath, stroke)

        // Speed motion trail dots
        val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.FILL
        }
        canvas.drawCircle(s * 0.16f, s * 0.48f, s * 0.04f, dotPaint)
        canvas.drawCircle(s * 0.14f, s * 0.64f, s * 0.035f, dotPaint)

        return bmp
    }

    fun renderDistanceMetricIconBitmap(sizePx: Int, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()

        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.STROKE
            strokeWidth = s * 0.11f
            strokeCap = Paint.Cap.ROUND
        }

        // Map pin / waypoint arrow
        val path = Path().apply {
            moveTo(s * 0.20f, s * 0.80f)
            lineTo(s * 0.82f, s * 0.50f)
            lineTo(s * 0.52f, s * 0.42f)
            lineTo(s * 0.44f, s * 0.18f)
            close()
        }
        canvas.drawPath(path, stroke)
        return bmp
    }

    fun renderSpeedMetricIconBitmap(sizePx: Int, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()

        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.STROKE
            strokeWidth = s * 0.10f
            strokeCap = Paint.Cap.ROUND
        }

        // Speedometer arc
        canvas.drawArc(RectF(s * 0.15f, s * 0.15f, s * 0.85f, s * 0.85f), 150f, 240f, false, stroke)

        // Needle pointing up-right
        canvas.drawLine(s * 0.50f, s * 0.50f, s * 0.70f, s * 0.35f, stroke)
        canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.07f, stroke)

        return bmp
    }

    fun renderFlameMetricIconBitmap(sizePx: Int, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()

        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#F97316") // Vivid calorie flame orange
            style = Paint.Style.FILL
        }

        // Flame silhouette
        val flame = Path().apply {
            moveTo(s * 0.50f, s * 0.14f)
            quadTo(s * 0.68f, s * 0.36f, s * 0.68f, s * 0.54f)
            quadTo(s * 0.68f, s * 0.82f, s * 0.50f, s * 0.84f)
            quadTo(s * 0.32f, s * 0.82f, s * 0.32f, s * 0.54f)
            quadTo(s * 0.32f, s * 0.38f, s * 0.50f, s * 0.14f)
            close()
        }
        canvas.drawPath(flame, fill)

        return bmp
    }

    fun renderTasksIconBitmap(sizePx: Int, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()

        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.STROKE
            strokeWidth = s * 0.08f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.bubbleBg
            style = Paint.Style.FILL
        }

        // Background squircle bubble
        canvas.drawRoundRect(RectF(s * 0.08f, s * 0.08f, s * 0.92f, s * 0.92f), s * 0.26f, s * 0.26f, fill)

        // Clipboard / notepad outline
        val pad = RectF(s * 0.24f, s * 0.22f, s * 0.76f, s * 0.82f)
        canvas.drawRoundRect(pad, s * 0.08f, s * 0.08f, stroke)

        // Checklist lines
        val linePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.STROKE
            strokeWidth = s * 0.07f
            strokeCap = Paint.Cap.ROUND
        }
        canvas.drawLine(s * 0.42f, s * 0.40f, s * 0.68f, s * 0.40f, linePaint)
        canvas.drawLine(s * 0.42f, s * 0.55f, s * 0.68f, s * 0.55f, linePaint)
        canvas.drawLine(s * 0.42f, s * 0.70f, s * 0.68f, s * 0.70f, linePaint)

        // Checkmarks
        val checkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.STROKE
            strokeWidth = s * 0.065f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val chk1 = Path().apply {
            moveTo(s * 0.30f, s * 0.40f)
            lineTo(s * 0.34f, s * 0.43f)
            lineTo(s * 0.38f, s * 0.37f)
        }
        canvas.drawPath(chk1, checkPaint)

        val chk2 = Path().apply {
            moveTo(s * 0.30f, s * 0.55f)
            lineTo(s * 0.34f, s * 0.58f)
            lineTo(s * 0.38f, s * 0.52f)
        }
        canvas.drawPath(chk2, checkPaint)

        return bmp
    }

    fun renderAddTaskIconBitmap(sizePx: Int, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.FILL
        }
        canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.46f, bgPaint)

        val plusPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = onColorFor(palette.primary)
            style = Paint.Style.STROKE
            strokeWidth = s * 0.11f
            strokeCap = Paint.Cap.ROUND
        }
        canvas.drawLine(s * 0.28f, s * 0.50f, s * 0.72f, s * 0.50f, plusPaint)
        canvas.drawLine(s * 0.50f, s * 0.28f, s * 0.50f, s * 0.72f, plusPaint)

        return bmp
    }

    fun renderTaskCheckmarkBitmap(sizePx: Int, completed: Boolean, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()

        if (completed) {
            val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = palette.primary
                style = Paint.Style.FILL
            }
            canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.42f, fillPaint)

            val checkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = if (palette.isDark) Color.BLACK else Color.WHITE
                style = Paint.Style.STROKE
                strokeWidth = s * 0.12f
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
            }
            val checkPath = Path().apply {
                moveTo(s * 0.32f, s * 0.50f)
                lineTo(s * 0.45f, s * 0.64f)
                lineTo(s * 0.70f, s * 0.36f)
            }
            canvas.drawPath(checkPath, checkPaint)
        } else {
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = palette.bubbleBg
                style = Paint.Style.FILL
            }
            canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.40f, bgPaint)

            val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = palette.primary
                style = Paint.Style.STROKE
                strokeWidth = s * 0.10f
                strokeCap = Paint.Cap.ROUND
            }
            canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.40f, strokePaint)
        }

        return bmp
    }

    fun renderTaskEmptyIconBitmap(sizePx: Int, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.bubbleBg
            style = Paint.Style.FILL
        }
        canvas.drawCircle(s * 0.50f, s * 0.50f, s * 0.44f, bgPaint)

        val checkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.STROKE
            strokeWidth = s * 0.11f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val checkPath = Path().apply {
            moveTo(s * 0.32f, s * 0.50f)
            lineTo(s * 0.46f, s * 0.65f)
            lineTo(s * 0.72f, s * 0.35f)
        }
        canvas.drawPath(checkPath, checkPaint)

        return bmp
    }

    fun renderClockDialBitmap(
        sizePx: Int,
        palette: WidgetPalette,
        dialMarkers: String = "ticks",
        showDayWindow: Boolean = false,
        showDateWindow: Boolean = false,
        windowPosition: String = "3oclock",
        showDayNightPhase: Boolean = false,
        calendar: java.util.Calendar = java.util.Calendar.getInstance()
    ): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val c = sizePx / 2f
        val r = sizePx / 2f - sizePx * 0.02f

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, c - r, 0f, c + r,
                palette.cardBg,
                blendArgb(palette.cardBg, palette.bubbleBg, 0.35f),
                Shader.TileMode.CLAMP
            )
            style = Paint.Style.FILL
        }
        canvas.drawCircle(c, c, r, bgPaint)

        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.border
            style = Paint.Style.STROKE
            strokeWidth = sizePx * 0.016f
        }
        canvas.drawCircle(c, c, r, borderPaint)

        val outerR = r - sizePx * 0.036f
        when (dialMarkers) {
            "dots" -> {
                val cardinalDot = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = palette.primary
                    style = Paint.Style.FILL
                }
                val hourDot = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(190, Color.red(palette.ink), Color.green(palette.ink), Color.blue(palette.ink))
                    style = Paint.Style.FILL
                }
                val minuteDot = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(58, Color.red(palette.ink), Color.green(palette.ink), Color.blue(palette.ink))
                    style = Paint.Style.FILL
                }
                val dotR = r - sizePx * 0.06f
                for (i in 0 until 60) {
                    val rad = Math.toRadians((i * 6).toDouble())
                    val dx = c + (dotR * sin(rad)).toFloat()
                    val dy = c - (dotR * cos(rad)).toFloat()
                    when {
                        i % 15 == 0 -> canvas.drawCircle(dx, dy, sizePx * 0.023f, cardinalDot)
                        i % 5 == 0 -> canvas.drawCircle(dx, dy, sizePx * 0.014f, hourDot)
                        else -> canvas.drawCircle(dx, dy, sizePx * 0.0055f, minuteDot)
                    }
                }
            }
            "numbers", "roman" -> {
                val outerTick = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(60, Color.red(palette.ink), Color.green(palette.ink), Color.blue(palette.ink))
                    style = Paint.Style.STROKE
                    strokeWidth = sizePx * 0.006f
                    strokeCap = Paint.Cap.ROUND
                }
                for (i in 0 until 60) {
                    if (i % 5 == 0) continue
                    val rad = Math.toRadians((i * 6).toDouble())
                    val inner = outerR - sizePx * 0.014f
                    canvas.drawLine(
                        c + (inner * sin(rad)).toFloat(),
                        c - (inner * cos(rad)).toFloat(),
                        c + (outerR * sin(rad)).toFloat(),
                        c - (outerR * cos(rad)).toFloat(),
                        outerTick
                    )
                }
                val roman = arrayOf("XII", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI")
                val textR = r * 0.77f
                val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    textAlign = Paint.Align.CENTER
                    typeface = if (dialMarkers == "roman") {
                        android.graphics.Typeface.create(android.graphics.Typeface.SERIF, android.graphics.Typeface.BOLD)
                    } else {
                        android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
                    }
                }
                for (i in 0 until 12) {
                    val isCardinal = i % 3 == 0
                    val label = if (dialMarkers == "roman") roman[i] else if (i == 0) "12" else "$i"
                    val rad = Math.toRadians((i * 30).toDouble())
                    textPaint.textSize = r * when {
                        dialMarkers == "roman" && isCardinal -> 0.135f
                        dialMarkers == "roman" -> 0.115f
                        isCardinal -> 0.15f
                        else -> 0.125f
                    }
                    textPaint.color = if (isCardinal) {
                        palette.primary
                    } else {
                        Color.argb(218, Color.red(palette.ink), Color.green(palette.ink), Color.blue(palette.ink))
                    }
                    val fm = textPaint.fontMetrics
                    val tx = c + (textR * sin(rad)).toFloat()
                    val ty = c - (textR * cos(rad)).toFloat() - (fm.ascent + fm.descent) / 2f
                    canvas.drawText(label, tx, ty, textPaint)
                }
            }
            else -> {
                val cardinalPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = palette.primary
                    style = Paint.Style.STROKE
                    strokeWidth = sizePx * 0.022f
                    strokeCap = Paint.Cap.ROUND
                }
                val hourTickPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(190, Color.red(palette.ink), Color.green(palette.ink), Color.blue(palette.ink))
                    style = Paint.Style.STROKE
                    strokeWidth = sizePx * 0.014f
                    strokeCap = Paint.Cap.ROUND
                }
                val minorTickPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(65, Color.red(palette.ink), Color.green(palette.ink), Color.blue(palette.ink))
                    style = Paint.Style.STROKE
                    strokeWidth = sizePx * 0.008f
                    strokeCap = Paint.Cap.ROUND
                }
                for (i in 0 until 60) {
                    val isCardinal = i % 15 == 0
                    val isHour = i % 5 == 0
                    val rad = Math.toRadians((i * 6).toDouble())
                    val len = when {
                        isCardinal -> sizePx * 0.072f
                        isHour -> sizePx * 0.048f
                        else -> sizePx * 0.022f
                    }
                    val innerR = outerR - len
                    canvas.drawLine(
                        c + (innerR * sin(rad)).toFloat(),
                        c - (innerR * cos(rad)).toFloat(),
                        c + (outerR * sin(rad)).toFloat(),
                        c - (outerR * cos(rad)).toFloat(),
                        when {
                            isCardinal -> cardinalPaint
                            isHour -> hourTickPaint
                            else -> minorTickPaint
                        }
                    )
                }
            }
        }

        // Day / Date Windows & Day/Night Phase Complication
        val days = arrayOf("SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT")
        val dayIdx = (calendar.get(java.util.Calendar.DAY_OF_WEEK) - 1).coerceIn(0, 6)
        val dayText = days[dayIdx]
        val dateText = String.format(java.util.Locale.US, "%02d", calendar.get(java.util.Calendar.DAY_OF_MONTH))
        val hasAnyWindow = showDayWindow || showDateWindow

        if (hasAnyWindow) {
            if (windowPosition == "12_6") {
                if (showDayWindow) {
                    drawClockWindowPill(canvas, c, c - r * 0.39f, r, palette, dayText, null)
                }
                if (showDateWindow) {
                    val dateY = if (showDayNightPhase) c + r * 0.28f else c + r * 0.39f
                    drawClockWindowPill(canvas, c, dateY, r, palette, dateText, null)
                }
            } else {
                if (showDayWindow && showDateWindow) {
                    drawClockWindowPill(canvas, c + r * 0.37f, c, r, palette, dayText, dateText)
                } else {
                    drawClockWindowPill(
                        canvas,
                        c + r * 0.42f,
                        c,
                        r,
                        palette,
                        if (showDayWindow) dayText else dateText,
                        null
                    )
                }
            }
        }

        if (showDayNightPhase) {
            val stackedWithDate = showDateWindow && windowPosition == "12_6"
            val phaseY = c + r * if (stackedWithDate) 0.50f else 0.41f
            val phaseR = r * if (stackedWithDate) 0.10f else 0.125f
            drawClockDayNightPhase(canvas, c, phaseY, phaseR, calendar.get(java.util.Calendar.HOUR_OF_DAY), palette.isDark)
        }

        return bmp
    }

    private fun drawClockWindowPill(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        r: Float,
        palette: WidgetPalette,
        leftText: String,
        rightText: String?
    ) {
        val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = r * 0.112f
            typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
            letterSpacing = 0.04f
            color = palette.ink
        }
        val leftW = textPaint.measureText(leftText)
        val rightW = if (rightText != null) textPaint.measureText(rightText) else 0f
        val padH = r * 0.062f
        val gap = if (rightText != null) r * 0.092f else 0f
        val width = leftW + rightW + gap + padH * 2f
        val height = r * 0.175f
        val rect = RectF(cx - width / 2f, cy - height / 2f, cx + width / 2f, cy + height / 2f)
        val corner = r * 0.048f

        // Outer beveled recessed housing
        val outerBevel = RectF(rect.left - r * 0.012f, rect.top - r * 0.012f, rect.right + r * 0.012f, rect.bottom + r * 0.012f)
        canvas.drawRoundRect(
            outerBevel,
            corner + r * 0.01f,
            corner + r * 0.01f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = if (palette.isDark) Color.argb(120, 255, 255, 255) else Color.argb(75, 0, 0, 0)
                style = Paint.Style.STROKE
                strokeWidth = (r * 0.010f).coerceAtLeast(1.2f)
            }
        )

        val topFill = if (palette.isDark) Color.parseColor("#181B24") else Color.parseColor("#F5F6FA")
        val botFill = if (palette.isDark) Color.parseColor("#252936") else palette.cardBg
        canvas.drawRoundRect(
            rect,
            corner,
            corner,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, rect.top, 0f, rect.bottom, topFill, botFill, Shader.TileMode.CLAMP)
                style = Paint.Style.FILL
            }
        )

        // Subtle tinted panel behind the date number when both Day & Date are shown
        if (rightText != null) {
            val divX = rect.left + padH + leftW + gap / 2f
            val dateBgRect = RectF(divX, rect.top, rect.right, rect.bottom)
            canvas.save()
            val clip = Path().apply { addRoundRect(rect, corner, corner, Path.Direction.CW) }
            canvas.clipPath(clip)
            canvas.drawRect(
                dateBgRect,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = withAlpha(palette.primary, if (palette.isDark) 52 else 28)
                    style = Paint.Style.FILL
                }
            )
            canvas.restore()

            canvas.drawLine(
                divX,
                rect.top + height * 0.16f,
                divX,
                rect.bottom - height * 0.16f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = withAlpha(palette.border, 220)
                    strokeWidth = (r * 0.011f).coerceAtLeast(1.1f)
                }
            )
        }

        // Top inner aperture shadow for real watch-window depth
        canvas.drawLine(
            rect.left + corner * 0.6f,
            rect.top + r * 0.008f,
            rect.right - corner * 0.6f,
            rect.top + r * 0.008f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = if (palette.isDark) Color.argb(110, 0, 0, 0) else Color.argb(38, 0, 0, 0)
                strokeWidth = (r * 0.012f).coerceAtLeast(1.4f)
            }
        )

        canvas.drawRoundRect(
            rect,
            corner,
            corner,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = palette.border
                style = Paint.Style.STROKE
                strokeWidth = (r * 0.012f).coerceAtLeast(1.3f)
            }
        )

        val fm = textPaint.fontMetrics
        val baselineY = cy - (fm.ascent + fm.descent) / 2f
        val startX = rect.left + padH
        canvas.drawText(leftText, startX, baselineY, textPaint)

        if (rightText != null) {
            textPaint.color = palette.primary
            canvas.drawText(rightText, startX + leftW + gap, baselineY, textPaint)
        }
    }

    private fun drawClockDayNightPhase(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        phaseR: Float,
        hourOfDay: Int,
        isDark: Boolean
    ) {
        val isDawn = hourOfDay in 5..6
        val isDusk = hourOfDay in 17..18
        val isDaytime = hourOfDay in 7..16

        val skyTop: Int
        val skyBot: Int
        val rimColor: Int
        when {
            isDawn -> {
                skyTop = Color.parseColor("#3B82F6")
                skyBot = Color.parseColor("#FDBA74")
                rimColor = Color.parseColor("#FB923C")
            }
            isDaytime -> {
                skyTop = Color.parseColor("#0284C7")
                skyBot = Color.parseColor("#BAE6FD")
                rimColor = Color.parseColor("#38BDF8")
            }
            isDusk -> {
                skyTop = Color.parseColor("#312E81")
                skyBot = Color.parseColor("#FB7185")
                rimColor = Color.parseColor("#F472B6")
            }
            else -> {
                skyTop = Color.parseColor("#0B1120")
                skyBot = Color.parseColor("#1E293B")
                rimColor = Color.parseColor("#93C5FD")
            }
        }

        // Outer metallic bezel highlight
        canvas.drawCircle(
            cx,
            cy,
            phaseR * 1.09f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = if (isDark) Color.argb(65, 255, 255, 255) else Color.argb(50, 0, 0, 0)
                style = Paint.Style.STROKE
                strokeWidth = (phaseR * 0.08f).coerceAtLeast(1.2f)
            }
        )

        val save = canvas.save()
        val clipPath = Path().apply { addCircle(cx, cy, phaseR, Path.Direction.CW) }
        canvas.clipPath(clipPath)

        // Smooth sky gradient
        canvas.drawRect(
            cx - phaseR,
            cy - phaseR,
            cx + phaseR,
            cy + phaseR,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(cx, cy - phaseR, cx, cy + phaseR, skyTop, skyBot, Shader.TileMode.CLAMP)
                style = Paint.Style.FILL
            }
        )

        if (isDaytime || isDawn || isDusk) {
            val sunY = if (isDaytime) cy - phaseR * 0.14f else cy + phaseR * 0.18f
            val sunCol = if (isDaytime) Color.parseColor("#FDE047") else Color.parseColor("#FEF08A")
            val haloCol = if (isDaytime) Color.parseColor("#F59E0B") else Color.parseColor("#FB923C")
            // Soft solar halo
            canvas.drawCircle(
                cx,
                sunY,
                phaseR * 0.62f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = android.graphics.RadialGradient(
                        cx, sunY, phaseR * 0.62f,
                        intArrayOf(withAlpha(sunCol, 150), withAlpha(haloCol, 40), Color.TRANSPARENT),
                        floatArrayOf(0f, 0.55f, 1f),
                        Shader.TileMode.CLAMP
                    )
                }
            )
            val rayPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = withAlpha(sunCol, 225)
                style = Paint.Style.STROKE
                strokeWidth = (phaseR * 0.095f).coerceAtLeast(1.1f)
                strokeCap = Paint.Cap.ROUND
            }
            for (i in 0 until 8) {
                val a = Math.toRadians((i * 45).toDouble())
                canvas.drawLine(
                    cx + (phaseR * 0.34f * cos(a)).toFloat(),
                    sunY + (phaseR * 0.34f * sin(a)).toFloat(),
                    cx + (phaseR * 0.52f * cos(a)).toFloat(),
                    sunY + (phaseR * 0.52f * sin(a)).toFloat(),
                    rayPaint
                )
            }
            canvas.drawCircle(
                cx,
                sunY,
                phaseR * 0.25f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = sunCol
                    style = Paint.Style.FILL
                }
            )
        } else {
            // Soft lunar glow + crescent moon + crisp sparkle stars
            val moonX = cx - phaseR * 0.08f
            val moonY = cy - phaseR * 0.06f
            canvas.drawCircle(
                moonX,
                moonY,
                phaseR * 0.65f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = android.graphics.RadialGradient(
                        moonX, moonY, phaseR * 0.65f,
                        intArrayOf(Color.argb(95, 253, 230, 138), Color.TRANSPARENT),
                        floatArrayOf(0f, 1f),
                        Shader.TileMode.CLAMP
                    )
                }
            )
            val moonLayer = canvas.saveLayer(cx - phaseR, cy - phaseR, cx + phaseR, cy + phaseR, null)
            canvas.drawCircle(
                moonX,
                moonY,
                phaseR * 0.38f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.parseColor("#FEF3C7")
                    style = Paint.Style.FILL
                }
            )
            canvas.drawCircle(
                moonX + phaseR * 0.20f,
                moonY - phaseR * 0.14f,
                phaseR * 0.32f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    xfermode = android.graphics.PorterDuffXfermode(android.graphics.PorterDuff.Mode.CLEAR)
                    style = Paint.Style.FILL
                }
            )
            canvas.restoreToCount(moonLayer)

            val starPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#E0F2FE")
                style = Paint.Style.FILL
            }
            canvas.drawCircle(cx + phaseR * 0.36f, cy - phaseR * 0.36f, phaseR * 0.075f, starPaint)
            canvas.drawCircle(cx + phaseR * 0.50f, cy - phaseR * 0.04f, phaseR * 0.055f, starPaint)
            canvas.drawCircle(cx - phaseR * 0.48f, cy - phaseR * 0.34f, phaseR * 0.05f, starPaint)
        }

        // Subtle curved horizon silhouette at bottom of aperture
        canvas.drawCircle(
            cx,
            cy + phaseR * 1.48f,
            phaseR * 1.04f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = when {
                    isDaytime -> Color.argb(120, 14, 116, 144)
                    isDawn || isDusk -> Color.argb(150, 30, 27, 75)
                    else -> Color.argb(180, 15, 23, 42)
                }
                style = Paint.Style.FILL
            }
        )

        canvas.restoreToCount(save)

        // Crisp aperture rim
        canvas.drawCircle(
            cx,
            cy,
            phaseR,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = withAlpha(rimColor, 195)
                style = Paint.Style.STROKE
                strokeWidth = (phaseR * 0.095f).coerceAtLeast(1.4f)
            }
        )
    }

    /**
     * Concentric dual-arc 260-degree radial battery gauge matching Tooler's
     * Update App & SOS [SmoothRadialGauge] signature style:
     * - Outer bold arc: live battery percentage with ambient glow & luminous tip orb
     * - Inner slim arc: live temperature (15°C -> 55°C) tinted with the active UI theme
     * - 25 precision inner micro-ticks inside the inner arc
     */
    fun renderBatteryHalfArcBitmap(
        widthPx: Int,
        heightPx: Int,
        percent: Int,
        isCharging: Boolean,
        tempC: Double,
        palette: WidgetPalette
    ): Bitmap {
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val w = widthPx.toFloat()
        val h = heightPx.toFloat()

        // 260-degree sweep (140° bottom-left -> 400° bottom-right), identical to SmoothRadialGauge
        val startAngleDeg = 140f
        val totalSweepDeg = 260f
        val startAngleRad = Math.toRadians(startAngleDeg.toDouble())
        val totalSweepRad = Math.toRadians(totalSweepDeg.toDouble())
        // sin(140°) = sin(40°) ≈ 0.6427876f -> total vertical span = r * (1 + 0.6427876)
        val verticalSpanFactor = 1.6427876f

        val glowPad = w * 0.044f
        val outerStroke = w * 0.064f
        val innerStroke = w * 0.036f
        val arcGap = outerStroke * 0.48f

        val maxRByWidth = (w - outerStroke - glowPad * 2f) / 2f
        val maxRByHeight = (h - outerStroke - glowPad * 2f) / verticalSpanFactor
        val outerR = kotlin.math.min(maxRByWidth, maxRByHeight).coerceAtLeast(10f)
        val innerR = (outerR - outerStroke / 2f - arcGap - innerStroke / 2f).coerceAtLeast(6f)

        val usedHeight = outerR * verticalSpanFactor + outerStroke
        val cx = w / 2f
        val cy = (h - usedHeight) / 2f + outerStroke / 2f + outerR

        val outerRect = RectF(cx - outerR, cy - outerR, cx + outerR, cy + outerR)
        val innerRect = RectF(cx - innerR, cy - innerR, cx + innerR, cy + innerR)

        val clampedPct = percent.coerceIn(0, 100)
        val outerFrac = clampedPct / 100f
        val tempFrac = if (tempC > 0.0) {
            ((tempC - 15.0) / 40.0).coerceIn(0.10, 1.0).toFloat()
        } else {
            0.40f
        }

        // Semantic outer battery colors matching Tooler Power status
        val outerEndColor: Int
        val outerStartColor: Int
        when {
            isCharging -> {
                outerStartColor = Color.parseColor("#34D399")
                outerEndColor = Color.parseColor("#10B981")
            }
            clampedPct <= 20 -> {
                outerStartColor = Color.parseColor("#FDA4AF")
                outerEndColor = Color.parseColor("#EF4444")
            }
            clampedPct <= 35 -> {
                outerStartColor = Color.parseColor("#FCD34D")
                outerEndColor = Color.parseColor("#F59E0B")
            }
            else -> {
                outerStartColor = blendArgb(palette.primary, Color.WHITE, if (palette.isDark) 0.24f else 0.16f)
                outerEndColor = palette.primary
            }
        }

        // Inner temperature bar follows the active UI theme (warming only at high °C)
        val outerUsesPrimary = !isCharging && clampedPct > 35
        val baseThemeInner = if (outerUsesPrimary) {
            blendArgb(palette.primary, Color.WHITE, if (palette.isDark) 0.34f else 0.26f)
        } else {
            palette.primary
        }
        val innerEndColor: Int
        val innerStartColor: Int
        when {
            tempC >= 44.0 -> {
                innerStartColor = Color.parseColor("#FB923C")
                innerEndColor = Color.parseColor("#EF4444")
            }
            tempC >= 40.0 -> {
                val warmT = ((tempC - 40.0) / 4.0).toFloat().coerceIn(0f, 1f)
                innerEndColor = blendArgb(baseThemeInner, Color.parseColor("#F59E0B"), 0.55f + 0.45f * warmT)
                innerStartColor = blendArgb(innerEndColor, Color.WHITE, 0.28f)
            }
            else -> {
                innerEndColor = baseThemeInner
                innerStartColor = blendArgb(baseThemeInner, Color.WHITE, if (palette.isDark) 0.30f else 0.22f)
            }
        }

        // Contrast-safe recessed track color matching Update App's SmoothRadialGauge
        val outerTrackColor = withAlpha(
            blendArgb(palette.border, palette.ink, if (palette.isDark) 0.16f else 0.12f),
            if (palette.isDark) 150 else 175
        )
        val innerTrackColor = withAlpha(outerTrackColor, if (palette.isDark) 115 else 135)

        // 1. 25 precision inner micro-ticks nested cleanly inside the inner arc
        val tickCount = 24
        val tickOuterR = innerR - innerStroke / 2f - w * 0.017f
        for (i in 0..tickCount) {
            val frac = i.toFloat() / tickCount.toFloat()
            val angRad = startAngleRad + totalSweepRad * frac
            val isMajor = i % 6 == 0
            val isLit = if (outerFrac > 0.004f) frac <= outerFrac else i == 0
            val tickLen = if (isMajor) w * 0.032f else w * 0.019f
            val tInnerR = (tickOuterR - tickLen).coerceAtLeast(4f)
            val tickColor = if (isLit && outerFrac > 0.004f) {
                val localT = (frac / outerFrac).coerceIn(0f, 1f)
                withAlpha(blendArgb(outerStartColor, outerEndColor, localT), if (isMajor) 216 else 132)
            } else if (isLit) {
                withAlpha(outerStartColor, 200)
            } else {
                withAlpha(outerTrackColor, if (isMajor) 170 else 95)
            }
            canvas.drawLine(
                cx + (tInnerR * cos(angRad)).toFloat(),
                cy + (tInnerR * sin(angRad)).toFloat(),
                cx + (tickOuterR * cos(angRad)).toFloat(),
                cy + (tickOuterR * sin(angRad)).toFloat(),
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = tickColor
                    strokeWidth = if (isMajor) w * 0.011f else w * 0.0065f
                    strokeCap = Paint.Cap.ROUND
                }
            )
        }

        // 2. Recessed outer & inner background tracks
        canvas.drawArc(
            outerRect, startAngleDeg, totalSweepDeg, false,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = outerTrackColor
                style = Paint.Style.STROKE
                strokeWidth = outerStroke
                strokeCap = Paint.Cap.ROUND
            }
        )
        canvas.drawArc(
            innerRect, startAngleDeg, totalSweepDeg, false,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = innerTrackColor
                style = Paint.Style.STROKE
                strokeWidth = innerStroke
                strokeCap = Paint.Cap.ROUND
            }
        )

        // Helper for cap-buffered SweepGradient so rounded start cap never wraps around 360°
        fun makeArcShader(startCol: Int, endCol: Int, sweepDeg: Float, alpha: Int = 255): SweepGradient {
            val capBufferDeg = 12.6f
            val effSweepDeg = sweepDeg.coerceAtLeast(4.5f)
            val sStop = capBufferDeg / 360f
            val eStop = (capBufferDeg + effSweepDeg) / 360f
            val cStart = withAlpha(startCol, alpha)
            val cMid = withAlpha(blendArgb(startCol, endCol, 0.5f), alpha)
            val cEnd = withAlpha(endCol, alpha)
            val colors = intArrayOf(cStart, cStart, cMid, cEnd, cEnd, cStart, cStart)
            val stops = floatArrayOf(
                0f,
                sStop,
                (sStop + eStop) * 0.5f,
                eStop,
                kotlin.math.max(eStop + 0.02f, 0.88f),
                0.94f,
                1f
            )
            val shader = SweepGradient(cx, cy, colors, stops)
            val matrix = Matrix()
            matrix.setRotate(startAngleDeg - capBufferDeg, cx, cy)
            shader.setLocalMatrix(matrix)
            return shader
        }

        // 3. Outer Battery % active arc + soft ambient bloom glow + luminous pointer orb
        if (outerFrac > 0.005f) {
            val sweepDeg = totalSweepDeg * outerFrac
            canvas.drawArc(
                outerRect, startAngleDeg, sweepDeg, false,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = makeArcShader(outerStartColor, outerEndColor, sweepDeg, 88)
                    style = Paint.Style.STROKE
                    strokeWidth = outerStroke * 1.42f
                    strokeCap = Paint.Cap.ROUND
                    maskFilter = BlurMaskFilter(outerStroke * 0.45f, BlurMaskFilter.Blur.NORMAL)
                }
            )
            canvas.drawArc(
                outerRect, startAngleDeg, sweepDeg, false,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = makeArcShader(outerStartColor, outerEndColor, sweepDeg)
                    style = Paint.Style.STROKE
                    strokeWidth = outerStroke
                    strokeCap = Paint.Cap.ROUND
                }
            )
            val tipRad = Math.toRadians((startAngleDeg + sweepDeg).toDouble())
            val tipX = cx + (outerR * cos(tipRad)).toFloat()
            val tipY = cy + (outerR * sin(tipRad)).toFloat()
            canvas.drawCircle(
                tipX, tipY, outerStroke * 0.72f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = withAlpha(outerEndColor, 108)
                    maskFilter = BlurMaskFilter(outerStroke * 0.32f, BlurMaskFilter.Blur.NORMAL)
                }
            )
            canvas.drawCircle(
                tipX, tipY, outerStroke * 0.42f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply { color = withAlpha(outerEndColor, 245) }
            )
            canvas.drawCircle(
                tipX, tipY, outerStroke * 0.27f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply { color = withAlpha(Color.WHITE, 246) }
            )
        } else {
            val startX = cx + (outerR * cos(startAngleRad)).toFloat()
            val startY = cy + (outerR * sin(startAngleRad)).toFloat()
            canvas.drawCircle(
                startX, startY, outerStroke * 0.50f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = withAlpha(outerStartColor, 88)
                    maskFilter = BlurMaskFilter(outerStroke * 0.24f, BlurMaskFilter.Blur.NORMAL)
                }
            )
            canvas.drawCircle(
                startX, startY, outerStroke * 0.32f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply { color = withAlpha(outerStartColor, 220) }
            )
            canvas.drawCircle(
                startX, startY, outerStroke * 0.18f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply { color = withAlpha(Color.WHITE, 238) }
            )
        }

        // 4. Inner Temperature active arc (UI theme) + soft glow + compact tip dot
        if (tempFrac > 0.005f) {
            val innerSweepDeg = totalSweepDeg * tempFrac
            canvas.drawArc(
                innerRect, startAngleDeg, innerSweepDeg, false,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = makeArcShader(innerStartColor, innerEndColor, innerSweepDeg, 74)
                    style = Paint.Style.STROKE
                    strokeWidth = innerStroke * 1.48f
                    strokeCap = Paint.Cap.ROUND
                    maskFilter = BlurMaskFilter(innerStroke * 0.48f, BlurMaskFilter.Blur.NORMAL)
                }
            )
            canvas.drawArc(
                innerRect, startAngleDeg, innerSweepDeg, false,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = makeArcShader(innerStartColor, innerEndColor, innerSweepDeg)
                    style = Paint.Style.STROKE
                    strokeWidth = innerStroke
                    strokeCap = Paint.Cap.ROUND
                }
            )
            val iTipRad = Math.toRadians((startAngleDeg + innerSweepDeg).toDouble())
            val iTipX = cx + (innerR * cos(iTipRad)).toFloat()
            val iTipY = cy + (innerR * sin(iTipRad)).toFloat()
            canvas.drawCircle(
                iTipX, iTipY, innerStroke * 0.56f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = withAlpha(innerEndColor, 102)
                    maskFilter = BlurMaskFilter(innerStroke * 0.28f, BlurMaskFilter.Blur.NORMAL)
                }
            )
            canvas.drawCircle(
                iTipX, iTipY, innerStroke * 0.30f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply { color = withAlpha(Color.WHITE, 235) }
            )
        }

        // 5. Subtle 100% emerald benchmark goal dot at outer end
        if (outerFrac < 0.97f) {
            val endRad = startAngleRad + totalSweepRad
            val endX = cx + (outerR * cos(endRad)).toFloat()
            val endY = cy + (outerR * sin(endRad)).toFloat()
            canvas.drawCircle(
                endX, endY, outerStroke * 0.27f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = withAlpha(Color.parseColor("#10B981"), 190)
                }
            )
        }

        return bmp
    }

    fun renderBatteryRingBitmap(
        sizePx: Int,
        percent: Int,
        isCharging: Boolean,
        palette: WidgetPalette
    ): Bitmap = renderBatteryHalfArcBitmap(sizePx, (sizePx * 0.83f).toInt().coerceAtLeast(1), percent, isCharging, 31.0, palette)

    fun renderClockHandBitmap(
        sizePx: Int,
        strokeFraction: Float,
        lengthUpFraction: Float,
        color: Int
    ): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val c = sizePx / 2f
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeWidth = sizePx * strokeFraction
            strokeCap = Paint.Cap.ROUND
        }
        canvas.drawLine(c, c, c, c - sizePx * lengthUpFraction, paint)
        return bmp
    }

    fun renderClockSecondHandBitmap(sizePx: Int, palette: WidgetPalette): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val c = sizePx / 2f

        val secPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.STROKE
            strokeWidth = sizePx * 0.013f
            strokeCap = Paint.Cap.ROUND
        }
        canvas.drawLine(c, c + sizePx * 0.12f, c, c - sizePx * 0.41f, secPaint)

        // Subtle counterweight tail cap
        val tailPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.FILL
        }
        canvas.drawCircle(c, c + sizePx * 0.095f, sizePx * 0.018f, tailPaint)

        val outerCap = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.primary
            style = Paint.Style.FILL
        }
        canvas.drawCircle(c, c, sizePx * 0.036f, outerCap)

        val innerCap = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = palette.cardBg
            style = Paint.Style.FILL
        }
        canvas.drawCircle(c, c, sizePx * 0.014f, innerCap)
        return bmp
    }

    fun renderSolidPillBitmap(
        widthPx: Int,
        heightPx: Int,
        radiusPx: Float,
        fillColor: Int,
        borderColor: Int? = null
    ): Bitmap {
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(1f, 1f, widthPx - 1f, heightPx - 1f)
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = fillColor
            style = Paint.Style.FILL
        }
        canvas.drawRoundRect(rect, radiusPx, radiusPx, fillPaint)
        if (borderColor != null) {
            val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = borderColor
                style = Paint.Style.STROKE
                strokeWidth = 1.6f
            }
            canvas.drawRoundRect(rect, radiusPx, radiusPx, strokePaint)
        }
        return bmp
    }

    fun renderWeatherStatusIconBitmap(sizePx: Int, isDay: Boolean, primaryColor: Int): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()
        val c = s * 0.50f
        if (isDay) {
            val sunColor = Color.parseColor("#F59E0B")
            val corePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = sunColor
                style = Paint.Style.FILL
            }
            val rayPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = sunColor
                style = Paint.Style.STROKE
                strokeWidth = s * 0.09f
                strokeCap = Paint.Cap.ROUND
            }
            canvas.drawCircle(c, c, s * 0.22f, corePaint)
            for (deg in 0 until 360 step 45) {
                val rad = Math.toRadians(deg.toDouble())
                canvas.drawLine(
                    c + (s * 0.31f * cos(rad)).toFloat(),
                    c + (s * 0.31f * sin(rad)).toFloat(),
                    c + (s * 0.42f * cos(rad)).toFloat(),
                    c + (s * 0.42f * sin(rad)).toFloat(),
                    rayPaint
                )
            }
        } else {
            val layer = canvas.saveLayer(0f, 0f, s, s, null)
            val moonPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = primaryColor
                style = Paint.Style.FILL
            }
            canvas.drawCircle(c * 0.94f, c, s * 0.32f, moonPaint)
            val cutPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                xfermode = android.graphics.PorterDuffXfermode(android.graphics.PorterDuff.Mode.CLEAR)
                style = Paint.Style.FILL
            }
            canvas.drawCircle(s * 0.63f, s * 0.38f, s * 0.25f, cutPaint)
            canvas.restoreToCount(layer)
        }
        return bmp
    }

    fun renderWalkPillIconBitmap(sizePx: Int): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#10B981")
            style = Paint.Style.STROKE
            strokeWidth = s * 0.11f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#10B981")
            style = Paint.Style.FILL
        }
        canvas.drawCircle(s * 0.56f, s * 0.21f, s * 0.08f, fill)
        canvas.drawLine(s * 0.52f, s * 0.33f, s * 0.46f, s * 0.58f, paint)
        canvas.drawLine(s * 0.46f, s * 0.58f, s * 0.32f, s * 0.84f, paint)
        canvas.drawLine(s * 0.46f, s * 0.58f, s * 0.68f, s * 0.84f, paint)
        canvas.drawLine(s * 0.34f, s * 0.44f, s * 0.68f, s * 0.48f, paint)
        return bmp
    }

    fun renderDistancePillIconBitmap(sizePx: Int): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#3B82F6")
            style = Paint.Style.STROKE
            strokeWidth = s * 0.10f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        canvas.drawRoundRect(RectF(s * 0.14f, s * 0.30f, s * 0.86f, s * 0.70f), s * 0.10f, s * 0.10f, paint)
        canvas.drawLine(s * 0.34f, s * 0.30f, s * 0.34f, s * 0.46f, paint)
        canvas.drawLine(s * 0.50f, s * 0.30f, s * 0.50f, s * 0.52f, paint)
        canvas.drawLine(s * 0.66f, s * 0.30f, s * 0.66f, s * 0.46f, paint)
        return bmp
    }

    fun renderCurrencyPillIconBitmap(sizePx: Int, primaryColor: Int): Bitmap {
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val s = sizePx.toFloat()
        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = primaryColor
            style = Paint.Style.STROKE
            strokeWidth = s * 0.095f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        // Circular exchange arrows around a crisp center dot/currency bar
        val arcRect = RectF(s * 0.15f, s * 0.15f, s * 0.85f, s * 0.85f)
        canvas.drawArc(arcRect, -155f, 130f, false, stroke)
        canvas.drawLine(s * 0.82f, s * 0.36f, s * 0.86f, s * 0.21f, stroke)
        canvas.drawLine(s * 0.82f, s * 0.36f, s * 0.68f, s * 0.32f, stroke)
        canvas.drawArc(arcRect, 25f, 130f, false, stroke)
        canvas.drawLine(s * 0.18f, s * 0.64f, s * 0.14f, s * 0.79f, stroke)
        canvas.drawLine(s * 0.18f, s * 0.64f, s * 0.32f, s * 0.68f, stroke)
        // Minimal currency bars inside
        canvas.drawLine(s * 0.50f, s * 0.32f, s * 0.50f, s * 0.68f, stroke)
        canvas.drawLine(s * 0.40f, s * 0.43f, s * 0.60f, s * 0.43f, stroke)
        canvas.drawLine(s * 0.40f, s * 0.57f, s * 0.60f, s * 0.57f, stroke)
        return bmp
    }
}
