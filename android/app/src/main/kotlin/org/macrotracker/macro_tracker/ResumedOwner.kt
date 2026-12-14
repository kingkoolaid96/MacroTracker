package org.macrotracker.macro_tracker

import java.lang.ref.WeakReference

/** Access only on the main thread. */
internal class ResumedOwner<T : Any> {
    private var current: WeakReference<T>? = null

    fun resume(owner: T) { current = WeakReference(owner) }
    fun pause(owner: T) { if (current?.get() === owner) current = null }
    fun get(): T? = current?.get()
    fun install(eligible: (T) -> Boolean = { true }, launch: (T) -> Unit): String {
        val owner = get() ?: return "ready_to_install"
        if (!eligible(owner)) return "ready_to_install"
        launch(owner)
        return "installer_started"
    }
}
