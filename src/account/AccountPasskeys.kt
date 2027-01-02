package dev.koolaid.macrotracker.rewrite

import android.app.Activity
import android.credentials.*
import android.os.Build
import android.os.Bundle
import android.os.OutcomeReceiver
import java.net.URI
import kotlin.concurrent.thread
import org.json.JSONObject

class UnconfirmedPasskeyLogout : Exception()

internal class PasskeyExchange(
    private val server: String,
    private val call: (String, String, JSONObject?, String?) -> JSONObject
) {
    fun begin(token: String?): JSONObject {
        val operation = if (token == null) "login" else "register"
        val origin = URI(server)
        require(origin.scheme == "https" && origin.host != null && origin.rawUserInfo == null &&
            origin.rawPath in listOf("", "/") && origin.query == null && origin.rawFragment == null)
        val options = call("POST", "/v1/passkeys/$operation/begin", null, token).getJSONObject("publicKey")
        val rp = if (token == null) options.opt("rpId") else options.optJSONObject("rp")?.opt("id")
        require(rp is String && rp.equals(origin.host, ignoreCase = true)) { "Invalid passkey domain" }
        return options
    }

    fun register(token: String, credential: JSONObject) {
        call("POST", "/v1/passkeys/register/finish", credential, token)
    }

    private fun JSONObject.requiredText(key: String): String {
        val value = opt(key)
        require(value is String && value.isNotBlank())
        return value
    }

    fun login(credential: JSONObject): AccountSession {
        val body = JSONObject().put("device", "phone").put("credential", credential)
        val token = call("POST", "/v1/passkeys/login/finish", body, null).requiredText("token")
        return try {
            val id = call("GET", "/v1/me", null, token).requiredText("account_id")
            AccountSession(server, id, token)
        } catch (failure: Exception) {
            try {
                call("POST", "/v1/logout", null, token)
            } catch (_: Exception) {
                throw UnconfirmedPasskeyLogout()
            }
            throw failure
        }
    }
}

object AccountPasskeys {
    fun available(activity: Activity): Boolean = Build.VERSION.SDK_INT >= 34 &&
        runCatching { PlatformPasskeys.available(activity) }.getOrDefault(false)

    fun enroll(activity: Activity, server: String, token: String, done: (Result<Unit>) -> Unit) =
        start(activity, server, token, done) { exchange, credential -> exchange.register(token, credential) }

    fun login(activity: Activity, server: String, done: (Result<AccountSession>) -> Unit) =
        start(activity, server, null, done) { exchange, credential -> exchange.login(credential) }

    private fun <T> failedRequest(): Result<T> =
        Result.failure(IllegalStateException("Passkey request not completed"))

    // Only the local logout warning is safe to disclose to the UI.
    internal fun <T> deliver(result: Result<T>, done: (Result<T>) -> Unit) {
        if (result.isSuccess || result.exceptionOrNull() is UnconfirmedPasskeyLogout) done(result)
        else done(failedRequest())
    }

    private fun <T> start(
        activity: Activity, server: String, token: String?, done: (Result<T>) -> Unit,
        finish: (PasskeyExchange, JSONObject) -> T
    ) {
        // Never forward network/provider exceptions or credential data to UI errors.
        fun fail() = done(failedRequest())
        if (!available(activity)) return fail()
        thread {
            val (exchange, options) = try {
                val api = AccountApi(server)
                val exchange = PasskeyExchange(api.server, api::call)
                exchange to exchange.begin(token)
            } catch (_: Exception) {
                activity.runOnUiThread { fail() }
                return@thread
            }
            activity.runOnUiThread {
                if (activity.isFinishing || activity.isDestroyed) return@runOnUiThread fail()
                try {
                    PlatformPasskeys.prompt(activity, options, token != null) { json ->
                        if (json == null) return@prompt fail()
                        thread {
                            val result = runCatching { finish(exchange, JSONObject(json)) }
                            activity.runOnUiThread { deliver(result, done) }
                        }
                    }
                } catch (_: Exception) {
                    fail()
                }
            }
        }
    }
}

// Keep API 34 classes out of the entry points loaded on older phones.
private object PlatformPasskeys {
    // Public-key provider wire format; these are Bundle keys, not an AndroidX dependency.
    private const val PREFIX = "androidx.credentials."
    private const val TYPE = PREFIX + "TYPE_PUBLIC_KEY_CREDENTIAL"

    fun available(activity: Activity) = activity.getSystemService(CredentialManager::class.java) != null

    fun prompt(activity: Activity, options: JSONObject, create: Boolean, reply: (String?) -> Unit) {
        val manager = checkNotNull(activity.getSystemService(CredentialManager::class.java))
        val subtype = if (create) "CREATE_PUBLIC_KEY_CREDENTIAL_REQUEST" else "GET_PUBLIC_KEY_CREDENTIAL_OPTION"
        val data = Bundle().apply {
            putString(PREFIX + "BUNDLE_KEY_SUBTYPE", PREFIX + "BUNDLE_VALUE_SUBTYPE_" + subtype)
            putString(PREFIX + "BUNDLE_KEY_REQUEST_JSON", options.toString())
        }
        val query = Bundle(data)
        if (create) {
            val user = options.getJSONObject("user")
            data.putBundle(PREFIX + "BUNDLE_KEY_REQUEST_DISPLAY_INFO", Bundle().apply {
                putString(PREFIX + "BUNDLE_KEY_USER_ID", user.getString("name"))
                putString(PREFIX + "BUNDLE_KEY_USER_DISPLAY_NAME", user.optString("displayName"))
            })
            val request = CreateCredentialRequest.Builder(TYPE, data, query).build()
            manager.createCredential(activity, request, null, activity.mainExecutor,
                object : OutcomeReceiver<CreateCredentialResponse, CreateCredentialException> {
                    override fun onError(error: CreateCredentialException) = reply(null)
                    override fun onResult(result: CreateCredentialResponse) = reply(runCatching {
                        result.data.getString(PREFIX + "BUNDLE_KEY_REGISTRATION_RESPONSE_JSON")
                    }.getOrNull())
                })
        } else {
            val option = CredentialOption.Builder(TYPE, data, query).build()
            val request = GetCredentialRequest.Builder(Bundle()).addCredentialOption(option).build()
            manager.getCredential(activity, request, null, activity.mainExecutor,
                object : OutcomeReceiver<GetCredentialResponse, GetCredentialException> {
                    override fun onError(error: GetCredentialException) = reply(null)
                    override fun onResult(result: GetCredentialResponse) = reply(runCatching {
                        val credential = result.credential
                        require(credential.type == TYPE)
                        credential.data.getString(PREFIX + "BUNDLE_KEY_AUTHENTICATION_RESPONSE_JSON")
                    }.getOrNull())
                })
        }
    }
}
