package org.macrotracker.macro_tracker

import java.io.IOException

/** Pure policy seam for Android's resolver and foreground launcher. */
internal object InstallerHandoff {
    data class Handler(val component: String, val system: Boolean, val exported: Boolean, val enabled: Boolean,
                       val installerAuthority: Boolean = false)
    class NoTrustedInstaller : Exception()

    fun select(handlers: List<Handler>, defaultComponent: String?): Handler? {
        val eligible = handlers.filter { it.system && it.exported && it.enabled && it.installerAuthority }.distinctBy { it.component }
        if (eligible.size == 1) return eligible.single()
        return eligible.singleOrNull { it.component == defaultComponent }
    }

    fun launch(permission: () -> Boolean, foreground: () -> Boolean, available: () -> Boolean,
               resolve: () -> Handler?, start: (Handler) -> Unit): String {
        if (!permission()) return "permission_required"
        if (!foreground()) return "ready_to_install"
        if (!available()) throw IOException("Verified update was removed from cache; retry")
        val handler = resolve() ?: throw NoTrustedInstaller()
        if (!permission()) return "permission_required"
        if (!foreground()) return "ready_to_install"
        if (!available()) throw IOException("Verified update was removed from cache; retry")
        start(handler)
        return "installer_started"
    }
}
