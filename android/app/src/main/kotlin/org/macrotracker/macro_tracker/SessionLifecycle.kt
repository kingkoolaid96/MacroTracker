package org.macrotracker.macro_tracker

/** Session IDs returned by getMySessions are further restricted to our target. */
internal object SessionLifecycle {
    fun ownSessionIds(sessions: List<Pair<Int, String?>>, packageName: String): List<Int> =
        sessions.filter { it.second == packageName }.map { it.first }

    /** Never guess an orphan's identity, even when it targets this app. */
    data class CancelResult(val canceled: List<Int>, val failed: Boolean, val unknown: Boolean)

    fun cancelTracked(sessions: List<Pair<Int, String?>>, packageName: String, tracked: Int?,
                      abandon: (Int) -> Unit, forgetMissing: (Int) -> Unit): CancelResult {
        val owned = ownSessionIds(sessions, packageName)
        val unknown = owned.any { it != tracked }
        if (tracked == null) return CancelResult(emptyList(), false, unknown)
        val match = sessions.firstOrNull { it.first == tracked }
        if (match != null && match.second != packageName) return CancelResult(emptyList(), true, unknown)
        return try {
            if (match != null) abandon(tracked) else forgetMissing(tracked)
            CancelResult(listOf(tracked), false, unknown)
        } catch (_: Exception) { CancelResult(emptyList(), true, unknown) }
    }

    /** No cleanup after commit is attempted, even if the call throws. */
    fun createAndStage(existing: () -> List<Int>, create: () -> Int, abandon: (Int) -> Unit,
                       stage: (Int, () -> Unit, () -> Unit) -> Unit): Boolean {
        if (existing().isNotEmpty()) return false
        val id = create()
        var attempted = false
        var abandoned = false
        val abandonBeforeCommit = {
            if (!attempted && !abandoned) { abandon(id); abandoned = true }
        }
        try {
            stage(id, { attempted = true }, abandonBeforeCommit)
        } catch (e: Exception) {
            try { abandonBeforeCommit() } catch (_: Exception) { }
            throw e
        }
        return true
    }
}

/** Reads the committed bytes, never a write-through memory cache. */
internal class DurableSessionStorage(
    private val readBytes: () -> ByteArray,
    private val writeBytes: (ByteArray) -> Unit
) {
    @Synchronized fun read(): SessionJournal.State {
        val bytes = readBytes()
        if (bytes.size > 4096) throw java.io.IOException("Invalid session journal")
        java.io.DataInputStream(bytes.inputStream()).use { input ->
            if (input.readInt() != 0x55504431) throw java.io.IOException("Invalid session journal")
            val id = if (input.readBoolean()) input.readInt() else null
            val token = if (input.readBoolean()) input.readUTF() else null
            val terminal = input.readBoolean()
            val failure = if (input.readBoolean()) input.readUTF() else null
            if ((id == null) != (token == null) || (id != null && id < 0) ||
                (token != null && (token.isEmpty() || token.length > 256)) ||
                (failure != null && failure.length > 512) || (terminal && id == null) || input.available() != 0)
                throw java.io.IOException("Invalid session journal")
            return SessionJournal.State(id, token, terminal, failure)
        }
    }

    @Synchronized fun write(state: SessionJournal.State) {
        val bytes = java.io.ByteArrayOutputStream().also { buffer ->
            java.io.DataOutputStream(buffer).use { output ->
                output.writeInt(0x55504431)
                output.writeBoolean(state.id != null); state.id?.let { output.writeInt(it) }
                output.writeBoolean(state.token != null); state.token?.let { output.writeUTF(it) }
                output.writeBoolean(state.terminal)
                output.writeBoolean(state.failure != null); state.failure?.let { output.writeUTF(it) }
            }
        }.toByteArray()
        writeBytes(bytes)
        if (read() != state) throw java.io.IOException("Session journal readback failed")
    }
}

internal class SessionJournal(
    private val read: () -> State,
    private val write: (State) -> Unit,
    private val cancelToken: (Int, String) -> Unit
) {
    data class State(val id: Int? = null, val token: String? = null, val terminal: Boolean = false, val failure: String? = null)

    @Synchronized fun begin(id: Int, token: String): Boolean {
        val state = read()
        if (state.id != null) return false
        require(id >= 0 && token.isNotEmpty())
        write(state.copy(id = id, token = token, terminal = false))
        return true
    }

    @Synchronized fun terminal(id: Int, token: String, status: Int): Boolean {
        val state = read()
        if (state.id != id || state.token != token || state.terminal) return false
        // Persist before cancelling the token so a crash cannot discard the outcome.
        val failure = if (status == 0) state.failure else "$id:$status:$token"
        write(state.copy(terminal = true, failure = failure))
        recoverTerminal()
        return true
    }

    @Synchronized fun abandon(id: Int) {
        val state = read()
        if (state.id != id) return
        if (!state.terminal) write(state.copy(terminal = true))
        recoverTerminal()
    }

    @Synchronized fun recoverTerminal() {
        val state = read()
        if (!state.terminal) return
        val id = state.id ?: throw IllegalStateException("Invalid session journal")
        val token = state.token ?: throw IllegalStateException("Invalid session journal")
        cancelToken(id, token)
        write(state.copy(id = null, token = null, terminal = false))
    }

    @Synchronized fun tracked(): Pair<Int, String>? {
        val state = read()
        val id = state.id ?: return null
        return id to (state.token ?: throw IllegalStateException("Invalid session journal"))
    }

    @Synchronized fun isPending(id: Int, token: String): Boolean {
        val state = read()
        return state.id == id && state.token == token && !state.terminal
    }

    @Synchronized fun failure(): String? = read().failure
    @Synchronized fun dismiss(expected: String) {
        val state = read()
        if (state.failure == expected) write(state.copy(failure = null))
    }
}

/** Main-thread only. A failed launch must remain retryable on a future resume. */
internal class PendingConfirmation<T : Any> {
    private var pending: Pair<Int, T>? = null

    fun remember(sessionId: Int, confirmation: T) { pending = sessionId to confirmation }
    fun clear(sessionId: Int) { if (pending?.first == sessionId) pending = null }
    fun <O : Any> launch(owner: O?, action: (O, T) -> Unit): Boolean {
        val item = pending ?: return false
        if (owner == null) return false
        action(owner, item.second)
        if (pending === item) pending = null
        return true
    }
}
