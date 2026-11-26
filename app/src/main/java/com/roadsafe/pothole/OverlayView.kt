package com.roadsafe.pothole

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.util.AttributeSet
import android.view.View
import kotlin.math.max

class OverlayView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null
) : View(context, attrs) {

    private var detections: List<Detection> = emptyList()
    private var frameW = 1
    private var frameH = 1
    private var inferenceMs = 0L
    private var fps = 0f
    private var backend = "CPU"

    private val boxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.parseColor("#00E676")
        style = Paint.Style.STROKE
        strokeWidth = 6f
    }

    private val labelBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.parseColor("#00E676")
        style = Paint.Style.FILL
    }

    private val labelTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.BLACK
        textSize = 36f
        isFakeBoldText = true
    }

    private val hudBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(170, 0, 0, 0)
        style = Paint.Style.FILL
    }

    private val hudTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        textSize = 38f
        isFakeBoldText = true
    }

    private val boxRect = RectF()
    private val labelRect = RectF()

    fun update(
        results: List<Detection>,
        imageWidth: Int,
        imageHeight: Int,
        latencyMs: Long,
        currentFps: Float,
        runtimeBackend: String
    ) {
        detections = results
        frameW = max(1, imageWidth)
        frameH = max(1, imageHeight)
        inferenceMs = latencyMs
        fps = currentFps
        backend = runtimeBackend
        postInvalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)

        val viewW = width.toFloat()
        val viewH = height.toFloat()
        // Match PreviewView FILL_CENTER (center-crop) scaling
        val scale = max(viewW / frameW, viewH / frameH)
        val dx = (viewW - frameW * scale) / 2f
        val dy = (viewH - frameH * scale) / 2f

        for (det in detections) {
            val l = det.x1 * frameW * scale + dx
            val t = det.y1 * frameH * scale + dy
            val r = det.x2 * frameW * scale + dx
            val b = det.y2 * frameH * scale + dy
            boxRect.set(l, t, r, b)
            canvas.drawRect(boxRect, boxPaint)

            val label = "pothole ${(det.score * 100).toInt()}%"
            val textW = labelTextPaint.measureText(label)
            val textH = 44f
            val labelTop = (t - textH).coerceAtLeast(0f)
            labelRect.set(l, labelTop, l + textW + 18f, labelTop + textH)
            canvas.drawRect(labelRect, labelBgPaint)
            canvas.drawText(label, l + 9f, labelTop + 33f, labelTextPaint)
        }

        val hud = String.format("%d ms | %.1f FPS | %s | det: %d", inferenceMs, fps, backend, detections.size)
        val hudW = hudTextPaint.measureText(hud) + 32f
        canvas.drawRoundRect(24f, 64f, 24f + hudW, 132f, 16f, 16f, hudBgPaint)
        canvas.drawText(hud, 40f, 111f, hudTextPaint)
    }
}
