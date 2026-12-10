package com.tooler.tooler

import android.app.Activity
import android.content.Context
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
import android.os.Build
import android.view.PointerIcon
import android.view.View
import android.view.ViewGroup
import androidx.core.graphics.ColorUtils
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.systemchannels.MouseCursorChannel
import java.lang.ref.WeakReference
import kotlin.math.roundToInt

/**
 * TOOLER BUILT-IN UI-THEMED HARDWARE MOUSE POINTER ENGINE (API 24+)
 * ---------------------------------------------------------------------------
 * Intercepts Flutter's `MouseCursorChannel` inside Tooler Activities so any
 * connected USB / Bluetooth mouse renders cohesive, high-contrast,
 * StationeryTheme-tinted Tooler cursors (`arrow`, `hand`, `grab`, `grabbing`,
 * `block`, `wait`, `type`, `verticalType`, `precise`, `move`, and `resize*`)
 * strictly inside Tooler, while reverting to Android's system pointer outside.
 */
class ToolerMousePointerManager(private val context: Context) {

    data class ThemePalette(
        val primary: Int = 0xFF7C3AED.toInt(),
        val primaryDark: Int = 0xFF5B21B6.toInt(),
        val secondary: Int = 0xFFB388FF.toInt(),
        val lavenderCard: Int = 0xFFF5F0FF.toInt(),
        val cardBg: Int = 0xFFFFFFFF.toInt(),
        val bg: Int = 0xFFF8F9FA.toInt(),
        val text: Int = 0xFF1A1A1A.toInt(),
        val border: Int = 0xFFE2E8F0.toInt(),
        val crimson: Int = 0xFFE11D48.toInt(),
        val themeMode: String = "classicDoodle",
        val isDark: Boolean = false
    ) {
        fun signature(): Long {
            var h = primary.toLong()
            h = h * 31L + primaryDark.toLong()
            h = h * 31L + secondary.toLong()
            h = h * 31L + cardBg.toLong()
            h = h * 31L + text.toLong()
            h = h * 31L + crimson.toLong()
            h = h * 31L + themeMode.hashCode().toLong()
            h = h * 31L + (if (isDark) 1L else 0L)
            return h
        }
    }

    private var palette = ThemePalette()
    private var cachedSignature: Long = palette.signature()
    private val iconCache = hashMapOf<String, PointerIcon>()

    private var activityRef: WeakReference<Activity>? = null
    private var currentKind: String = "basic"

    fun attach(activity: Activity, engine: FlutterEngine?) {
        activityRef = WeakReference(activity)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return

        engine?.mouseCursorChannel?.setMethodHandler(
            MouseCursorChannel.MouseCursorMethodHandler { kind ->
                applyCursor(kind)
            }
        )
        applyCursor(currentKind)
    }

    fun updateThemePalette(args: Map<*, *>?) {
        if (args == null) return
        val incomingPrimary = (args["primary"] as? Number)?.toInt() ?: palette.primary
        val derivedPrimaryDark = (args["primaryDark"] as? Number)?.toInt()
            ?: ColorUtils.blendARGB(incomingPrimary, Color.BLACK, 0.28f)
        val derivedSecondary = (args["secondary"] as? Number)?.toInt()
            ?: ColorUtils.blendARGB(incomingPrimary, Color.WHITE, 0.42f)
        val next = ThemePalette(
            primary = incomingPrimary,
            primaryDark = derivedPrimaryDark,
            secondary = derivedSecondary,
            lavenderCard = (args["lavenderCard"] as? Number)?.toInt() ?: palette.lavenderCard,
            cardBg = (args["cardBg"] as? Number)?.toInt() ?: palette.cardBg,
            bg = (args["bg"] as? Number)?.toInt() ?: palette.bg,
            text = (args["text"] as? Number)?.toInt() ?: palette.text,
            border = (args["border"] as? Number)?.toInt() ?: palette.border,
            crimson = (args["crimson"] as? Number)?.toInt() ?: palette.crimson,
            themeMode = (args["themeMode"] as? String) ?: palette.themeMode,
            isDark = (args["isDark"] as? Boolean) ?: palette.isDark
        )
        val nextSig = next.signature()
        if (nextSig != cachedSignature) {
            palette = next
            cachedSignature = nextSig
            iconCache.clear()
            applyCursor(currentKind)
        }
    }

