import dev.koolaid.macrotracker.rewrite.lookup

// Opt-in network smoke test; not part of offline builds.
fun main(){
    val foods=lookup("apple",false,"")
    check(foods.isNotEmpty())
    check(foods.all{it.title.isNotBlank() && it.values[0]!=null && !it.title.contains("xx:")})
    println("OFF: ${foods.size} usable results; ${foods.first().title}")
}
