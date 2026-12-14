package org.macrotracker.macro_tracker

/** Dedicated provider avoids AndroidX FileProvider's platform-specific subclassing issue. */
class UpdateFileProvider : androidx.core.content.FileProvider()
