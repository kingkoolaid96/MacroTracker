package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.view.*
import android.widget.*
import kotlin.concurrent.thread

internal class UpdateState {
    var available: Update? = null
    var checking = false
    var status = "Check for a newer build on GitHub."
    var onChange: (() -> Unit)? = null
}

internal fun Main.checkUpdates(manual: Boolean) {
    if (updates.checking) return
    updates.checking = true
    updates.status = "Checking GitHub…"
    updates.onChange?.invoke()
    thread {
        val answer = runCatching { discover(installed.code().toInt()) }
        runOnUiThread {
            if (isDestroyed || isFinishing) return@runOnUiThread
            updates.checking = false
            updates.available = answer.getOrNull()
            updates.status =
                when {
                    answer.exceptionOrNull() is java.io.FileNotFoundException ->
                        "No Mark II release published yet."
                    answer.isFailure -> "Could not check GitHub. Try again later."
                    updates.available == null -> "No newer build available."
                    else -> "Build ${updates.available!!.code} available."
                }
            updates.onChange?.invoke()
            if (!manual && updates.available != null && tab != 3 && hasWindowFocus())
                toast("Update available in Settings")
        }
    }
}

// AtomicFile does not serialize readers and writers across activity recreation.
private val checkpointLock = Any()

private fun Main.checkpoint() =
    android.util.AtomicFile(java.io.File(noBackupFilesDir, "before-update.json"))

internal fun Main.readCheckpoint() = synchronized(checkpointLock) { checkpoint().readFully() }

internal fun Main.hasCheckpoint() = synchronized(checkpointLock) {
    val base = checkpoint().baseFile
    base.exists() || java.io.File(base.path + ".bak").exists()
}

private fun Main.prepareInstaller(item: Update): Intent {
    val intent = verifiedInstaller(item)
    synchronized(checkpointLock) {
        val data =
            Diary(applicationContext).use { diary ->
                var json = ""
                diary.transaction { json = diary.backup() }
                json.toByteArray()
            }
        val file = checkpoint()
        val output = file.startWrite()
        try {
            output.write(data)
            file.finishWrite(output)
        } catch (e: Exception) {
            file.failWrite(output)
            throw e
        }
        check(file.readFully().contentEquals(data))
    }
    return intent
}

internal fun Main.installUpdate(item: Update) {
    if (!packageManager.canRequestPackageInstalls()) {
        confirm(
            "Allow MacroTracker II to install updates, then return and tap Download again.",
            "Open settings",
        ) {
            runCatching {
                    startActivity(
                        Intent(
                            android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            android.net.Uri.parse("package:$packageName"),
                        )
                    )
                }
                .onFailure {
                    toast("Open Android settings and allow installs from MacroTracker II.")
                }
        }
        return
    }
    task(
        "Preparing update…",
        "Could not prepare the update. Nothing was installed.",
        { prepareInstaller(item) },
    ) { intent ->
        runCatching { startActivity(intent) }
            .onFailure { toast("Could not open the Android installer. Retry from Settings.") }
    }
}
