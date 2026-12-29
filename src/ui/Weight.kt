package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.view.*
import android.widget.*
import java.time.LocalDate

internal fun Main.weightTrend(history: List<Pair<LocalDate, Double>>) {
    val today = LocalDate.now()
    val points = recentWeights(history, today)
    val rate = weeklyChange(points)
    val summary =
        when {
            rate == null -> "No average yet"
            kotlin.math.abs(rate) < 0.005 -> "Stable · 0 lb/wk"
            rate < 0 -> "Avg loss\n${(-rate).pretty()} lb/wk"
            else -> "Avg gain\n${rate.pretty()} lb/wk"
        }
    page.panel().apply {
        row().apply {
            label("30-day trend", 17, ink, true)
            label(summary, 15, accent, true).gravity = Gravity.END
        }
        if (points.isNotEmpty())
            put(WeightChart(this@weightTrend, points, today, palette), 8, px(150))
        if (rate == null)
            label(
                if (points.isEmpty()) "Log a weight to start your chart."
                else "Log another day to see your weekly average.",
                14,
                dim,
            )
    }
}

internal fun Main.weight(history: List<Pair<LocalDate, Double>>) {
    val current = history.find { it.first == day }
    val form = page.panel()
    form.label("Weight in pounds", 16, accent, true)
    val input = form.field("lb", number = false).bindNumber(current?.second, 2)
    restored?.weight?.let { input.setText(it) }
    pageDraft = { it.weight = input.draftText() }
    form.action(if (current == null) "Save weight" else "Update weight", true) {
        val w = input.num(2)
        if (w == null || w <= 0) toast("Enter a positive weight with up to two decimals")
        else {
            db.saveWeight(day, w)
            show()
        }
    }
    if (current != null)
        form.action("Remove weigh-in") {
            confirm("Delete weight for $day?", "Delete") {
                db.deleteWeight(day)
                show()
            }
        }
    if (history.size >= 2) {
        val points = history.take(30).reversed()
        val change = page.panel()
        val diff = points.last().second - points.first().second
        change.label(
            "${if(diff>0)"+" else ""}${diff.pretty()} lb  ·  last ${points.size} entries",
            17,
            accent,
            true,
        )
        change.label("${points.first().first}   →   ${points.last().first}", 13, dim)
    }
    page.label("History", 18, ink, true)
    history.forEach { (date, w) ->
        page.action("$date     ·     ${w.pretty()} lb") {
            day = date
            show()
        }
    }
}
