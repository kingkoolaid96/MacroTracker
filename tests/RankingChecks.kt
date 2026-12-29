import dev.koolaid.macrotracker.rewrite.*

private fun row(name: String, brand: String = "", id: String = name + brand,
                values: List<Double?> = listOf(52.0, 0.0, 14.3, 0.0, 3.2)) =
    Candidate(Food(if (brand.isBlank()) name else "$name · $brand", values = values),
        name, brand, "USDA", id, brand.isBlank())

fun main() {
    val apple = row("PINK LADY APPLES", "North")
    val repeated = row("PINK LADY APPLES, PINK LADY", "South", values = listOf(52.0, .32, 14.3, 0.0, 1.9))
    val fruit = listOf(apple, repeated, repeated.copy(sourceId = "other lot"),
        row("Pink Lady Organic Apples, Pink Lady", "West"), row("Pink Lady Michigan Apples, Pink Lady", "East"))
    val other = listOf(row("Beans, Dry, Pink (0% moisture)"), row("Apples, fuji, with skin, raw"),
        row("Pink Lady Apple Juice", "Mill"), row("Pink Lady Apple Chips", "Mill"),
        row("Pink Lady Apple Kombucha, Pink Lady Apple", "Mill"))
    val results = rankFoods("pink lady apples", other + fruit, emptyList())
    val first = results.first()
    check(first.title == "Pink Lady Apples") { first.title }
    check(first.primary === apple && first.alternatives.toSet() == fruit.drop(1).toSet())
    check(results.size == other.size + 1)

    val partial = row("Pink Lady Apples", "Partial", values = listOf(52.0, null, null, null, null))
    val off = row("Pink Lady Apple", "Farm", values = listOf(52.1, .23, 14.1, 0.0, null))
        .copy(source = "Open Food Facts", sourceId = "0012")
    val distinct = listOf(row(apple.name, "Protein", values = listOf(52.0, 8.0, 6.0, 0.0, null)),
        row(apple.name, "Energy", values = listOf(80.0, 0.0, 14.3, 0.0, null)),
        off.copy(basis = "mL"), off.copy(basis = "?"))
    val groups = rankFoods("pink lady apple", listOf(partial, off, apple) + distinct, emptyList())
    val full = groups.single { it.primary === apple }
    check(full.alternatives.contains(off) && distinct.none { it in full.alternatives })
    check(groups.flatMap { listOf(it.primary) + it.alternatives }.toSet() == (distinct + partial + apple + off).toSet())
    check(rankFoods("pink lady apples", listOf(partial, apple), emptyList()).first().primary === apple)
    check(off.food.copy(amount = 50.0).value(0) == 26.05 && off.food.value(4) == null)
    check(rankFoods("apple", listOf(row("Apple"), row("Apple").copy(food = Food("Apple", base = 30.0,
        values = apple.food.values))), emptyList()).size == 2)

    fun prefer(q: String, name: String, vararg distractions: String) {
        val plain = row(name)
        val ranked = rankFoods(q, distractions.map { row(it) } + row(q, "Supplier") + plain, emptyList())
        check(ranked.first().primary === plain) { "$q: ${ranked.first().title}" }
    }
    prefer("bananas", "Bananas, raw", "Bananas, dehydrated, or banana powder", "Pepper, banana, raw", "Banana chips")
    prefer("eggs", "Egg, whole, raw, fresh", "Bagels, egg", "Egg, whole, dried", "Egg, white, raw, fresh")
    prefer("white rice", "Rice, white, long-grain, regular, enriched, cooked", "Rice flour, white", "White rice pudding")
    prefer("ground beef", "Beef, ground, 85% lean meat / 15% fat, raw", "Taco with ground beef", "Ground beef patties")
    prefer("chicken breast", "Chicken, broilers or fryers, breast, skinless, boneless, meat only, raw",
        "Chicken breast sandwich", "Chicken, thigh, raw", "Chicken breast nuggets")
    val cuts = listOf("raw", "grilled", "roasted", "fried").map { row("Chicken, breast, meat only, $it") }
    val beef = listOf(row("Beef, ground, 85% lean"), row("Beef, ground, 90% lean"))
    check(rankFoods("grilled chicken breast", cuts, emptyList()).map { it.primary }.let {
        it.first() === cuts[1] && it.toSet() == cuts.toSet() })
    check(rankFoods("90% lean ground beef", beef, emptyList()).map { it.primary } == beef.reversed())

    val tyson = row("Chicken Breast", "Tyson Foods, Inc.")
    val chicken = listOf(row("Chicken Breast"), row("Chicken Breast Nuggets", "Tyson"), tyson)
    check(rankFoods("Tyson chicken breast", chicken, emptyList()).first().primary === tyson)
    val burger = row("Cheeseburger", "McDonald's")
    val burgers = listOf(row("Cheeseburger", "Other"), row("Double Cheeseburger (McDonalds)"), burger)
    check(rankFoods("McDonald’s cheeseburger", burgers, emptyList()).map { it.primary }.let {
        it.first() === burger && it.toSet() == burgers.toSet() })
    check(rankFoods("mcdonalds cheeseburger", listOf(row("Cheeseburger"), row("McDONALD'S, Cheeseburger")),
        emptyList()).first().primary.name.startsWith("McDONALD"))
    val bars = listOf(row("Protein Bar", "A"), row("Protein Bar", "B"),
        row("Protein Bar", "A").copy(source = "Open Food Facts", sourceId = "322"))
    val products = rankFoods("protein bar", bars, emptyList())
    check(products.size == 2 && products.first().alternatives.single() === bars.last())
    check(products.first().title.contains("A"))
    check(rankFoods("South pink lady apples", fruit, emptyList()).first().primary === repeated)

    val logs = listOf(Food("Unrelated"), other.last().food, cuts[2].food.copy(amount = 85.0), cuts[1].food)
    check(rankFoods("chicken breast", cuts, logs).take(2).map { it.primary } == listOf(cuts[2], cuts[1]))
    check(rankFoods("grilled chicken breast", cuts, logs).first().primary === cuts[1])
    check(rankFoods("pink lady apples", other + fruit, logs + repeated.food).first().primary === repeated)
    check(rankFoods("pink lady apples", emptyList(), logs).isEmpty())
    check(rankFoods("Tyson chicken breast", chicken, listOf(chicken.first().food)).first().primary === tyson)
    check(rankFoods("protein bar", bars, listOf(bars[1].food)).first().primary === bars[1])

    // USDA generic and unrestricted requests can return the same record.
    val bananas = row("Bananas, raw")
    val bananaOff = row("Banana", "South").copy(source = "Open Food Facts")
    val bananaGroup = rankFoods("banana", listOf(bananaOff, bananas, bananas.copy()), emptyList()).single()
    check(bananaGroup.primary === bananas && bananaGroup.alternatives == listOf(bananaOff))
    val missing = row("Bananas, raw", values = partial.food.values)
    check(rankFoods("banana", listOf(missing, bananaOff), emptyList()).first().primary === bananaOff)
    val labeled = row("Tyson Chicken Breast", "Tyson").copy(source = "Open Food Facts")
    val brandGroup = rankFoods("Tyson Chicken Breast", listOf(labeled, row("Chicken Breast", "Tyson")), emptyList())
    check(brandGroup.single().alternatives.size == 1)
    val organic = fruit[3]
    check(rankFoods("organic pink lady apples", fruit, emptyList()).first().primary === organic)

    val cultivarBrand = row("Pink Lady Apples, Pink Lady", "Pink Lady")
    val wrongVariety = row("Gala Apples", "Pink Lady Orchards")
    val varieties = rankFoods("Pink Lady apples", listOf(wrongVariety, apple, cultivarBrand), emptyList())
    check(varieties.first().primary === apple && varieties.first().alternatives == listOf(cultivarBrand))
    // A product whose ingredient name appears in its brand is still a distinct product.
    val appleSnacks = listOf(row("Caramel Apples", "A"), row("Caramel Apples", "B"))
    check(rankFoods("apple", appleSnacks, emptyList()).size == 2)
    val tysonCut = row("Chicken Breast Fillets", "Tyson Foods")
    val misleading = row("Tyson Chicken Breast Nuggets", "Other")
    check(rankFoods("Tyson chicken breast", listOf(misleading, tysonCut), emptyList()).first().primary === tysonCut)

    val vague = row("Apples", "Pink Lady Orchards")
    check(rankFoods("Pink Lady apples", listOf(vague, apple), emptyList()).first().primary === apple)
    val multi = row("Egg, whole, cooked, fried")
    val plainEgg = row("Egg, whole, raw, fresh")
    check(rankFoods("eggs", listOf(multi, plainEgg), emptyList()).first().primary === plainEgg)
    check(rankFoods("eggs", listOf(plainEgg, multi), listOf(multi.food)).first().primary === multi)
    val unknown = apple.copy(basis = "?")
    check(rankFoods("pink lady apples", listOf(unknown, apple), emptyList()).first().primary === apple)
    // OFF-only queries: group related produce listings but never infer their unit.
    val variants = fruit.map { it.copy(source = "OFF", basis = "?") }
    val outlier = row("Pink Lady Apples", "Dried", values = listOf(211.0, 1.4, 49.0, 0.0, null)).copy(source = "OFF", basis = "?")
    val related = rankFoods("pink lady apples", listOf(outlier) + variants, emptyList())
    check(related.size == 2 && related.first().alternatives.size == variants.size - 1)
    check(related.first().primary.forDiary("Breakfast") == null)
    check(related.last().primary === outlier)
    val potato = row("Potatoes, raw")
    val processed = (1..11).map { row("Raw potato chips", "Brand $it") }
    val potatoResults = rankFoods("raw potato", processed + potato, processed.map { it.food })
    check(potatoResults.first().primary === potato) { "Potatoes, raw ranked #${potatoResults.indexOfFirst { it.primary === potato } + 1}" }
    for ((q, name) in listOf("raw potatoes" to "Potato, raw", "raw tomato" to "Tomatoes, raw",
        "raw carrot" to "Carrots, raw", "fresh strawberry" to "Strawberries, fresh",
        "raw peach" to "Peaches, raw", "raw radish" to "Radishes, raw",
        "raw asparagus" to "Asparagus, raw", "raw potato" to "Potatoes, flesh and skin, raw")) {
        val target = row(name)
        val otherFood = row("$q soup", "Brand")
        check(rankFoods(q, listOf(otherFood, target), listOf(otherFood.food)).first().primary === target) { q }
    }
    val lessSpecific = listOf(row("Potatoes, flesh and skin, raw"), row("Potatoes, sweet, raw"),
        row("Potato", "Raw"), row("Potatoes, cooked"), row("Potatoes, fried"))
    check(rankFoods("raw potato", lessSpecific + potato, lessSpecific.map { it.food }).first().primary === potato)
    check(rankFoods("potato chips", processed + potato, listOf(potato.food)).first().primary in processed)
    val survey = potato.copy(generic = false)
    val rawBrand = row("Raw Potato", "Grocer")
    val crowded = lessSpecific + rawBrand + survey
    check(rankFoods("raw potato", crowded, listOf(rawBrand.food)).first().primary === survey) { "Unbranded survey result lost to a partial or branded match" }
    val unprocessed = row("Raw White Potato", "Farm")
    check(rankFoods("raw potato", processed + unprocessed, processed.map { it.food }).first().primary === unprocessed)
    fun headings(query: String, items: List<Candidate>): List<FoodGroup> {
        val ui = SearchUi()
        check(ui.finish(ui.start(), rankFoods(query, items, emptyList()), emptyList()))
        return ui.groups!!
    }
    val yellow = row("YELLOW POTATO", "GOYA", values = listOf(65.0, 1.0, 14.0, 0.0, 1.0))
    val labels = listOf("Bowl And Basket", "Hannaford", "Wegmans", "", "", "BC Fresh", "earth-and-time")
        .mapIndexed { i, brand -> row("Yellow potatoes", brand, "lot$i",
            listOf(if (i == 5) 79.0 else 74.0, 2.0, 17.0, 0.0, 1.0))
            .copy(basis = "?", source = "OFF", generic = false) }
    val page = headings("yellow potato", labels + yellow)
    check(page.size == 1) { "Yellow potato: ${page.size} headings" }
    check(page.single().primary === yellow && page.single().alternatives.toSet() == labels.toSet())
    check(page.single().alternatives.all { it.forDiary("Lunch") == null })
    check(headings("Wegmans yellow potato", labels + yellow).first().primary === labels[2])
    for ((one, many) in listOf("white peach" to "White Peaches", "cherry tomato" to "Cherry Tomatoes",
        "strawberry" to "Strawberries", "yellow carrot" to "Carrots, yellow, raw",
        "chicken breast" to "Chicken Breasts", "black bean" to "Black Beans", "kohlrabi" to "Organic Kohlrabi",
        "dragon fruit" to "Dragon Fruits", "red lentil" to "Red Lentils", "quince" to "Quinces")) {
        val a = row(one, "Farm")
        val b = row(many, "Market").copy(source = "OFF", basis = "?")
        check(headings(one, listOf(a,b)).singleOrNull()?.alternatives == listOf(b)) { one }
        check(headings(one, listOf(a,b.copy(basis="mL"))).size == 2)
    }
    for (name in listOf("potato chips", "protein bar", "caramel apples", "chicken nuggets", "potato soup",
            "roasted potato", "mashed potato", "strawberry yogurt", "breaded chicken", "frozen pizza")) {
        check(headings(name, listOf(row(name,"A"),row(name,"B"))).size == 2) { name }
    }
    val variantsOfPotato = listOf("Red Potato", "Yukon Gold Potatoes", "Yellow Potato Chips", "Yellow Potatoes, cooked",
        "Yellow potatoes, raw, skin removed", "Yellow potatoes, boiled", "Sweet potato").map { row(it) }
    check(headings("potato", variantsOfPotato + labels + yellow).size == variantsOfPotato.size + 1)
    check(headings("pink lady apple", listOf(apple, row("Pink Lady Apples", "Pink Lady"), row("Apples"))).size == 2)
    check(headings("raw potato", listOf(potato, rawBrand)).size == 1)
    check(headings("potato", listOf(row("Potato Chip", "A"), row("Potato Chip", "B"))).size == 2)
    check(headings("roasted almond", listOf(row("Raw Almonds"),row("Roasted Almonds"))).size == 2)
    check(headings("yellow potato", labels.reversed() + yellow).single().primary === yellow)
    val reversed = listOf("Cherry Tomatoes", "Cherry Tomatos", "Tomato cherry", "Cherry Tomato")
    check(headings("cherry tomato", reversed.map { row(it, "Market") }).size == 1) { "Alternate plural and order" }
    check(headings("peach", listOf(row("Peach Juice"), row("Juice Peach"))).size == 2)
    println("Ranking checks passed")
}
