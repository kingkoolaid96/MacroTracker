package org.macrotracker.macro_tracker

import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.nio.channels.Channels
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.StandardOpenOption
import java.security.MessageDigest

class HandoffTest {
    private fun request(text: String, version: Int = 42): UpdateRequest {
        val bytes = text.toByteArray()
        return UpdateRequest("https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-$version/MacroTracker-update-arm64.apk", UpdateSecurity.hex(MessageDigest.getInstance("SHA-256").digest(bytes)), bytes.size.toLong(), version)
    }
    private fun identityForTest(file: File): String? =
        Files.readAttributes(file.toPath(), java.nio.file.attribute.BasicFileAttributes::class.java, LinkOption.NOFOLLOW_LINKS).fileKey()?.toString()
    private fun store(root: File) = HandoffCache(File(root, "updates-handoff"), File(root, "updates-handoff-parts"),
        { Files.isSymbolicLink(it.toPath()) }, { file ->
            val channel = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
            HandoffCache.Opened(Channels.newOutputStream(channel)) { channel.force(true) }
        }, stageIdentity = ::identityForTest)
    private fun cleanupIfUnchanged(file: File): () -> Unit {
        val key = Files.readAttributes(file.toPath(), java.nio.file.attribute.BasicFileAttributes::class.java, LinkOption.NOFOLLOW_LINKS).fileKey()
        return {
            if (key != null && !Files.isSymbolicLink(file.toPath()) && file.exists() &&
                Files.readAttributes(file.toPath(), java.nio.file.attribute.BasicFileAttributes::class.java, LinkOption.NOFOLLOW_LINKS).fileKey() == key) {
                Files.delete(file.toPath())
            }
        }
    }
    private fun prepare(root: File, req: UpdateRequest, payload: String): File =
        store(root).prepare(req, { _, output -> output.write(payload.toByteArray()) }, { _, _ -> })

    @Test fun `300 lifecycles and retries never exhaust slots or remove prior files`() {
        val root = Files.createTempDirectory("handoff-life").toFile()
        try {
            val first = prepare(root, request("old", 3), "old")
            var launches = 0
            val handler = InstallerHandoff.Handler("system", true, true, true, true)
            repeat(300) {
                val req = request("version-$it", it + 4)
                val beforeDeath = store(root)
                val f = beforeDeath.prepare(req, { _, out -> out.write("version-$it".toByteArray()) }, { _, _ -> })
                assertEquals("installer_started", InstallerHandoff.launch({ true }, { true }, { beforeDeath.available(f, req) }, { handler }) { launches++ })
                val retry = store(root)
                assertEquals(f, retry.prepare(req, { _, _ -> fail("already cached") }, { _, _ -> }))
                assertEquals("installer_started", InstallerHandoff.launch({ true }, { true }, { retry.available(f, req) }, { handler }) { launches++ })
            }
            assertEquals(600, launches)
            assertEquals("old", first.readText())
            assertEquals(301, File(root, "updates-handoff").listFiles()!!.size)
        } finally { root.deleteRecursively() }
    }

    @Test fun `same size mutation with restored timestamp is rejected before handoff`() {
        val root = Files.createTempDirectory("handoff-coarse-time").toFile()
        try {
            val req = request("hello")
            val cache = HandoffCache(File(root, "handoff"), File(root, "parts"),
                { Files.isSymbolicLink(it.toPath()) }, { file ->
                    val c = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                    HandoffCache.Opened(Channels.newOutputStream(c)) { c.force(true) }
                }, fingerprint = { "coarse-metadata" })
            val file = cache.prepare(req, { _, out -> out.write("hello".toByteArray()) }, { _, _ -> })
            val time = file.lastModified()
            file.writeText("wrong")
            assertTrue(file.setLastModified(time))
            assertFalse(cache.recheckForHandoff(file, req))
        } finally { root.deleteRecursively() }
    }

    @Test fun `same size file changed after verification is not launched`() {
        val root = Files.createTempDirectory("handoff-changed-after-verify").toFile()
        try {
            val cache = store(root)
            val req = request("hello")
            val file = cache.prepare(req, { _, out -> out.write("hello".toByteArray()) }, { _, _ -> })
            assertTrue(cache.available(file, req))
            val originalTime = file.lastModified()
            file.writeText("wrong")
            assertTrue(file.setLastModified(originalTime + 2000))
            assertFalse(cache.available(file, req))
        } finally { root.deleteRecursively() }
    }

