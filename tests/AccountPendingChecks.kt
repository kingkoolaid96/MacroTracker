package dev.koolaid.macrotracker.rewrite

import org.json.JSONObject

fun main() {
    val p = AccountPending<String>()
    val events = mutableListOf<String>()
    check(!p.attach("first"))
    val ticket = p.begin("busy")
    p.detach()
    p.complete(ticket, { events += "discard" }) {
        events += "accepted:$this"
        p.remember { events += "code:$this" }
    }
    check(events.isEmpty())
    check(p.attach("second"))
    p.detach()
    check(p.attach("third"))
    check(events == listOf("accepted:second", "code:third"))
    val next = p.begin("busy")
    p.detach()
    check(!p.attach("fourth") && p.busy == "busy")
    p.complete(next, { error("discarded live result") }) { events += this }
    check(events.last() == "fourth" && p.busy == null)
    val stale = p.begin("waiting")
    p.close()
    p.complete(stale, { events += "discard" }) { error("accepted after dismissal") }
    check(events.last() == "discard")
    val response = JSONObject().put("account_id", "id").put("token", "token").put("recovery_code", "secret")
    check(response.signInResult("https://example.org", true).second == "secret")
    for (field in listOf("account_id", "token", "recovery_code")) {
        for (bad in listOf(JSONObject.NULL, 1, true, JSONObject(), " ")) {
            val invalid = JSONObject(response.toString()).put(field, bad)
            check(runCatching { invalid.signInResult("https://example.org", true) }.exceptionOrNull() is IllegalArgumentException)
            check(invalid.issuedToken() == if (field == "token") null else "token")
        }
    }
    var calls = 0
    val outcome = cleanSession({ error("disk") }, { calls++ })
    check(!outcome.local && outcome.remote && calls == 1)
    check(cleanSession({}, { throw AccountFailure(401) }).remote)
    check(!cleanSession({}, { throw AccountFailure(503) }).remote)
    println("Account pending checks passed")
}
