package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.view.*
import android.widget.*
import java.time.LocalDate
import kotlin.concurrent.thread

internal fun Main.food() {
    val context = page.row()
    context
        .action(dateLabel()) {
            DatePickerDialog(
                    this,
                    { _, y, m, d ->
                        day = LocalDate.of(y, m + 1, d)
                        show()
                    },
                    day.year,
                    day.monthValue - 1,
                    day.dayOfMonth,
                )
                .show()
        }
        .apply {
            setTextColor(accent)
            background = shape(card, 12)
        }
    val picker = context.action("$meal  ▾") {}
    picker.setOnClickListener {
        selectMeal(meal) {
            meal = it
            picker.text = "$meal  ▾"
        }
    }
    page.label("Add directly", 14, dim, true)
    page.row().apply {
        action("Manual entry") { edit(Food("", meal), source = "Manual entry") }
        action("Quick calories") { quick() }
        action("Scan") {
            AlertDialog.Builder(this@food)
                .setTitle("Scan a package")
                .setItems(arrayOf("Scan barcode", "Scan nutrition label")) { _, i ->
                    if (i == 0) barcodeMenu() else scanMenu()
                }
                .show()
        }
    }
    page.label("Choose a food", 18, ink, true).apply { setPadding(0, px(12), 0, 0) }
    val mode = page.row()
    val search = page.panel()
    val history = page.panel()
    val foods = page.panel()
    val online = mode.action("Online") {}
    val local = mode.action("Recent") {}
    val library = mode.action("My foods") {}
    val line = search.row()
    val query =
        line.field("Food or brand", restored?.query.orEmpty(), false).apply {
            setSelectAllOnFocus(true)
        }
    (query.layoutParams as LinearLayout.LayoutParams).weight = 2f
    val button = line.action("Search", true) {}
    val ui = restored?.search ?: SearchUi()
    activeSearch = ui
    val provider =
        search.choice(listOf("All sources", "USDA FoodData Central", "Open Food Facts"), ui.filter)
    val results = stack()
    var section = 0
    fun switch(index: Int) {
        section = index
        hideKeyboard(query)
        listOf(search, history, foods).forEachIndexed { i, panel ->
            panel.visibility = if (i == index) View.VISIBLE else View.GONE
        }
        listOf(online, local, library).forEachIndexed { i, v ->
            val active = i == index
            v.setTextColor(if (active) ink else dim)
            v.background = buttonSkin(active = active)
            v.isSelected = active
        }
    }
    refreshEntry = {
        picker.text = "$meal  ▾"
        foods.removeAllViews()
        val saved = db.foods(null, true)
        if (saved.isEmpty()) foods.label("Use Manual entry or Scan to save a food here.", 15, dim)
        saved.forEach { item ->
            foods.action(
                item.title +
                    " · " +
                    item.values[0]!!.displayNumber() +
                    " kcal / " +
                    item.base.displayNumber() +
                    " g"
            ) {
                edit(item.copy(meal = meal, id = 0))
            }
            if (item.code.isNotEmpty())
                foods.action("Check OFF / contribute · " + item.code) { offer(item) }
            foods.action("Remove") {
                confirm(
                    "Remove ${item.title} from My foods? The diary will stay unchanged.",
                    "Remove",
                ) {
                    db.deleteSavedFood(item.title)
                    refreshEntry?.invoke()
                }
            }
        }
        history.removeAllViews()
        fun loadRecent(offset: Int) {
            val recent = db.foods(null, recentOffset = offset)
            if (recent.isEmpty() && offset == 0)
                history.label("Foods you log will appear here.", 15, dim)
            recent.take(25).forEach { foodLine(history, it, true) }
            if (recent.size > 25)
                history.action("Show older foods") {
                    history.removeViewAt(history.childCount - 1)
                    loadRecent(offset + 25)
                }
        }
        loadRecent(0)
    }
    refreshEntry?.invoke()
    local.setOnClickListener { switch(1) }
    library.setOnClickListener { switch(2) }
    online.setOnClickListener { switch(0) }
    fun choose(candidate: Candidate) {
        fun open(unit: String) {
            candidate.forDiary(meal, unit)?.let { edit(it) }
        }
        if (candidate.basis != "?") return open(candidate.basis)
        AlertDialog.Builder(this)
            .setTitle("Check the package label")
            .setMessage(
                "${candidate.food.title}\nOpen Food Facts did not specify the basis. Which matches these values?"
            )
            .setPositiveButton("Per 100 g") { _, _ -> open("g") }
            .setNeutralButton("Per 100 mL") { _, _ -> open("mL") }
            .setNegativeButton("Cancel", null)
            .show()
    }
    fun render() {
        button.isEnabled = !ui.loading
        button.text = if (ui.loading) "…" else "Search"
        results.removeAllViews()
        ui.warnings.forEach { results.label(it, 14, palette.error) }
        val groups = ui.groups ?: return
        if (groups.isEmpty()) {
            if (ui.warnings.isEmpty()) results.label("No matches with calories. Try another name.")
            return
        }
        results.label("Expand a group, then choose a label. Nutrition can vary.", 13, dim)
        groups.forEach { group ->
            val grouped = group.alternatives.isNotEmpty()
            if (grouped)
                results
                    .action(ui.heading(group)) {
                        ui.toggle(group)
                        render()
                    }
                    .apply {
                        setTextColor(accent)
                        gravity = Gravity.START or Gravity.CENTER_VERTICAL
                    }
            ui.visible(group).forEach { item ->
                results
                    .action(ui.listing(item)) { choose(item) }
                    .apply {
                        gravity = Gravity.START or Gravity.CENTER_VERTICAL
                        setPadding(px(if (grouped) 24 else 12), px(10), px(12), px(10))
                    }
            }
        }
    }
    ui.onReady = {
        ui.lastUsda?.let { lastUsda = it }
        render()
    }
    render()
    switch(restored?.section ?: 0)
    pageDraft = { d ->
        d.query = query.text.toString()
        d.search = ui
        d.section = section
    }
    query.addTextChangedListener(
        object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}

            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                ui.changed(ui.filter)
                render()
            }

            override fun afterTextChanged(s: android.text.Editable?) {}
        }
    )
    provider.onItemSelectedListener =
        object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(p: AdapterView<*>?, v: View?, i: Int, id: Long) {
                if (i != ui.filter) {
                    ui.changed(i)
                    render()
                }
            }

            override fun onNothingSelected(p: AdapterView<*>?) {}
        }
    query.finishTyping { if (button.isEnabled) button.performClick() }
    button.setOnClickListener {
        hideKeyboard(query)
        val q = query.str()
        if (q.length < 2) {
            toast("Type at least two characters")
            return@setOnClickListener
        }
        val filter = provider.selectedItemPosition
        val diary = db.foods(null) // Active diary, newest IDs first; never sent to providers.
        if (filter != ui.filter) ui.changed(filter)
        val request = ui.start()
        render()
        thread {
            val (groups, batch) =
                try {
                    val found = searchSaved(q, filter) { usda.read() }
                    rankFoods(q, found.items, diary) to found
                } catch (_: Exception) {
                    emptyList<FoodGroup>() to
                        SearchBatch(
                            emptyList(),
                            listOf("Search unavailable. Check your connection and try again."),
                        )
                }
            // Match against local history only after providers return. Never send diary data.
            val matches =
                runCatching { Diary(applicationContext).use { it.matchingHistory(batch.items) } }
                    .getOrDefault(diary)
            runOnUiThread { ui.finish(request, groups, batch.warnings, batch.usdaStatus, matches) }
        }
    }
    search.put(results)
    search.label(
        "Open Food Facts (ODbL) and USDA FoodData Central. Check portions against the label.",
        12,
        dim,
    )
}
