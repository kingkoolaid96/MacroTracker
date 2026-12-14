package org.macrotracker.macro_tracker

import org.junit.Assert.*
import org.junit.Test

class UpdateGateTest {
    private val request = mapOf("url" to "https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-42/MacroTracker-update-arm64.apk", "sha256" to "a".repeat(64), "sizeBytes" to 5, "versionCode" to 42)

    @Test fun `invalid request never schedules work`() {
        val gate = UpdateGate()
        var scheduled = false
        assertEquals("invalid_request", gate.start(request + ("versionCode" to 41), 41, true) { scheduled = true })
        assertFalse(scheduled)
    }

    @Test fun `permission is returned without scheduling download`() {
        val gate = UpdateGate()
        var scheduled = false
        assertEquals("permission_required", gate.start(request, 41, false) { scheduled = true })
        assertFalse(scheduled)
        assertEquals("scheduled", gate.start(request, 41, true) { scheduled = true })
        assertTrue(scheduled)
        gate.finish()
    }

    @Test fun `only one update can run until completion`() {
        val gate = UpdateGate()
        assertEquals("scheduled", gate.start(request, 41, true) {})
        assertEquals("download_in_progress", gate.start(request, 41, true) { fail("second job started") })
        val other = request + mapOf("versionCode" to 43, "url" to (request["url"] as String).replace("android-update-42", "android-update-43"))
        assertEquals("update_in_progress", gate.start(other, 41, true) { fail("different job started") })
        gate.finish()
        assertEquals("scheduled", gate.start(request, 41, true) {})
        gate.finish()
    }

    @Test fun `simultaneous identical requests schedule exactly one job`() {
        val gate = UpdateGate()
        val start = java.util.concurrent.CountDownLatch(1)
        val pool = java.util.concurrent.Executors.newFixedThreadPool(2)
        val scheduled = java.util.concurrent.atomic.AtomicInteger()
        try {
            val calls = (1..2).map {
                pool.submit<String> {
                    start.await()
                    gate.start(request, 41, true) { scheduled.incrementAndGet() }
                }
            }
            start.countDown()
            assertEquals(setOf("scheduled", "download_in_progress"), calls.map { it.get(5, java.util.concurrent.TimeUnit.SECONDS) }.toSet())
            assertEquals(1, scheduled.get())
        } finally { gate.finish(); pool.shutdownNow() }
    }

    @Test fun `failure to schedule releases the gate`() {
        val gate = UpdateGate()
        try { gate.start(request, 41, true) { throw IllegalStateException() }; fail("Expected failure") } catch (_: IllegalStateException) { }
        assertEquals("scheduled", gate.start(request, 41, true) {})
        gate.finish()
    }
}
