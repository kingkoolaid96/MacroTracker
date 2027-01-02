package dev.koolaid.macrotracker.rewrite

import java.net.URI
import java.net.URISyntaxException
import java.util.Locale
import java.io.ByteArrayOutputStream
import java.net.URL
import javax.net.ssl.HttpsURLConnection
import org.json.JSONObject

// Status 0 means transport failure or an unreadable successful response.
class AccountFailure(val status: Int) : Exception()

class AccountApi(server: String) {
    val server: String

    init {
        val uri = try { URI(server) } catch (_: URISyntaxException) { throw IllegalArgumentException() }
        val host = requireNotNull(uri.host).lowercase(Locale.ROOT)
        val port = uri.port
        require(uri.scheme.equals("https", true) && uri.rawUserInfo == null &&
            uri.rawPath in listOf("", "/") && uri.query == null && uri.rawFragment == null &&
            '%' !in host && !host.endsWith('.') && (port == -1 || port in 1..65535))
        val suffix = if (port == -1) "" else ":$port"
        require(uri.rawAuthority.equals(host + suffix, true))
        this.server = "https://" + host + if (port == 443) "" else suffix
    }

    fun call(method: String, path: String, body: JSONObject? = null, token: String? = null): JSONObject {
        require(method in listOf("GET", "POST", "PUT", "DELETE") && (method != "GET" || body == null))
        require(path.matches(Regex("/v1/[A-Za-z0-9_-]+(?:/[A-Za-z0-9_-]+)*")))
        require(token == null || (token.isNotEmpty() && token.all { it in '!'..'~' }))
        try {
            val connection = URL(server + path).openConnection() as HttpsURLConnection
            try {
                connection.instanceFollowRedirects = false
                connection.useCaches = false
                connection.connectTimeout = 10_000
                connection.readTimeout = 15_000
                connection.requestMethod = method
                connection.setRequestProperty("Accept", "application/json")
                connection.setRequestProperty("Cache-Control", "no-store")
                if (token != null) connection.setRequestProperty("Authorization", "Bearer $token")
                if (body != null) {
                    val bytes = body.toString().toByteArray()
                    connection.doOutput = true
                    connection.setRequestProperty("Content-Type", "application/json; charset=utf-8")
                    connection.setFixedLengthStreamingMode(bytes.size)
                    connection.outputStream.use { it.write(bytes) }
                }
                val status = connection.responseCode
                if (status !in 200..299) throw AccountFailure(status.coerceAtLeast(0))
                if (status == 204) return JSONObject()
                val bytes = ByteArrayOutputStream()
                connection.inputStream.use { input ->
                    val buffer = ByteArray(8192)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (bytes.size() + count > 256 * 1024) throw AccountFailure(0)
                        bytes.write(buffer, 0, count)
                    }
                }
                return JSONObject(bytes.toString("UTF-8"))
            } finally {
                connection.disconnect()
            }
        } catch (failure: AccountFailure) {
            throw failure
        } catch (_: Exception) {
            throw AccountFailure(0)
        }
    }
}
