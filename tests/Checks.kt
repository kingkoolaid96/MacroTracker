import dev.koolaid.macrotracker.rewrite.*
import kotlin.math.abs
fun main(){
    val rice=Food("Dry brown rice",amount=245.0,values=listOf(370.0,7.5,77.0,2.7,null))
    check(abs(rice.value(0)!!-906.5)<0.0001)
    val half=rice.copy(amount=122.5)
    check(total(listOf(half,half),0)==rice.value(0))
    val oz=rice.copy(unit=1,amount=14.0)
    check(abs(oz.value(0)!!-14*28.349523125*3.7)<0.00001)
    val quick=Food("Extra",unit=2,amount=1.0,values=listOf(120.0,null,null,null,null))
    check(quick.value(1)==null)
    check(total(listOf(half,quick),1)==half.value(1))
    check(quick.copy(amount=2.5).value(0)==300.0)
    check(runCatching{factor(1.0,0,0.0)}.isFailure)
    check(runCatching{factor(-1.0,2,100.0)}.isFailure)
    // Output from a synthetic nutrition panel read with the bundled English model.
    val label=parseLabel("""Nutrition Facts

Serving size 1 cup (55g)
Calories 210

Total Fat 4g 5%

Saturated Fatlg 5%

Total Carbohydrate 35g 13%
Dietary Fiber3g 11%
Protein 8g""")
    check(label.grams==55.0 && label.values==listOf(210.0,8.0,35.0,4.0,3.0))
    val metric=parseLabel("Per 100 g\nEnergy 450 kJ / 108 kcal\nFat 2,5 g\nFibre 0g")
    check(metric.grams==100.0 && metric.values==listOf(108.0,null,null,2.5,0.0))
    val dual=parseLabel("Per serving Per container\nCalories 210 420\nTotal Fat 4g 8g")
    check(dual.ambiguous && dual.values.all{it==null})
    val missing=parseLabel("Serving size 1 cup (240ml)\nCalories\n90\nSaturated Fat 2g\nProtein <1g")
    check(missing.grams==null && missing.values==listOf(90.0,null,null,null,null))
    check(parseLabel("Total Carbohydrate 12g 4%\nProtein 7g").values[2]==12.0)
    println("Label, portion and nutrient checks passed")
}
