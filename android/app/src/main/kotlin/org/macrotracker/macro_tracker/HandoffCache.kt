package org.macrotracker.macro_tracker

import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.io.OutputStream
import java.util.Locale
import java.util.UUID

/** Worker-only. Published names are immutable forever, including failed/uncertain handoffs. */
internal class HandoffCache(
    directory: File,
    partialDirectory: File,
    private val isSymlink: (File) -> Boolean,
    private val openExclusive: (File) -> Opened,
    private val uuid: () -> UUID = UUID::randomUUID,
    private val fingerprint: (File) -> Any = { listOf(it.length(), it.lastModified()) },
    private val stageIdentity: (File) -> String? = { null }
) {
    data class Opened(val stream: OutputStream, val discardFailedBytes: () -> Unit = {},
                      val cleanupFailedCopy: () -> Unit = {}, val sync: () -> Unit)
    private val dir = File(requireNotNull(directory.absoluteFile.parentFile).canonicalFile, directory.name)
    private val parts = File(requireNotNull(partialDirectory.absoluteFile.parentFile).canonicalFile, partialDirectory.name)
    private val partialName = Regex("part-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\.part\\.apk")
    private val stagedName = Regex("update-([1-9][0-9]*)-[0-9a-f]{64}-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\.apk")
    private val sha = Regex("[0-9a-fA-F]{64}")
    private var verified: Pair<File, Any>? = null

    private fun ensureDir(base: File) {
        if (base.canonicalFile != base || isSymlink(base)) throw SecurityException("Invalid update cache directory")
        if (!base.isDirectory && !base.mkdirs()) throw IOException("Cannot create update cache directory")
        if (base.canonicalFile != base || isSymlink(base)) throw SecurityException("Invalid update cache directory")
    }

    private fun child(base: File, name: String): File {
        if (name != File(name).name || base.canonicalFile != base || isSymlink(base)) throw SecurityException("Invalid update cache path")
        val result = File(base, name)
        if (isSymlink(result) || result.canonicalFile != result.absoluteFile) throw SecurityException("Invalid update cache path")
        return result
    }

    // The app-private staging directory is not a FileProvider root. One updater
    // worker serializes access across operations/process restarts. Other same-UID
    // actors must be trusted: path checks and deletion are not atomic against a
    // hostile actor substituting files concurrently.
    private fun cleanParts() {
        val entries = parts.listFiles() ?: throw IOException("Cannot list partial update cache")
        for (entry in entries) if (partialName.matches(entry.name)) {
            val safe = try { child(parts, entry.name) } catch (_: SecurityException) { continue }
            if (safe.isFile && !safe.delete() && safe.exists()) throw IOException("Cannot clean partial update cache")
        }
        val staging = try { child(parts, "updates-handoff") } catch (_: SecurityException) { return }
        if (!staging.isDirectory) return
        for (entry in staging.listFiles() ?: throw IOException("Cannot list staging cache")) {
            val name = stagedName.matchEntire(entry.name) ?: continue
            if (name.groupValues[1].toIntOrNull() == null) continue
            val safe = try { child(staging, entry.name) } catch (_: SecurityException) { continue }
            if (!safe.isFile) continue
            // Older private copies have no record. New copies record their inode
            // before writing; a different inode means the path was substituted.
            val owner = try { child(parts, "owner-${entry.name}.id") } catch (_: SecurityException) { continue }
            if (owner.exists()) {
                if (!owner.isFile || owner.length() !in 1..256) continue
                val recorded = try { owner.readText(Charsets.UTF_8) } catch (_: IOException) { continue }
                val current = try { stageIdentity(safe) } catch (_: Exception) { null }
                if (current == null || current != recorded) continue
            }
            if (!safe.delete() && safe.exists()) throw IOException("Cannot clean staging cache")
            if (owner.exists() && !owner.delete() && owner.exists()) throw IOException("Cannot clean stage ownership record")
        }
    }

    private fun removeOwnedRecord(record: File?) {
        if (record == null) return
        try {
            val safe = child(parts, record.name)
            if (safe.isFile) safe.delete()
        } catch (_: Exception) { }
    }

    private fun matches(file: File, request: UpdateRequest): Boolean {
        if (!file.isFile || isSymlink(file) || file.length() != request.sizeBytes) return false
        return try {
            file.inputStream().use { UpdateSecurity.copyVerified(it, object : OutputStream() {
                override fun write(b: Int) = Unit
                override fun write(b: ByteArray, off: Int, len: Int) = Unit
            }, request.sizeBytes, request.sha256) }
            true
        } catch (_: FileNotFoundException) { false }
          catch (_: SecurityException) { false }
    }

    // Called on the worker immediately before dispatching to main. Metadata
    // alone is not sufficient on API 24-26 (ctime has one-second resolution).
    fun recheckForHandoff(file: File, request: UpdateRequest): Boolean = try {
        if (verified?.first != file || file.parentFile != dir || isSymlink(file)) false
        else {
            val before = fingerprint(file)
            if (!matches(file, request)) false
            else {
                val after = fingerprint(file)
                if (before != after) false else { verified = file to after; true }
            }
        }
    } catch (_: Exception) { false }

    // The main-thread check is deliberately metadata-only; the worker just
    // rehashed the sealed file. Same-UID hostile code is outside this boundary.
    fun available(file: File, request: UpdateRequest): Boolean = try {
        val snapshot = verified
        snapshot != null && snapshot.first == file && file.parentFile == dir && !isSymlink(file) &&
            file.isFile && file.length() == request.sizeBytes && fingerprint(file) == snapshot.second
    } catch (_: Exception) { false }

    private fun verifiedCandidate(file: File, request: UpdateRequest, verifyArchive: (File, Int) -> Unit): Boolean {
        if (!file.isFile || isSymlink(file)) return false
        val before = try { fingerprint(file) } catch (_: FileNotFoundException) { return false }
        if (!matches(file, request)) return false
        try { verifyArchive(file, request.versionCode) } catch (e: Exception) {
            if (!file.isFile) throw IOException("Update APK disappeared during verification", e)
            throw e
        }
        if (!matches(file, request)) return false
        val after = try { fingerprint(file) } catch (_: FileNotFoundException) { return false }
        if (before != after) return false
        verified = file to after
        return true
    }

    fun prepare(request: UpdateRequest, download: (UpdateRequest, OutputStream) -> Unit,
                verifyArchive: (File, Int) -> Unit): File {
        verified = null
        if (request.versionCode <= 0 || !sha.matches(request.sha256) || request.sizeBytes !in 1..UpdateSecurity.MAX_SIZE ||
            !UpdateSecurity.validReleaseUrl(request.url, request.versionCode)) throw SecurityException("Invalid update request")
        ensureDir(dir)
        ensureDir(parts)
        cleanParts()
        val prefix = "update-${request.versionCode}-${request.sha256.lowercase(Locale.ROOT)}-"
        val namePattern = Regex(Regex.escape(prefix) + "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\.apk")
        for (entry in dir.listFiles() ?: throw IOException("Cannot list update cache")) {
            if (!namePattern.matches(entry.name)) continue
            val candidate = try { child(dir, entry.name) } catch (_: SecurityException) { continue }
            if (verifiedCandidate(candidate, request, verifyArchive)) return candidate
        }
        val partial = child(parts, "part-${uuid()}.part.apk")
        // Do not clean a path that O_EXCL failed to create.
        val opened = openExclusive(partial)
        try {
            opened.stream.use { output -> download(request, output); opened.sync() }
            if (!matches(partial, request)) throw SecurityException("Downloaded APK mismatch")
            verifyArchive(partial, request.versionCode)
            val name = "$prefix${uuid()}.apk"
            val staging = child(parts, "updates-handoff")
            ensureDir(staging)
            val target = child(dir, name)
            if (target.exists()) throw IOException("Update publication collision")
            val staged = child(staging, name)
            // This directory is not a FileProvider root. A failed or interrupted
            // copy therefore cannot produce an incomplete grantable APK.
            val dest = openExclusive(staged)
            var owner: File? = null
            dest.stream.use { output ->
                try {
                    val identity = stageIdentity(staged)
                    if (identity != null) {
                        val encoded = identity.toByteArray(Charsets.UTF_8)
                        if (encoded.size !in 1..256) throw IOException("Invalid stage identity")
                        val record = child(parts, "owner-$name.id")
                        val openedRecord = openExclusive(record)
                        owner = record // only after successful exclusive creation
                        openedRecord.stream.use { out -> out.write(encoded); openedRecord.sync() }
                    }
                    partial.inputStream().use { input -> UpdateSecurity.copyVerified(input, output, request.sizeBytes, request.sha256) }
                    dest.sync()
                } catch (e: Exception) {
                    try { dest.discardFailedBytes() } catch (_: Exception) { }
                    try { dest.cleanupFailedCopy() } catch (_: Exception) { }
                    try { if (!staged.exists() && !isSymlink(staged)) removeOwnedRecord(owner) } catch (_: Exception) { }
                    throw e
                }
            }
            // The app's private cache and one updater worker are the trust
            // boundary. No other same-UID actor may mutate these directories;
            // renameTo is not an atomic no-replace operation on Android 24.
            if (child(dir, name).exists()) throw IOException("Update publication collision")
            if (!staged.renameTo(target)) throw IOException("Cannot publish update APK")
            removeOwnedRecord(owner)
            if (!verifiedCandidate(target, request, verifyArchive)) throw IOException("Update APK disappeared or changed")
            return target
        } finally {
            // This separate directory is never exposed through FileProvider.
            try { if (!isSymlink(partial) && partial.isFile) partial.delete() } catch (_: Exception) { }
        }
    }
}
