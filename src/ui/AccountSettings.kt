package dev.koolaid.macrotracker.rewrite

import android.app.Dialog
import android.text.InputType
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.LinearLayout
import android.widget.ScrollView
import kotlin.concurrent.thread

internal fun Main.accountSettings() {
    if (accountDialog == null) resumeAccount(AccountPending { it.live() })
}

internal fun Main.resumeAccount(state: AccountPending<AccountDialog>) {
    accountDialog = AccountDialog(this, state).also { it.open() }
}

internal fun Main.retainAccount() = accountDialog?.detach()
internal fun Main.destroyAccount() { accountDialog?.close() }

private const val PROFILE_NOTICE = "Use a trusted Android profile that only you use. " +
    "After logout, anyone with access to this profile can still read and export your local diary."
private const val WARNING = "Could not confirm server logout. Revoke this session from another device."

private fun revokeIssued(server: String, token: String) {
    AccountApi(server).call("POST", "/v1/logout", token = token)
}

private fun discard(context: android.content.Context, server: String, token: String?) {
    thread {
        if (token == null || !cleanSession({}, { revokeIssued(server, token) }).remote) {
            android.os.Handler(context.mainLooper).post {
                android.widget.Toast.makeText(context, WARNING, android.widget.Toast.LENGTH_LONG).show()
            }
        }
    }
}

internal class AccountDialog(private val main: Main, private val pending: AccountPending<AccountDialog>) {
    private val dialog = Dialog(main)
    private val scroll = ScrollView(main)
    private val content = main.stack()
    private val header = main.stack(true)
    private val heading = main.run { header.label("", 20, ink, true) }
    private val closeButton = main.run {
        header.action("×") { this@AccountDialog.close() }.apply {
            contentDescription = "Close account"
            textSize = 22f
            setPadding(0, 0, 0, 0)
            layoutParams = LinearLayout.LayoutParams(px(48), px(48))
        }
    }

    fun open() {
        dialog.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE)
        dialog.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        dialog.setCanceledOnTouchOutside(false)
        content.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        scroll.addView(content)
        val root = main.stack()
        header.setBackgroundColor(main.card)
        header.setPadding(main.px(16), main.px(6), main.px(8), main.px(6))
        root.addView(header)
        root.addView(scroll)
        dialog.setContentView(root)
        dialog.setOnDismissListener { close() }
        dialog.show()
        dialog.window?.setLayout(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        if (!pending.attach(this)) pending.busy?.let { waiting(it) } ?: restore()
    }

    fun live() = dialog.isShowing && !main.isDestroyed && !main.isFinishing

    fun detach(): AccountPending<AccountDialog>? {
        if (!dialog.isShowing) return null
        pending.detach()
        release()
        return pending
    }

    private fun release() {
        main.accountDialog = null
        dialog.setOnDismissListener(null)
        dialog.dismiss()
        content.removeAllViews()
    }

    fun close() {
        if (main.accountDialog !== this) return
        pending.close()
        release()
    }

    private fun screen(title: String, dismissible: Boolean = true,
                       build: LinearLayout.() -> Unit): Unit = main.run {
        dialog.setCancelable(dismissible)
        heading.text = title
        closeButton.visibility = if (dismissible) View.VISIBLE else View.GONE
        dialog.currentFocus?.let { hideKeyboard(it) }
        content.removeAllViews()
        scroll.scrollTo(0, 0)
        content.panel().apply(build)
    }

    private fun LinearLayout.input(name: String, variation: Int = InputType.TYPE_TEXT_VARIATION_PASSWORD) =
        with(main) {
            field(name, number = false).apply {
                inputType = InputType.TYPE_CLASS_TEXT or variation
                isSaveEnabled = false
                imeOptions = imeOptions or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
            }
        }

