import dev.koolaid.macrotracker.rewrite.*

import com.sun.net.httpserver.HttpsServer
import com.sun.net.httpserver.HttpsConfigurator
import java.net.InetSocketAddress
import java.io.File
import java.security.KeyStore
import javax.net.ssl.*
import org.json.JSONObject

fun main() {
    check(accountUsername("  9_-  ") == "9_-")
    check(accountUsername("I".repeat(32)) == "i".repeat(32))
    for (bad in listOf("", "ab", "a".repeat(33), "-ab", "_ab", "a b", "a@b", "a.b", "ébc",
        "\u212Aab", "\u00a0abc", "\tabc", "abc\n", "abc\r")) check(accountUsername(bad) == null)
    for ((form, path, key) in listOf(Triple(AccountForm.LOGIN, "/v1/login", null),
        Triple(AccountForm.REGISTER, "/v1/register", "invite"), Triple(AccountForm.RECOVER, "/v1/recover", "code"))) {
        val expected = JSONObject().put("username", "i_am-9").put("password", " spaced password ").put("device", "Android")
        if (key != null) expected.put(key, "Case-Sensitive")
        check(form.path == path)
        check(form.body("  I_Am-9 ", " spaced password ", key?.let { "Case-Sensitive" })!!.similar(expected))
        check(form.body("abc\t", " spaced password ", "code") == null)
    }
    check(AccountApi("HTTPS://Coach.Example:443/").server == "https://coach.example")
    check(AccountApi("https://localhost:8443").server == "https://localhost:8443")
    for (bad in listOf("http://host", "https:///host", "https://@host", "https://user:secret@host",
        "https://host/path", "https://host//", "https://host?", "https://host#", "https://host:",
        "https://host:0", "https://host:65536", "https://host%2f", "https://host\\@other")) {
        val error = runCatching { AccountApi(bad) }.exceptionOrNull()
        check(error is IllegalArgumentException && "secret" !in error.toString())
    }
    vaultChecks()
    transportChecks()
    println("Account API checks passed")
}

// One disposable certificate, trusted only in this JVM. No hostname verification bypass.
private fun transportChecks() {
    val dir = java.nio.file.Files.createTempDirectory("account-api").toFile()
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
        val hits = java.util.concurrent.atomic.AtomicInteger()
        server.createContext("/") { exchange ->
            hits.incrementAndGet()
            val (status, text) = when (exchange.requestURI.path) {
                "/v1/login" -> if (exchange.requestMethod == "POST" &&
                    exchange.requestBody.bufferedReader().readText() == "{\"device\":\"phone\"}")
                    200 to "{\"token\":\"fixture\"}" else 400 to ""
                "/v1/logout" -> if (exchange.requestHeaders.getFirst("Authorization") == "Bearer fixture")
                    204 to "" else 401 to "secret"
                "/v1/redirect" -> {
                    exchange.responseHeaders.add("Location", "/v1/login")
                    302 to "secret"
                }
                "/v1/large" -> 200 to (" ".repeat(1024 * 1024) + "{}")
                "/v1/broken" -> 200 to "secret"
                else -> 401 to "secret"
            }
            exchange.sendResponseHeaders(status, if (status == 204) -1L else 0L)
            exchange.responseBody.use { it.write(text.toByteArray()) }
        }
        server.start()
        val api = AccountApi("https://127.0.0.1:${server.address.port}")
        val token = api.call("POST", "/v1/login", JSONObject().put("device", "phone")).getString("token")
        check(api.call("POST", "/v1/logout", token = token).length() == 0)
        for ((path, code) in mapOf("redirect" to 302, "me" to 401, "large" to 0, "broken" to 0)) {
            val error = runCatching { api.call("GET", "/v1/$path", token = token) }.exceptionOrNull()
            check(error is AccountFailure && error.status == code && error.cause == null && error.message == null)
        }
        for (path in listOf("//other", "/v1/../login", "/v1/login?secret", "/v1/%2e")) {
            check(runCatching { api.call("GET", path) }.exceptionOrNull() is IllegalArgumentException)
        }
        check(hits.get() == 6)
    } finally {
        HttpsURLConnection.setDefaultSSLSocketFactory(previous)
        server.stop(0)
        dir.deleteRecursively()
    }
}

private fun vaultChecks() {
    val dir = java.nio.file.Files.createTempDirectory("vault").toFile()
    try {
        val file = File(dir, "session")
        val key = javax.crypto.KeyGenerator.getInstance("AES").generateKey()
        val session = AccountSession("https://coach.example", "account-fixture", "secret-token")
        val vault = SessionVault(file) { key }
        check(vault.read() == null && session.token !in session.toString())
        vault.save(session)
        val first = file.readBytes()
        check(listOf(session.token, session.accountId, session.server).none { it in String(first) })
        vault.save(session)
        check(!first.contentEquals(file.readBytes()))
        check(SessionVault(file) { key }.read() == session)
        val unavailable = SessionVault(file) { throw java.security.KeyStoreException() }
        check(runCatching { unavailable.read() }.exceptionOrNull() is java.security.KeyStoreException)
        check(runCatching { unavailable.save(session) }.exceptionOrNull() is java.security.KeyStoreException)
        check(runCatching { vault.save(session.copy(server = "http://host")) }.exceptionOrNull() is IllegalArgumentException)
        check(vault.read() == session)
        first[0] = first[0].inc()
        file.writeBytes(first)
        check(runCatching { vault.read() }.exceptionOrNull() is javax.crypto.AEADBadTagException)
        vault.clear()
        vault.clear()
        check(!file.exists() && vault.read() == null)
    } finally {
        dir.deleteRecursively()
    }
}
