package dev.koolaid.macrotracker.rewrite

/** A new object even for A → B → A. A queued operation never adopts the current ID. */
internal class ProfileGate {
    class Ticket(val id: String)
    @Volatile private var selected: Ticket? = null
    fun live(ticket: Ticket) = selected === ticket
    fun clear() { selected = null }
    fun select(id: String) = Ticket(id).also { selected = it }
    fun destination(id: String, active: Set<String>): Ticket? {
        clear()
        return if (id in active) select(id) else null
    }
}
