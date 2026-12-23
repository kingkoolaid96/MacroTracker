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
    println("Portion and nutrient checks passed")
}
