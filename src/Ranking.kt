package dev.koolaid.macrotracker.rewrite

private val token = Regex("""[\p{L}\p{N}]+""")
private fun words(text: String) = token.findAll(text.lowercase().replace("'", "").replace("’", ""))
    .map { it.value }.toList()

// Infer inflections from this result page, not a list of supported foods.
private fun identity(item: Candidate, wanted: Set<String>, vocabulary: Set<String>, sharedNames: Set<List<String>>): List<String> {
    val brand = words(item.brand)
    val all = words(item.name)
    val suffix = words(item.name.substringAfterLast(',', ""))
    val repeated = suffix.isNotEmpty() && all.take(suffix.size) == suffix && all.size > suffix.size * 2
    val parts = when {
        repeated -> all.dropLast(suffix.size)
        all !in sharedNames && brand.isNotEmpty() && all.size > brand.size && all.take(brand.size) == brand -> all.drop(brand.size)
        else -> all
    }
    val plain = parts.none { isProduct(it) || it in cooked }
    val core = if (plain) parts - (setOf("organic", "michigan", "fresh", "raw") - wanted) else parts
    // USDA commonly inverts the noun and variety: "Carrots, yellow, raw".
    val head = words(item.name.substringBefore(','))
    val ordered = if (plain && !repeated && ',' in item.name && head.size == 1 && core.size > 1 &&
        core.first() == head.first() && core.drop(1).none { it in descriptors || it in preparations })
        core.drop(1) + core.first() else core
    val normalized = if (plain) ordered.filter { it in preparations } + ordered.filterNot { it in preparations } else ordered
    // For a two-word plain food only, the query provides a natural order for
    // inverted labels. Do not reorder ingredients or discard extra qualifiers.
    val aligned = if (plain && normalized.size == 2 && wanted.size == 2 &&
        normalized.reversed().zip(wanted).all { (word, term) -> forms(word, term) })
        normalized.reversed() else normalized
    return aligned.map { word -> vocabulary.filter { forms(it, word) }.maxByOrNull { it.length } ?: word }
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

// Match common English singular/plural forms. Do not rewrite supplier names, IDs or labels.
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
    if (short.endsWith("os") && long == short.dropLast(1) + "es") return true
    if (long == short + "s" && !short.endsWith("s")) return true
    return (short.last() in "yosxzf" || short.endsWith("ch") || short.endsWith("sh") ||
        short.endsWith("fe")) && long == plural(short)
}
private val preparations = setOf("raw", "fresh", "cooked", "uncooked", "boiled", "grilled", "roasted", "baked", "fried", "steamed", "dried", "frozen")

private val products = setOf("chips", "crisps", "fries", "soup", "juice", "powder", "mix", "breaded",
    "nuggets", "sauce", "salad", "sandwich", "candy", "pudding", "snack", "crackers", "flour", "bar", "bars", "pizza", "burger", "cheeseburger",
    "caramel", "candied", "syrup", "yogurt", "drink", "soda", "kombucha", "smoothie", "shake", "cookies",
    "cake", "bread", "cereal", "spread", "butter", "dressing", "seasoned", "flavored", "coated", "stuffed",
    "puree", "mashed", "with", "in", "plus", "added", "and")
private fun isProduct(word: String) = products.any { forms(it, word) }
private val cooked = preparations - setOf("raw", "fresh", "uncooked")

private class Match(val item: Candidate, wanted: Set<String>, vocabulary: Set<String>, sharedNames: Set<List<String>>) {
    val brand = words(item.brand)
    val key = identity(item, wanted, vocabulary, sharedNames)
    private val missing = wanted.filterNot { word -> key.any { forms(word, it) } }
    private val brandHits = missing.count { it !in preparations && it in brand }
    val hits = wanted.size - missing.size + brandHits
    val explicitBrand = brandHits > 0
    val incidentalBrand = explicitBrand && brandHits < brand.size && missing.size > 1
    // Sharing a browse heading does not assert nutritional equivalence.
    val plain = !explicitBrand && key.isNotEmpty() && item.basis in setOf("g", "?") &&
        item.food.base == 100.0 && key.none { it in cooked || isProduct(it) || it.any(Char::isDigit) }
    val supplier = if (plain) emptyList() else brand
    val extra = key.filterNot { word -> wanted.any { forms(word, it) } }
    // FNDDS survey foods may be unbranded without being Foundation or SR Legacy.
    val exactGeneric = (item.generic || (item.source == "USDA" && item.brand.isBlank())) &&
        missing.isEmpty() && extra.isEmpty() && item.food.values.first() != null
    val processed = extra.any(::isProduct)
    val simple = extra.all { it in descriptors || it.toIntOrNull() != null }
    val nutrients = item.food.values.take(4).count { it != null }
    val complete = item.food.values.count { it != null }
    val prepared = extra.any { it in setOf("grilled", "roasted", "fried") }
}

fun rankFoods(query: String, items: List<Candidate>, history: List<Food>): List<FoodGroup> {
    val wanted = words(query).toSet()
    val recency = mutableMapOf<String, Int>()
    history.forEachIndexed { index, food -> recency.putIfAbsent(food.title.trim().lowercase(), index) }
    val vocabulary = items.flatMap { words(it.name) }.toSortedSet()
    // A variety can double as a trademark. Keep the prefix when independent
    // suppliers use it as part of the food name.
    val sharedNames = items.groupBy { words(it.name) }.filterValues { rows ->
        rows.map { words(it.brand) }.distinct().size > 1
    }.keys
    val ranked = items.distinct().map { Match(it, wanted, vocabulary, sharedNames) }.sortedWith(compareByDescending<Match> { it.hits }
        .thenByDescending { it.simple }
        .thenByDescending { it.exactGeneric && it.nutrients >= 3 }
        .thenBy { it.processed }
        .thenBy { it.incidentalBrand }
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
            group.first().plain == match.plain && group.first().key == match.key && group.first().supplier == match.supplier &&
                // Unconfirmed food labels may be browsed together, but each still
                // requires its own unit confirmation and cannot join a known mass group.
                (match.item.basis != "?" || match.plain) && group.all { compatible(it.item, match.item) }
        }
        if (existing == null) groups.add(mutableListOf(match)) else existing.add(match)
    }
    // Within one unconfirmed food prefer the best-supported label over isolated
    // outliers, without changing which food or explicit brand won the query.
    val top = groups.firstOrNull()?.first()
    if (top != null && top.plain && top.item.basis == "?" &&
        top.item.food.title.trim().lowercase() !in recency) {
        val best = groups.filter { it.first().plain && it.first().key == top.key && it.first().item.basis == "?" &&
            it.first().nutrients >= top.nutrients }.maxByOrNull { it.size }
        if (best != null && best.size > groups.first().size) {
            groups.remove(best)
            groups.add(0, best)
        }
    }
    return groups.map { group ->
        val primary = group.first().item
        val produceTitle = if (group.first().plain)
            group.first().key.joinToString(" ") { it.replaceFirstChar(Char::uppercase) } else null
        val title = produceTitle?.takeIf { group.size > 1 } ?: primary.food.title
        FoodGroup(title, primary, group.drop(1).map { it.item }, produceTitle)
    }
}