    @Test fun `changed and evicted files are never recreated or overwritten`() {
        val root = Files.createTempDirectory("handoff-evict").toFile()
        try {
            val req = request("hello")
            val old = prepare(root, req, "hello")
            old.writeText("wrong") // simulate external corruption, not an updater write
            val next = prepare(root, req, "hello")
            assertNotEquals(old, next)
            assertEquals("wrong", old.readText())
            assertTrue(next.delete()) // simulate Android cache eviction
            val last = prepare(root, req, "hello")
            assertNotEquals(next, last)
            assertFalse(next.exists())
            assertEquals("hello", last.readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `restart cleans abandoned private copies without touching shared or unrelated files`() {
        val root = Files.createTempDirectory("handoff-stage-restart").toFile()
        try {
            val req = request("hello")
            val handed = prepare(root, req, "hello")
            val stage = File(root, "updates-handoff-parts/updates-handoff").apply { mkdirs() }
            val abandoned = File(stage, handed.name).apply { writeBytes(ByteArray(512 * 1024) { 42 }) }
            val abandonedOther = File(stage, "update-9-${"a".repeat(64)}-11111111-1111-4111-8111-111111111111.apk").apply { writeText("interrupted copy") }
            val recorded = File(stage, "update-10-${"e".repeat(64)}-55555555-5555-4555-8555-555555555555.apk").apply { writeText("recorded stale copy") }
            val recordedOwner = File(stage.parentFile, "owner-${recorded.name}.id").apply { writeText(identityForTest(recorded)!!) }
            val replaced = File(stage, "update-11-${"f".repeat(64)}-66666666-6666-4666-8666-666666666666.apk").apply { writeText("original") }
            val replacedOwner = File(stage.parentFile, "owner-${replaced.name}.id").apply { writeText(identityForTest(replaced)!!) }
            Files.move(replaced.toPath(), File(root, "moved-original").toPath())
            replaced.writeText("replacement")
            val uncertain = File(stage, "update-12-${"1".repeat(64)}-77777777-7777-4777-8777-777777777777.apk").apply { writeText("uncertain") }
            val badOwner = File(stage.parentFile, "owner-${uncertain.name}.id").apply { createNewFile() }
            val unrelated = File(stage, "update-not-ours.apk").apply { writeText("keep") }
            val legacy = File(root, "updates/update.apk").apply { parentFile.mkdirs(); writeText("legacy") }
            val matchingDir = File(stage, "update-8-${"b".repeat(64)}-22222222-2222-4222-8222-222222222222.apk").apply { mkdirs() }
            val nested = File(matchingDir, "keep").apply { writeText("nested") }
            val link = File(stage, "update-7-${"c".repeat(64)}-33333333-3333-4333-8333-333333333333.apk")
            Files.createSymbolicLink(link.toPath(), handed.toPath())
            val dangling = File(stage, "update-6-${"d".repeat(64)}-44444444-4444-4444-8444-444444444444.apk")
            Files.createSymbolicLink(dangling.toPath(), File(root, "missing").toPath())
            val otherPart = File(root, "updates-handoff-parts/unrelated.part.apk").apply { writeText("other") }
            val retry = store(root).prepare(req, { _, _ -> fail("cached download should be reused") }, { _, _ -> })
            assertEquals(handed, retry)
            assertFalse("abandoned copy remains", abandoned.exists())
            assertFalse("other abandoned copy remains", abandonedOther.exists())
            assertFalse("recorded abandoned copy remains", recorded.exists())
            assertFalse("record for removed copy remains", recordedOwner.exists())
            assertEquals("replacement", replaced.readText())
            assertTrue(replacedOwner.exists())
            assertEquals("uncertain", uncertain.readText())
            assertTrue(badOwner.exists())
            assertEquals("original", File(root, "moved-original").readText())
            assertEquals("hello", handed.readText())
            assertEquals("legacy", legacy.readText())
            assertEquals("keep", unrelated.readText())
            assertEquals("nested", nested.readText())
            assertEquals("other", otherPart.readText())
            assertTrue(Files.isSymbolicLink(link.toPath()))
            assertTrue(Files.isSymbolicLink(dangling.toPath()))
        } finally { root.deleteRecursively() }
    }

    @Test fun `restart never traverses a substituted staging directory symlink`() {
        val root = Files.createTempDirectory("handoff-stage-dir-link").toFile()
        try {
            val req = request("hello")
            val handed = prepare(root, req, "hello")
            val stage = File(root, "updates-handoff-parts/updates-handoff")
            assertTrue(stage.delete())
            val outside = File(root, "outside").apply { mkdirs() }
            val protected = File(outside, handed.name).apply { writeText("keep") }
            Files.createSymbolicLink(stage.toPath(), outside.toPath())
            assertEquals(handed, store(root).prepare(req, { _, _ -> fail("unexpected download") }, { _, _ -> }))
            assertTrue(Files.isSymbolicLink(stage.toPath()))
            assertEquals("keep", protected.readText())
            assertEquals("hello", handed.readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `exclusive partial collision is not deleted by a failed open`() {
        val root = Files.createTempDirectory("handoff-part-collision").toFile()
        try {
            var raced: File? = null
            val cache = HandoffCache(File(root, "handoff"), File(root, "parts"), { Files.isSymbolicLink(it.toPath()) }, { file ->
                raced = file
                file.writeText("other operation") // inject a race after cleanup, before O_EXCL
                val c = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                HandoffCache.Opened(Channels.newOutputStream(c)) { c.force(true) }
            })
            try { cache.prepare(request("hello"), { _, o -> o.write("hello".toByteArray()) }, { _, _ -> }); fail() } catch (_: java.io.IOException) { }
            assertEquals("other operation", raced!!.readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `exclusive target collision leaves old URI bytes untouched`() {
        val root = Files.createTempDirectory("handoff-collision").toFile()
        try {
            val req = request("hello")
            val fixed = java.util.UUID.fromString("11111111-1111-4111-8111-111111111111")
            val dir = File(root, "handoff").apply { mkdirs() }
            val old = File(dir, "update-${req.versionCode}-${req.sha256}-$fixed.apk").apply { writeText("other") }
            val cache = HandoffCache(dir, File(root, "parts"), { Files.isSymbolicLink(it.toPath()) }, { file ->
                val c = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                HandoffCache.Opened(Channels.newOutputStream(c)) { c.force(true) }
            }, { fixed })
            try { cache.prepare(req, { _, o -> o.write("hello".toByteArray()) }, { _, _ -> }); fail("collision overwritten") }
            catch (_: java.io.IOException) { }
            assertEquals("other", old.readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `copy remains outside provider namespace until fully synced`() {
        val root = Files.createTempDirectory("handoff-private-copy").toFile()
        try {
            var copied: File? = null
            val cache = HandoffCache(File(root, "updates-handoff"), File(root, "updates-handoff-parts"),
                { Files.isSymbolicLink(it.toPath()) }, { file ->
                    val c = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                    if (file.parentFile.name == "updates-handoff") copied = file
                    HandoffCache.Opened(Channels.newOutputStream(c)) { c.force(true) }
                })
            val published = cache.prepare(request("hello"), { _, out -> out.write("hello".toByteArray()) }, { _, _ -> })
            assertEquals(File(root, "updates-handoff-parts"), copied!!.parentFile.parentFile)
            assertEquals(File(root, "updates-handoff"), published.parentFile)
            assertEquals("hello", published.readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `failed copy truncates its descriptor without touching a replacement`() {
        val root = Files.createTempDirectory("handoff-replaced").toFile()
        try {
            var replacement: File? = null
            var moved: File? = null
            val cache = HandoffCache(File(root, "updates-handoff"), File(root, "updates-handoff-parts"),
                { Files.isSymbolicLink(it.toPath()) }, { file ->
                    val channel = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                    val stream = Channels.newOutputStream(channel)
                    val output = if (file.parentFile.name == "updates-handoff") object : java.io.FilterOutputStream(stream) {
                        override fun write(b: ByteArray, off: Int, len: Int) {
                            out.write(b, off, 1)
                            moved = File(root, "moved-copy")
                            Files.move(file.toPath(), moved!!.toPath())
                            file.writeText("replacement")
                            replacement = file
                            throw java.io.IOException("ENOSPC")
                        }
                    } else stream
                    HandoffCache.Opened(output, discardFailedBytes = { channel.truncate(0) },
                        cleanupFailedCopy = cleanupIfUnchanged(file)) { channel.force(true) }
                }, stageIdentity = ::identityForTest)
            try { cache.prepare(request("hello"), { _, out -> out.write("hello".toByteArray()) }, { _, _ -> }); fail() }
            catch (_: java.io.IOException) { }
            assertEquals("replacement", replacement!!.readText())
            assertEquals(0L, moved!!.length())
            assertEquals("hello", prepare(root, request("hello"), "hello").readText())
            assertEquals("replacement", replacement!!.readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `a substituted staged symlink and its target survive failure and retry`() {
        val root = Files.createTempDirectory("handoff-replaced-symlink").toFile()
        try {
            val victim = File(root, "victim").apply { writeText("protected") }
            var link: File? = null
            val cache = HandoffCache(File(root, "updates-handoff"), File(root, "updates-handoff-parts"),
                { Files.isSymbolicLink(it.toPath()) }, { file ->
                    val channel = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                    val stream = Channels.newOutputStream(channel)
                    val output = if (file.parentFile.name == "updates-handoff") object : java.io.FilterOutputStream(stream) {
                        override fun write(b: ByteArray, off: Int, len: Int) {
                            out.write(b, off, 1)
                            Files.move(file.toPath(), File(root, "original").toPath())
                            Files.createSymbolicLink(file.toPath(), victim.toPath())
                            link = file
                            throw java.io.IOException("ENOSPC")
                        }
                    } else stream
                    HandoffCache.Opened(output, discardFailedBytes = { channel.truncate(0) },
                        cleanupFailedCopy = cleanupIfUnchanged(file)) { channel.force(true) }
                })
            try { cache.prepare(request("hello"), { _, out -> out.write("hello".toByteArray()) }, { _, _ -> }); fail() }
            catch (_: java.io.IOException) { }
            assertTrue(Files.isSymbolicLink(link!!.toPath()))
            assertEquals("protected", victim.readText())
            assertEquals("hello", prepare(root, request("hello"), "hello").readText())
            assertTrue(Files.isSymbolicLink(link!!.toPath()))
            assertEquals("protected", victim.readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `publication refuses a target created while the private copy is syncing`() {
        val root = Files.createTempDirectory("handoff-publish-collision").toFile()
        try {
            var replacement: File? = null
            var abandoned: File? = null
            val cache = HandoffCache(File(root, "updates-handoff"), File(root, "updates-handoff-parts"),
                { Files.isSymbolicLink(it.toPath()) }, { file ->
                    val channel = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                    HandoffCache.Opened(Channels.newOutputStream(channel)) {
                        channel.force(true)
                        if (file.parentFile.name == "updates-handoff") {
                            abandoned = file
                            replacement = File(root, "updates-handoff/${file.name}").apply { writeText("protected") }
                        }
                    }
                }, stageIdentity = ::identityForTest)
            try { cache.prepare(request("hello"), { _, out -> out.write("hello".toByteArray()) }, { _, _ -> }); fail() }
            catch (_: java.io.IOException) { }
            assertEquals("protected", replacement!!.readText())
            assertTrue(abandoned!!.isFile)
            val record = File(root, "updates-handoff-parts/owner-${abandoned!!.name}.id")
            assertTrue(record.isFile)
            assertEquals("hello", prepare(root, request("hello"), "hello").readText())
            assertFalse(abandoned!!.exists())
            assertFalse(record.exists())
            assertEquals("protected", replacement!!.readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `failed target copy does not leave an incomplete apk across retry`() {
        val root = Files.createTempDirectory("handoff-copy-failure").toFile()
        try {
            val cache = HandoffCache(File(root, "updates-handoff"), File(root, "updates-handoff-parts"),
                { Files.isSymbolicLink(it.toPath()) }, { file ->
                    val channel = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                    val stream = Channels.newOutputStream(channel)
                    val output = if (file.parentFile.name == "updates-handoff") object : java.io.FilterOutputStream(stream) {
                        override fun write(b: ByteArray, off: Int, len: Int) {
                            out.write(b, off, 1)
                            throw java.io.IOException("ENOSPC")
                        }
                    } else stream
                    HandoffCache.Opened(output, discardFailedBytes = { channel.truncate(0) },
                        cleanupFailedCopy = cleanupIfUnchanged(file)) { channel.force(true) }
                })
            try { cache.prepare(request("hello"), { _, out -> out.write("hello".toByteArray()) }, { _, _ -> }); fail() }
            catch (_: java.io.IOException) { }
            assertTrue(File(root, "updates-handoff-parts/updates-handoff").listFiles()!!.isEmpty())
            assertTrue(File(root, "updates-handoff").listFiles()!!.all { it.length() == 0L })
            assertEquals("hello", prepare(root, request("hello"), "hello").readText())
            assertEquals("failed copy should not leave an orphan", 1, File(root, "updates-handoff").listFiles()!!.size)
        } finally { root.deleteRecursively() }
    }

    @Test fun `failed sync cleans the owned unshared staged copy`() {
        val root = Files.createTempDirectory("handoff-private-sync-failure").toFile()
        try {
            val cache = HandoffCache(File(root, "updates-handoff"), File(root, "updates-handoff-parts"),
                { Files.isSymbolicLink(it.toPath()) }, { file ->
                    val channel = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                    HandoffCache.Opened(Channels.newOutputStream(channel),
                        discardFailedBytes = { channel.truncate(0) }, cleanupFailedCopy = cleanupIfUnchanged(file)) {
                        if (file.parentFile.name == "updates-handoff") throw java.io.IOException("sync failed")
                        channel.force(true)
                    }
                })
            try { cache.prepare(request("hello"), { _, out -> out.write("hello".toByteArray()) }, { _, _ -> }); fail() }
            catch (_: java.io.IOException) { }
            assertTrue(File(root, "updates-handoff-parts/updates-handoff").listFiles()!!.isEmpty())
            assertTrue(File(root, "updates-handoff").listFiles()!!.isEmpty())
            assertEquals("hello", prepare(root, request("hello"), "hello").readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `failure during staged sync is cleaned on retry`() {
        val root = Files.createTempDirectory("handoff-sync-failure").toFile()
        try {
            val req = request("hello")
            var uncertain: File? = null
            val failed = HandoffCache(File(root, "updates-handoff"), File(root, "updates-handoff-parts"),
                { Files.isSymbolicLink(it.toPath()) }, { file ->
                    val c = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                    HandoffCache.Opened(Channels.newOutputStream(c)) {
                        if (file.parentFile.name == "updates-handoff") { uncertain = file; throw java.io.IOException("sync failed") }
                        c.force(true)
                    }
                })
            try { failed.prepare(req, { _, o -> o.write("hello".toByteArray()) }, { _, _ -> }); fail() } catch (_: java.io.IOException) { }
            assertEquals("hello", uncertain!!.readText())
            assertEquals(File(root, "updates-handoff-parts/updates-handoff"), uncertain!!.parentFile)
            assertTrue(File(root, "updates-handoff").listFiles()!!.isEmpty())
            val verified = prepare(root, req, "hello")
            assertNotEquals(uncertain, verified) // an unsynced stage is never handed out
            assertEquals(File(root, "updates-handoff"), verified.parentFile)
            assertFalse("abandoned unsynced stage remains", uncertain!!.exists())
        } finally { root.deleteRecursively() }
    }

    @Test fun `eviction while archive is inspected is reported as a retryable cache failure`() {
        val root = Files.createTempDirectory("handoff-during-verify").toFile()
        try {
            try {
                store(root).prepare(request("hello"), { _, o -> o.write("hello".toByteArray()) }) { file, _ ->
                    if (file.parentFile.name == "updates-handoff") {
                        assertTrue(file.delete()) // simulate Android evicting the candidate
                        throw SecurityException("archive unavailable")
                    }
                }
                fail("evicted file accepted")
            } catch (e: java.io.IOException) {
                assertTrue(e.message!!.contains("disappeared"))
            }
        } finally { root.deleteRecursively() }
    }

    @Test fun `cached file fails closed on mismatched archive signer or version`() {
        val root = Files.createTempDirectory("handoff-identity").toFile()
        try {
            val req = request("hello")
            val cached = prepare(root, req, "hello")
            for ((version, signer) in listOf(42L to "wrong", 41L to "good", 43L to "good")) {
                try {
                    store(root).prepare(req, { _, _ -> fail("should reuse") }) { _, expected ->
                        if (!UpdateSecurity.validArchive("org.example", "org.example", 41, version, expected, setOf("good"), setOf(signer))) throw SecurityException("invalid archive")
                    }
                    fail("invalid archive accepted")
                } catch (_: SecurityException) { }
                assertEquals("hello", cached.readText())
            }
        } finally { root.deleteRecursively() }
    }

    @Test fun `exclusive open cannot replace an existing file or follow symlink`() {
        val root = Files.createTempDirectory("handoff-exclusive").toFile()
        try {
            val file = prepare(root, request("hello"), "hello")
            val original = file.readText()
            val collision = { _: File ->
                val channel = FileChannel.open(file.toPath(), StandardOpenOption.WRITE, StandardOpenOption.CREATE_NEW, LinkOption.NOFOLLOW_LINKS)
                HandoffCache.Opened(Channels.newOutputStream(channel)) { channel.force(true) }
            }
            val other = HandoffCache(File(root, "other"), File(root, "parts"), { Files.isSymbolicLink(it.toPath()) }, collision)
            try { other.prepare(request("different"), { _, o -> o.write("different".toByteArray()) }, { _, _ -> }); fail() } catch (_: java.io.IOException) { }
            assertEquals(original, file.readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `retries recheck bytes and archive identity before handing out path`() {
        val root = Files.createTempDirectory("handoff-verify").toFile()
        try {
            val req = request("hello")
            var downloads = 0
            var checks = 0
            val cache = store(root)
            val download: (UpdateRequest, java.io.OutputStream) -> Unit = { _, out -> downloads++; out.write("hello".toByteArray()) }
            val verify: (File, Int) -> Unit = { _, version -> checks++; assertEquals(42, version) }
            val file = cache.prepare(req, download, verify)
            assertEquals(file, store(root).prepare(req, download, verify))
            assertEquals(1, downloads)
            assertTrue(checks >= 2)
            try { store(root).prepare(req, download) { _, _ -> throw SecurityException("bad signer") }; fail() } catch (_: SecurityException) { }
            assertEquals("hello", file.readText())
        } finally { root.deleteRecursively() }
    }

    @Test fun `preinstalled fake default does not receive installer grant`() {
        val fake = InstallerHandoff.Handler("preinstalled-fake", true, true, true)
        val real = InstallerHandoff.Handler("genuine-installer", true, true, true, true)
        assertEquals(real, InstallerHandoff.select(listOf(fake, real), "preinstalled-fake"))
        assertNull(InstallerHandoff.select(listOf(fake), "preinstalled-fake"))
        val forgedUserApp = InstallerHandoff.Handler("user-app", false, true, true, true)
        assertNull(InstallerHandoff.select(listOf(forgedUserApp), "user-app"))
    }

    @Test fun `untrusted disabled and unexported installers are ignored`() {
        val trusted = InstallerHandoff.Handler("system", true, true, true, true)
        val evil = InstallerHandoff.Handler("evil", false, true, true)
        val disabled = InstallerHandoff.Handler("disabled", true, true, false, true)
        val hidden = InstallerHandoff.Handler("hidden", true, false, true, true)
        assertEquals(trusted, InstallerHandoff.select(listOf(evil, disabled, hidden, trusted), "evil"))
        assertNull(InstallerHandoff.select(listOf(evil, disabled, hidden), "evil"))
        val other = InstallerHandoff.Handler("other", true, true, true, true)
        assertNull(InstallerHandoff.select(listOf(trusted, other, evil), "evil"))
        assertEquals(other, InstallerHandoff.select(listOf(trusted, other), "other"))
    }

    @Test fun `permission and background gates never launch and thrown launch is not success`() {
        var launched = 0
        val handler = InstallerHandoff.Handler("system", true, true, true, true)
        fun attempt(permission: Boolean, foreground: Boolean, action: () -> Unit = { launched++ }): String =
            InstallerHandoff.launch({ permission }, { foreground }, { true }, { handler }) { action() }
        assertEquals("permission_required", attempt(false, true))
        assertEquals("ready_to_install", attempt(true, false))
        assertEquals(0, launched)
        try { attempt(true, true) { throw IllegalStateException("start failed") }; fail() } catch (_: IllegalStateException) { }
        assertEquals(0, launched)
        assertEquals("installer_started", attempt(true, true))
        assertEquals(1, launched)
        try { InstallerHandoff.launch({ true }, { true }, { false }, { handler }) { fail() }; fail() } catch (_: java.io.IOException) { }
    }
}
