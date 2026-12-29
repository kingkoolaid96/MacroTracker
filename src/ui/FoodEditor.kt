package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.view.*
import android.widget.*
import java.time.format.DateTimeFormatter

internal fun Main.selectMeal(current: String, selected: (String) -> Unit) {
    val options = (standard + db.foods(day).map { it.meal } + current).distinct()
    AlertDialog.Builder(this)
        .setTitle("Choose meal")
        .setItems((options + "+ New meal").toTypedArray()) { _, i ->
            if (i < options.size) selected(options[i])
            else {
                val name =
                    EditText(this).apply {
                        hint = "Meal name"
                        isSingleLine = true
                        finishTyping()
                    }
                AlertDialog.Builder(this)
                    .setTitle("New meal")
                    .setView(name)
                    .setPositiveButton("Use meal") { _, _ ->
                        if (name.str().isNotEmpty()) selected(name.str())
                    }
                    .setNegativeButton("Cancel", null)
                    .show()
            }
        }
        .show()
}

internal fun Main.edit(
    f: Food,
    quick: Boolean = false,
    photo: Bitmap? = null,
    scan: Label? = null,
    source: String? = null,
) {
    val saving = scan != null || source != null
    val form = stack()
    form.setPadding(px(18), px(4), px(18), px(14))
    if (f.code.isNotEmpty()) form.label((source ?: "Barcode") + "  ·  " + f.code, 14, accent, true)
    if (photo != null && scan != null) {
        val warning =
            when {
                scan.ambiguous -> "Multiple columns detected. Enter values for one column below."
                scan.values.all { it == null } ->
                    "No values recognized. Retake the photo or fill in the fields."
                scan.grams == null -> "Check values and enter the missing serving weight in grams."
                else -> "Check the serving weight and each number against the photo before saving."
            }
        form.label(warning, 15, gold, true)
        val picture =
            ImageView(this).apply {
                setImageBitmap(photo)
                adjustViewBounds = true
                maxHeight = px(170)
                contentDescription = "Nutrition label. Tap to enlarge."
                setOnClickListener {
                    maxHeight = if (maxHeight == px(170)) px(1600) else px(170)
                    requestLayout()
                }
            }
        form.put(picture, 8)
        form.action("Retake or choose another photo") {
            (form.tag as? AlertDialog)?.dismiss()
            scanMenu(f.code, f.title)
        }
    }
    var selected = f.meal
    val picker = form.action("Meal   ·   $selected   ▾") {}
    picker.setOnClickListener {
        selectMeal(selected) {
            selected = it
            picker.text = "Meal   ·   $it   ▾"
        }
    }
    val titleLabel = form.label("Food name", 14, dim)
    val title = form.field("e.g. Brown rice", f.title, false)
    val portion = form.label("Amount eaten", 15, accent, true)
    val amountRow = form.row()
    val qty =
        amountRow.field("Amount", number = false).bindNumber(f.amount, if (f.unit == 0) 0 else 2)
    val unit = amountRow.choice(listOf("grams", "ounces", "servings"), f.unit)
    val preview = form.label("", 15, palette.calories, true)
    val details = stack()
    val volume = f.base == 0.0 && f.unit == 2 && !saving && !quick
    val simple = f.values[0] != null && !quick && !saving && !volume
    var toggleDetails: View? = null
    if (simple) {
        val toggle = form.action("Edit nutrition facts  ▾") {}
        toggleDetails = toggle
        details.visibility = View.GONE
        toggle.setOnClickListener {
            val open = details.visibility != View.VISIBLE
            details.visibility = if (open) View.VISIBLE else View.GONE
            toggle.text = if (open) "Hide nutrition facts  ▴" else "Edit nutrition facts  ▾"
        }
    }
    form.put(details)
    val info = details.label("Label values per serving", 17, ink, true)
    val help =
        details.label(
            "Enter the grams and calories for one serving. Other nutrients are optional.",
            13,
            dim,
        )
    val basis = details.numberRow("Serving weight (g)", "Grams", f.base.takeIf { it > 0 })
    if (volume) {
        portion.text = "Amount eaten · 1 serving = 100 mL"
        help.text =
            "Enter the measured weight of 100 mL in grams. Do not assume 100 g. If unknown, cancel."
    }
    if (f.values.any { it != null && it % 1.0 != 0.0 } || f.base % 1.0 != 0.0)
        help.text = help.text.toString() + " Unedited values keep their full precision."
    if (quick)
        listOf(titleLabel, title, portion, amountRow, info, help, basis.parent as View, preview)
            .forEach { it.visibility = View.GONE }
    val fields =
        names.indices.map { i ->
            if (!quick || i == 0) {
                details.numberRow(
                    nutrientCaption(i),
                    if (i == 0) "Required" else "Optional",
                    f.values[i],
                )
            } else null
        }
    fun amountValue(): Double? {
        val selectedUnit = unit.selectedItemPosition
        val places = if (selectedUnit == 0) 0 else 2
        if (selectedUnit != f.unit && qty.tag is Double) {
            // Never reinterpret a hidden fraction as another unit.
            if (qty.str().toDoubleOrNull() != f.amount) return null
            return numericValue(qty.str(), null, places)
        }
        return qty.num(places)
    }
    fun update() {
        val amount = amountValue() ?: 0.0
        val base = basis.num() ?: 0.0
        val kcal = fields[0]?.num()
        val u = unit.selectedItemPosition
        preview.text =
            if (amount > 0 && base > 0 && kcal != null && u in 0..2) {
                Food("", base = base, amount = amount, unit = u, values = fields.map { it?.num() })
                    .macroPreview()
            } else if (volume) "Enter the weight of 100 mL below"
            else "Enter the portion and label calories"
    }
    val listener =
        object : android.text.TextWatcher {
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                update()
            }

            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}

            override fun afterTextChanged(s: android.text.Editable?) {}
        }
    (listOf(qty, basis) + fields.filterNotNull()).forEach {
        it.addTextChangedListener(listener)
        it.setSelectAllOnFocus(true)
    }
    unit.onItemSelectedListener =
        object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(p: AdapterView<*>?, v: View?, i: Int, id: Long) {
                update()
            }

            override fun onNothingSelected(p: AdapterView<*>?) {}
        }
    update()
    val heading =
        when {
            source == "Manual entry" -> "Save to My foods"
            source != null -> "Check product"
            scan != null -> "Check label"
            quick -> "Quick calories"
            f.id != 0L -> "Edit food"
            else -> "Add food"
        }
    val logNow =
        CheckBox(this).apply {
            text = "Also log this portion in the diary"
            isChecked = true
        }
    if (saving) form.addView(logNow, 1)
    val dialog =
        AlertDialog.Builder(this)
            .setTitle(heading + " · " + day.format(DateTimeFormatter.ofPattern("MMM d")))
            .setView(ScrollView(this).apply { addView(form) })
            .setNegativeButton("Cancel", null)
            .setPositiveButton(if (saving) "Save food" else if (f.id == 0L) "Log" else "Save", null)
            .apply { if (f.id != 0L) setNeutralButton("Delete", null) }
            .show()
    dialog.window?.setBackgroundDrawable(
        android.graphics.drawable.InsetDrawable(shape(card, 22), px(12))
    )
    listOf(-1, -2, -3).forEach { dialog.getButton(it)?.setTextColor(if (it == -1) accent else dim) }
    form.tag = dialog
    val inputs = listOfNotNull(title, qty, basis) + fields.filterNotNull()
    val scroll = form.parent as ScrollView
    restored?.editor?.let { draft ->
        inputs.zip(draft.values).forEach { (input, text) -> if (text != null) input.setText(text) }
        unit.setSelection(draft.unit)
        selected = draft.meal
        picker.text = "Meal   ·   $selected   ▾"
        if (simple && draft.expanded) toggleDetails?.performClick()
        logNow.isChecked = draft.log
        scroll.post { scroll.scrollTo(0, draft.scroll) }
    }
    editorDraft = {
        EditorDraft(
            f,
            quick,
            photo,
            scan,
            source,
            inputs.map { it.draftText() },
            selected,
            unit.selectedItemPosition,
            details.visibility == View.VISIBLE,
            logNow.isChecked,
            scroll.scrollY,
        )
    }
    dialog.setOnDismissListener { editorDraft = null }
    if (quick) {
        fields[0]?.requestFocus()
        dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE)
    } else if (f.id != 0L && restored?.editor == null) {
        // Only a freshly opened diary edit, never a restored draft or new food.
        qty.requestFocus()
        qty.selectAll()
        dialog.window?.setSoftInputMode(
            WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE or
                WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
        )
    }
    dialog.getButton(-1).setOnClickListener {
        hideKeyboard(form)
        fun invalid(input: EditText, message: String) {
            details.visibility = View.VISIBLE
            input.requestFocus()
            input.error = message
        }
        if (title.str().isEmpty()) return@setOnClickListener invalid(title, "Name this food")
        val a = amountValue() ?: 0.0
        val b = basis.num() ?: 0.0
        if (a <= 0)
            return@setOnClickListener invalid(
                qty,
                if (unit.selectedItemPosition == 0) "Enter a positive whole number of grams"
                else "Enter an amount with up to two decimals",
            )
        if (b <= 0) return@setOnClickListener invalid(basis, "Enter whole grams per serving")
        fields.forEachIndexed { i, v ->
            if (v != null && (i == 0 || v.str().isNotEmpty()) && v.num() == null)
                return@setOnClickListener invalid(v, "Enter a whole number of zero or more")
        }
        val item =
            Food(
                title.str(),
                selected,
                b,
                a,
                unit.selectedItemPosition,
                fields.map { it?.num() },
                f.id,
                f.code,
            )
        if (names.indices.any { item.value(it)?.isFinite() == false }) {
            toast("Portion too large")
            return@setOnClickListener
        }
        if (
            saving &&
                db.foods(null, true).any {
                    it.title.equals(item.title, true) &&
                        it.code.isNotEmpty() &&
                        it.code != item.code
                }
        ) {
            return@setOnClickListener invalid(
                title,
                "Another barcode uses this name. Include the brand or package size.",
            )
        }
        fun commit() {
            db.commitFood(day, item, saving, logNow.isChecked)
            meal = item.meal
            dialog.dismiss()
            if (saving) toast(if (logNow.isChecked) "Saved and logged" else "Saved to My foods")
            if (tab == 1 && f.id == 0L) {
                if (logNow.isChecked) {
                    activeSearch?.apply {
                        remember(item)
                        onReady?.invoke()
                    }
                    recordLoggedFood(item)
                }
                refreshEntry?.invoke()
            } else show(if (logNow.isChecked) 0 else 1)
            if (saving && item.code.isNotEmpty() && source?.startsWith("Open Food Facts") != true) {
                AlertDialog.Builder(this)
                    .setTitle("Saved on this phone")
                    .setMessage(
                        "Optionally check whether this food can be added to Open Food Facts. You’ll review the public details before publishing."
                    )
                    .setNegativeButton("Keep local", null)
                    .setPositiveButton("Review contribution") { _, _ -> offer(item) }
                    .show()
            }
        }
        if (
            saving &&
                db.foods(null, true).any {
                    it.title.equals(item.title, true) ||
                        (item.code.isNotEmpty() && it.code == item.code)
                }
        )
            confirm(
                "Replace the saved food named ${item.title}? Earlier diary entries stay unchanged.",
                "Replace",
            ) {
                commit()
            }
        else commit()
    }
    if (f.id != 0L)
        dialog.getButton(-3).setOnClickListener {
            confirm("Remove ${f.title} from $day?", "Delete") {
                db.deleteEntry(f.id)
                dialog.dismiss()
                show(0)
            }
        }
}
