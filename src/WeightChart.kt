package dev.koolaid.macrotracker.rewrite

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.view.View
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

class WeightChart(context: Context, private val points: List<Pair<LocalDate, Double>>,
                  today: LocalDate, private val palette: Meadow) : View(context) {
    private val start = today.minusDays(TREND_DAYS - 1L)
    private val dates = DateTimeFormatter.ofPattern("MMM d", Locale.US)
    private val dp = resources.displayMetrics.density
    private val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = 12 * resources.displayMetrics.scaledDensity
    }
    private val low = points.minOf { it.second }
    private val high = points.maxOf { it.second }
    private val mid = (high + low) / 2
    private val range = (high - low).coerceAtLeast(1.0)
    private val labels = listOf(mid + range / 2, mid, mid - range / 2).map { it.pretty() }

    init {
        contentDescription = "Weight in pounds. " + points.joinToString(", ") {
            "${it.first.format(dates)} ${it.second.pretty()}"
        }
    }

    override fun onDraw(canvas: Canvas) {
        val left = labels.maxOf { pen.measureText(it) } + 10 * dp
        val right = width - 6 * dp
        val top = pen.textSize
        val bottom = height - pen.textSize * 2
        val center = (bottom + top) / 2
        pen.strokeWidth = dp
        labels.forEachIndexed { i, label ->
            val y = top + (bottom - top) * i / 2
            pen.color = palette.divider
            canvas.drawLine(left, y, right, y, pen)
            pen.color = palette.dim
            canvas.drawText(label, 0f, y - (pen.ascent() + pen.descent()) / 2, pen)
        }
        val baseline = height - pen.descent()
        canvas.drawText(start.format(dates), left, baseline, pen)
        canvas.drawText("Today", right - pen.measureText("Today"), baseline, pen)

        pen.strokeWidth = 2 * dp
        pen.color = palette.labels[1]
        var prevX = 0f
        var prevY = 0f
        points.forEachIndexed { i, (date, weight) ->
            val x = left + (right - left) * (date.toEpochDay() - start.toEpochDay()) / (TREND_DAYS - 1)
            val y = center - (bottom - top) * ((weight - mid) / range).toFloat()
            if (i > 0) canvas.drawLine(prevX, prevY, x, y, pen)
            if (i == points.lastIndex) pen.color = palette.gold
            canvas.drawCircle(x, y, (if (i == points.lastIndex) 4 else 2) * dp, pen)
            prevX = x
            prevY = y
        }
    }
}