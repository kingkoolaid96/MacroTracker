package dev.koolaid.macrotracker.rewrite

import android.widget.LinearLayout

internal fun Main.changes(content: LinearLayout, page: CoachHistory, older: (Long) -> Unit) = with(content) {
    label("Change history", 19, ink, true)
    label("Synced changes, newest first. Dates refer to the diary day.", 14, dim)
    if (page.events.isEmpty()) label("No recorded changes yet.")
    for (event in page.events) panel().apply {
        val resource = event.record.substringBefore(':').replaceFirstChar { it.uppercase() }
        label("${event.day ?: "Undated"} · $resource · ${event.kind}", 16, ink, true)
        label("${event.actor} · revision ${event.rev}", 14, accent)
        if (event.record.startsWith("goals:")) {
            for ((side, value) in listOf("Before" to event.before, "After" to event.after)) {
                label(side, 15, ink, true)
                label(if (value == null) "No entry on this date" else syncDescription(event.record, value) ?: "Unavailable")
            }
        }
    }
    if (page.more && page.events.isNotEmpty()) action("Older changes") { older(page.events.last().rev) }
}
