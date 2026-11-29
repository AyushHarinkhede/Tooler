package com.tooler.tooler

import android.app.Activity
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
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
 * TOOLER BUILT-IN UI-MATCHED HARDWARE MOUSE POINTER ENGINE (API 24+)
 * ---------------------------------------------------------------------------
 * Intercepts Flutter's `MouseCursorChannel` inside Tooler Activities so any
 * connected USB / Bluetooth mouse renders Tooler's own UI-themed custom
 * stationery pointers (`arrow`, `hand`, `block`, `type`) purely inside Tooler,
 * while automatically reverting to Android's normal OS pointer outside Tooler.
 */
class ToolerMousePointerManager(private val context: Context) {

    data class ThemePalette(
        val primary: Int = 0xFF7C3AED.toInt(),
        val cardBg: Int = 0xFFFFFFFF.toInt(),
        val bg: Int = 0xFFF8F9FA.toInt(),
        val text: Int = 0xFF1A1A1A.toInt(),
        val border: Int = 0xFFE2E8F0.toInt(),
        val crimson: Int = 0xFFE11D48.toInt(),
        val isDark: Boolean = false
    ) {
        fun signature(): Long {
            var h = primary.toLong()
            h = h * 31L + cardBg.toLong()
            h = h * 31L + text.toLong()
            h = h * 31L + crimson.toLong()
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
        val next = ThemePalette(
            primary = (args["primary"] as? Number)?.toInt() ?: palette.primary,
            cardBg = (args["cardBg"] as? Number)?.toInt() ?: palette.cardBg,
            bg = (args["bg"] as? Number)?.toInt() ?: palette.bg,
            text = (args["text"] as? Number)?.toInt() ?: palette.text,
            border = (args["border"] as? Number)?.toInt() ?: palette.border,
            crimson = (args["crimson"] as? Number)?.toInt() ?: palette.crimson,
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
            "", "basic", "help", "contextMenu", "precise" -> "arrow"
            "click", "grab", "alias", "copy" -> "hand"
            "grabbing" -> "grabbing"
            "forbidden", "noDrop" -> "block"
            "wait" -> "block"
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

        val density = context.resources.displayMetrics.density.coerceIn(1.5f, 3.2f)
        val sizePx = (26f * density).roundToInt().coerceIn(48, 84)
        val scale = sizePx / 64f
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)

        val bodyColor = ColorUtils.blendARGB(palette.cardBg, palette.primary, if (palette.isDark) 0.18f else 0.08f)
        val outlineColor = palette.text
        val accentColor = palette.primary
        val blockColor = palette.crimson

        val shadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (palette.isDark) Color.argb(135, 0, 0, 0) else Color.argb(72, 15, 23, 42)
            style = Paint.Style.FILL
            maskFilter = BlurMaskFilter(2.2f * scale, BlurMaskFilter.Blur.NORMAL)
        }
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = bodyColor
            style = Paint.Style.FILL
        }
        val outlinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = outlineColor
            style = Paint.Style.STROKE
            strokeWidth = 2.6f * scale
            strokeJoin = Paint.Join.ROUND
            strokeCap = Paint.Cap.ROUND
        }
        val accentPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = accentColor
            style = Paint.Style.FILL
        }

        var hotX = 6f * scale
        var hotY = 5f * scale

        when (kind) {
            "hand", "grabbing" -> {
                val tuck = if (kind == "grabbing") 7f else 0f
                hotX = 22f * scale
                hotY = (6f + tuck) * scale

                val handPath = Path().apply {
                    // Index finger extending upward cleanly (tucks slightly in grabbing)
                    moveTo(19f, 8f + tuck)
                    cubicTo(19f, 4.2f + tuck, 25f, 4.2f + tuck, 25f, 8f + tuck)
                    lineTo(25f, 22f)
                    // Middle, ring, pinky knuckles
                    cubicTo(26.5f, 20f, 31.5f, 20.5f, 31.5f, 24f)
                    lineTo(31.5f, 26f)
                    cubicTo(33f, 24.5f, 37.5f, 25f, 37.5f, 28.5f)
                    lineTo(37.5f, 30f)
                    cubicTo(39f, 28.8f, 43f, 29.8f, 43f, 33f)
                    lineTo(43f, 41.5f)
                    cubicTo(43f, 47.5f, 38f, 51f, 32f, 51f)
                    lineTo(20f, 51f)
                    cubicTo(14.5f, 51f, 11.5f, 45.5f, 9.5f, 40f)
                    lineTo(7f, 34f)
                    cubicTo(5.6f, 30.8f, 9.5f, 28f, 12.2f, 30.2f)
                    lineTo(19f, 35.5f)
                    close()
                }
                scalePath(handPath, scale)

                drawWithShadow(canvas, handPath, shadowPaint, fillPaint, outlinePaint, scale)

                // Wrist cuff bar tinted in active Tooler primary accent
                val cuffPath = Path().apply {
                    addRoundRect(19f * scale, 49.5f * scale, 39.5f * scale, 56f * scale, 3.2f * scale, 3.2f * scale, Path.Direction.CW)
                }
                canvas.drawPath(cuffPath, accentPaint)
                canvas.drawPath(cuffPath, outlinePaint)

                // Subtle finger crease accents
                val creasePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = accentColor.withAlphaCompat(200)
                    style = Paint.Style.STROKE
                    strokeWidth = 2.0f * scale
                    strokeCap = Paint.Cap.ROUND
                }
                canvas.drawLine(25.5f * scale, 26f * scale, 25.5f * scale, 34f * scale, creasePaint)
                canvas.drawLine(31.5f * scale, 28f * scale, 31.5f * scale, 36f * scale, creasePaint)
                canvas.drawLine(37.5f * scale, 31f * scale, 37.5f * scale, 37.5f * scale, creasePaint)
            }

            "block" -> {
                hotX = 7f * scale
                hotY = 6f * scale

                // Crisp mini stationery arrow top-left
                val miniArrow = Path().apply {
                    moveTo(7f, 6f)
                    lineTo(7f, 34f)
                    lineTo(14.5f, 27.5f)
                    lineTo(19.5f, 37.5f)
                    lineTo(24f, 35.5f)
                    lineTo(19f, 25.5f)
                    lineTo(28f, 24.5f)
                    close()
                }
                scalePath(miniArrow, scale)
                drawWithShadow(canvas, miniArrow, shadowPaint, fillPaint, outlinePaint, scale)

                // Prohibited badge bottom-right (crimson ring + slash over card disc)
                val cx = 42f * scale
                val cy = 42f * scale
                val r = 14f * scale
                canvas.drawCircle(cx + 1.4f * scale, cy + 1.8f * scale, r, shadowPaint)
                val badgeFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = palette.cardBg
                    style = Paint.Style.FILL
                }
                canvas.drawCircle(cx, cy, r, badgeFill)
                val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = blockColor
                    style = Paint.Style.STROKE
                    strokeWidth = 3.8f * scale
                }
                canvas.drawCircle(cx, cy, r - 1.5f * scale, ringPaint)
                val slashOffset = r * 0.56f
                val slashPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = blockColor
                    style = Paint.Style.STROKE
                    strokeWidth = 3.6f * scale
                    strokeCap = Paint.Cap.ROUND
                }
                canvas.drawLine(cx - slashOffset, cy - slashOffset, cx + slashOffset, cy + slashOffset, slashPaint)
            }

            "type", "verticalType" -> {
                hotX = sizePx * 0.5f
                hotY = sizePx * 0.5f

                if (kind == "verticalType") {
                    canvas.save()
                    canvas.rotate(90f, hotX, hotY)
                }

                val haloPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = palette.cardBg.withAlphaCompat(225)
                    style = Paint.Style.STROKE
                    strokeWidth = 5.4f * scale
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                }
                val stemPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = outlineColor
                    style = Paint.Style.STROKE
                    strokeWidth = 2.6f * scale
                    strokeCap = Paint.Cap.ROUND
                }
                val serifPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = accentColor
                    style = Paint.Style.STROKE
                    strokeWidth = 3.0f * scale
                    strokeCap = Paint.Cap.ROUND
                }

                val cx = 32f * scale
                val topY = 12f * scale
                val botY = 52f * scale
                val serifW = 9f * scale

                // Protective contrast halo behind the entire I-beam
                canvas.drawLine(cx - serifW, topY, cx + serifW, topY, haloPaint)
                canvas.drawLine(cx, topY, cx, botY, haloPaint)
                canvas.drawLine(cx - serifW, botY, cx + serifW, botY, haloPaint)

                // Ink stem & Tooler primary serifs
                canvas.drawLine(cx, topY, cx, botY, stemPaint)
                canvas.drawLine(cx - serifW, topY, cx + serifW, topY, serifPaint)
                canvas.drawLine(cx - serifW, botY, cx + serifW, botY, serifPaint)
                canvas.drawCircle(cx, 32f * scale, 2.5f * scale, accentPaint)

                if (kind == "verticalType") {
                    canvas.restore()
                }
            }

            "move", "resizeH", "resizeV", "resizeDiagNW", "resizeDiagNE" -> {
                hotX = sizePx * 0.5f
                hotY = sizePx * 0.5f
                if (kind == "move") {
                    val cross = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = outlineColor
                        style = Paint.Style.STROKE
                        strokeWidth = 2.6f * scale
                        strokeCap = Paint.Cap.ROUND
                    }
                    val halo = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = palette.cardBg
                        style = Paint.Style.STROKE
                        strokeWidth = 5.2f * scale
                        strokeCap = Paint.Cap.ROUND
                    }
                    canvas.drawLine(14f * scale, 32f * scale, 50f * scale, 32f * scale, halo)
                    canvas.drawLine(32f * scale, 14f * scale, 32f * scale, 50f * scale, halo)
                    canvas.drawLine(14f * scale, 32f * scale, 50f * scale, 32f * scale, cross)
                    canvas.drawLine(32f * scale, 14f * scale, 32f * scale, 50f * scale, cross)
                    canvas.drawCircle(32f * scale, 32f * scale, 4.5f * scale, accentPaint)
                    canvas.drawCircle(32f * scale, 32f * scale, 4.5f * scale, outlinePaint)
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
                        moveTo(10f, 32f)
                        lineTo(20f, 23f)
                        lineTo(20f, 29f)
                        lineTo(44f, 29f)
                        lineTo(44f, 23f)
                        lineTo(54f, 32f)
                        lineTo(44f, 41f)
                        lineTo(44f, 35f)
                        lineTo(20f, 35f)
                        lineTo(20f, 41f)
                        close()
                    }
                    scalePath(dblArrow, scale)
                    drawWithShadow(canvas, dblArrow, shadowPaint, fillPaint, outlinePaint, scale)
                    canvas.drawCircle(32f * scale, 32f * scale, 3.0f * scale, accentPaint)
                    canvas.restore()
                }
            }

            else -> {
                // Tooler Stationery Slanted Arrow Pointer (with accent tail badge)
                hotX = 8f * scale
                hotY = 6f * scale

                val arrowPath = Path().apply {
                    moveTo(8f, 6f)
                    lineTo(8f, 47f)
                    lineTo(18.5f, 37.5f)
                    lineTo(26f, 52.5f)
                    cubicTo(27.2f, 54.6f, 32f, 52.6f, 31f, 50f)
                    lineTo(23.8f, 35.2f)
                    lineTo(37.5f, 34f)
                    close()
                }
                scalePath(arrowPath, scale)
                drawWithShadow(canvas, arrowPath, shadowPaint, fillPaint, outlinePaint, scale)

                // Tooler primary accent diamond inside arrow belly (pure UI signature)
                val accentNib = Path().apply {
                    moveTo(13.5f, 18.5f)
                    lineTo(22.5f, 29.5f)
                    lineTo(15.5f, 30.8f)
                    close()
                }
                scalePath(accentNib, scale)
                canvas.drawPath(accentNib, accentPaint)
            }
        }

        return PointerIcon.create(bmp, hotX.coerceIn(0f, (sizePx - 1).toFloat()), hotY.coerceIn(0f, (sizePx - 1).toFloat()))
    }

    private fun scalePath(path: Path, scale: Float) {
        val m = Matrix()
        m.setScale(scale, scale)
        path.transform(m)
    }

    private fun drawWithShadow(
        canvas: Canvas,
        path: Path,
        shadowPaint: Paint,
        fillPaint: Paint,
        outlinePaint: Paint,
        scale: Float
    ) {
        canvas.save()
        canvas.translate(1.5f * scale, 2.0f * scale)
        canvas.drawPath(path, shadowPaint)
        canvas.restore()
        canvas.drawPath(path, fillPaint)
        canvas.drawPath(path, outlinePaint)
    }

    private fun Int.withAlphaCompat(alpha: Int): Int {
        return Color.argb(alpha.coerceIn(0, 255), Color.red(this), Color.green(this), Color.blue(this))
    }
}
