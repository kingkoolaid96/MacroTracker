package dev.koolaid.macrotracker.rewrite

import org.json.JSONArray
import org.json.JSONObject

private const val uuid = "01234567-abcd-4321-89ab-0123456789ab"
private const val food = "food:$uuid"
private const val weight = "weight:2024-02-29"
private const val record = """["2024-02-29","Rice","Dinner","100","2.5","1","150","0",null,"1.2E-4",null]"""

private fun rejects(action: () -> Unit) {
    try { action() } catch (_: IllegalArgumentException) { return }
    error("Invalid wire data was accepted")
}

fun main() {
    check(SyncWire.valid(food, record))
    check(SyncWire.valid(weight, """["150.5"]"""))
    check(SyncWire.valid("goals:current", """[null,"2",null,null,"1","14"]"""))
    check(SyncWire.valid("goals:2024-02-29", null))
    val dated = "goals:2024-02-29"
    val legacy = """["2000",null,"100",null,null,"02"]"""
    val extended = JSONArray(legacy).put("170.123456789").put("-0.75").toString()
    check(SyncWire.valid(dated, legacy) && SyncWire.valid(dated, extended))
    check(!SyncWire.valid("goals:current", extended))
    check(!SyncWire.valid(dated, JSONArray(legacy).put("175").toString()))
    for (weekly in listOf("0", "+1.5", JSONObject.NULL))
        check(SyncWire.valid(dated, JSONArray(legacy).put(JSONObject.NULL).put(weekly).toString()))
    for ((i, bad) in listOf(1 to "-1", 5 to "00", 6 to "0", 6 to "-1", 6 to "NaN",
        7 to 1, 7 to "1e500", 7 to "0x1p4", 7 to "", 8 to JSONObject.NULL))
        check(!SyncWire.valid(dated, JSONArray(extended).put(i, bad).toString()))
    for (bad in listOf("weight:2023-02-29", "goals:2024-2-01", "food:${uuid.uppercase()}", "settings"))
        check(!SyncWire.valid(bad, null))
    for (bad in listOf("0", "-1", "NaN", "1e500", " 1", "2f", "0x1p4"))
        check(!SyncWire.valid(weight, JSONArray().put(bad).toString()))
    for (bad in listOf("[1]", "[null]", "['2']", "[\"2\"]x", "[\"2\",]", "[]"))
        check(!SyncWire.valid(weight, bad))
    for (bad in listOf("11", "5", "-"))
        check(!SyncWire.valid("goals:current", """[null,null,null,null,null,"$bad"]"""))
    for ((index, bad) in listOf(0 to "2024-04-31", 1 to " ", 2 to 1, 3 to "0", 4 to "-1", 5 to "3",
        6 to JSONObject.NULL, 7 to "-1", 8 to 1, 9 to "Infinity", 10 to "", 11 to "extra"))
        check(!SyncWire.valid(food, JSONArray(record).put(index, bad).toString()))

    check(!SyncWire.valid("goals:current", """[null,"0",null,null,"1","14"]"""))
    check(SyncWire.valid(weight, """[".5"]"""))
    check(!SyncWire.valid(food, record.replace("Rice", """\ud800""")))
    check(SyncWire.valid(food, record.replace("Rice", """\ud83c\udf75""")))

    val op = SyncOp(food, uuid, 1, record)
    val batch = SyncBatch(2, listOf(op))
    val body = SyncWire.request(batch)
    val item = body.getJSONArray("ops").getJSONObject(0)
    check(body.length() == 2 && body.getLong("cursor") == 2L && item.length() == 4)
    check(item.get("value") == record && item.get("op") == uuid && item.get("id") == food && item.getLong("base") == 1L)
    val ops = List(17) { i ->
        val key = uuid.dropLast(2) + i.toString().padStart(2, '0')
        SyncOp("food:$key", key, 0, null)
    }
    check(SyncWire.batch(0, ops) == SyncBatch(0, ops.take(16)))
    check(SyncWire.request(SyncBatch(0, ops.take(1))).getJSONArray("ops").getJSONObject(0).get("value") === JSONObject.NULL)
    val large = ops.map { it.copy(value = record.replace("Rice", "菜".repeat(1300))) }
    val limited = SyncWire.batch(2, large)
    check(limited.ops == large.take(14) && SyncWire.request(limited).toString().toByteArray().size < 60000)
    rejects { SyncWire.batch(0, listOf(op.copy(value = record.replace("Rice", "菜".repeat(1400))))) }
    rejects { SyncWire.request(SyncBatch(0, large.take(15))) }
    rejects { SyncWire.request(SyncBatch(0, ops)) }
    rejects { SyncWire.batch(-1, emptyList()) }
    rejects { SyncWire.batch(0, listOf(op.copy(base = -1))) }
    rejects { SyncWire.batch(0, listOf(op.copy(op = uuid.uppercase()))) }
    rejects { SyncWire.batch(0, listOf(op, op.copy(id = weight, value = null))) }
    rejects { SyncWire.batch(0, listOf(op, op.copy(op = ops.first().op))) }

    val first = large.take(14)
    val last = ops[14].copy(value = record)
    val used = SyncWire.request(limited).toString().toByteArray().size + 1 +
        SyncWire.request(SyncBatch(2, listOf(last))).getJSONArray("ops").getJSONObject(0).toString().toByteArray().size
    fun padded(bytes: Int) = first + last.copy(value = record.replace("Rice", "Rice" + "a".repeat(bytes - used)))
    check(SyncWire.request(SyncWire.batch(2, padded(59999))).toString().toByteArray().size == 59999)
    check(SyncWire.batch(2, padded(60000)).ops == first)

    fun row(id: String, rev: Long, value: String?) = JSONObject().put("id", id).put("rev", rev)
        .put("value", value ?: JSONObject.NULL)
    fun page() = JSONObject().put("cursor", 5).put("more", false)
        .put("acks", JSONArray().put(row(food, 3, record).put("op", uuid).put("applied", true)))
        .put("changes", JSONArray().put(row(food, 3, record)).put(row(weight, 5, null)))
    fun JSONObject.ack() = getJSONArray("acks").getJSONObject(0)
    fun JSONObject.last() = getJSONArray("changes").getJSONObject(1)
    val saved = SyncRow(food, 3, record)
    check(SyncWire.response(batch, page()) == SyncPage(listOf(SyncAck(uuid, true, saved)),
        listOf(saved, SyncRow(weight, 5, null)), 5, false))
    val replay = page().apply { getJSONArray("changes").put(0, row(food, 4, null)) }
    check(SyncWire.response(batch, replay).acks.single().row == saved)
    val conflict = page().apply { ack().put("applied", false).put("value", JSONObject.NULL).put("rev", 2) }
    check(SyncWire.response(batch, conflict).acks.single() == SyncAck(uuid, false, SyncRow(food, 2, null)))
    val pull = SyncBatch(2, emptyList())
    val empty = JSONObject("""{"cursor":2,"more":false,"acks":[],"changes":[]}""")
    check(SyncWire.response(pull, empty) == SyncPage(emptyList(), emptyList(), 2, false))
    rejects { SyncWire.response(pull, empty.put("more", true)) }
    rejects { SyncWire.response(pull, empty.put("more", false).put("cursor", 3)) }
    fun invalid(edit: JSONObject.() -> Unit) = rejects { SyncWire.response(batch, page().apply(edit)) }
    invalid { put("more", "false") }
    invalid { put("owner", uuid) }
    invalid { put("cursor", "5") }
    invalid { put("cursor", 5.0) }
    invalid { put("cursor", 4) }
    invalid { put("acks", JSONArray()) }
    invalid { ack().put("op", ops.first().op) }
    invalid { ack().put("id", ops.first().id) }
    invalid { ack().put("applied", 1) }
    invalid { ack().put("value", JSONObject.NULL) }
    invalid { ack().put("rev", 1) }
    invalid { ack().put("rev", 0).put("applied", false) }
    invalid { last().remove("value") }
    invalid { last().put("value", JSONArray()) }
    invalid { last().put("value", "[1]") }
    invalid { last().put("id", food) }
    invalid { last().put("rev", "5") }
    invalid { last().put("rev", 3); put("cursor", 3) }
    invalid { getJSONArray("changes").getJSONObject(0).put("rev", 2) }
    invalid { getJSONArray("changes").getJSONObject(0).put("value", JSONObject.NULL) }
    val rows = JSONArray()
    ops.forEachIndexed { i, o -> rows.put(row(o.id, i + 3L, null)) }
    val full = empty.put("changes", rows).put("cursor", 19)
    rejects { SyncWire.response(pull, full) }
    rows.remove(16)
    check(SyncWire.response(pull, full.put("cursor", 18).put("more", true)).more)
    println("Sync wire checks passed")
}