    private fun LinearLayout.offlinePause(): Unit = main.run {
        label("Before restoring a backup, pause sync on this device. This keeps the account link and pending changes. No sign-in needed.")
        action("Pause sync offline") {
            if (!live() || !isAttachedToWindow || pending.busy != null) return@action
            val context = main.applicationContext
            request("Pausing…", { PersonalSync.pauseOffline(context) }) { result ->
                screen(if (result.isSuccess) "Sync is off on this device" else "Could not confirm pause") {
                    if (result.isSuccess) label("Export your local diary before you restore a backup. Resuming sync can send changes and deletions.")
                    else label("Try again before restoring a backup.")
                }
            }
        }
    }

    private fun chooseServer(notice: String = ""): Unit = main.run {
        screen("Account") {
            if (notice.isNotEmpty()) label(notice)
            label("Optional. No diary sync without your permission. You can keep logging offline.", 15, dim)
            label("Only use a server you trust. Its operator can see your credentials and the server can read any data you send.")
            val address = input("https://server.example", InputType.TYPE_TEXT_VARIATION_URI)
            action("Use this server", true) {
                val server = runCatching { AccountApi(address.str()).server }.getOrNull()
                if (server != null) signIn(server) else address.error = "Enter an HTTPS server without a path, query or credentials."
            }
            offlinePause()
        }
    }

    private val vault by lazy { SessionVault(main) }

    private fun restore(): Unit = main.run {
        runCatching { vault.read() }.fold(
            { if (it == null) chooseServer() else connected(it) },
            {
                screen("Could not read saved sign-in") {
                    action("Retry") { restore() }
                    offlinePause()
                    action("Forget saved sign-in") {
                        screen("Forget on this device?") {
                            label(PROFILE_NOTICE)
                            label("This cannot revoke the session on the server. Revoke it from another device.")
                            action("Forget") {
                                runCatching { vault.clear() }.fold(
                                    { chooseServer("Saved sign-in removed.") },
                                    { toast("Could not remove the saved sign-in. Please retry.") },
                                )
                            }
                            action("Cancel") { dialog.dismiss() }
                        }
                    }
                }
            },
        )
    }

    private fun waiting(title: String) {
        screen(title, dismissible = false) {}
    }

    private fun begin(title: String): Int {
        waiting(title)
        return pending.begin(title)
    }

    private fun <R> request(title: String, work: () -> R, dropped: (Result<R>) -> Unit = {},
                            done: AccountDialog.(Result<R>) -> Unit) {
        val ticket = begin(title)
        thread {
            val result = runCatching(work)
            main.runOnUiThread { pending.complete(ticket, { dropped(result) }) { done(result) } }
        }
    }

    private fun errorText(error: Throwable) = when ((error as? AccountFailure)?.status) {
        400 -> "Check the details and try again."
        401 -> "Access denied. Check your details or log in again."
        429 -> "Too many attempts. Wait before trying again."
        else -> "Could not confirm the request. Check the server and your connection."
    }

