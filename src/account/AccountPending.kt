package dev.koolaid.macrotracker.rewrite

import org.json.JSONObject

// Main-thread only. Detach drops the old dialog; never serialize callbacks or secrets.
internal class AccountPending<T : Any>(private val live: (T) -> Boolean = { true }) {
    private var target: T? = null
    private var generation = 0
    private var replay: (T.() -> Unit)? = null
    private var abandoned: (() -> Unit)? = null
    var onClose: (() -> Unit)? = null
    var busy: String? = null
        private set

    fun attach(view: T): Boolean {
        target = view
        val action = replay ?: return false
        replay = null
        abandoned = null
        view.action()
        return true
    }

    fun detach() { target = null }
    fun remember(action: (T.() -> Unit)?) { replay = action }

    fun begin(title: String): Int {
        check(busy == null)
        replay = null
        busy = title
        return ++generation
    }

    fun complete(ticket: Int, discard: () -> Unit, deliver: T.() -> Unit) {
        if (ticket != generation || busy == null) return discard()
        busy = null
        val view = target
        if (view == null) {
            replay = deliver
            abandoned = discard
        } else if (live(view)) view.deliver() else discard()
    }

    fun close() {
        generation++
        busy = null
        detach()
        replay = null
        abandoned?.invoke()
        abandoned = null
        onClose?.invoke()
        onClose = null
    }
}

internal fun JSONObject.issuedToken() = (opt("token") as? String)?.takeIf {
    it.isNotEmpty() && it.all { c -> c in '!'..'~' }
}

internal fun JSONObject.signInResult(server: String, needsCode: Boolean): Pair<AccountSession, String?> {
    fun text(key: String) = requireNotNull((opt(key) as? String)?.takeIf { it.isNotBlank() })
    val session = AccountSession(server, text("account_id"), requireNotNull(issuedToken()))
    return session to if (needsCode) text("recovery_code") else null
}

internal class Cleanup(val local: Boolean, val remote: Boolean)

internal fun cleanSession(clear: () -> Unit, revoke: () -> Unit): Cleanup {
    val local = runCatching(clear).isSuccess
    val remote = runCatching(revoke)
    return Cleanup(local, remote.isSuccess || (remote.exceptionOrNull() as? AccountFailure)?.status == 401)
}