    fun applyCursor(rawKind: String?) {
        val kind = normalizeKind(rawKind)
        currentKind = kind
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return

        val activity = activityRef?.get() ?: return
        val applyTask = Runnable {
            try {
                val icon = getOrBuildPointerIcon(kind) ?: return@Runnable
                val decor = activity.window?.decorView ?: return@Runnable
                val flutterViews = collectFlutterViews(decor)
                if (flutterViews.isNotEmpty()) {
                    for (fv in flutterViews) {
                        fv.pointerIcon = icon
                    }
                }
                decor.pointerIcon = icon
            } catch (_: Throwable) {
            }
        }
        if (android.os.Looper.myLooper() == android.os.Looper.getMainLooper()) {
            applyTask.run()
        } else {
            activity.runOnUiThread(applyTask)
        }
    }

    fun normalizeKind(rawKind: String?): String {
        val k = rawKind?.trim() ?: ""
        return when (k) {
            "", "basic", "help", "contextMenu" -> "arrow"
            "precise" -> "precise"
            "click", "alias", "copy" -> "hand"
            "grab" -> "grab"
            "grabbing" -> "grabbing"
            "forbidden", "noDrop" -> "block"
            "wait" -> "wait"
            "text", "cell" -> "type"
            "verticalText" -> "verticalType"
            "move", "allScroll" -> "move"
            "resizeLeft", "resizeRight", "resizeLeftRight", "resizeColumn" -> "resizeH"
            "resizeUp", "resizeDown", "resizeUpDown", "resizeRow" -> "resizeV"
            "resizeUpLeft", "resizeDownRight", "resizeUpLeftDownRight" -> "resizeDiagNW"
            "resizeUpRight", "resizeDownLeft", "resizeUpRightDownLeft" -> "resizeDiagNE"
            "none" -> "none"
            else -> "arrow"
        }
    }

    private fun collectFlutterViews(root: View): List<FlutterView> {
        val out = mutableListOf<FlutterView>()
        if (root is FlutterView) out.add(root)
        if (root is ViewGroup) {
            for (i in 0 until root.childCount) {
                out.addAll(collectFlutterViews(root.getChildAt(i)))
            }
        }
        return out
    }

    private fun getOrBuildPointerIcon(normalizedKind: String): PointerIcon? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return null
        iconCache[normalizedKind]?.let { return it }