    private fun signIn(server: String, form: AccountForm = AccountForm.LOGIN, notice: String = ""): Unit = main.run {
        screen(form.title) {
            label(server, 16, ink, true)
            if (notice.isNotEmpty()) label(notice)
            if (form == AccountForm.RECOVER) label("Resetting your password signs out all devices, removes all passkeys and replaces your recovery code.")
            label(PROFILE_NOTICE)
            if (form == AccountForm.REGISTER) {
                label("This single-use invite code is not tied to a username. Anyone with it can register within 24 hours of issue. Keep it private. It’s separate from a 15-minute coach code.")
                label("$USERNAME_RULES Usernames are stored in lowercase.", 14, dim)
            }
            val username = input("Username", InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS)
            val extra = when (form) {
                AccountForm.REGISTER -> input("Invite code")
                AccountForm.RECOVER -> input("Recovery code")
                AccountForm.LOGIN -> null
            }
            val password = input(if (form == AccountForm.RECOVER) "New password" else "Password")
            if (extra != null) label("Use at least 12 characters for your password.", 14, dim)
            action(form.title, true) {
                if (password.text.isEmpty() || extra?.str()?.isEmpty() == true) {
                    toast("Fill in all fields")
                    return@action
                }
                if (extra != null && Character.codePointCount(password.text, 0, password.length()) < 12) {
                    password.error = "Use at least 12 characters"
                    return@action
                }
                val body = form.body(username.text.toString(), password.text.toString(), extra?.str())
                if (body == null) {
                    username.error = USERNAME_RULES
                    return@action
                }
                password.text.clear()
                extra?.text?.clear()
                val context = main.applicationContext
                request("Contacting server…", { AccountApi(server).call("POST", form.path, body) },
                    { result -> result.onSuccess { discard(context, server, it.issuedToken()) } }) { result ->
                    result.mapCatching { it.signInResult(server, form != AccountForm.LOGIN) }.fold(
                        { (session, code) -> accept(session, code) },
                        { error ->
                            result.onSuccess { discard(context, server, it.issuedToken()) }
                            signIn(server, form, errorText(error))
                        },
                    )
                }
            }
            if (form == AccountForm.LOGIN) {
                if (AccountPasskeys.available(main)) action("Log in with passkey") {
                    val ticket = begin("Waiting for passkey…")
                    val context = main.applicationContext
                    AccountPasskeys.login(main, server) { result ->
                        val session = result.getOrNull()
                        val uncertain = result.exceptionOrNull() is UnconfirmedPasskeyLogout
                        val dropped = {
                            if (session != null && session.server == server) discard(context, server, session.token)
                            else if (uncertain || session != null) discard(context, server, null)
                        }
                        pending.complete(ticket, dropped) {
                            if (session != null && session.server == server) accept(session)
                            else signIn(server, notice = if (uncertain || session != null) WARNING
                                else "Passkey login did not finish. Try again or use your password.")
                        }
                    }
                }
                action(AccountForm.REGISTER.title) { signIn(server, AccountForm.REGISTER) }
                action(AccountForm.RECOVER.title) { signIn(server, AccountForm.RECOVER) }
            } else action("Back to login") { signIn(server) }
            action("Change server") { chooseServer() }
        }
    }

    private fun accept(session: AccountSession, code: String? = null): Unit = main.run {
        val notice = if (runCatching { vault.save(session) }.isSuccess) ""
            else "Could not save this sign-in. Log out before closing."
        if (notice.isNotEmpty()) {
            val context = main.applicationContext
            pending.onClose = { discard(context, session.server, session.token) }
        }
        if (code == null) connected(session, notice) else recovery(session, code, notice)
    }

    private fun recovery(session: AccountSession, code: String, notice: String): Unit = main.run {
        pending.remember { recovery(session, code, notice) }
        screen("Recovery code", dismissible = false) {
            label("Write this down and store it privately. It is shown only once and can reset your password.")
            label(code, 19, ink, true).apply {
                typeface = android.graphics.Typeface.MONOSPACE
                isSaveEnabled = false
            }
            action("I saved the code", true) { connected(session, notice) }
        }
    }

    private fun connected(session: AccountSession, notice: String = ""): Unit = main.run {
        pending.remember { connected(session, notice) }
        screen("Account") {
            label(session.server, 16, ink, true)
            action("Change history") { history(session) }
            action("Diary access") { close(); main.coachAccess(session) }
            action("Personal sync") { syncSettings(session) }
            if (notice.isNotEmpty()) label(notice)
            if (AccountPasskeys.available(main)) action("Link passkey") {
                val ticket = begin("Waiting for passkey…")
                AccountPasskeys.enroll(main, session.server, session.token) { result ->
                    pending.complete(ticket, {}) {
                        connected(session, if (result.isSuccess) "Passkey linked." else "Could not confirm passkey setup.")
                    }
                }
            }
            action("Devices") { devices(session) }
            label(PROFILE_NOTICE)
            action("Log out") { logout(session) }
        }
    }

    private fun history(session: AccountSession, cursor: Long = 0): Unit = main.run {
        request("Loading changes…", { CoachApi(session).history("", cursor) }) { result ->
            pending.remember { history(session, cursor) }
            screen("Synced changes") {
                action("Back to account") { connected(session) }
                result.fold({ events -> main.changes(this, events) { history(session, it) } },
                    { label(errorText(it)) })
            }
        }
    }

