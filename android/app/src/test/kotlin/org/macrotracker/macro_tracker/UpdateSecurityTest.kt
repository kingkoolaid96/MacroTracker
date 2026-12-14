package org.macrotracker.macro_tracker

import org.junit.Assert.*
import org.junit.Test

class UpdateSecurityTest {
    @Test fun `only exact versioned release URL is accepted`() {
        val valid = "https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-42/MacroTracker-update-arm64.apk"
        assertTrue(UpdateSecurity.validReleaseUrl(valid, 42))
        assertFalse(UpdateSecurity.validReleaseUrl("$valid?token=1", 42))
        assertFalse(UpdateSecurity.validReleaseUrl(valid, 43))
        assertFalse(UpdateSecurity.validReleaseUrl(valid.replace("github.com/", "attacker@github.com/"), 42))
    }

    @Test fun `request validation enforces version, digest and size boundaries`() {
        val url = "https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-42/MacroTracker-update-arm64.apk"
        val hash = "a".repeat(64)
        val good = mapOf("url" to url, "sha256" to hash, "sizeBytes" to 100L, "versionCode" to 42)
        assertNotNull(UpdateSecurity.parseRequest(good, 41))
        for (bad in listOf(
            good + ("versionCode" to 41), good + ("sizeBytes" to 0),
            good + ("sizeBytes" to 524288001L), good + ("sizeBytes" to 1.5),
            good + ("sha256" to "g".repeat(64)), good + ("sha256" to "a".repeat(63)),
            good + ("url" to "$url#fragment")
        )) assertNull(UpdateSecurity.parseRequest(bad, 41))
        assertNotNull(UpdateSecurity.parseRequest(good + ("sizeBytes" to 524288000L), 41))
    }

    @Test fun `redirect targets cannot escape trusted HTTPS authorities`() {
        assertTrue(UpdateSecurity.validRedirect("https://release-assets.githubusercontent.com/file?signature=abc"))
        assertTrue(UpdateSecurity.validRedirect("https://github.com/path"))
        for (url in listOf("http://github.com/file", "https://github.com.evil.test/file", "https://github.com@evil.test/file", "https://user@github.com/file", "https://github.com:444/file", "https://github.com/file#fragment", "file:///tmp/file")) {
            assertFalse(url, UpdateSecurity.validRedirect(url))
        }
    }

    @Test fun `stream validates byte count and digest before success`() {
        val bytes = "hello".toByteArray()
        val hash = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
        val output = java.io.ByteArrayOutputStream()
        UpdateSecurity.copyVerified(bytes.inputStream(), output, 5, hash.uppercase())
        assertArrayEquals(bytes, output.toByteArray())
        for ((size, digest) in listOf(4L to hash, 6L to hash, 5L to "0".repeat(64))) {
            try {
                UpdateSecurity.copyVerified(bytes.inputStream(), java.io.ByteArrayOutputStream(), size, digest)
                fail("Expected rejection")
            } catch (_: SecurityException) { }
        }
    }

    @Test fun `archive may use legacy signers only when modern data is unavailable`() {
        assertEquals(setOf("old"), UpdateSecurity.selectSigners(null, setOf("old"), true))
        assertEquals(emptySet<String>(), UpdateSecurity.selectSigners(null, setOf("old"), false))
        assertEquals(emptySet<String>(), UpdateSecurity.selectSigners(emptySet(), setOf("old"), true))
        assertEquals(setOf("current"), UpdateSecurity.selectSigners(setOf("current"), setOf("old"), true))
        assertFalse(UpdateSecurity.matchSigners(setOf("installed"), UpdateSecurity.selectSigners(null, null, true)))
        assertFalse(UpdateSecurity.matchSigners(setOf("installed"), UpdateSecurity.selectSigners(null, setOf("other"), true)))
    }

    @Test fun `archive identity requires matching package exact newer version and matching signers`() {
        assertTrue(UpdateSecurity.validArchive("org.example", "org.example", 41, 42, 42, setOf("a"), setOf("a")))
        assertFalse(UpdateSecurity.validArchive("org.example", "org.evil", 41, 42, 42, setOf("a"), setOf("a")))
        assertFalse(UpdateSecurity.validArchive("org.example", "org.example", 42, 42, 42, setOf("a"), setOf("a")))
        assertFalse(UpdateSecurity.validArchive("org.example", "org.example", 41, 43, 42, setOf("a"), setOf("a")))
        assertFalse(UpdateSecurity.validArchive("org.example", "org.example", 41, 42, 42, setOf("a"), setOf("b")))
        assertFalse(UpdateSecurity.validArchive("org.example", "org.example", 41, 42, 42, emptySet(), emptySet()))
    }

    @Test fun `signer comparison is exact and never accepts empty signer sets`() {
        assertTrue(UpdateSecurity.matchSigners(setOf("a", "b"), setOf("b", "a")))
        assertFalse(UpdateSecurity.matchSigners(emptySet(), emptySet()))
        assertFalse(UpdateSecurity.matchSigners(setOf("a"), setOf("a", "b")))
        assertFalse(UpdateSecurity.matchSigners(setOf("a"), setOf("b")))
    }
}
