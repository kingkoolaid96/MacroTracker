package org.macrotracker.macro_tracker

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.OutputStream
import java.security.MessageDigest

class SessionStagerTest {
    @Test fun `failure opening session stream closes input and abandons session`() {
        val events = mutableListOf<String>()
        val input = object : ByteArrayInputStream(byteArrayOf(1)) {
            override fun close() { events.add("close input"); super.close() }
        }
        try {
            SessionStager.stageOpened({ input }, { throw IllegalStateException("open failed") },
                1, "0".repeat(64), sync = { }, release = { }, commit = { },
                abandon = { events.add("abandon") })
            fail("open must fail")
        } catch (_: IllegalStateException) { }
        assertEquals(listOf("close input", "abandon"), events)
    }

    @Test fun `uncertain commit is never abandoned`() {
        val bytes = "apk".toByteArray()
        val hash = UpdateSecurity.hex(MessageDigest.getInstance("SHA-256").digest(bytes))
        val events = mutableListOf<String>()
        try {
            SessionStager.stageOpened({ ByteArrayInputStream(bytes) }, { ByteArrayOutputStream() },
                bytes.size.toLong(), hash, sync = { }, release = { events.add("release") },
                commit = { events.add("commit"); throw IllegalStateException("uncertain") },
                abandon = { events.add("abandon") })
            fail("commit must fail")
        } catch (_: IllegalStateException) { }
        assertEquals(listOf("release", "commit"), events)
    }
    @Test fun `bad staged hash closes and abandons without releasing cache or committing`() {
        val events = mutableListOf<String>()
        val output = object : ByteArrayOutputStream() {
            override fun close() { events.add("close"); super.close() }
        }
        try {
            SessionStager.stage(ByteArrayInputStream("bad".toByteArray()), output, 3, "0".repeat(64),
                sync = { events.add("sync") }, release = { events.add("release") },
                commit = { events.add("commit") }, abandon = { events.add("abandon") })
            fail("Bad data was accepted")
        } catch (_: SecurityException) { }
        assertEquals(listOf("close", "abandon"), events)
    }

    @Test fun `verified session bytes sync and close before cache release and commit`() {
        val bytes = "apk bytes".toByteArray()
        val hash = UpdateSecurity.hex(MessageDigest.getInstance("SHA-256").digest(bytes))
        val events = mutableListOf<String>()
        val output = object : ByteArrayOutputStream() {
            override fun close() { events.add("close"); super.close() }
        }
        SessionStager.stage(
            ByteArrayInputStream(bytes), output, bytes.size.toLong(), hash,
            sync = { events.add("sync"); assertArrayEquals(bytes, output.toByteArray()) },
            release = { events.add("release") },
            commit = { events.add("commit") },
            abandon = { events.add("abandon") }
        )
        assertEquals(listOf("sync", "close", "release", "commit"), events)
    }
}
