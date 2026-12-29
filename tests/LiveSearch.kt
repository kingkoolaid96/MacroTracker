import dev.koolaid.macrotracker.rewrite.searchFoods

// Opt-in public probes only. --demo explicitly requests USDA's public test quota.
fun main(args: Array<String>) {
    val demo = "--demo" in args
    val queries = args.filterNot { it == "--demo" }.ifEmpty { listOf("Pink Lady apples", "banana") }
    val seen = mutableSetOf<String>()
    for ((index, query) in queries.withIndex()) {
        if (index > 0) Thread.sleep(6100) // Respect OFF's search rate limit.
        val batch = if (demo) searchFoods(query, 0, "DEMO_KEY") else searchFoods(query, 2, "")
        println("$query: ${batch.items.size} candidates; warnings=${batch.warnings}")
        check(batch.items.all { c -> c.name.isNotBlank() && !c.brand.contains("xx:") &&
            c.food.values.any { it != null } && c.basis in listOf("g", "mL", "?") })
        for ((type, rows) in batch.items.groupBy { if (it.generic) "generic" else it.source }) {
            seen.add(type)
            val row = rows.first()
            println("  $type ${rows.size}: ${row.sourceId} ${row.food.title} ${row.food.values} / 100 ${row.basis}")
        }
    }
    check("OFF" in seen) { "No usable live OFF results" }
    if (demo) check("USDA" in seen || "generic" in seen) { "No usable live USDA results" }
}
