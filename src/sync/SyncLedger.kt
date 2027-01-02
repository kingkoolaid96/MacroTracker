package dev.koolaid.macrotracker.rewrite

import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

// Persist the last known server version and the exact operations sent, not a
// second mutable diary. Re-diff the live rows after every network round-trip.
internal class SyncLedger private constructor(private val owner: String) {
    private val known = linkedMapOf<String, SyncRow>()
    private val conflicts = linkedSetOf<String>()
    private val sending = linkedMapOf<String, SyncOp>()
    var bound = false; private set
    var enabled = false; private set
    var cursor = 0L; private set
    var failed = false
    var lastSuccess = 0L

    fun enable() { bound = true; enabled = true }
    fun pause() { check(bound); enabled = false }

    private fun dirty(live: Map<String, String>) = (live.keys + known.keys).filter {
        it !in conflicts && live[it] != known[it]?.value
    }

    fun status(live: Map<String, String>): SyncStatus {
        val pending = if (bound) (dirty(live).toSet() + sending.keys).size else 0
        val choices = conflicts.map {
            val row = known.getValue(it)
            SyncConflict(it, live[it], row.value, row.rev)
        }
        return SyncStatus(bound, enabled, pending, choices, lastSuccess, failed)
    }

    fun prepare(live: Map<String, String>): List<SyncOp> {
        check(enabled)
        if (sending.isEmpty()) {
            for (id in dirty(live).take(16)) {
                sending[id] = SyncOp(id, UUID.randomUUID().toString(), known[id]?.rev ?: 0L, live[id])
            }
        }
        return sending.values.toList()
    }

    // A request can be smaller than 16 records when escaped strings are large.
    fun restrictTo(batch: SyncBatch) {
        check(batch.cursor == cursor && batch.ops == sending.values.take(batch.ops.size))
        sending.keys.retainAll(batch.ops.map { it.id }.toSet())
    }

    fun accept(page: SyncPage, live: MutableMap<String, String>) {
        check(enabled && page.cursor >= cursor && page.acks.size == sending.size)
        for (ack in page.acks) {
            val row = ack.row
            val op = requireNotNull(sending.remove(row.id))
            check(op.op == ack.op && row.rev > op.base)
            if (ack.applied) check(row.value == op.value)
            known[row.id] = row
            if (!ack.applied && live[row.id] != row.value) conflicts.add(row.id)
        }
        for (row in page.changes) {
            val id = row.id
            val previous = known[id]
            if (previous != null && previous.rev >= row.rev) continue
            val local = live[id]
            when {
                local == row.value -> conflicts.remove(id)
                id in conflicts || local != previous?.value -> conflicts.add(id)
                row.value == null -> live.remove(id)
                else -> live[id] = row.value
            }
            known[id] = row
        }
        cursor = page.cursor
    }

    fun resolve(live: MutableMap<String, String>, choice: SyncConflict, keepLocal: Boolean) {
        check(enabled && choice in status(live).conflicts)
        if (!keepLocal) {
            if (choice.remote == null) live.remove(choice.id) else live[choice.id] = choice.remote
        }
        conflicts.remove(choice.id)
    }

    fun encode(): String {
        check(bound)
        val rows = JSONArray()
        for ((id, row) in known) rows.put(JSONArray().put(id).put(row.rev)
            .put(row.value ?: JSONObject.NULL).put(id in conflicts))
        val ops = JSONArray()
        for (op in sending.values) ops.put(JSONArray().put(op.id).put(op.op).put(op.base)
            .put(op.value ?: JSONObject.NULL))
        return JSONObject().put("version", 1).put("owner", owner).put("enabled", enabled)
            .put("cursor", cursor).put("success", lastSuccess).put("failed", failed)
            .put("rows", rows).put("sending", ops).toString()
    }

    companion object {
        // Local recovery may only turn transfers off. Never infer a session from the stored owner.
        fun pauseOffline(data: String?): String? {
            if (data == null) return null
            val state = JSONObject(data)
            check(state.getInt("version") == 1 && state.getString("owner").isNotBlank())
            if (!state.getBoolean("enabled")) return null
            return state.put("enabled", false).toString()
        }

        fun open(data: String?, owner: String): SyncLedger = SyncLedger(owner).apply {
            if (data == null) return@apply
            val obj = JSONObject(data)
            check(obj.getString("owner") == owner && obj.getInt("version") == 1)
            bound = true
            enabled = obj.getBoolean("enabled")
            cursor = obj.getLong("cursor")
            lastSuccess = obj.getLong("success")
            failed = obj.getBoolean("failed")
            val rows = obj.getJSONArray("rows")
            repeat(rows.length()) {
                val r = rows.getJSONArray(it)
                val id = r.getString(0)
                known[id] = SyncRow(id, r.getLong(1), if (r.isNull(2)) null else r.getString(2))
                if (r.getBoolean(3)) conflicts.add(id)
            }
            val ops = obj.getJSONArray("sending")
            repeat(ops.length()) {
                val r = ops.getJSONArray(it)
                val id = r.getString(0)
                sending[id] = SyncOp(id, r.getString(1), r.getLong(2), if (r.isNull(3)) null else r.getString(3))
            }
        }
    }
}
