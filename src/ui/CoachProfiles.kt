package dev.koolaid.macrotracker.rewrite

import android.app.Dialog
import java.time.LocalDate
import android.net.ConnectivityManager
import android.net.Network
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.ScrollView
import kotlin.concurrent.thread

/** The owner's activity stays underneath. Shared rows exist only in this secure window. */
internal class CoachProfiles(private val main: Main) {
    private val gate = ProfileGate()
    private val handler = Handler(Looper.getMainLooper())
    private var entry: View? = null
    private var dialog: Dialog? = null
    private var body: LinearLayout? = null
    private var network: ConnectivityManager.NetworkCallback? = null
    private val connectivity get() = main.getSystemService(ConnectivityManager::class.java)
    private var started = false
    private var generation = 0L

    fun attach(page: LinearLayout?) {
        entry = page?.let { with(main) {
            it.action("Switch profile") { open() }.apply { visibility = View.GONE }
        } }
        if (started && dialog == null) refresh()
    }

    fun start() { started = true; refresh() }
    fun stop() { started = false; close() }

    private fun close() {
        generation++
        gate.clear()
        handler.removeCallbacksAndMessages(null)
        network?.let { runCatching { connectivity.unregisterNetworkCallback(it) } }
        network = null
        body?.removeAllViews()
        body = null
        dialog?.apply { setOnDismissListener(null); dismiss() }
        dialog = null
        entry?.visibility = View.GONE
    }

    private fun home(message: String? = null) {
        close()
        if (!started || main.isDestroyed || main.isFinishing) return
        if (message != null) main.toast(message)
        main.show(0)
    }

    private fun session() = SessionVault(main.applicationContext).read()
    private fun CoachApi.active() = list().filter { it.side == "coach" && it.state == "active" }

    fun refresh() {
        val token = ++generation
        val button = entry ?: return
        button.visibility = View.GONE
        if (!started || dialog != null) return
        thread(name = "profile-availability") {
            val available = runCatching {
                val account = session() ?: return@thread
                CoachApi(account).active().isNotEmpty() && account == session()
            }.getOrDefault(false)
            main.runOnUiThread {
                if (started && token == generation && available) button.visibility = View.VISIBLE
            }
        }
    }

    private fun open() {
        if (!started || dialog != null) return
        val window = Dialog(main, android.R.style.Theme_Material_NoActionBar)
        window.requestWindowFeature(Window.FEATURE_NO_TITLE)
        window.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        window.setOnDismissListener { if (dialog === window) home() }
        dialog = window
        window.show()
        val watcher = object : ConnectivityManager.NetworkCallback() {
            override fun onLost(network: Network) = main.runOnUiThread {
                if (dialog === window) home("Connection lost. Shared diary closed.")
            }
        }
        try {
            connectivity.registerDefaultNetworkCallback(watcher)
            network = watcher
        } catch (_: Exception) { home("Cannot monitor connection."); return }
        choose()
    }

    private fun screen(title: String, switch: Boolean): LinearLayout = with(main) {
        body?.removeAllViews()
        val root = stack()
        root.isSaveFromParentEnabled = false
        root.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        root.setBackgroundColor(palette.bg)
        root.setPadding(px(14), px(12), px(14), px(8))
        root.label(title, 17, ink, true)
        val controls = root.row()
        controls.action("My diary") { home() }
        if (switch) controls.action("Switch profile") { choose() }
        val content = stack()
        val scroll = ScrollView(main)
        scroll.addView(content)
        root.addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
        dialog!!.setContentView(root)
        body = content
        content
    }

    private fun choose() {
        if (dialog == null) return
        handler.removeCallbacksAndMessages(null)
        gate.clear()
        val token = ++generation
        val page = screen("Choose a diary", false)
        with(main) { page.label("Checking access…") }
        thread(name = "profile-list") {
            val result = runCatching {
                val account = checkNotNull(session())
                val links = CoachApi(account).active()
                check(account == session())
                account to links
            }
            main.runOnUiThread {
                if (generation != token || dialog == null) return@runOnUiThread
                val (account, links) = result.getOrNull() ?: return@runOnUiThread home("Cannot verify access.")
                if (links.isEmpty()) return@runOnUiThread home("No shared diaries available.")
                page.removeAllViews()
                val ids = links.map { it.id }.toSet()
                with(main) {
                    links.forEach { link ->
                        page.action(link.owner) {
                            if (generation == token && dialog != null) {
                                val ticket = gate.destination(link.id, ids) ?: return@action
                                load(account, link, ticket)
                            }
                        }
                    }
                }
                handler.postDelayed({ if (generation == token) home() }, 30000)
            }
        }
    }

