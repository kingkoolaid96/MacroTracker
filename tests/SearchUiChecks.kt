import dev.koolaid.macrotracker.rewrite.*

fun main() {
    val state = SearchUi()
    check(state.filter == 0)
    val first = state.start()
    state.changed(0) // Edit, even if the user then restores the same query.
    val retry = state.start()
    check(!state.finish(first, emptyList(), listOf("old error")))
    check(state.loading && state.warnings.isEmpty())
    state.changed(1)
    check(!state.loading && !state.finish(retry, emptyList(), emptyList()))
    val latest = state.start()
    check(state.finish(latest, emptyList(), listOf("USDA unavailable")))
    check(!state.loading && state.warnings.single() == "USDA unavailable")
    state.changed(2)
    check(state.groups == null && state.warnings.isEmpty() && state.filter == 2)

    val food = Food("Pink Lady · Orchard", values = listOf(52.32, 0.003, 13.5, 0.0, null))
    val apple = Candidate(food, "Pink Lady", "Orchard", "USDA", "1", false)
    check(apple.forDiary("Lunch") == food.copy(meal = "Lunch"))
    val unknown = apple.copy(source = "Open Food Facts", basis = "?")
    check(unknown.forDiary("Dinner") == null)
    check(unknown.forDiary("Dinner", "g") == food.copy(meal = "Dinner"))
    val liquid = unknown.copy(basis = "mL")
    check(liquid.forDiary("Lunch", "g") == null)
    val draft = checkNotNull(liquid.forDiary("Lunch"))
    check(draft == unknown.forDiary("Lunch", "mL"))
    check(draft.base == 0.0 && draft.title.contains("100 mL")) // editor requires a weight
    check(draft.unit == 2 && draft.amount == 1.0)
    val poured = draft.copy(base = 104.2, amount = 1.5)
    check(poured.value(0) == 52.32 * 1.5 && poured.value(4) == null)

    val group = FoodGroup("Pink Lady Apples", apple, listOf(unknown))
    val request = state.start()
    check(state.finish(request, listOf(group), listOf("Partial results")))
    check(state.visible(group) == listOf(apple))
    state.toggle(group)
    check(state.visible(group) == listOf(apple, unknown))
    val label = apple.resultLabel(group.title)
    listOf("Pink Lady Apples", "Orchard", "USDA", "52 kcal", "100 g", "Protein <1 g",
        "Carbs 13 g", "Fat 0 g", "Fiber —").forEach { check(it in label) { label } }
    check("100 mL" in liquid.resultLabel())
    check("Check basis" in unknown.resultLabel() && "100 g" !in unknown.resultLabel())
    state.changed(0)
    check(state.visible(group) == listOf(apple))

    val rotating = state.start()
    var oldPage = 0
    var newPage = 0
    state.onReady = { oldPage++ }
    state.onReady = null
    state.onReady = { newPage++ }
    check(!state.finish(first, emptyList(), listOf("late")))
    check(state.finish(rotating, listOf(group), emptyList()))
    check(oldPage == 0 && newPage == 1 && state.groups?.single() == group)
    val named = apple.copy(name = "Pink Lady Apples")
    val different = named.copy(source = "OFF", sourceId = "502", basis = "?",
        food = food.copy(title = "Pink Lady Apples · Market", values = listOf(95.0, .3, 14.9, .18, 2.62)))
    val juice = named.copy(name = "Pink Lady Apple Juice", sourceId = "503")
    val ranked = rankFoods("pink lady apples", listOf(named, different, juice), emptyList())
    check(ranked.size == 3)
    state.finish(state.start(), ranked, emptyList())
    val view = state.groups!!
    check(view.size == 2 && view.first().primary === named && view.first().alternatives == listOf(different))
    check(view.first().title == "Pink Lady Apples" && view.last().primary === juice)
    check(view.first().alternatives.first().forDiary("Lunch") == null)
    val obsolete = state.start()
    val current = state.start()
    state.finish(current, emptyList(), emptyList(), UsdaStatus.CONNECTED)
    state.finish(obsolete, emptyList(), emptyList(), UsdaStatus.DENIED)
    check(state.lastUsda == UsdaStatus.CONNECTED)
    check(275.85.displayNumber() == "275" && 32.99.displayNumber() == "32")
    check(0.75.displayNumber() == "<1" && 0.0.displayNumber() == "0")
    check(1.239.pretty() == "1.23" && 0.005.pretty() == "<0.01")
    check(food.copy(amount=28.349).portionLabel() == "28 g")
    check(food.copy(amount=1.239, unit=1).portionLabel() == "1.23 oz")
    check(food.copy(amount=0.55, unit=2).portionLabel() == "0.55 serving")
    check(total(List(4) { food }, 0).displayNumber() == "209")
    check(food.values == listOf(52.32, 0.003, 13.5, 0.0, null))
    // Untouched fields retain the precise source even though the editor displays less.
    check(numericValue("51", 51.9) == 51.9) { "Untouched provider calories lost precision" }
    check(numericValue("<1", 0.003) == 0.003)
    check(numericValue("51", null) == 51.0)
    check(numericValue("0",null) == 0.0 && numericValue("",null) == null)
    check(numericValue("51.9",null) == null && numericValue(".5",null) == null)
    check(numericValue(".5",null,2) == 0.5 && numericValue("1,25",null,2) == 1.25)
    check(numericValue("1.257",null,2) == null && numericValue("1e8",null) == null)
    check(numericValue("1.23",1.239,2) == 1.239)
    println("Search UI checks passed")
}
