package org.macrotracker.macro_tracker

import java.io.InputStream
import java.io.OutputStream
import java.net.URI
import java.security.MessageDigest

internal data class UpdateRequest(val url: String, val sha256: String, val sizeBytes: Long, val versionCode: Int)

internal object UpdateSecurity {
    const val MAX_SIZE = 500L * 1024 * 1024
    private val sha256Pattern = Regex("[0-9a-fA-F]{64}")

    fun validReleaseUrl(url: String, versionCode: Int): Boolean =
        url == "https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-$versionCode/MacroTracker-update-arm64.apk"

    private fun integer(value: Any?): Long? = when (value) {
        is Int -> value.toLong()
        is Long -> value
        else -> null
    }

    fun parseRequest(args: Any?, installed: Long): UpdateRequest? {
        val map = args as? Map<*, *> ?: return null
        val url = map["url"] as? String ?: return null
        val hash = map["sha256"] as? String ?: return null
        val size = integer(map["sizeBytes"]) ?: return null
        val version = integer(map["versionCode"]) ?: return null
        if (version <= installed || version !in 1..Int.MAX_VALUE.toLong() ||
            size !in 1..MAX_SIZE || !sha256Pattern.matches(hash) ||
            !validReleaseUrl(url, version.toInt())) return null
        return UpdateRequest(url, hash, size, version.toInt())
    }

    fun validRedirect(url: String): Boolean = try {
        val uri = URI(url)
        uri.scheme.equals("https", ignoreCase = true) &&
            (uri.host.equals("github.com", ignoreCase = true) ||
                uri.host.equals("release-assets.githubusercontent.com", ignoreCase = true)) &&
            uri.userInfo == null && uri.fragment == null && (uri.port == -1 || uri.port == 443)
    } catch (_: Exception) { false }

    fun copyVerified(input: InputStream, output: OutputStream, expectedSize: Long, expectedHash: String) {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        var count = 0L
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            if (n == 0) continue
            count += n
            if (count > expectedSize) throw SecurityException("Size mismatch")
            digest.update(buffer, 0, n)
            output.write(buffer, 0, n)
        }
        if (count != expectedSize || !hex(digest.digest()).equals(expectedHash, ignoreCase = true)) {
            throw SecurityException("Size or hash mismatch")
        }
    }

    fun hex(bytes: ByteArray): String = bytes.joinToString("") { "%02x".format(it.toInt() and 0xff) }
    fun selectSigners(modern: Set<String>?, legacy: Set<String>?, allowLegacy: Boolean): Set<String> =
        modern ?: (if (allowLegacy) legacy else null) ?: emptySet()

    fun matchSigners(installed: Set<String>, archive: Set<String>): Boolean = installed.isNotEmpty() && installed == archive

    fun validArchive(installedPackage: String, archivePackage: String, installedVersion: Long,
                     archiveVersion: Long, expectedVersion: Int,
                     installedSigners: Set<String>, archiveSigners: Set<String>): Boolean =
        installedPackage == archivePackage && archiveVersion == expectedVersion.toLong() &&
            archiveVersion > installedVersion && matchSigners(installedSigners, archiveSigners)
}
