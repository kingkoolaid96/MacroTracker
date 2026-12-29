package dev.koolaid.macrotracker.rewrite

// Main-thread state retained with the Add food draft. Detach the page callback when leaving or rotating.
class SearchUi {
    var onReady: (() -> Unit)? = null
    var filter = 0
        private set
    var groups: List<FoodGroup>? = null
        private set
    var warnings = emptyList<String>()
        private set
    private var pending: Any? = null
    val loading get() = pending != null

    private val expanded = mutableSetOf<FoodGroup>()
    fun toggle(group: FoodGroup) {
        if (!expanded.add(group)) expanded.remove(group)
    }
    fun visible(group: FoodGroup) = if (group in expanded) listOf(group.primary) + group.alternatives
        else listOf(group.primary)

    fun changed(source: Int) {
        expanded.clear()
        filter = source
        pending = null
        groups = null
        warnings = emptyList()
    }

    fun start(): Any {
        changed(filter)
        return Any().also { pending = it }
    }

    var lastUsda: UsdaStatus? = null
        private set

    fun finish(request: Any, results: List<FoodGroup>, notices: List<String>, status: UsdaStatus? = null): Boolean {
        if (pending !== request) return false
        pending = null
        // One heading per plain variety. Different nutrition profiles remain separately
        // selectable labels; do not transfer values or confirmed units between listings.
        val headings = mutableMapOf<String, Int>()
        val rows = mutableListOf<FoodGroup>()
        for (group in results) {
            val name = group.produceTitle
            val index = name?.let { headings.putIfAbsent(it, rows.size) }
            if (index == null) rows.add(group) else {
                val first = rows[index]
                rows[index] = first.copy(title = name, alternatives =
                    first.alternatives + group.primary + group.alternatives)
            }
        }
        groups = rows
        warnings = notices
        if (status != null) lastUsda = status
        onReady?.invoke()
        return true
    }
}

// A zero base opens a blank, required weight field; the diary cannot store volume.
fun Candidate.forDiary(meal: String, confirmed: String = basis): Food? {
    if (basis != "?" && basis != confirmed) return null
    val draft = food.copy(meal = meal, id = 0)
    return when (confirmed) {
        "g" -> draft
        "mL" -> draft.copy(title = "${food.title} · 100 mL serving", base = 0.0, amount = 1.0, unit = 2)
        else -> null
    }
}

fun Candidate.resultLabel(title: String = food.title): String {
    fun value(index: Int, unit: String): String {
        val n = food.values[index] ?: return "—"
        val text = if (n > 0 && n < 0.01) "<0.01" else
            String.format(java.util.Locale.US, "%.2f", n).trimEnd('0').trimEnd('.')
        return "$text $unit"
    }
    val basisText = if (basis == "?") "Check basis" else "per 100 $basis"
    val supplier = if (brand.isBlank() || title.contains(brand, true)) "" else " · $brand"
    val macros = (1..4).joinToString(" · ") { "${names[it]} ${value(it, "g")}" }
    return "$title$supplier\n${value(0, "kcal")} · $basisText · $source\n$macros"
}
