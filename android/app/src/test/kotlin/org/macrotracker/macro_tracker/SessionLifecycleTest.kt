package org.macrotracker.macro_tracker

import org.junit.Assert.*
import org.junit.Test

class SessionLifecycleTest {
    @Test fun `failed commit memory mutation cannot cancel token before durable terminal survives restart`() {
        val directory = java.nio.file.Files.createTempDirectory("journal-restart").toFile()
        try {
            val disk = java.io.File(directory, "journal")
            var memory = byteArrayOf()
            var failWrite = false
            val canceled = mutableListOf<Int>()
            fun storage() = DurableSessionStorage({ disk.readBytes() }, { next ->
                memory = next // Model a failed commit that changed only memory.
                if (failWrite) throw IllegalStateException("commit returned false")
                disk.writeBytes(next)
            })
            val store = storage()
            store.write(SessionJournal.State())
            val journal = SessionJournal(store::read, store::write, { id, _ -> canceled.add(id) })
            journal.begin(7, "token")
            failWrite = true
            try { journal.terminal(7, "token", 3); fail("write must fail") } catch (_: IllegalStateException) { }
            assertFalse(memory.contentEquals(disk.readBytes()))
            failWrite = false
            journal.recoverTerminal()
            assertTrue("unpersisted failure must not cancel callback", canceled.isEmpty())
            val restartedStore = storage()
            val restarted = SessionJournal(restartedStore::read, restartedStore::write, { id, _ -> canceled.add(id) })
            assertTrue(restarted.isPending(7, "token"))
            assertTrue(restarted.terminal(7, "token", 3))
            assertEquals(listOf(7), canceled)
            assertEquals("7:3:token", storage().read().failure)
        } finally { directory.deleteRecursively() }
    }

    @Test fun `unverified journal write cannot cancel terminal token`() {
        val directory = java.nio.file.Files.createTempDirectory("journal-readback").toFile()
        try {
            val disk = java.io.File(directory, "journal")
            var discardWrite = false
            val store = DurableSessionStorage({ disk.readBytes() }, { bytes -> if (!discardWrite) disk.writeBytes(bytes) })
            store.write(SessionJournal.State())
            val canceled = mutableListOf<Int>()
            val journal = SessionJournal(store::read, store::write, { id, _ -> canceled.add(id) })
            journal.begin(7, "token")
            discardWrite = true
            try { journal.terminal(7, "token", 3); fail("readback must fail") } catch (_: java.io.IOException) { }
            journal.recoverTerminal()
            assertTrue(canceled.isEmpty())
            assertTrue(journal.isPending(7, "token"))
        } finally { directory.deleteRecursively() }
    }

    @Test fun `journal survives restart records failure and rejects stale callbacks`() {
        var state = SessionJournal.State()
        val cancelled = mutableListOf<String>()
        fun journal() = SessionJournal({ state }, { state = it }, { id, token -> cancelled.add("$id:$token") })
        assertTrue(journal().begin(9, "nonce"))
        assertFalse(journal().begin(10, "other"))
        assertFalse(journal().terminal(9, "wrong", 4))
        assertTrue(journal().terminal(9, "nonce", 4))
        assertEquals("9:4:nonce", journal().failure())
        assertEquals(listOf("9:nonce"), cancelled)
        assertNull(journal().tracked())
        assertFalse(journal().terminal(9, "nonce", 0))
        assertEquals("9:4:nonce", journal().failure())
        journal().dismiss("stale")
        assertNotNull(journal().failure())
        journal().dismiss("9:4:nonce")
        assertNull(journal().failure())
    }

    @Test fun `pending keeps token until terminal and success is not a failure`() {
        var state = SessionJournal.State()
        val cancelled = mutableListOf<String>()
        val journal = SessionJournal({ state }, { state = it }, { id, token -> cancelled.add("$id:$token") })
        assertTrue(journal.begin(7, "token"))
        assertTrue(journal.isPending(7, "token"))
        assertFalse(journal.isPending(7, "wrong"))
        assertTrue(cancelled.isEmpty())
        assertTrue(journal.terminal(7, "token", 0))
        assertEquals(listOf("7:token"), cancelled)
        assertFalse(journal.isPending(7, "token"))
        assertNull(journal.failure())
        journal.abandon(7)
        assertEquals(1, cancelled.size)
    }

