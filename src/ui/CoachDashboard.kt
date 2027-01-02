package dev.koolaid.macrotracker.rewrite

import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.LinearLayout
import java.time.LocalDate
import org.json.JSONArray

/** One in-memory snapshot; keep each original revision beside its display model. */
internal class SharedDiary(private val link: CoachLink, rows: List<CoachRow>) {
    val meals = mutableMapOf<LocalDate, MutableList<Pair<CoachRow, Food>>>()
    val weights = sortedMapOf<LocalDate, Pair<CoachRow, Double>>()
    val goals = java.util.TreeMap<LocalDate, List<Double?>>()
    var current: List<Double?>? = null
        private set
    val days: List<LocalDate>

    init {
        require(link.side == "coach" && link.state == "active" && link.owner != link.coach)
        require(link.role == "viewer" || link.role == "editor")
        for (row in rows) {
            val value = row.value ?: continue
            val data = JSONArray(value)
            val key = row.id.substringAfter(':')
            when (row.id.substringBefore(':')) {
                "food" -> {
                    val day = LocalDate.parse(data.getString(0))
                    val food = Food(data.getString(1), data.getString(2), data.getDouble(3),
                        data.getDouble(4), data.getString(5).toInt(),
                        names.indices.map { if (data.isNull(it + 6)) null else data.getDouble(it + 6) })
                    meals.getOrPut(day) { mutableListOf() }.add(row to food)
                }
                "weight" -> weights[LocalDate.parse(key)] = row to data.getDouble(0)
                "goals" -> {
                    val fields = GoalValues(value)
                    val targets = names.indices.map { fields[it] }
                    if (key == "current") current = targets else goals[LocalDate.parse(key)] = targets
                }
            }
        }
        days = (meals.keys + weights.keys + goals.keys).sortedDescending()
    }

    fun trend(today: LocalDate) = recentWeights(weights.map { it.key to it.value.second }, today)

    fun goalsAt(day: LocalDate) = goals.floorEntry(day)?.value

    private val originals = rows.associateBy { it.id }

    fun canEdit(row: CoachRow) = link.role == "editor" && originals[row.id] === row &&
        row.rev > 0 && row.value != null && (row.id.startsWith("weight:") || row.id.startsWith("food:"))

    // Only replace touched fields; do not round-trip the displayed truncations.
    fun correct(row: CoachRow, edits: Map<Int, String>): String {
        require(canEdit(row) && edits.isNotEmpty())
        val data = JSONArray(requireNotNull(row.value))
        val weight = row.id.startsWith("weight:")
        for ((index, text) in edits) {
            require(if (weight) index == 0 else index == 4 || index in 6..10)
            if (text.isEmpty() && index in 7..10) {
                data.put(index, org.json.JSONObject.NULL)
            } else {
                val places = if (weight || index == 4 && data.getString(5) != "0") 2 else 0
                val number = requireNotNull(numericValue(text, null, places))
                require(index >= 6 || number > 0)
                data.put(index, number.toString())
            }
        }
        if (!weight) {
            val scale = factor(data.getDouble(4), data.getString(5).toInt(), data.getDouble(3))
            require((6..10).all { data.isNull(it) || (scale * data.getDouble(it)).isFinite() })
        }
        return data.toString().also { require(SyncWire.valid(row.id, it)) }
    }
}