        val icon = if (normalizedKind == "none") {
            PointerIcon.getSystemIcon(context, PointerIcon.TYPE_NULL)
        } else {
            buildThemedPointerIcon(normalizedKind)
        }
        if (icon != null) {
            iconCache[normalizedKind] = icon
        }
        return icon
    }

    private fun buildThemedPointerIcon(kind: String): PointerIcon? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return null

        val density = context.resources.displayMetrics.density.coerceIn(1.5f, 3.5f)
        val sizePx = (30f * density).roundToInt().coerceIn(60, 108)
        val scale = sizePx / 100f
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)

        val isLightAccent = ColorUtils.calculateLuminance(palette.primary) > 0.56
        val vividStart = if (palette.isDark) {
            ColorUtils.blendARGB(palette.primary, Color.WHITE, 0.14f)
        } else {
            palette.primary
        }
        val vividEnd = if (isLightAccent && !palette.isDark) {
            ColorUtils.blendARGB(palette.primaryDark, Color.BLACK, 0.18f)
        } else {
            palette.primaryDark
        }

        // High-contrast framing ensures legibility across obsidian, paper, and accent surfaces.
        val outerHaloColor = if (palette.isDark) {
            ColorUtils.blendARGB(0xFFF8FAFC.toInt(), palette.secondary, 0.08f)
        } else {
            Color.WHITE
        }
        val innerInkColor = if (palette.isDark) {
            0xFF0B0B10.toInt()
        } else {
            palette.text
        }
        val gloveSurfaceColor = if (palette.isDark) {
            ColorUtils.blendARGB(0xFF1F1F28.toInt(), palette.primary, 0.22f)
        } else {
            ColorUtils.blendARGB(palette.cardBg, palette.secondary, 0.14f)
        }

        val shadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (palette.isDark) Color.argb(145, 0, 0, 0) else Color.argb(74, 15, 23, 42)
            style = Paint.Style.FILL
            maskFilter = BlurMaskFilter(3.2f * scale, BlurMaskFilter.Blur.NORMAL)
        }
        val haloStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = outerHaloColor
            style = Paint.Style.STROKE
            strokeWidth = 6.2f * scale
            strokeJoin = Paint.Join.ROUND
            strokeCap = Paint.Cap.ROUND
        }
        val darkTrimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (palette.isDark) innerInkColor.withAlphaCompat(185) else innerInkColor.withAlphaCompat(230)
            style = Paint.Style.STROKE
            strokeWidth = 2.2f * scale
            strokeJoin = Paint.Join.ROUND
            strokeCap = Paint.Cap.ROUND
        }
        val accentShaderPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG).apply {
            style = Paint.Style.FILL
            shader = LinearGradient(
                14f * scale,
                10f * scale,
                84f * scale,
                86f * scale,
                vividStart,
                vividEnd,
                Shader.TileMode.CLAMP
            )
        }
        val accentFacetLightPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.DITHER_FLAG).apply {
            style = Paint.Style.FILL
            shader = LinearGradient(
                12f * scale,
                10f * scale,
                56f * scale,
                64f * scale,
                ColorUtils.blendARGB(vividStart, Color.WHITE, 0.34f),
                vividStart,
                Shader.TileMode.CLAMP
            )
        }
        val surfaceFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = gloveSurfaceColor
            style = Paint.Style.FILL
        }

        var hotX = 14f * scale
        var hotY = 10f * scale

        when (kind) {
            "hand", "grab", "grabbing" -> {
                if (kind == "grabbing") {
                    hotX = 48f * scale
                    hotY = 48f * scale
                    drawGrabHand(
                        canvas = canvas,
                        scale = scale,
                        closedFist = true,
                        shadowPaint = shadowPaint,
                        haloPaint = haloStrokePaint,
                        surfaceFillPaint = surfaceFillPaint,
                        trimPaint = darkTrimPaint,
                        accentPaint = accentShaderPaint,
                        secondaryTint = palette.secondary
                    )
                } else if (kind == "grab") {
                    hotX = 48f * scale
                    hotY = 42f * scale
                    drawGrabHand(
                        canvas = canvas,
                        scale = scale,
                        closedFist = false,
                        shadowPaint = shadowPaint,
                        haloPaint = haloStrokePaint,
                        surfaceFillPaint = surfaceFillPaint,
                        trimPaint = darkTrimPaint,
                        accentPaint = accentShaderPaint,
                        secondaryTint = palette.secondary
                    )
                } else {
                    hotX = 36f * scale
                    hotY = 10f * scale
                    drawPointingHand(
                        canvas = canvas,
                        scale = scale,
                        shadowPaint = shadowPaint,
                        haloPaint = haloStrokePaint,
                        surfaceFillPaint = surfaceFillPaint,
                        trimPaint = darkTrimPaint,
                        accentPaint = accentShaderPaint,
                        secondaryTint = palette.secondary,
                        outlineBase = innerInkColor
                    )
                }
            }

            "block", "wait" -> {
                hotX = 14f * scale
                hotY = 10f * scale

                val miniArrow = buildArrowPath(scale = 0.64f * scale, dx = 5f * scale, dy = 3.5f * scale)
                canvas.save()
                canvas.translate(2.0f * scale, 2.8f * scale)
                canvas.drawPath(miniArrow, shadowPaint)
                canvas.restore()
                canvas.drawPath(miniArrow, haloStrokePaint)
                canvas.drawPath(miniArrow, accentShaderPaint)
                canvas.drawPath(miniArrow, darkTrimPaint)

                // Status badge bottom-right
                val cx = 69f * scale
                val cy = 69f * scale
                val r = 19.5f * scale

                canvas.drawCircle(cx + 1.8f * scale, cy + 2.4f * scale, r + 2.2f * scale, shadowPaint)
                val badgeBase = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = outerHaloColor
                    style = Paint.Style.FILL
                }
                canvas.drawCircle(cx, cy, r + 2.2f * scale, badgeBase)

                val badgeInner = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = palette.cardBg
                    style = Paint.Style.FILL
                }
                canvas.drawCircle(cx, cy, r - 1.2f * scale, badgeInner)

                if (kind == "block") {
                    val stopGradient = LinearGradient(
                        cx - r,
                        cy - r,
                        cx + r,
                        cy + r,
                        0xFFFB7185.toInt(),
                        palette.crimson,
                        Shader.TileMode.CLAMP
                    )
                    val stopRingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        shader = stopGradient
                        style = Paint.Style.STROKE
                        strokeWidth = 5.4f * scale
                    }
                    canvas.drawCircle(cx, cy, r - 3.6f * scale, stopRingPaint)

                    val slashOffset = (r - 6.2f * scale) * 0.64f
                    val slashPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        shader = stopGradient
                        style = Paint.Style.STROKE
                        strokeWidth = 5.0f * scale
                        strokeCap = Paint.Cap.ROUND
                    }
                    canvas.drawLine(
                        cx - slashOffset,
                        cy - slashOffset,
                        cx + slashOffset,
                        cy + slashOffset,
                        slashPaint
                    )
                } else {
                    // Tooler wait spinner ring badge
                    val trackRing = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = palette.border.withAlphaCompat(140)
                        style = Paint.Style.STROKE
                        strokeWidth = 4.6f * scale
                    }
                    canvas.drawCircle(cx, cy, r - 4.2f * scale, trackRing)

                    val arcPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        shader = LinearGradient(
                            cx - r,
                            cy - r,
                            cx + r,
                            cy + r,
                            vividStart,
                            vividEnd,
                            Shader.TileMode.CLAMP
                        )
                        style = Paint.Style.STROKE
                        strokeWidth = 5.0f * scale
                        strokeCap = Paint.Cap.ROUND
                    }
                    val arcRect = RectF(
                        cx - (r - 4.2f * scale),
                        cy - (r - 4.2f * scale),
                        cx + (r - 4.2f * scale),
                        cy + (r - 4.2f * scale)
                    )
                    canvas.drawArc(arcRect, -90f, 235f, false, arcPaint)
                }
            }

            "type", "verticalType" -> {
                hotX = sizePx * 0.5f
                hotY = sizePx * 0.5f

                if (kind == "verticalType") {
                    canvas.save()
                    canvas.rotate(90f, hotX, hotY)
                }

                val cx = 50f * scale
                val topY = 17f * scale
                val botY = 83f * scale
                val wing = 13.5f * scale

                val iBeamHalo = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = outerHaloColor.withAlphaCompat(242)
                    style = Paint.Style.STROKE
                    strokeWidth = 7.4f * scale
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                }
                val topArmPath = Path().apply {
                    moveTo(cx - wing, topY - 2f * scale)
                    quadTo(cx - wing * 0.35f, topY + 2.5f * scale, cx, topY + 5f * scale)
                    quadTo(cx + wing * 0.35f, topY + 2.5f * scale, cx + wing, topY - 2f * scale)
                }
                val botArmPath = Path().apply {
                    moveTo(cx - wing, botY + 2f * scale)
                    quadTo(cx - wing * 0.35f, botY - 2.5f * scale, cx, botY - 5f * scale)
                    quadTo(cx + wing * 0.35f, botY - 2.5f * scale, cx + wing, botY + 2f * scale)
                }

                // Soft protective backdrop behind stem & serif tips
                canvas.drawLine(cx, topY + 3f * scale, cx, botY - 3f * scale, iBeamHalo)
                canvas.drawPath(topArmPath, iBeamHalo)
                canvas.drawPath(botArmPath, iBeamHalo)

                // Razor-sharp inner stem
                val stemPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = palette.text
                    style = Paint.Style.STROKE
                    strokeWidth = 3.2f * scale
                    strokeCap = Paint.Cap.ROUND
                }
                canvas.drawLine(cx, topY + 3.8f * scale, cx, botY - 3.8f * scale, stemPaint)

                // Theme-tinted graceful flared serifs & subtle middle crossbar tick
                val serifPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        cx - wing,
                        topY,
                        cx + wing,
                        botY,
                        vividStart,
                        vividEnd,
                        Shader.TileMode.CLAMP
                    )
                    style = Paint.Style.STROKE
                    strokeWidth = 4.0f * scale
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                }
                canvas.drawPath(topArmPath, serifPaint)
                canvas.drawPath(botArmPath, serifPaint)

                val tickPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = vividStart
                    style = Paint.Style.STROKE
                    strokeWidth = 2.4f * scale
                    strokeCap = Paint.Cap.ROUND
                }
                canvas.drawLine(cx - 4.5f * scale, 50f * scale, cx + 4.5f * scale, 50f * scale, tickPaint)

                if (kind == "verticalType") {
                    canvas.restore()
                }
            }

            "precise" -> {
                hotX = 50f * scale
                hotY = 50f * scale
                val cx = hotX
                val cy = hotY

                val haloPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = outerHaloColor.withAlphaCompat(235)
                    style = Paint.Style.STROKE
                    strokeWidth = 6.2f * scale
                    strokeCap = Paint.Cap.ROUND
                }
                val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = accentShaderPaint.shader
                    style = Paint.Style.STROKE
                    strokeWidth = 3.0f * scale
                }
                val linePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = palette.text
                    style = Paint.Style.STROKE
                    strokeWidth = 2.6f * scale
                    strokeCap = Paint.Cap.ROUND
                }

                canvas.drawCircle(cx, cy, 24f * scale, haloPaint)
                canvas.drawCircle(cx, cy, 24f * scale, ringPaint)

                val innerGap = 8f * scale
                val outerEnd = 38f * scale
                val segments = listOf(
                    floatArrayOf(cx - outerEnd, cy, cx - innerGap, cy),
                    floatArrayOf(cx + innerGap, cy, cx + outerEnd, cy),
                    floatArrayOf(cx, cy - outerEnd, cx, cy - innerGap),
                    floatArrayOf(cx, cy + innerGap, cx, cy + outerEnd)
                )
                for (seg in segments) {
                    canvas.drawLine(seg[0], seg[1], seg[2], seg[3], haloPaint)
                    canvas.drawLine(seg[0], seg[1], seg[2], seg[3], linePaint)
                }
                canvas.drawCircle(cx, cy, 3.2f * scale, accentShaderPaint)
            }

            "move", "resizeH", "resizeV", "resizeDiagNW", "resizeDiagNE" -> {
                hotX = sizePx * 0.5f
                hotY = sizePx * 0.5f
                val cx = 50f * scale
                val cy = 50f * scale

                if (kind == "move") {
                    val movePath = buildMoveArrowsPath(scale)
                    canvas.save()
                    canvas.translate(1.8f * scale, 2.4f * scale)
                    canvas.drawPath(movePath, shadowPaint)
                    canvas.restore()
                    canvas.drawPath(movePath, haloStrokePaint)
                    canvas.drawPath(movePath, surfaceFillPaint)
                    canvas.drawPath(movePath, darkTrimPaint)
                    canvas.drawCircle(cx, cy, 7.2f * scale, accentShaderPaint)
                    canvas.drawCircle(cx, cy, 7.2f * scale, darkTrimPaint)
                } else {
                    canvas.save()
                    val deg = when (kind) {
                        "resizeV" -> 90f
                        "resizeDiagNW" -> 45f
                        "resizeDiagNE" -> -45f
                        else -> 0f
                    }
                    canvas.rotate(deg, hotX, hotY)
                    val dblArrow = Path().apply {
                        moveTo(14f, 50f)
                        lineTo(31f, 35f)
                        lineTo(31f, 44f)
                        lineTo(69f, 44f)
                        lineTo(69f, 35f)
                        lineTo(86f, 50f)
                        lineTo(69f, 65f)
                        lineTo(69f, 56f)
                        lineTo(31f, 56f)
                        lineTo(31f, 65f)
                        close()
                    }
                    scalePath(dblArrow, scale)
                    canvas.save()
                    canvas.translate(1.8f * scale, 2.4f * scale)
                    canvas.drawPath(dblArrow, shadowPaint)
                    canvas.restore()
                    canvas.drawPath(dblArrow, haloStrokePaint)
                    canvas.drawPath(dblArrow, accentShaderPaint)
                    canvas.drawPath(dblArrow, darkTrimPaint)
                    canvas.drawCircle(cx, cy, 4.0f * scale, surfaceFillPaint)
                    canvas.restore()
                }
            }

            else -> {
                // Tooler Sculpted Faceted Aero Pointer (UI-themed)
                hotX = 14f * scale
                hotY = 10f * scale

                val fullArrow = buildArrowPath(scale = scale, dx = 0f, dy = 0f)
                val leftFacet = buildLeftFacetPath(scale = scale)

                // 1. Soft diffused drop shadow
                canvas.save()
                canvas.translate(2.4f * scale, 3.4f * scale)
                canvas.drawPath(fullArrow, shadowPaint)
                canvas.restore()

                // 2. Outer crisp contrasting rim so cursor stays vivid on both bg and primary buttons
                canvas.drawPath(fullArrow, haloStrokePaint)

                // 3. Rich primary -> primaryDark right wing / body fill
                canvas.drawPath(fullArrow, accentShaderPaint)

                // 4. Lighter secondary/highlight left facet for clean 3D stationery bevel depth
                canvas.drawPath(leftFacet, accentFacetLightPaint)

                // 5. Delicate center crease gleam along spine
                val spinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.WHITE.withAlphaCompat(110)
                    style = Paint.Style.STROKE
                    strokeWidth = 1.6f * scale
                    strokeCap = Paint.Cap.ROUND
                }
                canvas.drawLine(16.5f * scale, 16f * scale, 31f * scale, 56f * scale, spinePaint)

                // 6. Sharp dark ink trim separating fill cleanly from outer halo
                canvas.drawPath(fullArrow, darkTrimPaint)
            }
        }

        return PointerIcon.create(
            bmp,
            hotX.coerceIn(0f, (sizePx - 1).toFloat()),
            hotY.coerceIn(0f, (sizePx - 1).toFloat())
        )
    }

    private fun buildArrowPath(scale: Float, dx: Float, dy: Float): Path {
        val path = Path().apply {
            moveTo(14f, 10f)
            lineTo(14f, 71f)
            quadTo(14f, 75f, 17.5f, 72.2f)
            lineTo(31.5f, 60.5f)
            lineTo(42.8f, 84.5f)
            cubicTo(44.2f, 87.5f, 47.6f, 88.2f, 50.6f, 86.8f)
            cubicTo(53.4f, 85.5f, 54.4f, 82.1f, 53.0f, 79.1f)
            lineTo(41.8f, 55.2f)
            lineTo(62.2f, 52.8f)
            quadTo(66.5f, 52.2f, 63.4f, 49.0f)
            close()
        }
        val m = Matrix().apply {
            setScale(scale, scale)
            postTranslate(dx, dy)
        }
        path.transform(m)
        return path
    }

    private fun buildLeftFacetPath(scale: Float): Path {
        val path = Path().apply {
            moveTo(14f, 10f)
            lineTo(14f, 71f)
            quadTo(14f, 75f, 17.5f, 72.2f)
            lineTo(31.5f, 60.5f)
            lineTo(48.8f, 87.4f)
            lineTo(34.5f, 57.5f)
            close()
        }
        scalePath(path, scale)
        return path
    }

    private fun drawPointingHand(
        canvas: Canvas,
        scale: Float,
        shadowPaint: Paint,
        haloPaint: Paint,
        surfaceFillPaint: Paint,
        trimPaint: Paint,
        accentPaint: Paint,
        secondaryTint: Int,
        outlineBase: Int
    ) {
        val handPath = Path().apply {
            // Sleek index finger (tip centered at x=36, y=10)
            moveTo(30.5f, 16f)
            cubicTo(30.5f, 8.2f, 41.5f, 8.2f, 41.5f, 16f)
            lineTo(41.5f, 34f)
            // Smoothly nested middle, ring, and pinky fingers
            cubicTo(44.5f, 30.8f, 52f, 31.5f, 52f, 37.5f)
            lineTo(52f, 39.5f)
            cubicTo(55f, 36.8f, 62f, 37.5f, 62f, 43.2f)
            lineTo(62f, 45f)
            cubicTo(65f, 42.5f, 71.5f, 43.8f, 71.5f, 49.2f)
            lineTo(71.5f, 61.5f)
            cubicTo(71.5f, 70.5f, 64f, 76.5f, 54.5f, 76.5f)
            lineTo(33.5f, 76.5f)
            cubicTo(24.5f, 76.5f, 19.5f, 68.5f, 16.5f, 59.5f)
            lineTo(12.2f, 49.5f)
            cubicTo(10.0f, 44.2f, 16.2f, 39.2f, 20.8f, 43.2f)
            lineTo(30.5f, 52.0f)
            close()
        }
        scalePath(handPath, scale)

        canvas.save()
        canvas.translate(2.2f * scale, 3.0f * scale)
        canvas.drawPath(handPath, shadowPaint)
        canvas.restore()
        canvas.drawPath(handPath, haloPaint)
        canvas.drawPath(handPath, surfaceFillPaint)
        canvas.drawPath(handPath, trimPaint)

        // Subtle finger fold accents tinted softly with primary/outline
        val foldPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = ColorUtils.blendARGB(outlineBase, palette.primary, 0.45f).withAlphaCompat(140)
            style = Paint.Style.STROKE
            strokeWidth = 2.4f * scale
            strokeCap = Paint.Cap.ROUND
        }
        canvas.drawLine(41.5f * scale, 41.5f * scale, 41.5f * scale, 53f * scale, foldPaint)
        canvas.drawLine(52.0f * scale, 44.5f * scale, 52.0f * scale, 54.5f * scale, foldPaint)
        canvas.drawLine(62.0f * scale, 48.0f * scale, 62.0f * scale, 56f * scale, foldPaint)

        // Theme-colored rounded pill cuff below palm
        val cuffRect = RectF(30.5f * scale, 76.5f * scale, 64.5f * scale, 88.5f * scale)
        val cuffPath = Path().apply {
            addRoundRect(cuffRect, 6f * scale, 6f * scale, Path.Direction.CW)
        }
        canvas.drawPath(cuffPath, haloPaint)
        canvas.drawPath(cuffPath, accentPaint)
        canvas.drawPath(cuffPath, trimPaint)

        // Tiny bright clasp dot on the wristband
        val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = ColorUtils.blendARGB(Color.WHITE, secondaryTint, 0.35f)
            style = Paint.Style.FILL
        }
        canvas.drawCircle(38.5f * scale, 82.5f * scale, 2.5f * scale, dotPaint)
    }

    private fun drawGrabHand(
        canvas: Canvas,
        scale: Float,
        closedFist: Boolean,
        shadowPaint: Paint,
        haloPaint: Paint,
        surfaceFillPaint: Paint,
        trimPaint: Paint,
        accentPaint: Paint,
        secondaryTint: Int
    ) {
        val yShift = if (closedFist) 6f else 0f
        val palmPath = Path().apply {
            if (closedFist) {
                // Curled gripping fingers (compact fist)
                moveTo(27f, 34f + yShift)
                cubicTo(27f, 26f + yShift, 37f, 26f + yShift, 37f, 34f + yShift)
                cubicTo(37f, 25f + yShift, 48f, 25f + yShift, 48f, 34f + yShift)
                cubicTo(48f, 26f + yShift, 59f, 26f + yShift, 59f, 35f + yShift)
                cubicTo(59f, 28f + yShift, 69f, 29f + yShift, 69f, 38f + yShift)
                lineTo(69f, 56f + yShift)
                cubicTo(69f, 65f + yShift, 61f, 71f + yShift, 51f, 71f + yShift)
                lineTo(33f, 71f + yShift)
                cubicTo(24f, 71f + yShift, 19f, 63f + yShift, 17f, 54f + yShift)
                lineTo(15f, 47f + yShift)
                cubicTo(13.5f, 41f + yShift, 19.5f, 37f + yShift, 24f, 42f + yShift)
                lineTo(27f, 45f + yShift)
                close()
            } else {
                // Relaxed open 4-finger hover grab hand
                moveTo(26f, 25f)
                cubicTo(26f, 17.5f, 36.5f, 17.5f, 36.5f, 25f)
                lineTo(36.5f, 38f)
                cubicTo(37.5f, 15.5f, 47.5f, 15.5f, 48f, 24f)
                lineTo(48f, 38f)
                cubicTo(49f, 17.5f, 59f, 17.5f, 59.5f, 26f)
                lineTo(59.5f, 40f)
                cubicTo(60.5f, 23f, 70f, 23.5f, 70f, 31f)
                lineTo(70f, 56f)
                cubicTo(70f, 66f, 62f, 73f, 52f, 73f)
                lineTo(33f, 73f)
                cubicTo(24f, 73f, 19f, 65f, 16f, 55f)
                lineTo(12f, 45f)
                cubicTo(10f, 39.5f, 16.5f, 35.5f, 21f, 40f)
                lineTo(26f, 45f)
                close()
            }
        }
        scalePath(palmPath, scale)

        canvas.save()
        canvas.translate(2.2f * scale, 3.0f * scale)
        canvas.drawPath(palmPath, shadowPaint)
        canvas.restore()
        canvas.drawPath(palmPath, haloPaint)
        canvas.drawPath(palmPath, surfaceFillPaint)
        canvas.drawPath(palmPath, trimPaint)

        val cuffTop = (if (closedFist) 72f + yShift else 74f) * scale
        val cuffRect = RectF(30f * scale, cuffTop, 65f * scale, cuffTop + 11.5f * scale)
        val cuffPath = Path().apply {
            addRoundRect(cuffRect, 5.8f * scale, 5.8f * scale, Path.Direction.CW)
        }
        canvas.drawPath(cuffPath, haloPaint)
        canvas.drawPath(cuffPath, accentPaint)
        canvas.drawPath(cuffPath, trimPaint)

        val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = ColorUtils.blendARGB(Color.WHITE, secondaryTint, 0.35f)
            style = Paint.Style.FILL
        }
        canvas.drawCircle(38f * scale, cuffTop + 5.75f * scale, 2.3f * scale, dotPaint)
    }

    private fun buildMoveArrowsPath(scale: Float): Path {
        val path = Path().apply {
            moveTo(50f, 10f)
            lineTo(62f, 25f)
            lineTo(55f, 25f)
            lineTo(55f, 45f)
            lineTo(75f, 45f)
            lineTo(75f, 38f)
            lineTo(90f, 50f)
            lineTo(75f, 62f)
            lineTo(75f, 55f)
            lineTo(55f, 55f)
            lineTo(55f, 75f)
            lineTo(62f, 75f)
            lineTo(50f, 90f)
            lineTo(38f, 75f)
            lineTo(45f, 75f)
            lineTo(45f, 55f)
            lineTo(25f, 55f)
            lineTo(25f, 62f)
            lineTo(10f, 50f)
            lineTo(25f, 38f)
            lineTo(25f, 45f)
            lineTo(45f, 45f)
            lineTo(45f, 25f)
            lineTo(38f, 25f)
            close()
        }
        scalePath(path, scale)
        return path
    }

    private fun scalePath(path: Path, scale: Float) {
        val m = Matrix()
        m.setScale(scale, scale)
        path.transform(m)
    }

    private fun Int.withAlphaCompat(alpha: Int): Int {
        return Color.argb(alpha.coerceIn(0, 255), Color.red(this), Color.green(this), Color.blue(this))
    }
}
