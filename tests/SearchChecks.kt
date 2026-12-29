import dev.koolaid.macrotracker.rewrite.*
import java.net.*
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.ConcurrentLinkedQueue

// Standalone JVM only. Exercise the real request path without contacting either provider.
fun main() {
    var failed = ""
    val calls = ConcurrentLinkedQueue<String>()
    val started = CountDownLatch(3)
    URL.setURLStreamHandlerFactory { scheme -> if (scheme != "https") null else object : URLStreamHandler() {
        override fun openConnection(url: URL) = object : HttpURLConnection(url) {
            override fun connect() {}
            override fun disconnect() {}
            override fun usingProxy() = false
            override fun getResponseCode() = if (url.host != "api.nal.usda.gov") 200 else when (failed) {
                "limited" -> 429
                "invalid", "forbidden" -> 403
                else -> 200
            }
            override fun getErrorStream() = if (failed == "invalid")
                """{"error":{"code":"API_KEY_INVALID","message":"private-key"}}""".byteInputStream() else null
            override fun getInputStream(): java.io.InputStream {
                val us = url.host == "api.nal.usda.gov"
                val generic = url.query.contains("dataType=")
                val route = if (!us) "OFF" else if (generic) "generic" else "all"
                calls.add(route)
                if (route == failed) throw java.io.IOException("private-key")
                check(!instanceFollowRedirects && connectTimeout > 0 && readTimeout > 0)
                check(!url.toString().contains("private-key"))
                check(getRequestProperty("X-Api-Key") == if (us) "private-key" else null)
                started.countDown()
                check(started.await(2, TimeUnit.SECONDS)) { "Providers must run concurrently" }
                if (us) {
                    check(url.path == "/fdc/v1/foods/search")
                    if (generic) {
                        check(URLDecoder.decode(url.query, "UTF-8").contains("dataType=Foundation,SR Legacy"))
                        return """{"foods":[{"fdcId":15,"dataType":"Foundation","description":"Rice","foodNutrients":[{"nutrientId":2048,"value":130}]}]}""".byteInputStream()
                    }
                    return """{"foods":[{"fdcId":15,"dataType":"Foundation","description":"Rice","foodNutrients":[{"nutrientId":2048,"value":130}]},{"fdcId":16,"dataType":"Branded","description":"Rice cake","brandName":"Farm","brandOwner":"Owner","foodNutrients":[{"nutrientId":1008,"value":99},{"nutrientId":1003,"value":1.25}]}]}""".byteInputStream()
                }
                check(url.host == "search.openfoodfacts.org" && url.path == "/search")
                check(url.query.contains("code"))
                if (url.query.contains("q=nutrition")) return """{"hits":[
                    {"product_name":"Juice","nutrition_data_per":"100ml","nutriments":{"energy-kcal_100g":-1,"energy-kj_100g":209.2,"energy_100g":0,"carbohydrates_100g":12}},
                    {"product_name":"Tea","nutriments":{"energy_100g":0,"proteins_100g":"NaN"}},
                    {"product_name":"Partial","nutriments":{"fiber_100g":2.5}},
                    {"product_name":"Invalid","nutriments":{"energy_100g":-1}}
                ]}""".byteInputStream()
                check(url.query.contains("q=a+%26+b"))
                return """{"hits":[
                    {"code":"001","product_name":"Apple","brands":["xx:Farm","xx:Orchard"],"nutrition_data_per":"100g","nutriments":{"energy-kcal_100g":52,"fat_100g":0}},
                    {"product_name":"Water","nutriments":{"energy-kcal_100g":0}},
                    {"product_name":"Unknown","nutriments":{}}
                ]}""".byteInputStream()
            }
        }
    }}
    val batch = searchFoods("a & b", 0, "private-key")
    check(calls.sorted() == listOf("OFF", "all", "generic") && batch.warnings.isEmpty())
    check(batch.items.count { it.sourceId == "15" } == 1) { "Overlapping USDA pages duplicated an ID" }
    val (rice, cake, apple) = batch.items
    check(rice.generic && rice.sourceId == "15" && rice.source == "USDA" && rice.basis == "g")
    check(!cake.generic && cake.name == "Rice cake" && cake.brand == "Farm" && cake.sourceId == "16")
    check(cake.food.values == listOf(99.0, 1.25, null, null, null))
    check(apple.sourceId == "001" && apple.basis == "?" && apple.source == "OFF")
    calls.clear()
    check(searchFoods("rice", 1, " ").warnings.single().contains("USDA"))
    check(lookup("rice", true, " ").isEmpty() && calls.isEmpty())
    val foods = lookup("a & b", false, "private-key")
    check(foods.map { it.title } == listOf("Apple · Farm, Orchard", "Water"))
    check(foods.first().values == listOf(52.0, null, null, 0.0, null))
    check(calls.toList() == listOf("OFF"))
    calls.clear()
    check(lookup("rice", true, "private-key").first().values.first() == 130.0)
    check(calls.sorted() == listOf("all", "generic"))
    for ((route, label) in listOf("generic" to "USDA generic", "all" to "USDA unrestricted", "OFF" to "Open Food Facts")) {
        failed = route
        val partial = searchFoods("a & b", 0, "private-key")
        check(partial.warnings.single().contains(label) && !partial.toString().contains("private-key"))
        check(partial.items == batch.items.filterNot {
            when (route) { "generic" -> false; "all" -> it == cake; else -> it.source == "OFF" }
        })
    }
    failed = ""
    val drinks = searchFoods("nutrition", 0, "")
    check(drinks.warnings.single().contains("USDA"))
    check(drinks.items.map { it.name } == listOf("Juice", "Tea", "Partial"))
    val (juice, tea, partial) = drinks.items
    check(juice.basis == "mL" && kotlin.math.abs(juice.food.values[0]!! - 50.0) < 1e-9)
    check(juice.food.values[2] == 12.0 && tea.food.values == listOf(0.0, null, null, null, null))
    check(partial.food.values == listOf(null, null, null, null, 2.5))
    failed = "limited"
    val limited = searchFoods("a & b", 0, "private-key")
    check(limited.items == batch.items.filter { it.source == "OFF" })
    check(limited.warnings.size == 2 && limited.warnings.all { it.contains("429") })
    // An unavailable Android Keystore must not become a missing credential for this session.
    failed = ""
    var reads = 0
    val recovered = searchSaved("rice", 1) {
        reads++
        if (reads == 1) error("temporarily locked")
        "private-key"
    }
    check(reads == 2 && recovered.items.any { it.name == "Rice" }) { "A transient key read disabled USDA: ${recovered.warnings}" }
    calls.clear()
    val locked = searchSaved("a & b", 0) { error("private-key") }
    check(locked.items == batch.items.filter { it.source == "OFF" } && calls.toList() == listOf("OFF"))
    check(locked.warnings.single().contains("unlock") && !locked.toString().contains("private-key"))
    check(searchSaved("rice", 1) { "" }.warnings.single().contains("Add a key"))
    check(searchSaved("a & b", 2) { error("OFF must not need the key") }.warnings.isEmpty())
    failed = "invalid"
    val bad = searchSaved("rice", 1) { "private-key" }
    check(bad.warnings.singleOrNull()?.contains("invalid", true) == true && !bad.toString().contains("private-key")) { bad.warnings }
    failed = "forbidden"
    val denied = searchSaved("rice", 1) { "private-key" }
    check(denied.warnings.single().contains("403") && !denied.warnings.single().contains("invalid"))
    check(recovered.usdaStatus == UsdaStatus.CONNECTED && locked.usdaStatus == UsdaStatus.LOCKED)
    check(bad.usdaStatus == UsdaStatus.INVALID && denied.usdaStatus == UsdaStatus.DENIED)
    check(limited.usdaStatus == UsdaStatus.LIMITED && drinks.usdaStatus == UsdaStatus.MISSING)
    failed = ""
    check(searchSaved("rice", 1) { "private-key" }.usdaStatus == UsdaStatus.CONNECTED)
    check(searchSaved("a & b", 2) { "" }.usdaStatus == null)
    println("Search checks passed")
}