    private fun load(account: AccountSession, link: CoachLink, ticket: ProfileGate.Ticket,
                     edit: Pair<CoachRow, String?>? = null, day: LocalDate = LocalDate.now()) {
        if (!gate.live(ticket) || dialog == null) return
        generation++
        handler.removeCallbacksAndMessages(null)
        val page = screen(link.owner, true)
        with(main) { page.label(if (edit == null) "Checking access…" else "Saving…") }
        thread(name = "shared-diary") {
            val result = runCatching {
                val api = CoachApi(account)
                check(session() == account && gate.live(ticket))
                if (edit != null) {
                    check(link.role == "editor")
                    val row = edit.first
                    if (row.value == null || row.id.startsWith("goals:"))
                        api.write(ticket.id, row.id, row.rev, edit.second)
                    else api.edit(ticket.id, row.id, row.rev, edit.second)
                }
                check(gate.live(ticket))
                val rows = api.read(ticket.id)
                check(session() == account && gate.live(ticket))
                rows
            }
            main.runOnUiThread {
                if (!gate.live(ticket)) return@runOnUiThread
                val rows = result.getOrNull() ?: return@runOnUiThread home(
                    when ((result.exceptionOrNull() as? AccountFailure)?.status) {
                        409 -> "Someone changed this entry. Reopen to compare before saving."
                        403 -> "Permission denied. Ask the owner to check your access."
                        else -> if (edit == null) "Shared diary unavailable." else "Change not confirmed. Reopen to check."
                    })
                page.removeAllViews()
                try {
                    main.coachDashboard(page, link, rows, day, { selected, cursor ->
                        if (gate.live(ticket)) history(account, link, gate.select(ticket.id), selected, cursor)
                    }) { row, value, selected ->
                        val known = rows.firstOrNull { it.id == row.id }
                        val valid = if (known == null) row.rev == 0L && row.value == null && value != null else known === row
                        if (gate.live(ticket) && link.role == "editor" && valid) {
                            load(account, link, gate.select(ticket.id), row to value, selected)
                        }
                    }
                } catch (_: Exception) { home("Cannot display shared diary."); return@runOnUiThread }
                renew(account, link, ticket)
            }
        }
    }

    private fun history(account: AccountSession, link: CoachLink, ticket: ProfileGate.Ticket,
                        day: LocalDate, cursor: Long) {
        handler.removeCallbacksAndMessages(null)
        val page = screen(link.owner, true)
        with(main) { page.label("Loading changes…") }
        thread(name = "shared-changes") {
            val result = runCatching {
                check(gate.live(ticket) && session() == account)
                val events = CoachApi(account).history(ticket.id, cursor)
                check(session() == account)
                events
            }
            main.runOnUiThread {
                if (!gate.live(ticket)) return@runOnUiThread
                val events = result.getOrNull() ?: return@runOnUiThread home("History unavailable.")
                page.removeAllViews()
                with(main) {
                    page.action("Back to dashboard") {
                        if (gate.live(ticket)) load(account, link, gate.select(ticket.id), day = day)
                    }
                    changes(page, events) { next ->
                        if (gate.live(ticket)) history(account, link, gate.select(ticket.id), day, next)
                    }
                }
                renew(account, link, ticket)
            }
        }
    }

    // An idle shared editor also loses access. Never persist or replay its contents.
    private fun renew(account: AccountSession, link: CoachLink, ticket: ProfileGate.Ticket) {
        val expire = Runnable { if (gate.live(ticket)) home("Shared access expired.") }
        handler.postDelayed(expire, 20000)
        handler.postDelayed({
            if (gate.live(ticket)) thread(name = "shared-access") {
                val valid = runCatching {
                    session() == account && link in CoachApi(account).active() && session() == account
                }.getOrDefault(false)
                main.runOnUiThread {
                    if (!gate.live(ticket)) return@runOnUiThread
                    handler.removeCallbacks(expire)
                    if (valid) renew(account, link, ticket) else home("Shared access unavailable.")
                }
            }
        }, 10000)
    }
}
