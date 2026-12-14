package org.macrotracker.macro_tracker

import java.io.File
import java.io.FileOutputStream
import java.io.OutputStream
import java.io.IOException
import java.util.Locale

/**
 * Worker-thread-only cache. Unresolved reservations pin distinct APKs; after an
 * installer result they are cleaned on a later attempt, or Android may evict
 * them sooner. Disk use can grow while reservations remain unresolved.
 * Legacy URI-backed callers require atomic publication. The isolated session
 * cache may use exclusive creation because its files are never shared.
 */
internal class UpdateCache(directory: File, reservationDirectory: File, private val isSymlink: (File) -> Boolean,
                           private val cleanupPublishedOnFailure: Boolean = true,
                           private val publish: (File, File) -> Unit) {
    data class Prepared(val file: File, val installerPending: Boolean)
    class InstallerBusy : Exception()
    private data class Reservations(val files: Set<String>, val unknown: Boolean)

    companion object {
        const val LEGACY_FIRST_REQUEST = 0x7000
        const val LEGACY_LAST_REQUEST = 0x70ff
        const val FIRST_REQUEST = 0x7100
        const val LAST_REQUEST = 0x71ff
        fun isInstallerRequest(code: Int) = code in LEGACY_FIRST_REQUEST..LEGACY_LAST_REQUEST || code in FIRST_REQUEST..LAST_REQUEST
        private val APK_NAME = Regex("update-([1-9][0-9]*)-([0-9a-f]{64})\\.apk")
        private val SHA = Regex("[0-9a-fA-F]{64}")

        data class SessionOutput(val stream: OutputStream, val sync: () -> Unit)

        /** Only for the unshared, worker-owned session cache, never legacy URIs. */
        fun publishSession(source: File, target: File, openExclusive: (File) -> SessionOutput) {
            if (source.parentFile != target.parentFile) throw IOException("Invalid publication directory")
            // Open once: all bytes and fsync use the exclusive descriptor, never
            // reopen a pathname that could have been replaced in the meantime.
            source.inputStream().use { input ->
                val opened = openExclusive(target)
                opened.stream.use { output ->
                    val buffer = ByteArray(64 * 1024)
                    var count = 0L
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        count += read
                        if (count > UpdateSecurity.MAX_SIZE) throw IOException("Session cache too large")
                        output.write(buffer, 0, read)
                    }
                    opened.sync()
                }
            }
            // Do not unlink on failure: the name may now refer to another file.
            // Cache eviction or a later guarded cleanup can reclaim an orphan.
        }
    }

    private fun normalized(directory: File) = File(directory.absoluteFile.parentFile.canonicalFile, directory.name).absoluteFile
    private val dir = normalized(directory)
    private val markerDir = normalized(reservationDirectory)
    private val part get() = child(dir, "update.part")
    private fun marker(code: Int, legacy: Boolean) = child(if (legacy) dir else markerDir, "installer-$code.${if (legacy) "pending" else "reservation"}")

    // Never follow a symlink, including a dangling one, out of either private directory.
    private fun child(base: File, name: String): File {
        if (name != File(name).name || name == "." || name == "..") throw SecurityException("Invalid cache path")
        if (base.canonicalFile != base || isSymlink(base)) throw SecurityException("Invalid cache directory")
        val file = File(base, name).absoluteFile
        if (file.canonicalFile != file || isSymlink(file)) throw SecurityException("Invalid cache path")
        return file
    }

    private fun ensureDirectory() {
        for (base in listOf(dir, markerDir)) {
            if (base.canonicalFile != base || isSymlink(base)) throw SecurityException("Invalid cache directory")
            if (!base.isDirectory && !base.mkdirs()) throw IllegalStateException("Cache unavailable")
            if (base.canonicalFile != base || isSymlink(base)) throw SecurityException("Invalid cache directory")
        }
    }

    private fun delete(file: File) {
        val base = file.absoluteFile.parentFile
        if (base != dir && base != markerDir) throw SecurityException("Invalid cache path")
        val safe = child(base, file.name)
        if (safe.exists() && !safe.delete()) throw IllegalStateException("Cache cleanup failed")
    }

    private fun validName(name: String): Boolean {
        val match = APK_NAME.matchEntire(name) ?: return false
        return match.groupValues[1].toIntOrNull()?.let { it > 0 } == true
    }

    private fun reservations(): Reservations {
        val reserved = mutableSetOf<String>()
        var unknown = false
        val entries = (dir.listFiles() ?: throw IllegalStateException("Cache unavailable")) +
            (markerDir.listFiles() ?: throw IllegalStateException("Reservation store unavailable"))
        for (entry in entries) {
            val name = entry.name
            if (entry.parentFile == dir && name.startsWith("installer-") && name.endsWith(".pending")) {
                // The old implementation used empty markers exclusively for update.apk.
                child(dir, name)
                reserved.add("update.apk")
            } else if (entry.parentFile == markerDir && name.startsWith("installer-") && name.endsWith(".reservation")) {
                try {
                    val safe = child(markerDir, name)
                    if (!safe.isFile || safe.length() !in 1..100) { unknown = true; continue }
                    val target = safe.readText(Charsets.US_ASCII)
                    if (!validName(target)) unknown = true else reserved.add(target)
                } catch (_: Exception) { unknown = true }
            }
        }
        return Reservations(reserved, unknown)
    }

    private fun matches(file: File, request: UpdateRequest): Boolean {
        val safe = child(dir, file.name)
        if (!safe.isFile || safe.length() != request.sizeBytes) return false
        return try {
            safe.inputStream().use { input ->
                val sink = object : OutputStream() {
                    override fun write(b: Int) = Unit
                    override fun write(b: ByteArray, off: Int, len: Int) = Unit
                }
                UpdateSecurity.copyVerified(input, sink, request.sizeBytes, request.sha256)
            }
            true
        } catch (_: SecurityException) { false }
    }

    fun prepare(request: UpdateRequest, download: (UpdateRequest, File) -> Unit,
                verifyArchive: (File, Int) -> Unit): Prepared {
        if (request.versionCode <= 0 || !SHA.matches(request.sha256) ||
            request.sizeBytes !in 1..UpdateSecurity.MAX_SIZE ||
            !UpdateSecurity.validReleaseUrl(request.url, request.versionCode)) throw SecurityException("Invalid update")
        ensureDirectory()
        delete(part)
        val file = child(dir, "update-${request.versionCode}-${request.sha256.lowercase(Locale.ROOT)}.apk")
        val reservations = reservations()
        val pinned = reservations.unknown || file.name in reservations.files
        if (!reservations.unknown) {
            for (entry in dir.listFiles() ?: throw IllegalStateException("Cache unavailable")) {
                // Legacy marker files were cache-evictable; absence cannot prove the URI is unused.
                if (entry.name.startsWith("update-") && entry.name.endsWith(".apk") &&
                    entry.name != file.name && entry.name !in reservations.files) delete(entry)
            }
        }
        if (matches(file, request)) {
            try {
                verifyArchive(file, request.versionCode)
                return Prepared(file, pinned)
            } catch (e: Exception) {
                if (!pinned) delete(file)
                throw e
            }
        }
        // Do not replace even an evicted or corrupt path while a URI may be in use.
        if (pinned) throw InstallerBusy()
        delete(file)
        var published = false
        try {
            download(request, part)
            if (!matches(part, request)) throw SecurityException("Cached download mismatch")
            // Session publication is exclusive; these files are never shared with an installer.
            publish(part, file)
            published = true
            delete(part)
            if (!matches(file, request)) throw SecurityException("Published download mismatch")
            verifyArchive(file, request.versionCode)
            return Prepared(file, false)
        } catch (e: Exception) {
            try { delete(part) } catch (_: Exception) { }
            if (published && cleanupPublishedOnFailure) try { delete(file) } catch (_: Exception) { }
            throw e
        }
    }

    /** Remove a safely copied APK only when no legacy installer may still use its URI. */
    fun releaseStaged(file: File) {
        ensureDirectory()
        val safe = child(dir, file.name)
        if (file.absoluteFile != safe || !validName(safe.name)) throw SecurityException("Invalid staged file")
        val held = reservations()
        if (held.unknown || safe.name in held.files) throw InstallerBusy()
        delete(safe)
    }

    fun reserveInstaller(file: File): Int {
        ensureDirectory()
        val safe = child(dir, file.name)
        if (file.absoluteFile != safe || !validName(safe.name) || !safe.isFile) throw SecurityException("Invalid installer file")
        val temporary = child(markerDir, "reservation.part")
        delete(temporary)
        try {
            FileOutputStream(temporary).use {
                it.write(safe.name.toByteArray(Charsets.US_ASCII))
                it.fd.sync()
            }
            for (code in FIRST_REQUEST..LAST_REQUEST) {
                if (marker(code, true).exists()) continue
                val reservation = marker(code, false)
                if (reservation.exists()) continue
                // Publish a complete record atomically before passing the URI out.
                publish(temporary, reservation)
                delete(temporary)
                return code
            }
            throw InstallerBusy()
        } catch (e: Exception) {
            try { delete(temporary) } catch (_: Exception) { }
            throw e
        }
    }

    fun releaseInstaller(code: Int) {
        if (!isInstallerRequest(code)) return
        val legacy = marker(code, true)
        val current = marker(code, false)
        // Ambiguous reused request codes must fail closed.
        if (legacy.exists() && current.exists()) throw IllegalStateException("Ambiguous reservation")
        delete(if (legacy.exists()) legacy else current)
    }
}
