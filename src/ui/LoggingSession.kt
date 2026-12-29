package dev.koolaid.macrotracker.rewrite

import java.time.LocalDate

/** Summary for the current Add food visit. Totals stay unrounded until display. */
internal class LoggingSession(private var day: LocalDate, count: Int = 0, kcal: Double = 0.0) {
    var count = count
        private set

    var kcal = kcal
        private set

    fun navigate(date: LocalDate, stayingInAddFood: Boolean) {
        if (stayingInAddFood && date == day) return
        day = date
        count = 0
        kcal = 0.0
    }

    fun record(calories: Double) {
        count++
        kcal += calories
    }
}
