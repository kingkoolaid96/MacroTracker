package dev.koolaid.macrotracker.rewrite

import android.text.InputType
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.LinearLayout
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject

// Slot 5 is the legacy list of untargeted nutrients, not an editable number.
private val goalSlots = names.indices.toList() + listOf(6, 7)

internal class GoalValues(initial: String?) {
    private val row = initial?.let { JSONArray(it) }
    private val original = goalSlots.associateWith { i ->
        when {
            row == null -> defaults.getOrNull(i)
            i in 1..4 && i.toString() in row.getString(5) -> null
            !row.isNull(i) -> row.getString(i)
            i == 0 || (row.length() == 6 && i in 1..4) -> defaults[i]
            else -> null
        }
    }

    operator fun get(i: Int) = original[i]?.toDouble()

    private fun parse(i: Int, text: String): Double? {
        val magnitude = if (i == 7 && text.firstOrNull() in listOf('+', '-')) text.drop(1) else text
        val value = numericValue(magnitude, null, if (i >= 6) 2 else 0) ?: return null
        return if (text.startsWith('-')) -value else value
    }

    fun invalid(edits: Map<Int, String>) = goalSlots.firstOrNull { i ->
        val text = edits[i] ?: return@firstOrNull false
        if (text.isEmpty()) return@firstOrNull i == 0
        val value = parse(i, text)
        value == null || (i != 7 && value <= 0)
    }

    // Preserve untouched strings, including precision not shown in the controls.
    fun encode(edits: Map<Int, String>): String {
        require(invalid(edits) == null)
        val result = JSONArray()
        for (i in goalSlots) {
            if (i == 6) result.put((1..4).filter { result.isNull(it) }.joinToString(""))
            val text = edits[i]
            val value = when {
                text == null -> original[i]
                text.isEmpty() -> null
                else -> text.replace(',', '.').toBigDecimal().stripTrailingZeros().toPlainString()
            }
            result.put(value ?: JSONObject.NULL)
        }
        return result.toString()
    }
}

internal class GoalConfirmation(private val replacing: Boolean) {
    private var pending: String? = null

    fun ready(value: String): Boolean {
        if (!replacing || value == pending) return true
        pending = value
        return false
    }
}

internal class GoalFields(val goals: GoalValues) {
    val inputs = mutableMapOf<Int, EditText>()

    fun draft() = inputs.mapValues { it.value.draftText() }

    fun validated(): String? {
        val edits = inputs.filterValues { it.draftText() != null }.mapValues { it.value.str() }
        val bad = goals.invalid(edits) ?: return goals.encode(edits)
        inputs.getValue(bad).apply {
            requestFocus()
            error = when (bad) {
                6 -> "Enter positive pounds, up to two decimals"
                7 -> "Enter a weekly change, up to two decimals"
                else -> "Enter a positive whole number"
            }
        }
        return null
    }
}

internal fun Main.goalWeights(content: LinearLayout, fields: GoalFields) {
    for (i in 6..7) {
        val caption = if (i == 6) "Target weight (lb)" else "Weekly change (lb)"
        content.label(caption, 15, ink, true)
        fields.inputs[i] = content.field("Optional", number = false).bindNumber(fields.goals[i], 2).apply {
            contentDescription = caption
            if (i == 7) setRawInputType(inputType or InputType.TYPE_NUMBER_FLAG_SIGNED)
        }
    }
    content.label("Use a negative change for loss, positive for gain or 0 to maintain.", 13, dim)
}

internal fun Main.goalForm(
    content: LinearLayout,
    day: LocalDate,
    initial: String?,
    replacing: Boolean,
    cancel: () -> Unit,
    save: (String) -> Unit,
) {
    val fields = GoalFields(GoalValues(initial))
    val confirmation = GoalConfirmation(replacing)
    content.label("Goals from $day until the next change", 16, ink, true)
    for (i in names.indices) {
        val caption = if (i == 0) "Calories (kcal)" else "${names[i]} (g)"
        fields.inputs[i] = content.numberRow(caption, if (i == 0) "Required" else "None", fields.goals[i])
    }
    goalWeights(content, fields)
    fields.inputs.values.forEach {
        it.isSaveEnabled = false
        it.imeOptions = it.imeOptions or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
    }
    val submit = content.action("Save goals", true) {}
    submit.setOnClickListener {
        if (!submit.isAttachedToWindow) return@setOnClickListener
        val value = fields.validated() ?: return@setOnClickListener
        if (confirmation.ready(value)) save(value)
        else submit.text = "Confirm replacement for $day"
    }
    content.action("Cancel") { if (content.isAttachedToWindow) cancel() }
}
