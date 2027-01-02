package dev.koolaid.macrotracker.rewrite

import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.time.format.DateTimeParseException

object SyncWire {
    private val uuid = Regex("[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")
    private val day = Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}")
    private val decimal = Regex("""[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[Ee][+-]?[0-9]+)?""")
    // Android's JSONArray also accepts single quotes, comments and missing fields.
    private const val token = """(?:null|"(?:[^"\\\x00-\x1f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*+")"""
    private val compact = Regex("""\[$token(?:,$token){0,10}\]""")

    internal fun date(text: String): Boolean = try {
        day.matches(text) && LocalDate.parse(text).year > 0
    } catch (_: DateTimeParseException) { false }

    fun valid(id: String, value: String?): Boolean {
        val key = id.substringAfter(':', "")
        val legacySize = when {
            id.startsWith("food:") && uuid.matches(key) -> 11
            id.startsWith("weight:") && date(key) -> 1
            id == "goals:current" || id.startsWith("goals:") && date(key) -> 6
            else -> return false
        }
        if (value == null) return true
        if (value.length > 4096 || value.toByteArray().size > 4096 || !compact.matches(value)) return false
        val fields = JSONArray(value)
        val size = fields.length()
        if (size != legacySize && !(legacySize == 6 && key != "current" && size == 8)) return false
        val strings = List(size) { fields.opt(it) as? String }
        if (strings.any { it != null && ('\u0000' in it || it.toByteArray().decodeToString() != it) }) return false
        fun number(i: Int, positive: Boolean = false, optional: Boolean = false, signed: Boolean = false): Boolean {
            val text = strings[i] ?: return optional
            if (!decimal.matches(text)) return false
            val n = text.toDoubleOrNull() ?: return false
            return n.isFinite() && (signed || if (positive) n > 0 else n >= 0)
        }
        return when (size) {
            1 -> number(0, positive = true)
            6, 8 -> (0..4).all { number(it, positive = true, optional = true) } && strings[5]?.let { flags ->
                flags.all { it in '0'..'4' } && flags.toSet().size == flags.length
            } == true && (size == 6 || (number(6, positive = true, optional = true) &&
                number(7, optional = true, signed = true)))
            else -> date(strings[0] ?: return false) && !strings[1].isNullOrBlank() && strings[2] != null &&
                number(3, positive = true) && number(4, positive = true) && strings[5] in listOf("0", "1", "2") &&
                number(6) && (7..10).all { number(it, optional = true) }
        }
    }

    fun batch(cursor: Long, ops: List<SyncOp>): SyncBatch {
        val prefix = encode(cursor, ops.take(16)).getJSONArray("ops").length()
        require(prefix > 0 || ops.isEmpty())
        return SyncBatch(cursor, ops.take(prefix))
    }

    fun request(batch: SyncBatch): JSONObject {
        require(batch.ops.size <= 16)
        val body = encode(batch.cursor, batch.ops)
        require(body.getJSONArray("ops").length() == batch.ops.size)
        return body
    }

    private fun encode(cursor: Long, ops: List<SyncOp>): JSONObject {
        require(cursor >= 0)
        val items = JSONArray()
        val body = JSONObject().put("cursor", cursor).put("ops", items)
        var bytes = body.toString().toByteArray().size
        val ids = mutableSetOf<String>()
        val tokens = mutableSetOf<String>()
        for (op in ops) {
            require(op.base >= 0 && uuid.matches(op.op) && valid(op.id, op.value))
            require(ids.add(op.id) && tokens.add(op.op))
            val item = JSONObject().put("id", op.id).put("op", op.op).put("base", op.base)
                .put("value", op.value ?: JSONObject.NULL)
            bytes += item.toString().toByteArray().size + if (items.length() == 0) 0 else 1
            if (bytes >= 60_000) break
            items.put(item)
        }
        return body
    }

    // Do not use org.json's coercing accessors for untrusted wire fields.
    private fun JSONObject.integer(key: String): Long = when (val n = opt(key)) {
        is Int -> n.toLong()
        is Long -> n
        else -> throw IllegalArgumentException()
    }

    private fun JSONObject.row(): SyncRow {
        val id = requireNotNull(opt("id") as? String)
        val value = opt("value")
        require(value === JSONObject.NULL || value is String)
        require(valid(id, value as? String))
        return SyncRow(id, integer("rev"), value as? String)
    }

    fun response(batch: SyncBatch, json: JSONObject): SyncPage {
        require(batch.cursor >= 0 && batch.ops.size <= 16 && json.length() == 4)
        val cursor = json.integer("cursor")
        val more = requireNotNull(json.opt("more") as? Boolean)
        val replies = requireNotNull(json.optJSONArray("acks"))
        val rows = requireNotNull(json.optJSONArray("changes"))
        require(replies.length() == batch.ops.size && rows.length() <= 16)
        val revisions = mutableSetOf<Long>()
        val acks = batch.ops.mapIndexed { i, op ->
            val ack = requireNotNull(replies.optJSONObject(i))
            require(ack.length() == 5 && ack.opt("op") == op.op)
            val applied = requireNotNull(ack.opt("applied") as? Boolean)
            val row = ack.row()
            require(row.id == op.id && row.rev >= 0)
            if (row.rev == 0L) require(!applied && op.base > 0 && row.value == null)
            else require(revisions.add(row.rev))
            if (applied) require(row.rev > op.base && row.value == op.value)
            SyncAck(op.op, applied, row)
        }
        var previous = batch.cursor
        val ids = mutableSetOf<String>()
        val changes = List(rows.length()) { i ->
            val item = requireNotNull(rows.optJSONObject(i))
            require(item.length() == 3)
            val row = item.row()
            require(row.rev > previous && ids.add(row.id))
            previous = row.rev
            row
        }
        require(cursor == previous && (!more || changes.isNotEmpty()))
        // An earlier write may have been superseded before its replay reached us.
        for ((_, _, ack) in acks) {
            val latest = changes.find { it.id == ack.id }
            if (latest != null) require(latest.rev >= ack.rev)
            if (!more && ack.rev > batch.cursor) require(latest != null)
            changes.find { it.rev == ack.rev }?.let { require(it == ack) }
        }
        return SyncPage(acks, changes, cursor, more)
    }
}
