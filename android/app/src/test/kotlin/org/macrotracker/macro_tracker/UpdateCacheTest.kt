package org.macrotracker.macro_tracker

import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.nio.file.Files
import java.security.MessageDigest

class UpdateCacheTest {
    @Test fun `Android session publication does not call SELinux denied hard links`() {
        val bridge = File("src/main/kotlin/org/macrotracker/macro_tracker/UpdateBridge.kt").readText()
        assertFalse("Android denies untrusted-app Os.link even within private storage", bridge.contains("android.system.Os.link("))
    }
    private fun openExclusive(file: File): UpdateCache.Companion.SessionOutput {
        val channel = java.nio.channels.FileChannel.open(file.toPath(), java.nio.file.StandardOpenOption.WRITE,
            java.nio.file.StandardOpenOption.CREATE_NEW, java.nio.file.LinkOption.NOFOLLOW_LINKS)
        return UpdateCache.Companion.SessionOutput(java.nio.channels.Channels.newOutputStream(channel)) { channel.force(true) }
    }
    private fun publish(source: File, target: File) = UpdateCache.publishSession(source, target, ::openExclusive)

    @Test fun `pathname swap after exclusive open cannot touch another file even on failure`() {
        val dir = Files.createTempDirectory("session-swap").toFile()
        try {
            val source = File(dir, "source").apply { writeText("payload") }
            val target = File(dir, "target")
            val moved = File(dir, "opened")
            val outside = File(dir, "outside").apply { writeText("untouched") }
            try {
                UpdateCache.publishSession(source, target) { file ->
                    val opened = openExclusive(file)
                    Files.move(target.toPath(), moved.toPath())
                    Files.createSymbolicLink(target.toPath(), outside.toPath())
                    UpdateCache.Companion.SessionOutput(opened.stream) { throw java.io.IOException("sync failed") }
                }
                fail("sync should fail")
            } catch (_: java.io.IOException) { }
            assertEquals("untouched", outside.readText())
            assertEquals("payload", moved.readText())
            assertTrue(Files.isSymbolicLink(target.toPath()))
        } finally { dir.deleteRecursively() }
    }

