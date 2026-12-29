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
    check(state.visible(group).isEmpty()) { "Collapsed group exposed a loggable food" }
    state.toggle(group)
    check(state.visible(group) == listOf(apple, unknown))
    state.toggle(group)
    check(state.visible(group).isEmpty())
    check(state.visible(FoodGroup("Single",apple,emptyList()))==listOf(apple))
    val label = apple.resultLabel(group.title)
    listOf("Pink Lady Apples", "Orchard", "USDA", "52 kcal", "100 g", "Protein <1 g",
        "Carbs 13 g", "Fat 0 g", "Fiber —").forEach { check(it in label) { label } }
    check("100 mL" in liquid.resultLabel())
    check("Check basis" in unknown.resultLabel() && "100 g" !in unknown.resultLabel())
    state.changed(0)
    check(state.visible(group).isEmpty()) { "Collapsed group exposed a loggable food" }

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
    val merged = view.first()
    check(state.visible(merged).isEmpty())
    check(state.heading(merged)=="🍎  Pink Lady Apples\n2 listings  ▾")
    state.toggle(merged)
    state.remember(different.food.copy(amount=150.0))
    check(state.visible(merged)==listOf(different, named))
    check(state.listing(different).contains("Previously logged"))
    check(!state.listing(named).contains("Previously logged"))
    check(state.listing(different).contains("95 kcal") && state.listing(named).contains("52 kcal"))
    check(state.visible(view.last())==listOf(juice))
    state.toggle(merged)
    check(state.visible(merged).isEmpty())
    state.finish(state.start(),listOf(group),emptyList(),history=listOf(food))
    check(!state.listing(apple).contains("Previously logged")) // ambiguous source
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
    val portion = Food("Test",values=listOf(80.0,4.0,10.0,2.0,null),amount=150.0)
    val spans = mutableListOf<Pair<Int, IntRange>>()
    val detail = portion.entryLabel { i, start, end -> spans.add(i to (start until end)) }
    check(detail == "150 g · 6\u00A0P / 15\u00A0C / 3\u00A0F")
    check(spans.map { (i, range) -> i to detail.substring(range) } == listOf(1 to "6\u00A0P", 2 to "15\u00A0C", 3 to "3\u00A0F"))
    check(portion.copy(values=listOf(80.0,null,0.0,0.2,null)).entryLabel() == "150 g · —\u00A0P / 0\u00A0C / <1\u00A0F")
    check(portion.copy(unit=2,amount=1.5).entryLabel() == "1.5 serving · 6\u00A0P / 15\u00A0C / 3\u00A0F")
    check(portion.macroPreview() == "120 kcal\nProtein 6 g  ·  Carbs 15 g\nFat 3 g  ·  Fiber —")
    check(portion.copy(unit=2,amount=1.5).macroPreview()==portion.macroPreview())
    check(portion.copy(unit=1,amount=1.0).macroPreview().startsWith("22 kcal"))
    check("Fiber 0 g" in portion.copy(values=listOf(1.0,null,null,null,0.0)).macroPreview())
    for ((title, expected) in listOf("Chicken breast" to FoodIcon.MEAT, "Pink Lady Apples · Farm" to FoodIcon.FRUIT,
        "Carrots" to FoodIcon.VEG, "YELLOW POTATOES" to FoodIcon.POTATO, "Brown Rice" to FoodIcon.GRAIN,
        "Potato chips" to FoodIcon.PACKAGE, "Test" to FoodIcon.UNKNOWN, "Pineapple" to FoodIcon.FRUIT)) {
        check(foodIcon(title,null)==expected)
        check(foodIcon(title,"PACKAGE")==FoodIcon.PACKAGE)
    }
    check(iconKey("  Brown Rice ")==iconKey("brown rice"))
    val high = portion.copy(title="Rice",amount=100.0,values=listOf(120.0,null,null,null,2.4))
    val low = high.copy(title="Pear",values=listOf(160.0,null,null,null,3.1))
    val day = listOf(low, high, high.copy(title="rice",amount=50.0), portion,
        high.copy(title="Oil", values=listOf(200.0,null,null,null,0.0)))
    val fiber = contributors(day,4)
    check(fiber.map { it.first } == listOf("Rice","Pear"))
    check(kotlin.math.abs(fiber.first().second-3.6)<1e-8)
    check(kotlin.math.abs(fiber.sumOf { it.second } - total(day,4)) < 1e-8)
    check(contributors(day,0).first().first=="Oil")
    check(contributors(day,1).single()==("Test" to 6.0))
    check(contributors(emptyList(),4).isEmpty())
    val legacy = macroLayout("3142",false,null)
    check(legacy.visible == listOf(3,1,2))
    check(macroLayout("1234",true,null).visible == listOf(1,2,3,4))
    for(mask in 0..15){
        val chosen=(1..4).filter{ mask and (1 shl (it-1)) != 0 }
        val layout=macroLayout("4213",false,chosen.joinToString(""))
        check(layout.visible==listOf(4,2,1,3).filter{it in chosen})
        check(layout.moved(3,0).visible==listOf(3,4,2,1).filter{it in chosen})
        check(layout.moved(4,3).visible==listOf(2,1,3,4).filter{it in chosen})
    }
    check(!validMacros("22") && !validMacros("0") && !validMacros("15") && validMacros(""))
    check(macroText(1.5,null)=="1 g" && macroText(1.5,30.0)=="1 / 30 g")
    println("Search UI checks passed")
}
