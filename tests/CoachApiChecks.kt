package dev.koolaid.macrotracker.rewrite

import com.sun.net.httpserver.HttpsServer
import com.sun.net.httpserver.HttpsConfigurator
import java.net.InetSocketAddress
import java.io.File
import java.security.KeyStore
import javax.net.ssl.*
import org.json.JSONObject

fun main() {
    val dir = java.nio.file.Files.createTempDirectory("coach-api").toFile()
    val store = File(dir, "fixture.p12")
    val server = HttpsServer.create(InetSocketAddress("127.0.0.1", 0), 0)
    val previous = HttpsURLConnection.getDefaultSSLSocketFactory()
    try {
        check(ProcessBuilder("${System.getProperty("java.home")}/bin/keytool", "-genkeypair",
            "-keyalg", "EC", "-dname", "CN=localhost", "-ext", "SAN=ip:127.0.0.1",
            "-storetype", "PKCS12", "-keystore", store.path, "-storepass", "fixture").start().waitFor() == 0)
        val keys = KeyStore.getInstance("PKCS12")
        store.inputStream().use { keys.load(it, "fixture".toCharArray()) }
        val km = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm())
        km.init(keys, "fixture".toCharArray())
        val tm = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
        tm.init(keys)
        val tls = SSLContext.getInstance("TLS")
        tls.init(km.keyManagers, tm.trustManagers, null)
        server.httpsConfigurator = HttpsConfigurator(tls)
        HttpsURLConnection.setDefaultSSLSocketFactory(tls.socketFactory)
        val requests = java.util.concurrent.LinkedBlockingQueue<Pair<String, JSONObject>>()
        val replies = java.util.concurrent.ConcurrentLinkedQueue<Pair<Int, String>>()
        server.createContext("/") { e ->
            e.use {
                check(e.requestMethod == "POST" && e.requestHeaders.getFirst("Authorization") == "Bearer synthetic")
                check(e.requestHeaders.getFirst("Cache-Control") == "no-store")
                requests.add(e.requestURI.toString() to JSONObject(e.requestBody.reader().readText()))
                val (status, text) = replies.remove()
                val bytes = text.toByteArray()
                e.sendResponseHeaders(status, bytes.size.toLong())
                e.responseBody.write(bytes)
            }
        }
        server.start()
        val api = CoachApi(AccountSession("https://127.0.0.1:${server.address.port}", "account", "synthetic"))
        fun reply(text: String, status: Int = 200) { replies.add(status to text) }
        fun sent(action: String, body: String = "{}") {
            val (path, json) = requests.remove()
            check(path == "/v1/coaching/$action" && json.similar(JSONObject(body)))
        }
        fun failure(status: Int, call: () -> Unit) {
            val error = runCatching(call).exceptionOrNull()
            check(error is AccountFailure && error.status == status && error.message == null)
        }
        check(runCatching { failure(0) { error("unrelated") } }.isFailure)
        val id = "11223344-aaaa-4444-8181-123456789abc"
        val link = """{"id":"$id","owner":"owner-1","coach":"coach_2","role":"viewer","state":"active","side":"coach"}"""
        reply("""{"links":[$link]}""")
        check(api.list() == listOf(CoachLink(id, "owner-1", "coach_2", "viewer", "active", "coach")))
        sent("list")
        for (bad in listOf(link.replace("viewer", "admin"), link.replace("active", "revoked"),
            link.replace("owner-1", "Owner"), link.replace("owner-1", " owner-1"),
            link.replace("coach_2", "coach@host"), link.replace("coach_2", "owner-1"),
            link.replace("$id", "invalid"), link.replace("\"owner-1\"", "1"),
            link.replace("\"coach\"}", "\"both\"}"), link.dropLast(1) + ""","code":"private"}""", "$link,$link")) {
            reply("""{"links":[$bad]}""")
            failure(0) { api.list() }
            sent("list")
        }
        for (status in listOf(400, 401, 403, 409, 503, 302)) {
            reply("""{"error":"private"}""", status)
            failure(status) { api.list() }
            sent("list")
        }
        check(runCatching { api.invite("coach_2\t", "viewer") }.exceptionOrNull() is IllegalArgumentException)
        check(requests.isEmpty())
        val target = """{"id":"$id"}"""
        val permission = """{"id":"$id","role":"editor","collaborative":true,"history":true}"""
        val code = """{"code":"synthetic-code"}"""
        val ok = """{"ok":true}"""
        reply("""{"id":"$id","code":"synthetic-code"}""")
        check(api.invite(" CoAch_2  ", "editor") == CoachInvite(id, "synthetic-code"))
        sent("invite", """{"username":"coach_2","role":"editor"}""")
        reply("""{"owner":"owner-1","role":"editor"}""")
        check(api.preview("synthetic-code") == CoachPreview("owner-1", "editor"))
        sent("preview", code)
        reply(target)
        check(api.accept("synthetic-code") == id)
        sent("accept", code)
        reply(ok); api.confirm(id, "editor"); sent("confirm", permission)
        reply(ok); api.change(id, "editor"); sent("change", permission)
        val viewer = """{"id":"$id","role":"viewer","history":true}"""
        reply(ok); api.confirm(id, "viewer"); sent("confirm", viewer)
        reply(ok); api.change(id, "viewer"); sent("change", viewer)
        reply(ok); api.revoke(id); sent("revoke", target)
        reply(ok); api.leave(id); sent("leave", target)
        for (bad in listOf("{}", "[]", """{"ok":false}""", """{"ok":"true"}""", """{"ok":true,"extra":1}""")) {
            reply(bad)
            failure(0) { api.confirm(id, "editor") }
            sent("confirm", permission)
        }
        reply("""{"id":"$id","code":null}""")
        failure(0) { api.invite(" CoAch_2  ", "editor") }
        sent("invite", """{"username":"coach_2","role":"editor"}""")
        reply("""{"owner":"owner-1","role":"owner"}""")
        failure(0) { api.preview("synthetic-code") }
        sent("preview", code)
        reply(permission)
        failure(0) { api.accept("synthetic-code") }
        sent("accept", code)
        val record = "weight:2026-01-01"
        val value = """["175.25"]"""
        val rev = 3000000000L
        fun row(key: String, revision: Long, wire: String?) = JSONObject().put("id", key)
            .put("rev", revision).put("value", wire ?: JSONObject.NULL).toString()
        fun page(rows: String, cursor: Long, more: Boolean) =
            """{"rows":[$rows],"cursor":$cursor,"more":$more}"""
        fun readSent(cursor: Long) = sent("read", """{"id":"$id","cursor":$cursor}""")
        val first = page(row(record, rev, value), rev, true)
        reply(first)
        reply(page(row("goals:current", rev + 1, null) + "," + row(record, rev + 2, null), rev + 2, false))
        check(api.read(id).toSet() == setOf(CoachRow(record, rev + 2, null), CoachRow("goals:current", rev + 1, null)))
        readSent(0); readSent(rev)
        reply(page(row(record, rev, value), rev, false))
        check(api.read(id) == listOf(CoachRow(record, rev, value)))
        readSent(0)
        reply(page("", 0, false))
        check(api.read(id).isEmpty()); readSent(0)
        reply(first); reply("""{"error":"denied"}""", 403)
        failure(403) { api.read(id) }; readSent(0); readSent(rev)
        reply(first); reply(first)
        failure(0) { api.read(id) }; readSent(0); readSent(rev)
        val tooMany = (1L..17L).joinToString(",") { row("weight:2026-01-${it.toString().padStart(2, '0')}", it, value) }
        for (bad in listOf(page(tooMany, 17, false), page("", 0, true), page("", 1, false),
            first.replace("true", "\"true\""), first.replace("$rev", "\"$rev\""),
            first.replace("$rev", "$rev.5"), first.replace("$record", "notes:private"),
            first.replace("175.25", "-1"), page("""{"id":"$record","rev":1}""", 1, false),
            page("""{"id":"$record","rev":1,"value":12}""", 1, false),
            first.dropLast(1) + """, "extra":true}""")) {
            reply(bad); failure(0) { api.read(id) }; readSent(0)
        }
        fun editSent(wire: String?) = sent("edit", JSONObject().put("id", id).put("record", record)
            .put("base", rev).put("value", wire ?: JSONObject.NULL).toString())
        reply(ok); api.edit(id, record, rev, value); editSent(value)
        reply(ok); api.edit(id, record, rev, null); editSent(null)
        reply("""{"error":"conflict"}""", 409)
        failure(409) { api.edit(id, record, rev, value) }; editSent(value)
        check(runCatching { api.edit(id, record, 0, value) }.exceptionOrNull() is IllegalArgumentException)
        check(runCatching { api.edit(id, "goals:current", rev, null) }.exceptionOrNull() is IllegalArgumentException)
        check(runCatching { api.edit(id, record, rev, "[]") }.exceptionOrNull() is IllegalArgumentException)
        reply("""{"links":[]}""")
        check(api.list().isEmpty()); sent("list")
        for (bad in listOf("""{"links":null}""", "not-json", "X".repeat(256 * 1024 + 1))) {
            reply(bad); failure(0) { api.list() }; sent("list")
        }
        reply("""{"owner":"old@example.org","role":"viewer"}""")
        failure(0) { api.preview("synthetic-code") }; sent("preview", code)
        val goal = "goals:2026-01-01"
        val legacy = """["2100",null,"180",null,null,"02"]"""
        val goals = """["2100",null,"180",null,null,"02","170.123456789","-0.5"]"""
        val meal = """["2026-01-01","Rice","Lunch","100","1","1","120.123456789",null,null,null,null]"""
        fun writeSent(key: String, base: Long, wire: String?) = sent("write", JSONObject().put("id", id)
            .put("record", key).put("base", base).put("value", wire ?: JSONObject.NULL).toString())
        for ((key, wire) in listOf(record to value, goal to goals, "food:$id" to meal)) {
            reply(ok); api.write(id, key, 0, wire); writeSent(key, 0, wire)
            reply(ok); api.write(id, key, rev, wire); writeSent(key, rev, wire)
        }
        reply(ok); api.write(id, record, rev, null); writeSent(record, rev, null)
        for (status in listOf(403, 409)) {
            reply("{}", status); failure(status) { api.write(id, goal, rev, goals) }; writeSent(goal, rev, goals)
        }
        fun invalidWrite(key: String, base: Long, wire: String?) {
            check(runCatching { api.write(id, key, base, wire) }.exceptionOrNull() is IllegalArgumentException)
        }
        invalidWrite(record, -1, value)
        invalidWrite(record, 0, null)
        invalidWrite("goals:current", rev, legacy)
        invalidWrite(goal, rev, null)
        invalidWrite(goal, rev, legacy)
        invalidWrite(goal, rev, goals.replace("\"2100\"", "null"))
        check(runCatching { api.edit(id, goal, rev, goals) }.exceptionOrNull() is IllegalArgumentException)
        val day = "2026-01-01"
        fun event() = JSONObject().put("rev", rev).put("record", goal).put("day", day)
            .put("actor", "You").put("kind", "update").put("before", legacy).put("after", goals)
        fun history(events: String, more: Boolean = false) = """{"events":[$events],"more":$more}"""
        fun historySent(linkId: String, cursor: Long) = sent("history", """{"id":"$linkId","cursor":$cursor}""")
        val deleted = event().put("rev", rev - 1).put("record", "food:$id").put("actor", "Another coach")
            .put("kind", "delete").put("before", JSONObject.NULL).put("after", JSONObject.NULL)
        reply(history("${event()},$deleted", true))
        val events = api.history(id)
        check(events == CoachHistory(listOf(CoachEvent(rev, goal, day, "You", "update", legacy, goals),
            CoachEvent(rev - 1, "food:$id", day, "Another coach", "delete", null, null)), true))
        check(!events.toString().contains("2100"))
        historySent(id, 0)
        reply("{}", 403); failure(403) { api.history(id, rev - 1) }; historySent(id, rev - 1)
        reply(history(event().put("record", "goals:current").put("day", JSONObject.NULL)
            .put("actor", "Owner").put("after", legacy).toString()))
        check(api.history("").events.single().day == null); historySent("", 0)
        reply(history(event().put("actor", "coach_2").toString()))
        check(api.history("", rev + 1).events.single().actor == "coach_2"); historySent("", rev + 1)
        for (name in listOf("owner", "you", "Owner")) {
            reply(history(event().put("actor", name).toString()))
            check(api.history("").events.single().actor == name); historySent("", 0)
        }
        for (bad in listOf("You", "Another coach", "CoAch", "coach ", "c@host")) {
            reply(history(event().put("actor", bad).toString()))
            failure(0) { api.history("") }; historySent("", 0)
        }
        for (bad in listOf("owner", "you")) {
            reply(history(event().put("actor", bad).toString()))
            failure(0) { api.history(id) }; historySent(id, 0)
        }
        reply(history("")); check(api.history(id, rev) == CoachHistory(emptyList(), false)); historySent(id, rev)
        reply(history(event().toString())); failure(0) { api.history(id, rev) }; historySent(id, rev)
        for (bad in listOf(history("", true), history("${event()},${event()}"), history("$deleted,${event()}"),
            history((0..8).joinToString(",") { event().put("rev", rev - it).toString() }),
            history(event().toString()).replace("false", "\"false\""), history(deleted.put("before", meal).toString()))) {
            reply(bad); failure(0) { api.history(id) }; historySent(id, 0)
        }
        for ((key, bad) in listOf("rev" to "1", "rev" to 0, "actor" to "coach_2", "day" to "2026-02-30",
            "record" to "notes:private", "kind" to "unknown", "before" to 1, "after" to "[]", "extra" to true)) {
            reply(history(event().put(key, bad).toString())); failure(0) { api.history(id) }; historySent(id, 0)
        }
        check(requests.isEmpty() && replies.isEmpty())
        println("Coach API checks passed")
    } finally {
        server.stop(0)
        HttpsURLConnection.setDefaultSSLSocketFactory(previous)
        dir.deleteRecursively()
    }
}
