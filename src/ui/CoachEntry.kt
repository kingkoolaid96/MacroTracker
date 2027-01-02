package dev.koolaid.macrotracker.rewrite

import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.ScrollView
import java.time.LocalDate
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

private fun entryRecord(id: String, data: JSONArray): Pair<String, String> {
    val value = data.toString()
    require(SyncWire.valid(id, value)) { "Check the date and entry length." }
    return id to value
}

internal fun coachWeightRecord(day: LocalDate, text: String): Pair<String, String> {
    val pounds = numericValue(text, null, 2)
    require(pounds != null && pounds > 0) { "Enter a positive weight with up to two decimals." }
    return entryRecord("weight:$day", JSONArray().put(pounds.toString()))
}

internal fun coachFoodRecord(
    day: LocalDate,
    title: String,
    meal: String,
    basis: String,
    amount: String,
    unit: Int,
    nutrients: List<String>,
): Pair<String, String> {
    require(title.isNotBlank()) { "Name this food." }
    require(unit in units.indices && nutrients.size == names.size)
    val portion = numericValue(amount, null, if (unit == 0) 0 else 2)
    require(portion != null && portion > 0) {
        if (unit == 0) "Enter a positive whole number of grams."
        else "Enter a positive amount with up to two decimals."
    }
    val grams = numericValue(basis, null)
    require(grams != null && grams > 0) { "Enter positive whole grams per serving." }
    val scale = factor(portion, unit, grams)
    val data = JSONArray().put(day.toString()).put(title).put(meal)
        .put(grams.toString()).put(portion.toString()).put(unit.toString())
    nutrients.forEachIndexed { i, text ->
        if (i > 0 && text.isEmpty()) data.put(JSONObject.NULL)
        else {
            val number = requireNotNull(numericValue(text, null)) {
                "${names[i]}: enter a whole number of zero or more."
            }
            require((number * scale).isFinite()) { "Portion too large." }
            data.put(number.toString())
        }
    }
    return entryRecord("food:${UUID.randomUUID()}", data)
}

internal fun Main.coachEntry(
    content: LinearLayout,
    day: LocalDate,
    weight: Boolean,
    cancel: () -> Unit,
    save: (String, String) -> Unit,
) {
    content.removeAllViews()
    val body = stack()
    content.put(body)
    (content.parent as? ScrollView)?.scrollTo(0, 0)
    fun active() = body.parent === content && body.isAttachedToWindow
    fun field(caption: String, numeric: Boolean = true) = body.run {
        val label = label(caption, 14, dim)
        field(caption, number = false).apply {
            if (numeric) bindNumber(null)
            id = View.generateViewId()
            label.labelFor = id
            isSaveEnabled = false
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
            imeOptions = imeOptions or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
        }
    }
    fun submit(title: String, record: () -> Pair<String, String>) {
        val error = body.label("", 14, palette.error)
        error.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        body.action(title, true) {
            if (!active()) return@action
            hideKeyboard(body)
            val result = try {
                record()
            } catch (e: IllegalArgumentException) {
                error.text = e.message
                return@action
            }
            save(result.first, result.second)
        }
        body.action("Cancel") {
            if (active()) {
                hideKeyboard(body)
                cancel()
            }
        }
    }
    if (weight) {
        body.label("Weight · $day", 20, ink, true)
        val pounds = field("Weight (lb)")
        submit("Log weight") { coachWeightRecord(day, pounds.str()) }
        return
    }
    body.label("Food eaten · $day", 20, ink, true)
    val title = field("Food name", false)
    val meal = field("Meal (optional)", false)
    val amount = field("Amount eaten")
    val choices = RadioGroup(this).apply {
        orientation = RadioGroup.HORIZONTAL
        isSaveEnabled = false
    }
    units.forEach { unit ->
        choices.addView(RadioButton(this).apply {
            id = View.generateViewId()
            text = unit
            setTextColor(ink)
            isSaveEnabled = false
            minHeight = px(48)
        })
    }
    choices.check(choices.getChildAt(0).id)
    body.put(choices)
    body.label("Nutrition per serving", 17, accent, true)
    body.label("Enter whole grams and calories. Leave unknown macros blank.", 14, dim)
    val basis = field("Serving weight (g)")
    val nutrients = names.indices.map { field(nutrientCaption(it)) }
    submit("Log food") {
        val unit = choices.indexOfChild(choices.findViewById<View>(choices.checkedRadioButtonId))
        coachFoodRecord(day, title.str(), meal.str(), basis.str(), amount.str(), unit,
            nutrients.map { it.str() })
    }
}
