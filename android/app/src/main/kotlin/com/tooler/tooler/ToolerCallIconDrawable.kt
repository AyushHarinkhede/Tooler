package com.tooler.tooler

import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.drawable.Drawable

/**
 * Crisp custom Canvas vector drawables for ToolerFakeCallActivity
 * (Zero emoji, crisp at any density, tintable dynamically).
 */
class ToolerCallIconDrawable(
    private val kind: Kind,
    private val color: Int,
    private val strokeWidthDp: Float = 2.1f
) : Drawable() {

    enum class Kind {
        PHONE_ANSWER,
        PHONE_HANGUP,
        MIC,
        MIC_OFF,
        SPEAKER,
        KEYPAD,
        PAUSE_HOLD,
        RECORD_DOT,
        BLUETOOTH,
        ADD_CALL,
        NOTES,
        MESSAGE,
        ALARM,
        MORE_GRID,
        VIDEO,
        BACKSPACE,
        CHEVRON_RIGHT
    }

    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
    }

    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        if (w <= 0f || h <= 0f) return

        val s = minOf(w, h)
        val ox = b.left + (w - s) / 2f
        val oy = b.top + (h - s) / 2f

        strokePaint.color = color
        strokePaint.strokeWidth = s * (strokeWidthDp / 24f)
        fillPaint.color = color

        canvas.save()
        canvas.translate(ox, oy)
        val u = s / 24f

        when (kind) {
            Kind.PHONE_ANSWER -> drawHandset(canvas, u, rotatedHangup = false)
            Kind.PHONE_HANGUP -> drawHandset(canvas, u, rotatedHangup = true)
            Kind.MIC -> drawMic(canvas, u, muted = false)
            Kind.MIC_OFF -> drawMic(canvas, u, muted = true)
            Kind.SPEAKER -> drawSpeaker(canvas, u)
            Kind.KEYPAD -> drawKeypad(canvas, u)
            Kind.PAUSE_HOLD -> drawPause(canvas, u)
            Kind.RECORD_DOT -> drawRecord(canvas, u)
            Kind.BLUETOOTH -> drawBluetooth(canvas, u)
            Kind.ADD_CALL -> drawAddCall(canvas, u)
            Kind.NOTES -> drawNotes(canvas, u)
            Kind.MESSAGE -> drawMessage(canvas, u)
            Kind.ALARM -> drawAlarm(canvas, u)
            Kind.MORE_GRID -> drawMoreGrid(canvas, u)
            Kind.VIDEO -> drawVideo(canvas, u)
            Kind.BACKSPACE -> drawBackspace(canvas, u)
            Kind.CHEVRON_RIGHT -> drawChevronRight(canvas, u)
        }

        canvas.restore()
    }

    private fun drawHandset(canvas: Canvas, u: Float, rotatedHangup: Boolean) {
        canvas.save()
        if (rotatedHangup) {
            canvas.rotate(135f, 12f * u, 12f * u)
        }
        val path = Path().apply {
            moveTo(6.6f * u, 10.8f * u)
            cubicTo(8.0f * u, 13.6f * u, 10.4f * u, 16.0f * u, 13.2f * u, 17.4f * u)
            lineTo(15.4f * u, 15.2f * u)
            cubicTo(15.7f * u, 14.9f * u, 16.1f * u, 14.8f * u, 16.5f * u, 14.95f * u)
            cubicTo(17.6f * u, 15.3f * u, 18.8f * u, 15.5f * u, 20.0f * u, 15.5f * u)
            cubicTo(20.55f * u, 15.5f * u, 21.0f * u, 15.95f * u, 21.0f * u, 16.5f * u)
            lineTo(21.0f * u, 20.0f * u)
            cubicTo(21.0f * u, 20.55f * u, 20.55f * u, 21.0f * u, 20.0f * u, 21.0f * u)
            cubicTo(10.6f * u, 21.0f * u, 3.0f * u, 13.4f * u, 3.0f * u, 4.0f * u)
            cubicTo(3.0f * u, 3.45f * u, 3.45f * u, 3.0f * u, 4.0f * u, 3.0f * u)
            lineTo(7.5f * u, 3.0f * u)
            cubicTo(8.05f * u, 3.0f * u, 8.5f * u, 3.45f * u, 8.5f * u, 4.0f * u)
            cubicTo(8.5f * u, 5.25f * u, 8.7f * u, 6.45f * u, 9.05f * u, 7.55f * u)
            cubicTo(9.18f * u, 7.95f * u, 9.08f * u, 8.35f * u, 8.8f * u, 8.6f * u)
            close()
        }
        canvas.drawPath(path, fillPaint)
        canvas.restore()
    }

    private fun drawMic(canvas: Canvas, u: Float, muted: Boolean) {
        val rect = RectF(9f * u, 3f * u, 15f * u, 13f * u)
        canvas.drawRoundRect(rect, 3f * u, 3f * u, strokePaint)
        val arc = RectF(6f * u, 6f * u, 18f * u, 17f * u)
        canvas.drawArc(arc, 0f, 180f, false, strokePaint)
        canvas.drawLine(12f * u, 17f * u, 12f * u, 21f * u, strokePaint)
        canvas.drawLine(8.5f * u, 21f * u, 15.5f * u, 21f * u, strokePaint)
        if (muted) {
            canvas.drawLine(4.5f * u, 4.5f * u, 19.5f * u, 19.5f * u, strokePaint)
        }
    }

    private fun drawSpeaker(canvas: Canvas, u: Float) {
        val body = Path().apply {
            moveTo(4f * u, 9.5f * u)
            lineTo(8.5f * u, 9.5f * u)
            lineTo(13.5f * u, 5f * u)
            lineTo(13.5f * u, 19f * u)
            lineTo(8.5f * u, 14.5f * u)
            lineTo(4f * u, 14.5f * u)
            close()
        }
        canvas.drawPath(body, strokePaint)
        canvas.drawArc(RectF(12.5f * u, 8f * u, 17.5f * u, 16f * u), -50f, 100f, false, strokePaint)
        canvas.drawArc(RectF(11.5f * u, 5.5f * u, 20.5f * u, 18.5f * u), -50f, 100f, false, strokePaint)
    }

    private fun drawKeypad(canvas: Canvas, u: Float) {
        val xs = floatArrayOf(6.5f, 12f, 17.5f)
        val ys = floatArrayOf(5f, 10f, 15f)
        for (y in ys) {
            for (x in xs) {
                canvas.drawCircle(x * u, y * u, 1.45f * u, fillPaint)
            }
        }
        canvas.drawCircle(12f * u, 19.8f * u, 1.45f * u, fillPaint)
    }

    private fun drawPause(canvas: Canvas, u: Float) {
        canvas.drawRoundRect(RectF(6.5f * u, 5f * u, 10.2f * u, 19f * u), 1.5f * u, 1.5f * u, fillPaint)
        canvas.drawRoundRect(RectF(13.8f * u, 5f * u, 17.5f * u, 19f * u), 1.5f * u, 1.5f * u, fillPaint)
    }

    private fun drawRecord(canvas: Canvas, u: Float) {
        canvas.drawCircle(12f * u, 12f * u, 7.5f * u, strokePaint)
        canvas.drawCircle(12f * u, 12f * u, 3.6f * u, fillPaint)
    }

    private fun drawBluetooth(canvas: Canvas, u: Float) {
        val p = Path().apply {
            moveTo(7f * u, 7.5f * u)
            lineTo(17f * u, 16.5f * u)
            lineTo(12f * u, 21f * u)
            lineTo(12f * u, 3f * u)
            lineTo(17f * u, 7.5f * u)
            lineTo(7f * u, 16.5f * u)
        }
        canvas.drawPath(p, strokePaint)
    }

    private fun drawAddCall(canvas: Canvas, u: Float) {
        canvas.drawLine(12f * u, 5f * u, 12f * u, 19f * u, strokePaint)
        canvas.drawLine(5f * u, 12f * u, 19f * u, 12f * u, strokePaint)
    }

    private fun drawNotes(canvas: Canvas, u: Float) {
        canvas.drawRoundRect(RectF(5f * u, 3.5f * u, 19f * u, 20.5f * u), 2.5f * u, 2.5f * u, strokePaint)
        canvas.drawLine(8.5f * u, 8.5f * u, 15.5f * u, 8.5f * u, strokePaint)
        canvas.drawLine(8.5f * u, 12.5f * u, 15.5f * u, 12.5f * u, strokePaint)
        canvas.drawLine(8.5f * u, 16.5f * u, 13f * u, 16.5f * u, strokePaint)
    }

    private fun drawMessage(canvas: Canvas, u: Float) {
        val p = Path().apply {
            moveTo(4f * u, 5.5f * u)
            lineTo(20f * u, 5.5f * u)
            lineTo(20f * u, 16.5f * u)
            lineTo(9f * u, 16.5f * u)
            lineTo(4.5f * u, 20f * u)
            lineTo(4.5f * u, 16.5f * u)
            lineTo(4f * u, 16.5f * u)
            close()
        }
        canvas.drawPath(p, strokePaint)
    }

    private fun drawAlarm(canvas: Canvas, u: Float) {
        canvas.drawCircle(12f * u, 13f * u, 7.5f * u, strokePaint)
        canvas.drawLine(12f * u, 9.5f * u, 12f * u, 13.5f * u, strokePaint)
        canvas.drawLine(12f * u, 13.5f * u, 15f * u, 15f * u, strokePaint)
        canvas.drawLine(5f * u, 4.5f * u, 8f * u, 6.5f * u, strokePaint)
        canvas.drawLine(19f * u, 4.5f * u, 16f * u, 6.5f * u, strokePaint)
    }

    private fun drawMoreGrid(canvas: Canvas, u: Float) {
        canvas.drawCircle(6f * u, 12f * u, 1.7f * u, fillPaint)
        canvas.drawCircle(12f * u, 12f * u, 1.7f * u, fillPaint)
        canvas.drawCircle(18f * u, 12f * u, 1.7f * u, fillPaint)
    }

    private fun drawVideo(canvas: Canvas, u: Float) {
        canvas.drawRoundRect(RectF(3.5f * u, 6.5f * u, 15.5f * u, 17.5f * u), 2.5f * u, 2.5f * u, strokePaint)
        val tri = Path().apply {
            moveTo(15.5f * u, 10f * u)
            lineTo(20.8f * u, 7f * u)
            lineTo(20.8f * u, 17f * u)
            lineTo(15.5f * u, 14f * u)
            close()
        }
        canvas.drawPath(tri, strokePaint)
    }

    private fun drawBackspace(canvas: Canvas, u: Float) {
        val p = Path().apply {
            moveTo(9f * u, 6f * u)
            lineTo(20.5f * u, 6f * u)
            lineTo(20.5f * u, 18f * u)
            lineTo(9f * u, 18f * u)
            lineTo(3.5f * u, 12f * u)
            close()
        }
        canvas.drawPath(p, strokePaint)
        canvas.drawLine(12f * u, 9.5f * u, 16.5f * u, 14.5f * u, strokePaint)
        canvas.drawLine(16.5f * u, 9.5f * u, 12f * u, 14.5f * u, strokePaint)
    }

    private fun drawChevronRight(canvas: Canvas, u: Float) {
        val p = Path().apply {
            moveTo(9f * u, 6f * u)
            lineTo(15.5f * u, 12f * u)
            lineTo(9f * u, 18f * u)
        }
        canvas.drawPath(p, strokePaint)
    }

    override fun setAlpha(alpha: Int) {
        strokePaint.alpha = alpha
        fillPaint.alpha = alpha
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        strokePaint.colorFilter = colorFilter
        fillPaint.colorFilter = colorFilter
    }

    @Suppress("DEPRECATION")
    override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
}
