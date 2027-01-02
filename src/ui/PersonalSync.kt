package dev.koolaid.macrotracker.rewrite

import android.content.Context
import android.widget.LinearLayout
import java.text.DateFormat
import java.util.Date
import org.json.JSONArray

internal fun Main.syncPanel(
    content: LinearLayout,
    session: AccountSession,
    status: SyncStatus,
    submit: (String, (Context) -> SyncStatus) -> Unit,
): Unit = with(content) {
    val state = when {
        status.enabled -> "On"
        status.bound -> "Paused"
        else -> "Off"
    }
    val last = if (status.lastSuccess > 0) DateFormat.getDateTimeInstance().format(Date(status.lastSuccess)) else "Never"
    label("$state  ·  Pending: ${status.pending}  ·  Conflicts: ${status.conflicts.size}", 16, ink, true)
    label("Last successful sync: $last", 14, dim)
    if (status.failed) label("Sync failed. Check your connection and sign-in before retrying.")
    label("Sync food entries, weight history and goals, including deletions. Your food library and app settings stay on this device.")
    label("Local and remote records merge without replacing either diary. If both sides changed a record, you choose which version to keep.")
    label("Only use a server you trust. Its operator can read your synced data.")
    label("Sync links this diary to this account and server only, even after logout. Pausing stops transfers without deleting data or breaking the link.")
    if (!status.enabled) {
        action(if (status.bound) "Resume and sync" else "Enable personal sync", true) {
            submit("Syncing…") { context ->
                PersonalSync.enable(context, session)
                PersonalSync.run(context, session)
            }
        }
    } else {
        action(if (status.failed) "Retry sync" else "Sync now", true) {
            submit("Syncing…") { context -> PersonalSync.run(context, session) }
        }
        action("Pause sync") {
            submit("Pausing…") { context ->
                PersonalSync.pause(context, session)
                PersonalSync.status(context, session)
            }
        }
    }
    if (status.conflicts.isNotEmpty()) {
        val review = stack().also { put(it, 12) }
        fun display(index: Int): Unit = with(review) {
            removeAllViews()
            val conflict = status.conflicts[index]
            label("Conflict ${index + 1} of ${status.conflicts.size}", 18, ink, true)
            label("Local · This device", 16, accent, true)
            val local = syncDescription(conflict.id, conflict.local)
            label(local ?: "Could not read local version")
            label("Remote · Server", 16, accent, true)
            val remote = syncDescription(conflict.id, conflict.remote)
            label(remote ?: "Could not read remote version")
            if (!status.enabled) label("Resume sync to resolve conflicts.")
            else if (local != null && remote != null) {
                label("Keep one version and discard the other. Keeping a deletion removes the record. Sync again to send pending changes.")
                fun resolve(keepLocal: Boolean) {
                    submit("Saving choice…") { context ->
                        PersonalSync.resolve(context, session, conflict, keepLocal)
                        PersonalSync.status(context, session)
                    }
                }
                action("Keep local") { resolve(true) }
                action("Keep remote") { resolve(false) }
            }
            if (status.conflicts.size > 1) action("Next conflict") {
                display((index + 1) % status.conflicts.size)
            }
        }
        display(0)
    }
}

internal fun syncDescription(id: String, value: String?): String? = runCatching {
    val key = id.substringAfter(':')
    val kind = id.substringBefore(':')
    val title = when (kind) {
        "food" -> "Food entry"
        "weight" -> "Weight · $key"
        "goals" -> if (key == "current") "Current goals" else "Goals · $key"
        else -> error("Unknown record")
    }
    if (value == null) return@runCatching "$title · Deleted"
    val fields = JSONArray(value)
    fun number(i: Int) = fields.getString(i).removeSuffix(".0")
    fun nutrients(offset: Int, disabled: String = "") = names.indices.joinToString("\n") { i ->
        val unit = if (i == 0) "kcal" else "g"
        val n = if (fields.isNull(offset + i)) null else "${number(offset + i)} $unit"
        val text = when {
            i.toString() in disabled -> "No target" + (n?.let { " (saved: $it)" } ?: "")
            n != null -> n
            offset == 0 -> "Unset"
            else -> "Unknown"
        }
        "${names[i]}: $text"
    }
    when (kind) {
        "weight" -> "$title\n${number(0)} lb"
        "goals" -> "$title\n${nutrients(0, fields.getString(5))}" +
            "\nTarget weight: " + (if (fields.isNull(6)) "Unset" else "${number(6)} lb") +
            "\nWeekly change: " + (if (fields.isNull(7)) "Unset" else "${number(7)} lb")
        else -> {
            val unit = fields.getString(5).toInt()
            val basis = if (unit == 2) "serving (${number(3)} g)" else "${number(3)} g"
            "${fields.getString(0)} · ${fields.getString(2)}\n${fields.getString(1)}\n" +
                "Amount: ${number(4)} ${units[unit]}\nPer $basis:\n${nutrients(6)}"
        }
    }
}.getOrNull()
