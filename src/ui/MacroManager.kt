package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.view.*
import android.widget.*

internal fun Main.goal(i: Int) = db.get(names[i], defaults[i]).toDouble()

internal fun Main.layoutPrefs() =
    macroLayout(
        db.get("order", "1234"),
        db.get("fiber", "true") == "true",
        db.get("visibleMacros", "legacy").takeUnless { it == "legacy" },
    )

internal fun Main.manageMacros() {
    var layout = restored?.layout ?: layoutPrefs()
    val untargeted = db.get("noTargets", "")
    val form = stack().apply { setPadding(px(16), px(4), px(16), px(12)) }
    val energy = form.numberRow("Calories (kcal)", "Required", goal(0))
    val inputs = mutableMapOf(0 to energy)
    form.label("Check to show on the diary. Leave grams blank to track without a goal.", 14, dim)
    val list = stack()
    form.put(list, 6)
    val rows = mutableMapOf<Int, LinearLayout>()
    fun move(id: Int, to: Int) {
        if (layout.order.indexOf(id) == to) return
        layout = layout.moved(id, to)
        val row = rows.getValue(id)
        list.removeView(row)
        list.addView(row, to)
    }
    for (i in layout.order) {
        val line = list.row()
        rows[i] = line
        line.background = shape(palette.bg, 12)
        val check =
            CheckBox(this).apply {
                text = names[i]
                textSize = 15f
                setTextColor(ink)
                minHeight = px(48)
                isChecked = i in layout.enabled
                setOnCheckedChangeListener { _, on ->
                    layout =
                        layout.copy(enabled = if (on) layout.enabled + i else layout.enabled - i)
                }
            }
        line.put(check)
        val amount =
            line
                .field("None", number = false)
                .bindNumber(if (i.toString() in untargeted) null else goal(i))
        amount.contentDescription = "${names[i]} goal in grams"
        amount.gravity = Gravity.END or Gravity.CENTER_VERTICAL
        amount.layoutParams = LinearLayout.LayoutParams(px(70), -2)
        inputs[i] = amount
        line.label("g", 14, dim).layoutParams = LinearLayout.LayoutParams(px(16), -2)
        val handle = line.action("☰") { move(i, (layout.order.indexOf(i) + 3) % 4) }
        handle.layoutParams = LinearLayout.LayoutParams(px(48), px(48))
        handle.contentDescription = "Move ${names[i]} up"
        handle.setOnLongClickListener { v ->
            v.startDragAndDrop(
                ClipData.newPlainText("Reorder", ""),
                View.DragShadowBuilder(v),
                i,
                0,
            )
        }
        line.setOnDragListener { _, event ->
            val id = event.localState as? Int ?: return@setOnDragListener false
            when (event.action) {
                DragEvent.ACTION_DRAG_ENTERED -> line.background = shape(palette.selected, 12)
                DragEvent.ACTION_DRAG_ENDED,
                DragEvent.ACTION_DRAG_EXITED -> line.background = shape(palette.bg, 12)
                DragEvent.ACTION_DROP -> move(id, layout.order.indexOf(i))
            }
            true
        }
    }
    form.label(
        "Drag ☰ to reorder or tap it to move up. Hiding a counter keeps its goal and history.",
        13,
        dim,
    )
    restored?.goals?.forEachIndexed { i, v -> if (v != null) inputs.getValue(i).setText(v) }
    val dialog =
        AlertDialog.Builder(this)
            .setTitle("Macros & goals")
            .setView(ScrollView(this).apply { addView(form) })
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Save", null)
            .show()
    dialog.window?.setBackgroundDrawable(
        android.graphics.drawable.InsetDrawable(shape(card, 22), px(8))
    )
    macroDraft = { draft ->
        draft.layout = layout
        draft.goals = names.indices.map { inputs.getValue(it).draftText() }
    }
    dialog.setOnDismissListener { macroDraft = null }
    dialog.getButton(-2).setTextColor(dim)
    dialog.getButton(-1).setTextColor(accent)
    dialog.getButton(-1).setOnClickListener {
        val missing = mutableListOf<Int>()
        val goals = mutableMapOf<String, String>()
        for ((id, input) in inputs) {
            if (id != 0 && input.str().isEmpty()) {
                missing.add(id)
                continue
            }
            val value = input.num()
            if (value == null || value <= 0) {
                input.requestFocus()
                input.error = "Enter a positive whole number"
                return@setOnClickListener
            }
            goals[names[id]] = value.toString().removeSuffix(".0")
        }
        db.saveGoals(goals, missing, layout)
        dialog.dismiss()
        if (tab == 0) show(0) else toast("Macros saved")
    }
}
