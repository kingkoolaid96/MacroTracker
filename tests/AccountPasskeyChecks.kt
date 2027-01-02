package dev.koolaid.macrotracker.rewrite

import org.json.JSONObject

fun main() {
    val origin = "https://coach.example:8443"
    val options = JSONObject("""{"rp":{"id":"coach.example"},"challenge":"abc"}""")
    val registration = JSONObject("""{"id":"pk","response":{"attestationObject":"xyz"}}""")
    val paths = mutableListOf<String>()
    val exchange = PasskeyExchange(origin) { method, path, body, token ->
        paths.add(path)
        check(method == "POST" && token == "existing")
        when (path) {
            "/v1/passkeys/register/begin" -> {
                check(body == null)
                JSONObject().put("publicKey", options)
            }
            "/v1/passkeys/register/finish" -> {
                check(body === registration)
                JSONObject()
            }
            else -> error("Unexpected path")
        }
    }
    check(exchange.begin("existing") === options)
    exchange.register("existing", registration)
    check(paths.size == 2)

    val assertion = JSONObject("""{"id":"pk","response":{"userHandle":"AQID"}}""")
    val request = JSONObject("""{"rpId":"coach.example","challenge":"def"}""")
    paths.clear()
    val signIn = PasskeyExchange(origin) { method, path, body, token ->
        paths.add(path)
        when (path) {
            "/v1/passkeys/login/begin" -> {
                check(method == "POST" && token == null && body == null)
                JSONObject().put("publicKey", request)
            }
            "/v1/passkeys/login/finish" -> {
                check(method == "POST" && token == null && body != null)
                check(body.length() == 2 && body.getString("device") == "phone")
                check(body.getJSONObject("credential") === assertion)
                JSONObject().put("token", "fresh")
            }
            "/v1/me" -> {
                check(method == "GET" && token == "fresh" && body == null)
                JSONObject().put("account_id", "verified")
            }
            else -> error("Unexpected path")
        }
    }
    check(signIn.begin(null) === request)
    val session = signIn.login(assertion)
    check(session.server == origin && session.token == "fresh" && session.accountId == "verified")
    check(paths == listOf("/v1/passkeys/login/begin", "/v1/passkeys/login/finish", "/v1/me"))

    for (token in listOf(null, "existing")) {
        val mismatch = JSONObject("""{"rpId":"example","rp":{"id":"coach.example.evil"}}""")
        val wrongRp = PasskeyExchange(origin) { _, _, _, _ -> JSONObject().put("publicKey", mismatch) }
        val failure = runCatching { wrongRp.begin(token) }.exceptionOrNull()
        check(failure is IllegalArgumentException && failure.message == "Invalid passkey domain")
    }
    var calls = 0
    val insecure = PasskeyExchange("http://coach.example") { _, _, _, _ -> calls++; JSONObject() }
    check(runCatching { insecure.begin("existing") }.exceptionOrNull() is IllegalArgumentException)
    check(calls == 0)

    for (bad in listOf(" ", 42, JSONObject.NULL)) {
        calls = 0
        val invalid = PasskeyExchange(origin) { _, _, _, _ -> calls++; JSONObject().put("token", bad) }
        check(runCatching { invalid.login(assertion) }.exceptionOrNull() is IllegalArgumentException)
        check(calls == 1)
    }

    val offline = AccountFailure(0)
    for (bad in listOf(null, " ", 42, JSONObject.NULL, offline)) {
        paths.clear()
        val unverified = PasskeyExchange(origin) { method, path, body, token ->
            paths.add(path)
            when (path) {
                "/v1/passkeys/login/finish" -> JSONObject().put("token", "issued")
                "/v1/me" -> {
                    if (bad === offline) throw offline
                    JSONObject().put("account_id", bad)
                }
                "/v1/logout" -> {
                    check(method == "POST" && body == null && token == "issued")
                    JSONObject()
                }
                else -> error("Unexpected path")
            }
        }
        val failure = runCatching { unverified.login(assertion) }.exceptionOrNull()
        check(if (bad === offline) failure === offline else failure is IllegalArgumentException)
        check(paths == listOf("/v1/passkeys/login/finish", "/v1/me", "/v1/logout")) { "Unverified session: $paths" }
    }
    paths.clear()
    val uncertain = PasskeyExchange(origin) { _, path, _, _ ->
        paths.add(path)
        when (path) {
            "/v1/passkeys/login/finish" -> JSONObject().put("token", "issued")
            "/v1/me" -> throw offline
            "/v1/logout" -> error("sensitive provider details")
            else -> error("Unexpected path")
        }
    }
    val warning = runCatching { uncertain.login(assertion) }.exceptionOrNull()
    check(paths == listOf("/v1/passkeys/login/finish", "/v1/me", "/v1/logout"))
    check(warning is UnconfirmedPasskeyLogout)
    check(warning.message == null && warning.cause == null)
    val delivered = mutableListOf<Result<AccountSession>>()
    AccountPasskeys.deliver(Result.success(session)) { delivered.add(it) }
    AccountPasskeys.deliver<AccountSession>(Result.failure(Exception("secret"))) { delivered.add(it) }
    AccountPasskeys.deliver<AccountSession>(Result.failure(warning)) { delivered.add(it) }
    check(delivered.size == 3 && delivered[0].getOrNull() === session)
    val sanitized = delivered[1].exceptionOrNull()
    check(sanitized is IllegalStateException && sanitized.message == "Passkey request not completed" && sanitized.cause == null)
    check(delivered[2].exceptionOrNull() === warning) { "Logout warning lost before callback" }
    println("Passkey checks passed")
}
