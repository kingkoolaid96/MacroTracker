package dev.koolaid.macrotracker.rewrite

import org.json.JSONArray
import org.json.JSONObject

data class CoachLink(val id: String, val owner: String, val coach: String, val role: String,
                     val state: String, val side: String)

data class CoachInvite(val id: String, val code: String) {
    override fun toString() = "CoachInvite(redacted)"
}
data class CoachPreview(val owner: String, val role: String)

data class CoachRow(val id: String, val rev: Long, val value: String?) {
    override fun toString() = "CoachRow(redacted)"
}

data class CoachHistory(val events: List<CoachEvent>, val more: Boolean)

data class CoachEvent(val rev: Long, val record: String, val day: String?, val actor: String,
                      val kind: String, val before: String?, val after: String?) {
    override fun toString() = "CoachEvent(redacted)"
}

class CoachApi(private val session: AccountSession) {
    private val api = AccountApi(session.server)
    private val uuid = Regex("[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")

    private fun JSONObject.text(key: String): String =
        requireNotNull(opt(key) as? String).also { require(it.isNotBlank() && it.none(Char::isISOControl)) }

    private fun JSONObject.username(key: String) = text(key).also {
        require(accountUsername(it) == it)
    }

    private fun JSONObject.id() = text("id").also { require(uuid.matches(it)) }
    private fun JSONObject.role() = text("role").also { require(it == "viewer" || it == "editor") }

    private fun <T> post(action: String, body: JSONObject, parse: JSONObject.() -> T): T {
        val reply = api.call("POST", "/v1/coaching/$action", body, session.token)
        return try { reply.parse() } catch (_: IllegalArgumentException) { throw AccountFailure(0) }
    }

    fun list(): List<CoachLink> = post("list", JSONObject()) {
        require(length() == 1)
        val links = requireNotNull(optJSONArray("links"))
        val ids = mutableSetOf<String>()
        List(links.length()) { i ->
            with(requireNotNull(links.optJSONObject(i))) {
                require(length() == 6)
                val link = CoachLink(id(), username("owner"), username("coach"), role(), text("state"), text("side"))
                require(ids.add(link.id) && link.owner != link.coach)
                require(link.state in listOf("invited", "accepted", "active"))
                require(link.side == "owner" || link.side == "coach")
                link
            }
        }
    }

    fun invite(username: String, role: String): CoachInvite =
        post("invite", JSONObject().put("username", requireNotNull(accountUsername(username))).put("role", role)) {
            require(length() == 2)
            CoachInvite(id(), text("code"))
        }

    fun preview(code: String): CoachPreview = post("preview", JSONObject().put("code", code)) {
        require(length() == 2)
        CoachPreview(username("owner"), role())
    }

    fun accept(code: String): String = post("accept", JSONObject().put("code", code)) {
        require(length() == 1)
        id()
    }

    private fun target(id: String) = JSONObject().put("id", id)
    private fun update(action: String, body: JSONObject) = post(action, body) {
        require(length() == 1 && opt("ok") == true)
    }

    private fun permission(id: String, role: String) = target(id).put("role", role).apply {
        put("history", true)
        if (role == "editor") put("collaborative", true)
    }

    fun confirm(id: String, role: String) = update("confirm", permission(id, role))
    fun change(id: String, role: String) = update("change", permission(id, role))
    fun revoke(id: String) = update("revoke", target(id))
    fun leave(id: String) = update("leave", target(id))

    fun read(id: String): List<CoachRow> {
        val latest = linkedMapOf<String, CoachRow>()
        var cursor = 0L
        while (true) {
            val page = post("read", target(id).put("cursor", cursor)) {
                // Shared reads use personal change pages without an operations/ack channel.
                require(length() == 3)
                val rows = requireNotNull(optJSONArray("rows"))
                val changes = JSONObject().put("changes", rows).put("acks", JSONArray())
                    .put("cursor", opt("cursor")).put("more", opt("more"))
                SyncWire.response(SyncBatch(cursor, emptyList()), changes)
            }
            // A record can be updated or deleted again between page requests.
            for (row in page.changes) latest[row.id] = CoachRow(row.id, row.rev, row.value)
            if (!page.more) return latest.values.toList()
            cursor = page.cursor
        }
    }

    private fun JSONObject.nullableText(key: String): String? =
        if (opt(key) === JSONObject.NULL) null else text(key)

    private fun JSONObject.event(own: Boolean): CoachEvent {
        require(length() == 7)
        val rev = opt("rev")
        require(rev is Int || rev is Long)
        val record = text("record")
        val day = nullableText("day")
        val actor = text("actor")
        val kind = text("kind")
        val before = nullableText("before")
        val after = nullableText("after")
        require(kind in listOf("create", "update", "delete"))
        if (own) {
            if (actor != "Owner") username("actor")
        } else require(actor in listOf("Owner", "You", "Another coach"))
        require(SyncWire.valid(record, before) && SyncWire.valid(record, after))
        if (!record.startsWith("goals:")) require(before == null && after == null)
        when {
            record == "goals:current" -> require(day == null)
            record.startsWith("food:") -> require(day == null || SyncWire.date(day))
            else -> require(day == record.substringAfter(':'))
        }
        return CoachEvent((rev as Number).toLong(), record, day, actor, kind, before, after)
    }

    fun history(id: String, cursor: Long = 0): CoachHistory {
        require(cursor >= 0)
        return post("history", target(id).put("cursor", cursor)) {
            require(length() == 2)
            val more = requireNotNull(opt("more") as? Boolean)
            val rows = requireNotNull(optJSONArray("events"))
            require(rows.length() <= 8 && (!more || rows.length() > 0))
            var previous = cursor
            val events = List(rows.length()) { i ->
                val event = requireNotNull(rows.optJSONObject(i)).event(id.isEmpty())
                require(event.rev > 0 && (previous == 0L || event.rev < previous))
                previous = event.rev
                event
            }
            CoachHistory(events, more)
        }
    }

    fun write(id: String, record: String, base: Long, value: String?) {
        require(base >= 0 && (base > 0 || value != null) && SyncWire.valid(record, value))
        if (record.startsWith("goals:")) {
            val goals = JSONArray(requireNotNull(value))
            require(goals.length() == 8 && !goals.isNull(0))
        }
        update("write", target(id).put("record", record).put("base", base)
            .put("value", value ?: JSONObject.NULL))
    }

    fun edit(id: String, record: String, base: Long, value: String?) {
        require(base > 0 && !record.startsWith("goals:") && SyncWire.valid(record, value))
        update("edit", target(id).put("record", record).put("base", base)
            .put("value", value ?: JSONObject.NULL))
    }
}
