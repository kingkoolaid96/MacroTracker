package dev.koolaid.macrotracker.rewrite

// Older installs may still have a local checkpoint available for export.
internal fun Main.checkpoint() =
    android.util.AtomicFile(java.io.File(noBackupFilesDir, "before-update.json"))