    private fun syncSettings(
        session: AccountSession,
        title: String = "Checking sync status…",
        operation: ((android.content.Context) -> SyncStatus)? = null,
        notice: String = "",
    ) {
        val context = main.applicationContext
        val work = operation ?: { ctx: android.content.Context -> PersonalSync.status(ctx, session) }
        request(title, { work(context) }) { result ->
            val error = result.exceptionOrNull()
            // A failed exchange can still have committed local changes. Re-read, never replay it.
            if (error != null && operation != null) syncSettings(session, notice = errorText(error))
            else showSync(session, result, notice)
        }
    }

    private fun showSync(session: AccountSession, result: Result<SyncStatus>, notice: String): Unit = main.run {
        pending.remember { syncSettings(session, notice = notice) }
        screen("Personal sync") {
            label(session.server, 16, ink, true)
            label("Account: ${session.accountId}", 14, dim)
            action("Back to account") { connected(session) }
            result.fold({ status ->
                if (notice.isNotEmpty()) label(notice)
                syncPanel(this, session, status) { title, operation ->
                    if (live() && isAttachedToWindow && pending.busy == null) {
                        syncSettings(session, title, operation)
                    }
                }
            }, { error ->
                if (error is IllegalStateException) {
                    label("This diary may be linked to another account or server. Sign in to the original account on its original server.")
                } else label(errorText(error))
                action("Retry status") { syncSettings(session) }
                offlinePause()
            })
        }
    }

    private data class Device(val id: String, val name: String, val current: Boolean, val expires: String)

    private fun devices(session: AccountSession) {
        request("Loading devices…", { AccountApi(session.server).call("GET", "/v1/devices", token = session.token) }) { result ->
            result.mapCatching { response ->
                val list = response.getJSONArray("devices")
                List(list.length()) { index ->
                    val item = list.getJSONObject(index)
                    val id = item.getString("id")
                    require(id.matches(Regex("[A-Za-z0-9_-]+")))
                    Device(id, item.getString("device"), item.getBoolean("current"), item.getString("expires_at"))
                }
            }.onFailure { connected(session, errorText(it)) }.onSuccess { devices -> showDevices(session, devices) }
        }
    }

    private fun showDevices(session: AccountSession, devices: List<Device>): Unit = main.run {
        screen("Devices") {
            action("Back to account") { connected(session) }
            if (devices.isEmpty()) label("No active devices")
            for (device in devices) {
                label(if (device.current) "This device" else "Other device", 16, ink, true)
                label(device.name)
                label("Expires ${device.expires}", 14, dim)
                if (!device.current) action("Revoke") { revoke(session, device) }
            }
        }
    }

    private fun revoke(session: AccountSession, device: Device): Unit = main.run {
        screen("Sign out this device?") {
            label(device.name)
            label("Expires ${device.expires}", 14, dim)
            action("Revoke", true) {
                val id = device.id
                request("Revoking access…", { AccountApi(session.server).call("DELETE", "/v1/devices/$id", token = session.token) }) {
                    it.fold({ connected(session, "Device signed out.") }, { e -> connected(session, errorText(e)) })
                }
            }
            action("Cancel") { connected(session) }
        }
    }

    private fun logout(session: AccountSession) {
        pending.onClose = null
        request("Logging out…", {
            cleanSession({ vault.clear() }, { revokeIssued(session.server, session.token) })
        }) { result ->
            val status = result.getOrNull() ?: Cleanup(false, false)
            if (!status.local) retryCleanup(session, status.remote)
            else chooseServer(if (status.remote) "Logged out." else "Logged out here. $WARNING")
        }
    }

    private fun retryCleanup(session: AccountSession, remote: Boolean): Unit = main.run {
        pending.remember { retryCleanup(session, remote) }
        screen("Could not remove the saved sign-in.", dismissible = false) {
            if (!remote) label(WARNING)
            action("Retry cleanup", true) { logout(session) }
        }
    }
}
