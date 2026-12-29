package dev.koolaid.macrotracker.rewrite

import java.time.LocalDate
import java.math.BigDecimal
import java.math.RoundingMode

// Format only at display boundaries, never before summing or scaling a portion.
fun Double.displayNumber(decimals: Int = 0): String {
    if (!isFinite()) return "—"
    val truncated = BigDecimal.valueOf(this).setScale(decimals, RoundingMode.DOWN)
    if (truncated.signum() == 0 && this != 0.0) {
        val limit = if (decimals == 0) "1" else "0.01"
        return if (this < 0) ">-$limit" else "<$limit"
    }
    return truncated.stripTrailingZeros().toPlainString()
}
fun Double.pretty() = displayNumber(2)
fun Food.portionLabel() = amount.displayNumber(if (unit == 0) 0 else 2) + " " + units[unit]
fun Food.entryLabel(onMacro: (index: Int, start: Int, end: Int) -> Unit = { _, _, _ -> }) = buildString {
    append(portionLabel()).append(" · ")
    for (i in 1..3) {
        if (i > 1) append(" / ")
        val start = length
        append(value(i)?.displayNumber() ?: "—").append(names[i].first())
        onMacro(i, start, length)
    }
}

private val wholeInput = Regex("[0-9]+")
private val fractionalInput = Regex("[0-9]+(?:[.,][0-9]{0,2})?|[.,][0-9]{1,2}")
// original is cleared at the first user edit, even if they type the same visible digits.
fun numericValue(text: String, original: Double?, places: Int = 0): Double? {
    if (original != null) return original
    val pattern = if (places == 0) wholeInput else fractionalInput
    if (!pattern.matches(text)) return null
    return text.replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() }
}

val names = listOf("Calories","Protein","Carbs","Fat","Fiber")
val units = listOf("g","oz","serving")
fun factor(amount:Double, unit:Int, basis:Double):Double {
    require(amount.isFinite() && amount>0 && basis.isFinite() && basis>0)
    return when(unit){0 -> amount/basis; 1 -> amount*28.349523125/basis; 2 -> amount; else -> error("Unit")}
}
data class Food(val title:String, val meal:String="Breakfast", val base:Double=100.0,
    val amount:Double=100.0, val unit:Int=0, val values:List<Double?> = List(5){null}, val id:Long=0,val code:String=""){
    fun value(i:Int) = values[i]?.times(factor(amount,unit,base))
}
fun total(foods:List<Food>,i:Int) = foods.sumOf { it.value(i) ?: 0.0 }

const val TREND_DAYS = 30

fun recentWeights(history: List<Pair<LocalDate, Double>>, today: LocalDate): List<Pair<LocalDate, Double>> {
    val window = today.minusDays(TREND_DAYS - 1L)..today
    return history.filter { it.first in window }.sortedBy { it.first }
}

// Least-squares slope over calendar days gives each recorded weight equal influence.
fun weeklyChange(points: List<Pair<LocalDate, Double>>): Double? {
    if (points.size < 2) return null
    val meanDay = points.map { it.first.toEpochDay() }.average()
    val meanWeight = points.map { it.second }.average()
    var covariance = 0.0
    var variance = 0.0
    for ((date, weight) in points) {
        val days = date.toEpochDay() - meanDay
        covariance += days * (weight - meanWeight)
        variance += days * days
    }
    return if (variance > 0) covariance / variance * 7 else null
}

fun Food.macroPreview(): String {
    fun grams(i: Int) = names[i] + " " + (value(i)?.let { "${it.displayNumber()} g" } ?: "—")
    return "${value(0)?.displayNumber() ?: "—"} kcal\n${grams(1)}  ·  ${grams(2)}\n${grams(3)}  ·  ${grams(4)}"
}

enum class FoodIcon(val symbol: String, val label: String, terms: String) {
    PACKAGE("📦", "Package", "chips crisps snack snacks cracker crackers cookie cookies bar bars soda pizza soup sauce breaded cereal candy chocolate powder shake yogurt yoghurt biscuit biscuits sandwich sandwiches granola fries"),
    POTATO("🥔", "Potato", "potato potatoes yam yams"),
    MEAT("🥩", "Meat", "beef steak steaks pork bacon ham chicken turkey poultry lamb sausage sausages salmon shrimp tuna fish tilapia duck venison brisket ribs groundbeef meat meatballs"),
    FRUIT("🍎", "Fruit", "fruit apple apples banana bananas mango mangoes orange oranges pineapple pineapples watermelon melon peach peaches pear pears strawberries strawberry berry berries blueberries blueberry raspberry raspberries cherries grapes grape kiwi avocado lemon lime plum plums grapefruit"),
    VEG("🥦", "Vegetable", "vegetable vegetables veggie veggies broccoli carrot carrots tomato tomatoes onion onions cabbage spinach cauliflower lettuce kale zucchini cucumber cucumbers asparagus peas pepper peppers mushroom mushrooms celery bean beans lentil lentils squash greens"),
    GRAIN("🌾", "Grain", "grain grains rice barley quinoa wheat oat oats oatmeal bread toast pasta noodle noodles corn rye bulgur spaghetti tortilla tortillas bagel bagels"),
    UNKNOWN("❓", "Unknown", "");
    val words = terms.split(' ').toSet()
}
fun iconKey(title: String) = "icon:" + title.trim().lowercase()
private val foodWord = Regex("[\\p{L}]+")
fun foodIcon(title: String, overrideName: String?): FoodIcon {
    FoodIcon.values().firstOrNull { it.name == overrideName }?.let { return it }
    val words = foodWord.findAll(title.substringBefore('·').lowercase()).map { it.value }.toSet()
    return FoodIcon.values().firstOrNull { icon -> words.any { it in icon.words } } ?: FoodIcon.UNKNOWN
}

// Sum all portions before display truncation. Keep suppliers in the title.
fun contributors(entries: List<Food>, nutrient: Int): List<Pair<String,Double>> =
    entries.filter { (it.value(nutrient) ?: 0.0) > 0.0 }
        .groupBy { it.title.trim().lowercase() }.values
        .map { it.first().title to total(it,nutrient) }
        .sortedByDescending { it.second }

// IDs follow the existing diary columns. Visibility never changes the underlying data.
fun validMacros(ids:String) = ids.all { it in '1'..'4' } && ids.toSet().size == ids.length

data class MacroLayout(val order:List<Int>, val enabled:Set<Int>) {
    val visible get() = order.filter { it in enabled }
    fun moved(id:Int, to:Int):MacroLayout {
        val next=order.toMutableList()
        require(next.remove(id))
        next.add(to,id)
        return copy(order=next)
    }
}
fun macroLayout(order:String, fiber:Boolean, enabled:String?):MacroLayout {
    val ids=enabled ?: if(fiber) "1234" else "123"
    require(validMacros(order) && order.length==4 && validMacros(ids))
    return MacroLayout(order.map{it.digitToInt()},ids.map{it.digitToInt()}.toSet())
}
fun macroText(amount:Double,target:Double?) = amount.displayNumber() +
    (target?.let { " / ${it.displayNumber()}" } ?: "") + " g"
