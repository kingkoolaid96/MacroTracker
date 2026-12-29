import dev.koolaid.macrotracker.rewrite.*
import kotlin.math.abs
fun main(){
    checkLoggingSession()
    checkOff()
    checkWeightTrend()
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

fun checkOff(){
    val code="3017620422003"
    check(barcode("3017620422004")==null && barcode("00000000")==null)
    check(barcode("0036000291452")=="036000291452")
    for((type,number) in listOf(com.google.zxing.BarcodeFormat.EAN_13 to code,
        com.google.zxing.BarcodeFormat.UPC_A to "036000291452",com.google.zxing.BarcodeFormat.EAN_8 to "96385074")){
        val m=com.google.zxing.MultiFormatWriter().encode(number,type,560,140)
        val pixels=IntArray(560*140){if(m[it%560,it/560])0xff000000.toInt() else -1}
        check(decodeCode(pixels,560,140)==number)
        val vertical=IntArray(pixels.size){pixels[(139-it%140)*560+it/140]}
        check(decodeCode(vertical,140,560)==number)
    }
    val missing=Reply(404,org.json.JSONObject("""{"status":0,"status_verbose":"product not found"}"""))
    val hit=Reply(200,org.json.JSONObject("""{"status":1,"product":{"code":"3017620422003","product_name":"Test","nutriments":{"energy-kcal_100g":301,"proteins_100g":7}}}"""))
    var product=hit
    var writes=0
    val service=Off{path,form,cookie->
        when(path){
            "/cgi/auth.pl"->{
                check(form==mapOf("body" to "1","user_id" to "demo","password" to "fixture") && cookie==null)
                Reply(200,org.json.JSONObject("""{"status":1,"user_id":"demo"}"""),listOf("session=test; HttpOnly; Secure"))
            }
            "/cgi/product_jqm2.pl"->{
                check(cookie=="session=test")
                val post=checkNotNull(form)
                check(post["code"]==code && post["serving_size"]=="50 g" && post["nutrition_data_per"]=="serving")
                check(post["nutriment_energy-kcal"]=="135" && post["nutriment_proteins"]=="6.5")
                check(post.keys.none{it in listOf("password","user_id","meal","weight","photo","nutriment_fiber")})
                writes++
                Reply(200,org.json.JSONObject("""{"status":1}"""))
            }
            else->{check(path.startsWith("/api/v2/product/$code.json?") && form==null && cookie==null);product}
        }
    }
    val session=service.login("demo","fixture")
    check(session.user=="demo")
    for((http,status,cookies) in listOf(Triple(403,0,emptyList()),Triple(200,0,listOf("session=fake")),
        Triple(200,1,emptyList()),Triple(200,1,listOf("session=; Path=/")),Triple(503,1,listOf("session=fake")))){
        val fake=Off{_,_,_->Reply(http,org.json.JSONObject().put("status",status).put("user_id","demo"),cookies)}
        check(runCatching{fake.login("demo","fixture")}.isFailure)
    }
    val food=Food("Test",base=50.0,amount=250.0,values=listOf(135.0,6.5,null,null,null),code=code)
    check(service.find(code)?.food?.values==listOf(301.0,7.0,null,null,null))
    check(!service.publish(food,session) && writes==0)
    product=Reply(503,org.json.JSONObject())
    check(runCatching{service.publish(food,session)}.isFailure && writes==0)
    product=missing
    check(service.find(code)==null && service.publish(food,session) && writes==1)
    check(runCatching{Off{_,_,_->Reply(200,org.json.JSONObject())}.login("demo","invalid")}.isFailure)
    System.getenv("OFF_SAMPLE")?.let{file->
        val real=Off{_,_,_->Reply(200,org.json.JSONObject(java.io.File(file).readText()))}
        check(real.find(code)?.food?.values?.first()==539.0)
        println("Live OFF response parsed")
    }
    println("Barcode and simulated OFF checks passed")
}

fun checkWeightTrend() {
    val today = java.time.LocalDate.of(2024, 3, 1)
    val history = listOf(today to 160.0, today.minusDays(30) to 190.0,
        today.minusDays(7) to 162.0, today.plusDays(1) to 180.0,
        today.minusDays(29) to 168.0)
    val recent = recentWeights(history, today)
    check(recent.map { it.second } == listOf(168.0, 162.0, 160.0))
    check(weeklyChange(emptyList()) == null)
    check(weeklyChange(recent.take(1)) == null)
    check(weeklyChange(recent.takeLast(2)) == -2.0)
    val week = listOf(today.minusDays(7) to 160.0, today to 162.0)
    check(weeklyChange(week) == 2.0)
    check(weeklyChange(week + (today.minusDays(6) to 161.0))!! < 2.0)
    check(weeklyChange(week.map { it.first to 160.0 }) == 0.0)
}

private fun checkLoggingSession() {
    val date = java.time.LocalDate.of(2026, 1, 2)
    val session = LoggingSession(date)
    session.record(51.9)
    session.record(26.1)
    session.navigate(date, stayingInAddFood = true)
    check(session.count == 2 && session.kcal == 78.0)
    session.navigate(date.plusDays(1), stayingInAddFood = true)
    check(session.count == 0 && session.kcal == 0.0)
    val restored = LoggingSession(date, 3, 77.85)
    restored.navigate(date, stayingInAddFood = true)
    check(restored.count == 3 && restored.kcal == 77.85)
    restored.navigate(date, stayingInAddFood = false)
    check(restored.count == 0 && restored.kcal == 0.0)
}
