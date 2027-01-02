package dev.koolaid.macrotracker.rewrite

import android.app.Dialog
import android.text.InputType
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.LinearLayout
import android.widget.ScrollView
import kotlin.concurrent.thread

internal fun Main.coachAccess(session: AccountSession) {
    CoachAccess(this, CoachApi(session)).open()
}

private class CoachAccess(private val main: Main, private val api: CoachApi) : View.OnAttachStateChangeListener {
    private val dialog = Dialog(main)
    private val scroll = ScrollView(main)
    private val content = main.stack()
    private val header = main.stack(true)
    private val heading = main.run { header.label("", 20, ink, true) }
    private var generation = 0

    fun open() {
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)
        dialog.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        content.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        content.isSaveFromParentEnabled = false
        scroll.addView(content)
        val root = main.stack()
        header.setBackgroundColor(main.card)
        header.setPadding(main.px(16), main.px(6), main.px(8), main.px(6))
        main.run {
            header.action("×") { dialog.dismiss() }.apply {
                contentDescription = "Close diary access"
                textSize = 22f
                setPadding(0, 0, 0, 0)
                layoutParams = LinearLayout.LayoutParams(px(48), px(48))
            }
        }
        root.addView(header)
        root.addView(scroll)
        dialog.setContentView(root)
        dialog.setCanceledOnTouchOutside(false)
        main.window.decorView.addOnAttachStateChangeListener(this)
        dialog.setOnDismissListener {
            main.window.decorView.removeOnAttachStateChangeListener(this)
            clearScreen()
            if (!main.isDestroyed && !main.isFinishing) main.refreshCoaches()
        }
        dialog.show()
        dialog.window?.setLayout(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        reload()
    }

    override fun onViewAttachedToWindow(view: View) = Unit
    override fun onViewDetachedFromWindow(view: View) = dialog.dismiss()

    private fun live() = dialog.isShowing && !main.isDestroyed && !main.isFinishing

    private fun clearScreen() {
        generation++
        dialog.currentFocus?.let { main.hideKeyboard(it) }
        content.removeAllViews()
        scroll.scrollTo(0, 0)
    }

    private fun screen(title: String, build: LinearLayout.() -> Unit): Unit = main.run {
        clearScreen()
        heading.text = title
        content.panel().apply(build)
    }

    private fun <T> request(work: () -> T, done: (T) -> Unit) {
        if (!live()) return
        screen("Contacting server…") {}
        val ticket = generation
        thread {
            val result = runCatching(work)
            main.runOnUiThread {
                if (!live() || ticket != generation) return@runOnUiThread
                result.fold(done) { error ->
                    main.run {
                        screen("Could not confirm access") {
                            label(when ((error as? AccountFailure)?.status) {
                                401 -> "Sign in again to manage sharing."
                                403 -> "Check the account, invitation or permissions. The code may have expired."
                                else -> "Check your connection. Refresh before repeating any change."
                            })
                            action("Reload access") { reload() }
                        }
                    }
                }
            }
        }
    }

    private fun reload(): Unit = main.run {
        request({ api.list() }) { links ->
            screen("Diary access") {
                action("Invite a coach") { inviteForm() }
                action("Enter coach code") { enterCode() }
                action("Refresh") { reload() }
                if (links.isEmpty()) label("No invitations or shared diaries.")
                for (link in links) linkPanel(link)
            }
        }
    }

    private fun rights(role: String): String {
        val shared = "View synced food, portions, totals, weight, goals and change history, including previous and removed goal values and future updates."
        return when (role) {
            "viewer" -> "Viewer · $shared No changes allowed."
            "editor" -> "Editor · $shared Can log, edit or delete food and weight and set dated goals. Older grants may require a fresh invitation."
            else -> "Unknown role"
        }
    }

    private fun LinearLayout.input(hint: String, variation: Int) = with(main) {
        field(hint, number = false).apply {
            inputType = InputType.TYPE_CLASS_TEXT or variation
            isSaveEnabled = false
            imeOptions = imeOptions or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
        }
    }

