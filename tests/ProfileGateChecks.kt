package dev.koolaid.macrotracker.rewrite

fun main() {
    val gate = ProfileGate()
    val a = gate.select("owner-a-grant")
    check(gate.live(a))
    val delayedWrite = a
    val b = gate.select("owner-b-grant")
    check(!gate.live(a) && gate.live(b))
    check(delayedWrite.id == "owner-a-grant" && !gate.live(delayedWrite))
    val again = gate.select(a.id)
    check(!gate.live(a) && !gate.live(b) && gate.live(again))
    gate.clear()
    check(!gate.live(again))
    check(gate.destination("old-link", setOf("new-link")) == null)
    check(gate.destination("new-link", setOf("new-link"))?.id == "new-link")
    check(gate.destination("stale", emptySet()) == null)
    check(!gate.live(again))
    println("Profile switch, delayed write, home and stale destination guards passed")
}
