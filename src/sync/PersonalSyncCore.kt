package dev.koolaid.macrotracker.rewrite

import android.content.Context
import kotlin.concurrent.thread

/** One owner per local diary. No bearer, provider credential or UI setting enters the ledger. */
object PersonalSyncCore {
    private fun <T : Any> atomic(db: Diary, block: () -> T): T {
        var value: T? = null
        db.transaction { value = block() }
        return checkNotNull(value)
    }

    private fun state(db: Diary, session: AccountSession) =
        SyncLedger.open(db.syncState(), session.syncOwner())

    fun status(db: Diary, session: AccountSession): SyncStatus = atomic(db) {
        val ledger = state(db, session)
        ledger.status(if (ledger.bound) db.syncRecords() else emptyMap())
    }

    private fun verified(session: AccountSession): AccountApi {
        val api = AccountApi(session.server)
        check(api.server == session.server && session.accountId.isNotBlank())
        check(api.call("GET", "/v1/me", token = session.token).opt("account_id") == session.accountId)
        return api
    }

    @Synchronized
    fun enable(db: Diary, session: AccountSession) {
        verified(session)
        db.transaction {
            val ledger = state(db, session)
            ledger.enable()
            db.putSyncState(ledger.encode())
        }
    }

    @Synchronized
    fun pause(db: Diary, session: AccountSession) = db.transaction {
        val ledger = state(db, session)
        ledger.pause()
        db.putSyncState(ledger.encode())
    }

    @Synchronized
    fun pauseOffline(db: Diary) = db.transaction {
        SyncLedger.pauseOffline(db.syncState())?.let(db::putSyncState)
    }

    private fun update(db: Diary, ledger: SyncLedger, edit: (MutableMap<String, String>) -> Unit): SyncStatus {
        val before = db.syncRecords()
        val live = before.toMutableMap()
        edit(live)
        for (id in before.keys + live.keys) {
            if (before[id] != live[id]) db.applySync(id, live[id])
        }
        db.putSyncState(ledger.encode())
        return ledger.status(live)
    }

    fun resolve(db: Diary, session: AccountSession, conflict: SyncConflict, keepLocal: Boolean) {
        db.transaction {
            val ledger = state(db, session)
            update(db, ledger) { ledger.resolve(it, conflict, keepLocal) }
        }
    }

    // Serialize exchanges, not diary writers. A local edit made while the request
    // is in flight is compared against the precise version acknowledged below.
    @Synchronized
    fun run(db: Diary, session: AccountSession): SyncStatus = exchange(db, session) { true }

    @Synchronized
    internal fun exchange(db: Diary, session: AccountSession, current: () -> Boolean): SyncStatus {
        check(state(db, session).enabled && current())
        try {
            val api = verified(session)
            repeat(128) {
                check(current())
                val batch = atomic(db) {
                    val ledger = state(db, session)
                    val batch = SyncWire.batch(ledger.cursor, ledger.prepare(db.syncRecords()))
                    ledger.restrictTo(batch)
                    db.putSyncState(ledger.encode())
                    batch
                }
                val request = SyncWire.request(batch)
                check(current() && state(db, session).enabled)
                val reply = api.call("POST", "/v1/sync", request, session.token)
                val page = SyncWire.response(batch, reply)
                check(current())
                val progress = atomic(db) {
                    val state = state(db, session)
                    check(state.enabled && state.cursor == batch.cursor)
                    update(db, state) { live ->
                        state.accept(page, live)
                        if (!page.more && state.status(live).pending == 0) {
                            state.failed = false
                            state.lastSuccess = System.currentTimeMillis()
                        }
                    }
                }
                if (!page.more && progress.pending == 0) return progress
            }
            error("Sync page budget reached; resume from the saved cursor")
        } catch (e: Exception) {
            db.transaction {
                val ledger = state(db, session)
                if (ledger.enabled) {
                    ledger.failed = true
                    db.putSyncState(ledger.encode())
                }
            }
            throw e
        }
    }
}

object PersonalSync {
    private fun <T> withDiary(context: Context, session: AccountSession, block: (Diary) -> T): T {
        val app = context.applicationContext
        check(SessionVault(app).read() == session)
        return Diary(app).use(block)
    }

    fun enable(context: Context, session: AccountSession) =
        withDiary(context, session) { PersonalSyncCore.enable(it, session) }
    fun pause(context: Context, session: AccountSession) =
        withDiary(context, session) { PersonalSyncCore.pause(it, session) }
    fun pauseOffline(context: Context) =
        Diary(context.applicationContext).use { PersonalSyncCore.pauseOffline(it) }
    fun status(context: Context, session: AccountSession) =
        withDiary(context, session) { PersonalSyncCore.status(it, session) }
    fun resolve(context: Context, session: AccountSession, conflict: SyncConflict, keepLocal: Boolean) =
        withDiary(context, session) { PersonalSyncCore.resolve(it, session, conflict, keepLocal) }
    fun run(context: Context, session: AccountSession) = withDiary(context, session) { db ->
        PersonalSyncCore.exchange(db, session) { SessionVault(context.applicationContext).read() == session }
    }

    // No account is required, and a signed-in user must still explicitly opt in.
    // Never replace a draft or navigate away from an editor on completion.
    fun foreground(main: Main) {
        val app = main.applicationContext
        thread(name = "personal-sync") {
            val result = runCatching {
                val session = SessionVault(app).read() ?: return@thread
                if (!status(app, session).enabled) return@thread
                run(app, session)
            }
            main.runOnUiThread {
                if (main.isFinishing || main.isDestroyed || !main.hasWindowFocus()) return@runOnUiThread
                if (result.isSuccess && main.tab == 0) main.show(0)
                if (result.getOrNull()?.conflicts?.isNotEmpty() == true)
                    main.toast("Review sync conflicts in Settings → Account")
            }
        }
    }
}
