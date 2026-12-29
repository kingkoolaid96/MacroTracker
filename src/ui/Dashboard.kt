package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.view.*
import android.widget.*
import java.time.format.DateTimeFormatter

private fun Main.showContributors(entries: List<Food>, index: Int) {
    val unit = if (index == 0) "kcal" else "g"
    val items = contributors(entries, index)
    val missing = entries.count { it.value(index) == null }
    val body = stack().apply { setPadding(px(20), px(4), px(20), px(12)) }
    body.label(
        "${total(entries,index).displayNumber()} $unit logged · ${day.format(DateTimeFormatter.ofPattern("MMM d"))}",
        16,
        accent,
        true,
    )
    if (items.isEmpty()) body.label("No known contributions for this day.", 15, dim)
    items.forEach { (title, value) ->
        val line = body.row()
        val icon = foodIcon(title, db.get(iconKey(title), ""))
        line.addView(
            TextView(this).apply {
                text = icon.symbol
                textSize = 22f
                gravity = Gravity.CENTER
            },
            px(38),
            px(44),
        )
        line.label(title, 15, ink, true)
        line.label("${value.displayNumber()} $unit", 16, palette.labels[index], true).apply {
            layoutParams = LinearLayout.LayoutParams(-2, -2)
            setPadding(px(10), 0, 0, 0)
        }
        body.put(View(this).apply { setBackgroundColor(palette.divider) }, 4, px(1))
    }
    if (missing > 0)
        body.label(
            "Entries without ${names[index].lowercase()} data: $missing. Not counted.",
            13,
            dim,
        )
    val dialog =
        AlertDialog.Builder(this)
            .setTitle("${names[index]} by food")
            .setView(ScrollView(this).apply { addView(body) })
            .setPositiveButton("Done", null)
            .show()
    dialog.window?.setBackgroundDrawable(
        android.graphics.drawable.InsetDrawable(shape(card, 22), px(12))
    )
    dialog.getButton(-1).setTextColor(accent)
}

internal fun Main.today() {
    val entries = db.foods(day)
    val kcal = total(entries, 0)
    val target = goal(0)
    val left = target - kcal
    page.panel().apply {
        val hero = row()
        hero.isFocusable = true
        hero.setOnClickListener { showContributors(entries, 0) }
        val summary = stack()
        hero.put(summary)
        summary.label(if (left >= 0) "Calories left" else "Calories over goal", 15, dim, true)
        summary.label(
            kotlin.math.abs(left).displayNumber(),
            38,
            if (left >= 0) palette.calories else palette.error,
            true,
        )
        summary.label(
            kcal.displayNumber() + " eaten of " + target.displayNumber() + " kcal",
            14,
            dim,
        )
        hero.addView(
            object : View(this@today) {
                val brush = Paint(Paint.ANTI_ALIAS_FLAG)

                override fun onDraw(canvas: Canvas) {
                    val d = width.toFloat()
                    val pct = (kcal / target).coerceIn(0.0, 1.0).toFloat()
                    brush.style = Paint.Style.STROKE
                    brush.strokeCap = Paint.Cap.ROUND
                    brush.strokeWidth = px(8).toFloat()
                    brush.color = palette.divider
                    canvas.drawCircle(d / 2, d / 2, d / 2 - px(6), brush)
                    brush.color = if (left >= 0) palette.calories else palette.error
                    val pad = px(6).toFloat()
                    if (pct > 0)
                        canvas.drawArc(pad, pad, d - pad, d - pad, -90f, 360 * pct, false, brush)
                    brush.style = Paint.Style.FILL
                    brush.textSize = px(17).toFloat()
                    brush.textAlign = Paint.Align.CENTER
                    brush.typeface = Typeface.DEFAULT_BOLD
                    canvas.drawText(
                        if (left < 0) "Over" else "${(100*pct).toInt()}%",
                        d / 2,
                        d / 2 - (brush.ascent() + brush.descent()) / 2,
                        brush,
                    )
                }
            },
            px(80),
            px(80),
        )
        // A small glyph with a full touch target, independent of the calorie summary.
        hero.addView(
            ImageButton(this@today).apply {
                setImageResource(R.drawable.edit_macros)
                setColorFilter(dim)
                scaleType = ImageView.ScaleType.CENTER
                setPadding(0, 0, 0, 0)
                background =
                    android.graphics.drawable.RippleDrawable(
                        android.content.res.ColorStateList.valueOf(palette.pressed),
                        null,
                        shape(ink, 24),
                    )
                contentDescription = "Edit macros and goals"
                setOnClickListener { manageMacros() }
            },
            LinearLayout.LayoutParams(px(48), px(48)).apply {
                gravity = Gravity.TOP
                marginEnd = -px(12)
                topMargin = -px(10)
            },
        )
        val noTargets = db.get("noTargets", "")
        layoutPrefs().visible.chunked(2).forEach { pair ->
            val line = row()
            pair.forEach { i ->
                val b = stack()
                line.put(b, 14)
                b.isFocusable = true
                b.setOnClickListener { showContributors(entries, i) }
                b.label(names[i] + "  ›", 14, palette.labels[i], true)
                val amount = total(entries, i)
                val grams = if (i.toString() in noTargets) null else goal(i)
                b.label(macroText(amount, grams), 14)
                if (grams != null) meter(b, amount, grams, palette.fills[i])
            }
            if (pair.size == 1) line.put(Space(this@today), 14, 0)
        }
    }
    page.row().apply {
        action("+ Add food", true) { show(1) }
        action("Quick calories") { quick() }
    }
    page.label("Meals", 20, ink, true)
    val groups = entries.groupBy { it.meal }
    val meals = (standard + groups.keys).distinct()
    meals.forEach { group ->
        val items = groups[group].orEmpty()
        if (items.isEmpty()) {
            page
                .action("+  Add " + group.lowercase()) {
                    meal = group
                    show(1)
                }
                .apply {
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(px(16), 0, 0, 0)
                    background = shape(card)
                    setTextColor(accent)
                }
        } else
            page.panel().apply {
                val header = row()
                header.label(group, 18, ink, true)
                header.label(total(items, 0).displayNumber() + " kcal", 15, dim, true).gravity =
                    Gravity.END
                items.forEach { foodLine(this, it, false) }
                action("+ Add to " + group) {
                    meal = group
                    show(1)
                }
            }
    }
    if (db.foods(day.minusDays(1)).isNotEmpty())
        page.action(
            "Copy meals from " + day.minusDays(1).format(DateTimeFormatter.ofPattern("MMM d"))
        ) {
            val old = db.foods(day.minusDays(1))
            confirm("Add ${old.size} foods to ${dateLabel()}? Existing foods will stay.", "Copy") {
                db.copyMeals(day, old)
                show()
            }
        }
}

private fun Main.meter(parent: LinearLayout, consumed: Double, g: Double, c: Int) {
    val track =
        object : View(this@meter) {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)

            override fun onDraw(canvas: Canvas) {
                val h = height.toFloat()
                paint.color = palette.divider
                canvas.drawRoundRect(0f, 0f, width.toFloat(), h, h / 2, h / 2, paint)
                paint.color = c
                canvas.drawRoundRect(
                    0f,
                    0f,
                    width * (consumed / g).coerceIn(0.0, 1.0).toFloat(),
                    h,
                    h / 2,
                    h / 2,
                    paint,
                )
            }
        }
    parent.put(track, 7, px(8))
}