    @Test fun `failed session verification does not delete a substituted target`() {
        val dir = Files.createTempDirectory("session-cleanup-swap").toFile()
        try {
            val cache = UpdateCache(File(dir, "cache"), File(dir, "reservations"),
                { Files.isSymbolicLink(it.toPath()) }, false, ::publish)
            val req = request("verified")
            var substituted: File? = null
            try {
                cache.prepare(req, { _, part -> part.writeText("verified") }, { target, _ ->
                    Files.delete(target.toPath())
                    target.writeText("other component")
                    substituted = target
                    throw SecurityException("verification failed")
                })
                fail("verification must fail")
            } catch (_: SecurityException) { }
            assertEquals("other component", substituted!!.readText())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `session exclusive copy publishes without a hard link and preserves existing targets`() {
        val dir = Files.createTempDirectory("session-publish").toFile()
        try {
            val source = File(dir, "part").apply { writeText("verified payload") }
            val target = File(dir, "target")
            // A hard-link operation on Android would throw EPERM; this path must not need one.
            publish(source, target)
            assertEquals("verified payload", target.readText())
            source.writeText("replacement")
            try { publish(source, target); fail("overwrite") } catch (_: java.io.IOException) { }
            assertEquals("verified payload", target.readText())
            val failed = File(dir, "failed")
            try { publish(File(dir, "missing"), failed); fail("copy should fail") } catch (_: java.io.IOException) { }
            assertFalse(failed.exists())
            val dangling = File(dir, "dangling")
            Files.createSymbolicLink(dangling.toPath(), File(dir, "outside").toPath())
            try { publish(source, dangling); fail("symlink accepted") } catch (_: java.io.IOException) { }
            assertFalse(File(dir, "outside").exists())
        } finally { dir.deleteRecursively() }
    }

    @Suppress("DEPRECATION")
    @Test fun `session cache works when hard link creation is denied`() {
        val dir = Files.createTempDirectory("session-link-denied").toFile()
        val previous = System.getSecurityManager()
        try {
            System.setSecurityManager(object : SecurityManager() {
                override fun checkPermission(permission: java.security.Permission) {
                    if (permission is java.nio.file.LinkPermission && permission.name == "hard") {
                        throw SecurityException("simulated Android SELinux link denial")
                    }
                }
            })
            val source = File(dir, "source").apply { writeText("source") }
            try { Files.createLink(File(dir, "link").toPath(), source.toPath()); fail("hard link was not denied") }
            catch (_: SecurityException) { }
            val cache = UpdateCache(File(dir, "cache"), File(dir, "reservations"), { Files.isSymbolicLink(it.toPath()) }, false, ::publish)
            val result = prep(cache, request("verified bytes"), "verified bytes")
            assertEquals("verified bytes", result.file.readText())
            cache.releaseStaged(result.file)
            assertFalse(result.file.exists())
        } finally {
            System.setSecurityManager(previous)
            dir.deleteRecursively()
        }
    }

    private fun request(text: String, version: Int = 42): UpdateRequest {
        val bytes = text.toByteArray()
        return UpdateRequest("https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-$version/MacroTracker-update-arm64.apk", UpdateSecurity.hex(MessageDigest.getInstance("SHA-256").digest(bytes)), bytes.size.toLong(), version)
    }
    private fun cache(dir: File) = UpdateCache(File(dir, "cache"), File(dir, "reservations"), { Files.isSymbolicLink(it.toPath()) }) { source, target -> Files.createLink(target.toPath(), source.toPath()) }
    private fun prep(cache: UpdateCache, request: UpdateRequest, text: String): UpdateCache.Prepared =
        cache.prepare(request, { _, part -> part.writeText(text) }, { _, _ -> })

    @Test fun `a previously handed off APK remains untouched after process restart and another version`() {
        val dir = Files.createTempDirectory("handoff-regression").toFile()
        try {
            fun handoff(): HandoffCache = HandoffCache(File(dir, "handoff"), File(dir, "parts"),
                { Files.isSymbolicLink(it.toPath()) }, { target ->
                    val channel = java.nio.channels.FileChannel.open(target.toPath(), java.nio.file.StandardOpenOption.WRITE,
                        java.nio.file.StandardOpenOption.CREATE_NEW, java.nio.file.LinkOption.NOFOLLOW_LINKS)
                    HandoffCache.Opened(java.nio.channels.Channels.newOutputStream(channel)) { channel.force(true) }
                })
            val first = handoff().prepare(request("old", 3), { _, out -> out.write("old".toByteArray()) }, { _, _ -> })
            val next = handoff().prepare(request("new", 4), { _, out -> out.write("new".toByteArray()) }, { _, _ -> })
            assertNotEquals(first, next)
            assertEquals("old", first.readText())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `safely staged apk can be released without reserving installer slots`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val cache = cache(dir)
            repeat(300) { index ->
                val apk = prep(cache, request("payload-$index", index + 1), "payload-$index").file
                cache.releaseStaged(apk)
                assertFalse(apk.exists())
            }
        } finally { dir.deleteRecursively() }
    }

    @Test fun `pending version three survives process death while version four downloads`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val beforeDeath = cache(dir)
            val v3 = request("third", 3)
            val old = prep(beforeDeath, v3, "third").file
            val reservation = beforeDeath.reserveInstaller(old)
            val v4 = request("fourth", 4)
            val args = mapOf("url" to v4.url, "sha256" to v4.sha256, "sizeBytes" to v4.sizeBytes, "versionCode" to v4.versionCode)
            assertNotNull(UpdateSecurity.parseRequest(args, 3))
            val afterDeath = cache(dir)
            val latest = prep(afterDeath, v4, "fourth").file
            assertNotEquals(old, latest)
            assertEquals("third", old.readText())
            assertEquals("fourth", latest.readText())
            afterDeath.releaseInstaller(reservation)
            prep(afterDeath, request("fifth", 5), "fifth")
            assertFalse(old.exists())
            assertFalse(latest.exists())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `each reservation protects only its exact file until all its holders release`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val cache = cache(dir)
            val old = prep(cache, request("old", 3), "old").file
            val first = cache.reserveInstaller(old)
            val second = cache.reserveInstaller(old)
            val newer = prep(cache, request("new", 4), "new").file
            val newerReservation = cache.reserveInstaller(newer)
            cache.releaseInstaller(first)
            prep(cache, request("next", 5), "next")
            assertTrue(old.exists())
            assertTrue(newer.exists())
            cache.releaseInstaller(second)
            prep(cache, request("last", 6), "last")
            assertFalse(old.exists())
            assertTrue(newer.exists())
            cache.releaseInstaller(newerReservation)
            prep(cache, request("final", 7), "final")
            assertFalse(newer.exists())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `retry rehashes and rechecks identity without another download`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val cache = cache(dir)
            val req = request("hello")
            var downloads = 0
            var verifications = 0
            val download: (UpdateRequest, File) -> Unit = { _, part -> downloads++; part.writeText("hello") }
            val verify: (File, Int) -> Unit = { _, _ -> verifications++ }
            val first = cache.prepare(req, download, verify).file
            assertEquals(first, cache.prepare(req, download, verify).file)
            assertEquals(1, downloads)
            assertEquals(2, verifications)
            first.writeText("wrong")
            cache.prepare(req, download, verify)
            assertEquals(2, downloads)
            assertEquals(3, verifications)
        } finally { dir.deleteRecursively() }
    }

