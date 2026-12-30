package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.view.*
import android.widget.*

private fun Main.iconButton(food: Food): TextView =
    TextView(this).apply {
        textSize = 27f
        gravity = Gravity.CENTER
        background = shape(palette.bg, 14)
        isFocusable = true
        fun renderIcon() {
            val icon = foodIcon(food.title, db.get(iconKey(food.title), ""))
            text = icon.symbol
            contentDescription = "Change icon for ${food.title}: ${icon.label}"
        }
        renderIcon()
        setOnClickListener {
            val icons = FoodIcon.values()
            val choices = icons.map { "${it.symbol}   ${it.label}" } + "Automatic"
            AlertDialog.Builder(this@iconButton)
                .setTitle("Icon for ${food.title}")
                .setItems(choices.toTypedArray()) { _, i ->
                    db.chooseIcon(food.title, icons.getOrNull(i))
                    if (tab == 0) show(0) else refreshEntry?.invoke()
                }
                .setNegativeButton("Cancel", null)
                .show()
        }
    }

internal fun Main.foodLine(parent: LinearLayout, food: Food, add: Boolean) {
    val rowView = parent.row()
    rowView.setPadding(0, px(9), 0, px(9))
    rowView.addView(iconButton(food), LinearLayout.LayoutParams(px(48), px(48)))
    val description = stack()
    rowView.put(description, 10)
    description.label(food.title, 16, ink, true)
    val ranges = mutableListOf<Triple<Int, Int, Int>>()
    val detail =
        SpannableString(food.entryLabel { i, start, end -> ranges.add(Triple(i, start, end)) })
    val portionEnd = food.portionLabel().length
    val flags = Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
    detail.setSpan(ForegroundColorSpan(ink), 0, portionEnd, flags)
    detail.setSpan(StyleSpan(Typeface.BOLD), 0, portionEnd, flags)
    detail.setSpan(RelativeSizeSpan(15f / 13f), 0, portionEnd, flags)
    for ((i, start, end) in ranges) {
        detail.setSpan(
            ForegroundColorSpan(palette.labels[i]),
            start,
            end,
            flags,
        )
    }
    description.label(detail, 13, dim)
    val right =
        rowView.label(food.value(0)!!.displayNumber() + " kcal   ›", 14, palette.calories, true)
    right.gravity = Gravity.END
    right.layoutParams = LinearLayout.LayoutParams(-2, -2)
    right.setPadding(px(8), 0, 0, 0)
    rowView.isFocusable = true
    rowView.setOnClickListener { edit(if (add) food.copy(id = 0, meal = meal) else food) }
    rowView.contentDescription =
        (if (add) "Add " else "Edit ") + food.title + ", " + detail + ", " + right.text
    parent.put(View(this).apply { setBackgroundColor(palette.divider) }, 0, px(1))
}
