package org.macrotracker.macro_tracker

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayInputStream
import java.net.URL
import java.nio.file.Files

class UpdateDownloaderTest {
    private val hash = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
    private val request = UpdateRequest("https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-42/MacroTracker-update-arm64.apk", hash, 5, 42)

    private fun response(code: Int, location: String? = null, body: String = "hello") =
        UpdateHttpResponse(code, location, if (code == 200) body.length.toLong() else null, body.byteInputStream()) {}

    @Test fun `logical slow drip times out while fast bytes succeed`() {
        val now = java.util.concurrent.atomic.AtomicLong(0)
        fun transport(step: Long): (URL) -> UpdateHttpResponse = {
            val body = object : java.io.InputStream() {
                private val bytes = "hello".toByteArray()
                private var pos = 0
                override fun read(): Int {
                    if (pos == bytes.size) return -1
                    now.addAndGet(step)
                    return bytes[pos++].toInt()
                }
                override fun read(b: ByteArray, off: Int, len: Int): Int {
                    if (len == 0) return 0
                    val one = read()
                    if (one < 0) return -1
                    b[off] = one.toByte()
                    return 1
                }
            }
            UpdateHttpResponse(200, null, 5, body) {}
        }
        val out = java.io.ByteArrayOutputStream()
        UpdateDownloader(totalTimeoutMillis = 1000, nanoTime = now::get, open = transport(1)).download(request, out)
        assertEquals("hello", out.toString("UTF-8"))
        now.set(0)
        try {
            UpdateDownloader(totalTimeoutMillis = 1000, nanoTime = now::get,
                open = transport(java.util.concurrent.TimeUnit.MILLISECONDS.toNanos(250))).download(request, java.io.ByteArrayOutputStream())
            fail("slow drip succeeded")
        } catch (_: java.net.SocketTimeoutException) { }
    }

    @Test fun `slow drip cannot occupy download indefinitely`() {
        val body = object : java.io.InputStream() {
            private val bytes = "hello".toByteArray()
            private var pos = 0
            override fun read(): Int {
                if (pos == bytes.size) return -1
                Thread.sleep(40)
                return bytes[pos++].toInt()
            }
        }
        val downloader = UpdateDownloader(totalTimeoutMillis = 60) { UpdateHttpResponse(200, null, 5, body) {} }
        try { downloader.download(request, java.io.ByteArrayOutputStream()); fail("slow drip must time out") }
        catch (_: java.net.SocketTimeoutException) { }
    }

    @Test fun `stuck transport is bounded across retries`() {
        val entered = java.util.concurrent.CountDownLatch(1)
        val release = java.util.concurrent.CountDownLatch(1)
        val finished = java.util.concurrent.CountDownLatch(1)
        val calls = java.util.concurrent.atomic.AtomicInteger()
        val stuck = UpdateDownloader(totalTimeoutMillis = 150) {
            calls.incrementAndGet()
            entered.countDown()
            try {
                while (true) try { release.await(); break } catch (_: InterruptedException) { }
                response(200)
            } finally { finished.countDown() }
        }
        try {
            try { stuck.download(request, java.io.ByteArrayOutputStream()); fail() }
            catch (_: java.net.SocketTimeoutException) { }
            assertTrue(entered.await(1, java.util.concurrent.TimeUnit.SECONDS))
            try { stuck.download(request, java.io.ByteArrayOutputStream()); fail() }
            catch (_: java.net.SocketTimeoutException) { }
            assertEquals(1, calls.get())
        } finally {
            release.countDown()
            assertTrue(finished.await(1, java.util.concurrent.TimeUnit.SECONDS))
        }
        val output = java.io.ByteArrayOutputStream()
        UpdateDownloader(totalTimeoutMillis = 1000) { response(200) }.download(request, output)
        assertEquals("hello", output.toString("UTF-8"))
    }

    @Test fun `exclusive output is neither reopened nor closed by downloader`() {
        val out = object : java.io.ByteArrayOutputStream() {
            var closed = false
            override fun close() { closed = true; super.close() }
        }
        UpdateDownloader { response(200) }.download(request, out)
        assertEquals("hello", out.toString("UTF-8"))
        assertFalse(out.closed)
        try { UpdateDownloader { response(200, body = "wrong") }.download(request, out); fail() } catch (_: SecurityException) { }
        assertFalse(out.closed)
    }

    @Test fun `trusted redirects download and validate exact bytes`() {
        val opened = mutableListOf<String>()
        val downloader = UpdateDownloader { url ->
            opened.add(url.toString())
            if (opened.size == 1) response(302, "https://release-assets.githubusercontent.com/file?sig=value") else response(200)
        }
        val file = Files.createTempDirectory("update-test").resolve("update.part").toFile()
        try {
            downloader.download(request, file)
            assertEquals("hello", file.readText())
            assertEquals(2, opened.size)
        } finally { file.delete(); file.parentFile.delete() }
    }

    @Test fun `untrusted redirect is rejected before request and removes partial`() {
        val opened = mutableListOf<String>()
        val downloader = UpdateDownloader { url -> opened.add(url.toString()); response(302, "https://attacker.test/apk") }
        val file = Files.createTempDirectory("update-test").resolve("update.part").toFile()
        file.writeText("old")
        try {
            try { downloader.download(request, file); fail("Expected failure") } catch (_: SecurityException) { }
            assertEquals(1, opened.size)
            assertFalse(file.exists())
        } finally { file.delete(); file.parentFile.delete() }
    }

    @Test fun `bad hash removes downloaded partial`() {
        val downloader = UpdateDownloader { response(200, body = "wrong") }
        val file = Files.createTempDirectory("update-test").resolve("update.part").toFile()
        try {
            try { downloader.download(request, file); fail("Expected failure") } catch (_: SecurityException) { }
            assertFalse(file.exists())
        } finally { file.delete(); file.parentFile.delete() }
    }

    @Test fun `redirect loops are bounded`() {
        var requests = 0
        val downloader = UpdateDownloader { requests++; response(302, "https://github.com/again") }
        val file = Files.createTempDirectory("update-test").resolve("update.part").toFile()
        try {
            try { downloader.download(request, file); fail("Expected failure") } catch (_: SecurityException) { }
            assertEquals(6, requests)
            assertFalse(file.exists())
        } finally { file.delete(); file.parentFile.delete() }
    }

    @Test fun `HTTP response parser handles chunked bodies`() {
        val input = ByteArrayInputStream("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nhe\r\n3\r\nllo\r\n0\r\n\r\n".toByteArray())
        val response = UpdateHttp.parseResponse(input) {}
        assertEquals(200, response.code)
        assertEquals("hello", response.body.readBytes().toString(Charsets.UTF_8))
    }

    @Test fun `HTTP parser rejects conflicting and excessive headers`() {
        for (text in listOf(
            "HTTP/1.1 200 OK\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n",
            "HTTP/1.1 200 OK\r\nX-Fill: " + "a".repeat(17000) + "\r\n\r\n"
        )) {
            try { UpdateHttp.parseResponse(text.byteInputStream()) {}; fail("Expected failure") } catch (_: SecurityException) { }
        }
    }
}