    @Test fun `confirmed abandonment cancels token and ignores late terminal callback`() {
        var state = SessionJournal.State()
        val cancelled = mutableListOf<String>()
        val journal = SessionJournal({ state }, { state = it }, { id, token -> cancelled.add("$id:$token") })
        assertTrue(journal.begin(7, "token"))
        journal.abandon(7)
        assertEquals(listOf("7:token"), cancelled)
        assertFalse(journal.terminal(7, "token", 0))
        assertNull(journal.failure())
        assertTrue(journal.begin(8, "next"))
    }

    @Test fun `terminal callback wins cancellation race without losing failure or duplicating token cleanup`() {
        var state = SessionJournal.State()
        val entered = java.util.concurrent.CountDownLatch(1)
        val release = java.util.concurrent.CountDownLatch(1)
        val cancelled = mutableListOf<String>()
        val journal = SessionJournal({ state }, { state = it }, { id, token ->
            cancelled.add("$id:$token")
            entered.countDown()
            check(release.await(5, java.util.concurrent.TimeUnit.SECONDS))
        })
        assertTrue(journal.begin(7, "token"))
        val callback = Thread { journal.terminal(7, "token", 3) }
        val cancellation = Thread { journal.abandon(7) }
        callback.start()
        assertTrue(entered.await(5, java.util.concurrent.TimeUnit.SECONDS))
        cancellation.start()
        release.countDown()
        callback.join(5000)
        cancellation.join(5000)
        assertFalse(callback.isAlive)
        assertFalse(cancellation.isAlive)
        assertEquals(listOf("7:token"), cancelled)
        assertEquals("7:3:token", journal.failure())
        assertNull(journal.tracked())
    }

    @Test fun `failed token cancellation remains recoverable without fabricating success`() {
        var state = SessionJournal.State()
        var fail = true
        fun journal() = SessionJournal({ state }, { state = it }, { _, _ -> if (fail) throw IllegalStateException() })
        assertTrue(journal().begin(5, "token"))
        try { journal().terminal(5, "token", 2); fail("cancel should fail") } catch (_: IllegalStateException) { }
        assertEquals("5:2:token", journal().failure())
        assertFalse(journal().begin(6, "other"))
        fail = false
        journal().recoverTerminal()
        assertNull(journal().tracked())
        assertEquals("5:2:token", journal().failure())
    }
    @Test fun `cancellation and staging exclude each other`() {
        val gate = UpdateGate()
        val request = mapOf("url" to "https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-42/MacroTracker-update-arm64.apk", "sha256" to "a".repeat(64), "sizeBytes" to 5, "versionCode" to 42)
        assertEquals("scheduled", gate.start(request, 41, true) { })
        assertFalse(gate.startCancel { fail("cancel during staging") })
        gate.finish()
        assertTrue(gate.startCancel { })
        assertEquals("update_in_progress", gate.start(request, 41, true) { fail("stage during cancellation") })
        gate.finish()
        assertEquals("scheduled", gate.start(request, 41, true) { })
        gate.finish()
    }
    @Test fun `existing own session blocks creation without abandonment`() {
        val events = mutableListOf<String>()
        assertFalse(SessionLifecycle.createAndStage(
            existing = { listOf(77) }, create = { events.add("create"); 8 },
            abandon = { events.add("abandon") }, stage = { _, _, _ -> events.add("stage") }))
        assertTrue(events.isEmpty())
    }

    @Test fun `precommit failure abandons the newly created session`() {
        val events = mutableListOf<String>()
        try {
            SessionLifecycle.createAndStage(existing = { emptyList() },
                create = { events.add("create"); 8 }, abandon = { events.add("abandon $it") },
                stage = { _, _, _ -> events.add("stage"); throw IllegalStateException() })
            fail("stage must fail")
        } catch (_: IllegalStateException) { }
        assertEquals(listOf("create", "stage", "abandon 8"), events)
    }

    @Test fun `commit uncertainty never causes abandonment`() {
        val events = mutableListOf<String>()
        try {
            SessionLifecycle.createAndStage(existing = { emptyList() },
                create = { 8 }, abandon = { events.add("abandon $it") },
                stage = { _, attempted, _ -> attempted(); events.add("commit"); throw IllegalStateException() })
            fail("commit must fail")
        } catch (_: IllegalStateException) { }
        assertEquals(listOf("commit"), events)
    }