internal fun Main.coachDashboard(
    content: LinearLayout,
    link: CoachLink,
    rows: List<CoachRow>,
    initialDay: LocalDate,
    historyPage: (LocalDate, Long) -> Unit,
    save: (CoachRow, String?, LocalDate) -> Unit,
) {
    val diary = SharedDiary(link, rows)
    val today = LocalDate.now()
    val trend = diary.trend(today)
    var selected = initialDay
    val pageSize = 14
    var offset = 0

    fun render(edit: CoachRow? = null, item: Food? = null) {
        content.removeAllViews()
        val body = stack()
        content.put(body)
        // Detached buttons must not redraw or submit after navigation or a profile change.
        fun LinearLayout.button(text: String, primary: Boolean = false, click: () -> Unit) {
            action(text, primary) {
                if (body.parent === content && body.isAttachedToWindow) {
                    hideKeyboard(body)
                    click()
                }
            }
        }
        (content.parent as? android.widget.ScrollView)?.scrollTo(0, 0)
        if (edit != null) {
            require(diary.canEdit(edit))
            val title = item?.title ?: "Weight"
            body.label("$selected · $title", 20, ink, true)
            val inputs = mutableMapOf<Int, android.widget.EditText>()
            fun input(index: Int, caption: String, value: Double?, places: Int = 0) {
                body.label(caption, 14, dim)
                inputs[index] = body.field(caption, number = false).bindNumber(value, places).apply {
                    isSaveEnabled = false
                    importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
                    imeOptions = imeOptions or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
                }
            }
            if (item == null) {
                input(0, "Weight (lb)", diary.weights.getValue(selected).second, 2)
            } else {
                input(4, "Portion (${units[item.unit]})", item.amount, if (item.unit == 0) 0 else 2)
                val basis = if (item.unit == 2) "one serving" else "${item.base.pretty()} g"
                body.label("Nutrition per $basis", 17, accent, true)
                body.label("Leave unknown macros blank. Untouched values keep their precision.", 14, dim)
                names.indices.forEach { input(it + 6, nutrientCaption(it), item.values[it]) }
            }
            val error = body.label("", 14, palette.error)
            body.button("Save correction", true) {
                val edits = inputs.filter { (index, field) ->
                    field.tag == null && (index < 7 || field.str().isNotEmpty() ||
                        item?.values?.get(index - 6) != null)
                }.mapValues { it.value.str() }
                val value = try {
                    diary.correct(edit, edits)
                } catch (_: IllegalArgumentException) {
                    error.text = "Check the change. Use whole calories and grams, up to two decimals for other units, and a positive portion or weight."
                    return@button
                }
                save(edit, value, selected)
            }
            body.button("Cancel") { render() }
            body.button("Delete entry") {
                body.removeAllViews()
                body.label("Delete $title on $selected from ${link.owner}’s diary?", 17, ink, true)
                body.button("Confirm deletion", true) { save(edit, null, selected) }
                body.button("Cancel") { render() }
            }
            return
        }

        fun select(date: LocalDate) {
            selected = date
            render()
        }
        body.label("Dashboard · ${if (link.role == "editor") "Editor" else "View only"}", 20, ink, true)
        body.label("Diary · $selected", 17, accent, true)
        body.row().apply {
            button("Previous day") { select(selected.minusDays(1)) }
            button("Today") { select(today) }
            button("Next day") { select(selected.plusDays(1)) }
        }
        val exact = rows.firstOrNull { it.id == "goals:$selected" }
        val dated = diary.goals.floorKey(selected)
        val effective = rows.firstOrNull { it.id == "goals:${dated ?: "current"}" }?.value
        if (link.role == "editor") {
            fun entry(weight: Boolean) {
                body.removeAllViews()
                coachEntry(body, selected, weight, { render() }) { id, value ->
                    if (body.parent === content && body.isAttachedToWindow) {
                        val row = rows.firstOrNull { it.id == id }
                        if (row?.value == null) save(row ?: CoachRow(id, 0, null), value, selected)
                        else toast("Entry already exists. Edit it instead.")
                    }
                }
            }
            if (!selected.isAfter(today)) body.row().apply {
                button("Log food") { entry(false) }
                if (selected !in diary.weights) button("Log weight") { entry(true) }
            }
            body.button("Set goals from this date") {
                body.removeAllViews()
                goalForm(body, selected, effective, exact?.value != null, { render() }) { value ->
                    if (body.parent === content && body.isAttachedToWindow)
                        save(exact ?: CoachRow("goals:$selected", 0, null), value, selected)
                }
            }
        }
        body.button("Change history") { historyPage(selected, 0) }
        val entries = diary.meals[selected].orEmpty()
        val foods = entries.map { it.second }
        val targets = diary.goalsAt(selected) ?: diary.current
        body.panel().apply {
            label("Daily totals / goals", 18, ink, true)
            if (effective != null) {
                val data = JSONArray(effective)
                if (!data.isNull(6)) label("Target weight: ${data.getString(6)} lb", 15, ink)
                if (!data.isNull(7)) label("Weekly change: ${data.getString(7)} lb", 15, ink)
            }
            if (targets == null) label("No saved goals for this date", 14, dim)
            names.indices.forEach { i ->
                val missing = foods.count { it.value(i) == null }
                val amount = if (missing == foods.size) "—" else total(foods, i).displayNumber()
                val goal = targets?.get(i)?.displayNumber() ?: "—"
                val note = if (missing > 0) " · $missing missing" else ""
                label("${nutrientCaption(i)}  $amount / $goal$note", 15, palette.labels[i], true)
            }
        }
        body.label("Meals", 18, ink, true)
        if (entries.isEmpty()) body.label("No food logged", 15, dim)
        entries.groupBy { it.second.meal }.forEach { (meal, group) ->
            val kcal = total(group.map { it.second }, 0).displayNumber()
            val panel = body.panel()
            panel.label("${meal.ifBlank { "Other" }} · $kcal kcal", 17, accent, true)
            for ((record, food) in group) {
                panel.label("${food.title} · ${food.value(0)?.displayNumber()} kcal", 16, ink, true)
                panel.label(food.entryLabel() + " · ${food.value(4)?.displayNumber() ?: "—"} Fiber", 14, dim)
                if (diary.canEdit(record)) panel.button("Edit food") { render(record, food) }
            }
        }
        body.panel().apply {
            label("Weight · $selected", 17, ink, true)
            val weighIn = diary.weights[selected]
            label(weighIn?.let { "${it.second.pretty()} lb" } ?: "No weigh-in", 16, accent)
            if (weighIn != null && diary.canEdit(weighIn.first)) {
                button("Edit weight") { render(weighIn.first) }
            }
            label("Last $TREND_DAYS days · lb", 15, dim)
            if (trend.isEmpty()) label("No recent weigh-ins", 14, dim)
            else put(WeightChart(this@coachDashboard, trend, today, palette), 8, px(180))
        }
        body.label("History", 18, ink, true)
        if (diary.days.isEmpty()) body.label("No recorded days", 15, dim)
        val history = stack()
        body.put(history)
        fun showDates(start: Int) {
            offset = start
            history.removeAllViews()
            val end = minOf(start + pageSize, diary.days.size)
            if (start > 0) history.button("Newer dates") { showDates(start - pageSize) }
            diary.days.subList(start, end).forEach { date ->
                val summary = buildList {
                    add(date.toString())
                    diary.meals[date]?.let { meals ->
                        add("${total(meals.map { it.second }, 0).displayNumber()} kcal")
                    }
                    diary.weights[date]?.let { add("${it.second.pretty()} lb") }
                    if (date in diary.goals) add("Goals")
                }
                history.button(summary.joinToString(" · ")) { select(date) }
            }
            if (end < diary.days.size) history.button("Older dates") { showDates(end) }
        }
        showDates(offset)
    }
    render()
}