    @Test fun `reserved corrupt and evicted files are never overwritten`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val cache = cache(dir)
            val req = request("hello")
            val file = prep(cache, req, "hello").file
            cache.reserveInstaller(file)
            file.writeText("wrong")
            try { prep(cache, req, "hello"); fail("Reserved file overwritten") } catch (_: UpdateCache.InstallerBusy) { }
            assertEquals("wrong", file.readText())
            assertTrue(file.delete())
            try { prep(cache, req, "hello"); fail("Evicted reserved path recreated") } catch (_: UpdateCache.InstallerBusy) { }
            assertFalse(file.exists())
            assertEquals("other", prep(cache, request("other", 43), "other").file.readText())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `reservation survives eviction of the entire cache directory`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val req = request("hello", 3)
            val first = cache(dir)
            val apk = prep(first, req, "hello").file
            first.reserveInstaller(apk)
            assertTrue(File(dir, "cache").deleteRecursively())
            val restarted = cache(dir)
            try { prep(restarted, req, "hello"); fail("Evicted reserved path recreated") } catch (_: UpdateCache.InstallerBusy) { }
            assertEquals("next", prep(restarted, request("next", 4), "next").file.readText())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `legacy reservations preserve old path without blocking new downloads`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val legacy = File(dir, "cache/update.apk"); legacy.parentFile.mkdirs(); legacy.writeText("legacy")
            val oldMarker = File(dir, "cache/installer-${UpdateCache.LEGACY_FIRST_REQUEST}.pending"); oldMarker.writeBytes(byteArrayOf())
            val cache = cache(dir)
            val newest = prep(cache, request("new", 43), "new").file
            assertEquals("legacy", legacy.readText())
            assertEquals("new", newest.readText())
            cache.releaseInstaller(UpdateCache.LEGACY_FIRST_REQUEST)
            prep(cache, request("next", 44), "next")
            assertEquals("legacy", legacy.readText()) // Legacy cache markers could have been evicted.
        } finally { dir.deleteRecursively() }
    }

    @Test fun `evicted legacy marker cannot cause request code reuse`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val legacy = File(dir, "cache/installer-${0x7000}.pending")
            legacy.parentFile.mkdirs()
            legacy.writeBytes(byteArrayOf())
            val cache = cache(dir)
            val apk = prep(cache, request("new", 4), "new").file
            cache.reserveInstaller(apk)
            assertTrue(legacy.delete()) // Android may evict the old marker independently.
            val code = cache.reserveInstaller(apk)
            assertFalse("new code overlaps old request range", code in 0x7000..0x70ff)
        } finally { dir.deleteRecursively() }
    }

    @Test fun `malformed reservation fails closed without path traversal or deletion`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        val outside = Files.createTempFile("update-outside", ".apk").toFile()
        try {
            outside.writeText("outside")
            val cache = cache(dir)
            val saved = prep(cache, request("saved", 3), "saved").file
            File(dir, "reservations/installer-${UpdateCache.FIRST_REQUEST}.reservation").writeText("../../${outside.name}")
            try { prep(cache, request("new", 4), "new"); fail("Unknown reservation accepted") } catch (_: UpdateCache.InstallerBusy) { }
            assertEquals("saved", saved.readText())
            assertEquals("outside", outside.readText())
        } finally { dir.deleteRecursively(); outside.delete() }
    }

    @Test fun `symlink candidate is rejected without touching its target`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        val outside = Files.createTempFile("update-outside", ".apk").toFile()
        try {
            outside.writeText("outside")
            val req = request("hello")
            val path = File(dir, "cache/update-${req.versionCode}-${req.sha256}.apk")
            path.parentFile.mkdirs()
            Files.createSymbolicLink(path.toPath(), outside.toPath())
            try { prep(cache(dir), req, "hello"); fail("Symlink accepted") } catch (_: SecurityException) { }
            assertEquals("outside", outside.readText())
        } finally { dir.deleteRecursively(); outside.delete() }
    }

    @Test fun `dangling symlink candidate is rejected`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val req = request("hello")
            val path = File(dir, "cache/update-${req.versionCode}-${req.sha256}.apk")
            path.parentFile.mkdirs()
            Files.createSymbolicLink(path.toPath(), dir.toPath().resolve("missing-target"))
            try { prep(cache(dir), req, "hello"); fail("Dangling symlink accepted") } catch (_: SecurityException) { }
            assertFalse(File(dir, "missing-target").exists())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `reservation publication failure leaves no partial marker`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val cache = UpdateCache(File(dir, "cache"), File(dir, "reservations"), { Files.isSymbolicLink(it.toPath()) }) { source, target ->
                if (target.name.endsWith(".reservation")) {
                    assertFalse(target.exists())
                    assertTrue(source.readText().startsWith("update-"))
                    throw java.io.IOException("simulated failure")
                }
                Files.createLink(target.toPath(), source.toPath())
            }
            val old = prep(cache, request("old", 3), "old").file
            try { cache.reserveInstaller(old); fail("Reservation should fail") } catch (_: java.io.IOException) { }
            assertFalse(File(dir, "reservations").listFiles()!!.any { it.name.endsWith(".reservation") })
            prep(cache, request("new", 4), "new")
            assertFalse(old.exists())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `tampering during publication is rejected and not left as an APK`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            var published: File? = null
            val cache = UpdateCache(File(dir, "cache"), File(dir, "reservations"), { Files.isSymbolicLink(it.toPath()) }) { source, target ->
                source.writeText("wrong")
                Files.createLink(target.toPath(), source.toPath())
                published = target
            }
            try { prep(cache, request("hello"), "hello"); fail("Tampered APK accepted") } catch (_: SecurityException) { }
            assertFalse(published!!.exists())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `atomic publication never overwrites a file created concurrently`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            var racedFile: File? = null
            val cache = UpdateCache(File(dir, "cache"), File(dir, "reservations"), { Files.isSymbolicLink(it.toPath()) }) { source, target ->
                target.writeText("concurrent")
                racedFile = target
                Files.createLink(target.toPath(), source.toPath())
            }
            try { prep(cache, request("hello"), "hello"); fail("Existing file overwritten") } catch (_: java.nio.file.FileAlreadyExistsException) { }
            assertEquals("concurrent", racedFile!!.readText())
            assertFalse(File(dir, "cache/update.part").exists())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `cleanup does not delete unrelated APK files`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val unrelated = File(dir, "cache/other.apk")
            unrelated.parentFile.mkdirs()
            unrelated.writeText("keep")
            prep(cache(dir), request("hello"), "hello")
            assertEquals("keep", unrelated.readText())
        } finally { dir.deleteRecursively() }
    }

    @Test fun `starting another attempt cleans old APKs and failed partials`() {
        val dir = Files.createTempDirectory("update-cache").toFile()
        try {
            val obsolete = File(dir, "cache/update-obsolete.apk"); obsolete.parentFile.mkdirs(); obsolete.writeText("old")
            val cache = cache(dir)
            try {
                cache.prepare(request("hello"), { _, f -> f.writeText("partial"); throw IllegalStateException() }, { _, _ -> })
                fail("Expected failure")
            } catch (_: IllegalStateException) { }
            assertFalse(File(dir, "cache/update.part").exists())
            assertFalse(obsolete.exists())
        } finally { dir.deleteRecursively() }
    }
}
