package org.macrotracker.macro_tracker

import java.io.InputStream
import java.io.OutputStream

/** Staging must finish durably before deleting the private cache or committing. */
internal object SessionStager {
    fun stage(input: InputStream, output: OutputStream, size: Long, sha256: String,
              sync: (OutputStream) -> Unit, release: () -> Unit,
              commit: () -> Unit, abandon: () -> Unit) =
        stageOpened({ input }, { output }, size, sha256, sync, release, commit, abandon)

    fun stageOpened(input: () -> InputStream, output: () -> OutputStream, size: Long, sha256: String,
                    sync: (OutputStream) -> Unit, release: () -> Unit,
                    commit: () -> Unit, abandon: () -> Unit) {
        try {
            input().use { source ->
                output().use { sink ->
                    UpdateSecurity.copyVerified(source, sink, size, sha256)
                    sync(sink)
                }
            }
            release()
        } catch (e: Exception) {
            try { abandon() } catch (_: Exception) { }
            throw e
        }
        // A thrown commit can have an uncertain outcome; never abandon here.
        commit()
    }
}