    @Test fun `cancellation must not touch an unrelated same uid session`() {
        val attempted = mutableListOf<Int>()
        val result = SessionLifecycle.cancelTracked(listOf(1 to "self", 4 to "self"), "self", 1,
            { attempted.add(it) }, { fail("tracked session exists") })
        assertEquals(listOf(1), attempted)
        assertEquals(listOf(1), result.canceled)
        assertTrue(result.unknown)
        assertFalse(result.failed)
    }

    @Test fun `unknown session after create before journal is never guessed`() {
        val outcome = SessionLifecycle.cancelTracked(listOf(4 to "self"), "self", null,
            { fail("unknown session must not be abandoned") }, { fail("no tracked session") })
        assertTrue(outcome.unknown)
        assertTrue(outcome.canceled.isEmpty())
    }

    @Test fun `process death after create never causes unrelated session cancellation`() {
        val dir = java.nio.file.Files.createTempDirectory("orphan-recovery").toFile()
        try {
            val disk = java.io.File(dir, "journal")
            fun storage() = DurableSessionStorage({ disk.readBytes() }, { bytes -> disk.writeBytes(bytes) })
            val initial = storage()
            initial.write(SessionJournal.State())
            val sessions = mutableListOf<Pair<Int, String?>>()
            val canceled = mutableListOf<Int>()
            class ProcessDeath : Error()
            try {
                SessionLifecycle.createAndStage(existing = { emptyList() },
                    create = { sessions.add(7 to "self"); 7 },
                    abandon = { canceled.add(it) },
                    stage = { _, _, _ -> throw ProcessDeath() })
                fail("simulated death")
            } catch (_: ProcessDeath) { }
            sessions.add(8 to "self") // Another component's installation.
            val reopened = storage()
            val journal = SessionJournal(reopened::read, reopened::write, { _, _ -> fail("no token") })
            val result = SessionLifecycle.cancelTracked(sessions, "self", journal.tracked()?.first,
                { canceled.add(it) }, { journal.abandon(it) })
            assertTrue(result.unknown)
            assertFalse(result.failed)
            assertEquals(listOf(7, 8), sessions.map { it.first })
            assertTrue(canceled.isEmpty())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `failed abandonment is reported`() {
        val outcome = SessionLifecycle.cancelTracked(listOf(4 to "self"), "self", 4,
            { throw IllegalStateException() }, { fail("session exists") })
        assertTrue(outcome.failed)
        assertTrue(outcome.canceled.isEmpty())
    }

    @Test fun `missing tracked session can be explicitly recovered without claiming installation`() {
        val forgotten = mutableListOf<Int>()
        val outcome = SessionLifecycle.cancelTracked(emptyList(), "self", 4,
            { fail("no session to cancel") }, { forgotten.add(it) })
        assertEquals(listOf(4), forgotten)
        assertFalse(outcome.failed)
        assertFalse(outcome.unknown)
    }

    @Test fun `only sessions for own target can block or be canceled`() {
        val sessions = listOf(1 to "self", 2 to "other", 3 to null, 4 to "self")
        assertEquals(listOf(1, 4), SessionLifecycle.ownSessionIds(sessions, "self"))
    }

    @Test fun `pending confirmation waits for resumed owner and survives failed launch`() {
        val pending = PendingConfirmation<String>()
        pending.remember(7, "confirm")
        assertFalse(pending.launch(null) { _, _ -> fail("must not launch") })
        try { pending.launch("activity") { _, _ -> throw IllegalStateException() } }
        catch (_: IllegalStateException) { }
        assertTrue(pending.launch("activity") { owner, intent ->
            assertEquals("activity", owner)
            assertEquals("confirm", intent)
        })
        assertFalse(pending.launch("activity") { _, _ -> fail("already launched") })
    }

    @Test fun `terminal and canceled sessions clear only their confirmation`() {
        val pending = PendingConfirmation<String>()
        pending.remember(7, "confirm")
        pending.clear(8)
        assertTrue(pending.launch("activity") { _, _ -> })
        pending.remember(9, "confirm2")
        pending.clear(9)
        assertFalse(pending.launch("activity") { _, _ -> fail("must be cleared") })
    }
}
