package dev.koolaid.macrotracker.rewrite

import java.time.LocalDate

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
