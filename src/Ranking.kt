package dev.koolaid.macrotracker.rewrite

private val token = Regex("""[\p{L}\p{N}]+""")
private fun words(text: String) = token.findAll(text.lowercase().replace("'", "").replace("’", ""))
    .map { when (it.value) {
        "apple", "banana", "egg", "breast" -> it.value + "s"
        else -> it.value
    } }.toList()

private fun identity(name: String, brand: List<String>, wanted: Set<String>): List<String> {
    val all = words(name)
    // A cultivar (e.g. Pink Lady) may itself be the brand. Keep it in the name.
    val fruit = "apples" in all || "bananas" in all
    val parts = if (!fruit && all.size > brand.size && all.take(brand.size) == brand) all.drop(brand.size) else all
    // USDA branded produce can repeat the cultivar after a comma.
    val suffix = words(name.substringAfterLast(',', ""))
    val core = if (suffix.isNotEmpty() && parts.take(suffix.size) == suffix && parts.size > suffix.size * 2)
        parts.dropLast(suffix.size) else parts
    if (!fruit) return core
    return core - (setOf("organic", "michigan", "fresh", "raw") - wanted)
}

// Allow label rounding and minor crop variation, never infer macros from calories alone.
private val tolerance = listOf(5.0, .75, 1.5, .75, 1.5)
private fun compatible(a: Candidate, b: Candidate): Boolean {
    if (a.basis != b.basis || a.food.base != b.food.base) return false
    var compared = 0
    for (i in tolerance.indices) {
        val x = a.food.values.getOrNull(i) ?: continue
        val y = b.food.values.getOrNull(i) ?: continue
        if (kotlin.math.abs(x - y) > tolerance[i]) return false
        if (i in 1..3) compared++
    }
    return compared >= 2
}

private val descriptors = setOf("raw", "fresh", "whole", "with", "skin", "without", "boneless", "skinless",
    "meat", "only", "broilers", "or", "fryers", "lean", "fat", "grass", "fed", "long", "medium", "short",
    "flesh", "and", "grain", "regular", "enriched", "unenriched", "cooked", "uncooked", "grilled", "roasted", "fried")

private val produceTerms = setOf("organic", "fresh", "raw", "whole", "michigan", "pink", "lady", "gala",
    "fuji", "honeycrisp", "granny", "smith", "red", "golden", "delicious", "cavendish")

// Compare inflections only for relevance. Do not rewrite supplier names, IDs or labels.
private fun plural(word: String): String = when {
    word.endsWith("y") && word.length > 1 && word[word.lastIndex - 1] !in "aeiou" -> word.dropLast(1) + "ies"
    word.endsWith("f") -> word.dropLast(1) + "ves"
    word.endsWith("fe") -> word.dropLast(2) + "ves"
    else -> word + "es"
}
private fun forms(a: String, b: String): Boolean {
    if (a == b) return true
    val (short, long) = if (a.length < b.length) a to b else b to a
    if (short.length < 3 || short.first() != long.first()) return false
    if (long == short + "s" && !short.endsWith("s")) return true
    return (short.last() in "yosxzf" || short.endsWith("ch") || short.endsWith("sh") ||
        short.endsWith("fe")) && long == plural(short)
}
private val preparations = setOf("raw", "fresh", "cooked", "uncooked", "boiled", "grilled", "roasted", "baked", "fried", "steamed", "dried", "frozen")

private val products = setOf("chips", "crisps", "fries", "soup", "juice", "powder", "mix", "breaded",
    "nuggets", "sauce", "salad", "sandwich", "candy", "pudding", "snack", "crackers", "flour")

private class Match(val item: Candidate, wanted: Set<String>) {
    val brand = words(item.brand)
    val key = identity(item.name, brand, wanted)
    private val missing = wanted.filterNot { word -> key.any { forms(word, it) } }
    private val brandHits = missing.count { it !in preparations && it in brand }
    val hits = wanted.size - missing.size + brandHits
    val explicitBrand = brandHits > 0
    // Suppliers are interchangeable for plain produce, not prepared products.
    val produce = key.lastOrNull() in setOf("apples", "bananas", "eggs") &&
        key.dropLast(1).all { it in produceTerms }
    val supplier = if (produce) emptyList() else brand
    val extra = key.filterNot { word -> wanted.any { forms(word, it) } }
    // FNDDS survey foods may be unbranded without being Foundation or SR Legacy.
    val exactGeneric = (item.generic || (item.source == "USDA" && item.brand.isBlank())) &&
        missing.isEmpty() && extra.isEmpty() && item.food.values.first() != null
    val processed = extra.any { it in products }
    val simple = extra.all { it in descriptors || it.toIntOrNull() != null }
    val namedProduce = produce && "apples" in wanted && wanted.size > 1 && key.containsAll(wanted)
    val nutrients = item.food.values.take(4).count { it != null }
    val complete = item.food.values.count { it != null }
    val prepared = extra.any { it in setOf("grilled", "roasted", "fried") }
}

fun rankFoods(query: String, items: List<Candidate>, history: List<Food>): List<FoodGroup> {
    val wanted = words(query).toSet()
    val recency = mutableMapOf<String, Int>()
    history.forEachIndexed { index, food -> recency.putIfAbsent(food.title.trim().lowercase(), index) }
    val ranked = items.distinct().map { Match(it, wanted) }.sortedWith(compareByDescending<Match> { it.hits }
        .thenByDescending { it.simple }
        .thenByDescending { it.namedProduce }
        .thenByDescending { it.exactGeneric && it.nutrients >= 3 }
        .thenBy { it.processed }
        .thenByDescending { it.explicitBrand }
        .thenByDescending { it.nutrients }
        .thenBy { it.item.basis == "?" }
        .thenByDescending { it.item.generic }
        .thenByDescending { it.complete }
        .thenBy { match ->
            val recent = recency[match.item.food.title.trim().lowercase()]
            if (match.hits == wanted.size && recent != null) recent else Int.MAX_VALUE
        }
        .thenBy { it.prepared }
        .thenBy { it.extra.size })
    val groups = mutableListOf<MutableList<Match>>()
    for (match in ranked) {
        val existing = groups.firstOrNull { group ->
            group.first().key == match.key && group.first().supplier == match.supplier &&
                // Unconfirmed produce labels may be browsed together, but each still
                // requires its own unit confirmation and cannot join a known mass group.
                (match.item.basis != "?" || match.produce) && group.all { compatible(it.item, match.item) }
        }
        if (existing == null) groups.add(mutableListOf(match)) else existing.add(match)
    }
    // Within one unconfirmed cultivar prefer the best-supported label over isolated
    // outliers, without changing which food or explicit brand won the query.
    val top = groups.firstOrNull()?.first()
    if (top != null && top.produce && top.item.basis == "?" && !top.explicitBrand &&
        top.item.food.title.trim().lowercase() !in recency) {
        val best = groups.filter { it.first().key == top.key && it.first().item.basis == "?" &&
            it.first().nutrients >= top.nutrients }.maxByOrNull { it.size }
        if (best != null && best.size > groups.first().size) {
            groups.remove(best)
            groups.add(0, best)
        }
    }
    return groups.map { group ->
        val primary = group.first().item
        val produceTitle = if (group.first().produce && !group.first().explicitBrand)
            group.first().key.joinToString(" ") { it.replaceFirstChar(Char::uppercase) } else null
        val title = produceTitle?.takeIf { group.size > 1 } ?: primary.food.title
        FoodGroup(title, primary, group.drop(1).map { it.item }, produceTitle)
    }
}
