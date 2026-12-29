package dev.koolaid.macrotracker.rewrite

import java.math.BigDecimal
import java.math.RoundingMode

// Format only at display boundaries, never before summing or scaling a portion.
fun Double.displayNumber(decimals: Int = 0): String {
    if (!isFinite()) return "—"
    val truncated = BigDecimal.valueOf(this).setScale(decimals, RoundingMode.DOWN)
    if (truncated.signum() == 0 && this != 0.0) {
        val limit = if (decimals == 0) "1" else "0.01"
        return if (this < 0) ">-$limit" else "<$limit"
    }
    return truncated.stripTrailingZeros().toPlainString()
}

fun Double.pretty() = displayNumber(2)

fun Food.portionLabel() = amount.displayNumber(if (unit == 0) 0 else 2) + " " + units[unit]

fun Food.entryLabel(onMacro: (index: Int, start: Int, end: Int) -> Unit = { _, _, _ -> }) =
    buildString {
        append(portionLabel()).append(" · ")
        for (i in 1..3) {
            if (i > 1) append(" / ")
            val start = length
            append(value(i)?.displayNumber() ?: "—").append('\u00A0').append(names[i].first())
            onMacro(i, start, length)
        }
    }

private val wholeInput = Regex("[0-9]+")
private val fractionalInput = Regex("[0-9]+(?:[.,][0-9]{0,2})?|[.,][0-9]{1,2}")

// original is cleared at the first user edit, even if they type the same visible digits.
fun numericValue(text: String, original: Double?, places: Int = 0): Double? {
    if (original != null) return original
    val pattern = if (places == 0) wholeInput else fractionalInput
    if (!pattern.matches(text)) return null
    return text.replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() }
}
