package dev.koolaid.macrotracker.rewrite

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