    private fun inviteForm(): Unit = main.run {
        screen("Invite a coach") {
            val recipient = input("Coach’s username", InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS)
            for (role in listOf("viewer", "editor")) {
                label(rights(role))
                action("Review $role invitation") {
                    val username = accountUsername(recipient.text.toString())
                    if (username == null) recipient.error = USERNAME_RULES
                    else reviewInvitation(username, role)
                }
            }
            action("Cancel") { reload() }
        }
    }

    private fun reviewInvitation(username: String, role: String): Unit = main.run {
        screen("Check the recipient") {
            label(username, 17, ink, true)
            label(rights(role))
            label("No access until they accept and you confirm their account.")
            action("Create code", true) {
                request({ api.invite(username, role) }) { invite ->
                    screen("Single-use invitation") {
                        label("Give this code privately to $username. It expires in 15 minutes and won’t be shown again.")
                        label(invite.code, 18, ink, true).apply {
                            typeface = android.graphics.Typeface.MONOSPACE
                            isSaveEnabled = false
                        }
                        label("After they accept, refresh and confirm the recipient before sharing.")
                        action("Done") { reload() }
                    }
                }
            }
            action("Cancel") { reload() }
        }
    }

    private fun enterCode(): Unit = main.run {
        screen("Enter coach code") {
            label("Use the 15-minute code from the diary owner, not an account invite code.")
            val code = input("Coach code", InputType.TYPE_TEXT_VARIATION_PASSWORD)
            action("Review invitation", true) {
                val value = code.str()
                if (value.isEmpty()) {
                    code.error = "Enter a code"
                    return@action
                }
                code.text.clear()
                request({ api.preview(value) }) { preview ->
                    screen("Diary owner") {
                        label(preview.owner, 17, ink, true)
                        label(rights(preview.role))
                        label("The owner must confirm your account before you can open this diary.")
                        if (preview.role == "viewer" || preview.role == "editor") {
                            action("Accept invitation", true) {
                                request({ api.accept(value) }) { reload() }
                            }
                        }
                        action("Cancel") { reload() }
                    }
                }
            }
            action("Cancel") { reload() }
        }
    }

    private fun linkPanel(link: CoachLink): Unit = main.run {
        val owner = link.side == "owner"
        val status = when (link.state) {
            "invited" -> if (owner) "Pending acceptance · No access" else "Enter the owner’s code · No access"
            "accepted" -> if (owner) "Accepted · Verify recipient · No access" else "Pending owner confirmation · No access"
            "active" -> "Active"
            else -> return@run
        }
        content.panel().apply {
            label(if (owner) "My diary · Coach" else "Shared with me · Owner", 14, dim)
            label(if (owner) link.coach else link.owner, 17, ink, true)
            label(status, 15, ink, true)
            label(rights(link.role))
            if (owner) {
                if (link.state == "accepted") {
                    action("Verify recipient") {
                        reviewGrant(link, link.role) { api.confirm(link.id, link.role) }
                    }
                } else if (link.state == "active") {
                    val next = if (link.role == "viewer") "editor" else "viewer"
                    action("Change to $next") {
                        reviewGrant(link, next) { api.change(link.id, next) }
                    }
                }
                action(if (link.state == "active") "Revoke access" else "Cancel invitation") {
                    endSharing(link.coach, "Revoke") { api.revoke(link.id) }
                }
            } else if (link.side == "coach") {
                action(if (link.state == "active") "Leave diary" else "Decline invitation") {
                    endSharing(link.owner, "Leave") { api.leave(link.id) }
                }
            }
        }
    }

    private fun reviewGrant(link: CoachLink, role: String, save: () -> Unit): Unit = main.run {
        screen("Verify coach account") {
            label(link.coach, 17, ink, true)
            label("Check this address with your coach. Only confirm if this is the intended recipient.")
            label(rights(role))
            action("Confirm $role access", true) { request(save) { reload() } }
            action("Cancel") { reload() }
        }
    }

    private fun endSharing(person: String, verb: String, remove: () -> Unit): Unit = main.run {
        screen("$verb this connection?") {
            label(person, 17, ink, true)
            label("To share again, the owner will need to issue a new invitation.")
            action(verb, true) { request(remove) { reload() } }
            action("Cancel") { reload() }
        }
    }
}
