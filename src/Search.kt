package dev.koolaid.macrotracker.rewrite

import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

private fun JSONObject.number(key: String) = optDouble(key, Double.NaN).takeIf { it.isFinite() && it >= 0 }
private fun JSONObject.text(key: String) = if (isNull(key)) "" else optString(key).trim()

private fun JSONObject.usdaValues(): List<Double?> {
    val nutrients = optJSONArray("foodNutrients")
    val byId = mutableMapOf<Int, Double>()
    repeat(nutrients?.length() ?: 0) { i ->
        val row = nutrients?.optJSONObject(i) ?: return@repeat
        row.number("value")?.let { byId[row.optInt("nutrientId")] = it }
    }
    return listOf(byId[1008] ?: byId[2048] ?: byId[2047], byId[1003], byId[1005], byId[1004], byId[1079])
}

private fun JSONObject.offBrands(): String {
    val brands = optJSONArray("brands") ?: return text("brands").removePrefix("xx:")
    return (0 until brands.length()).mapNotNull {
        (brands.opt(it) as? String)?.trim()?.removePrefix("xx:")?.takeIf(String::isNotBlank)
    }.joinToString(", ")
}

private fun JSONObject.candidate(us: Boolean): Candidate? {
    val name = text(if (us) "description" else "product_name")
    if (name.isBlank()) return null
    val brand = if (us) text("brandName").ifBlank { text("brandOwner") } else offBrands()
    val values = if (us) usdaValues() else {
        val n = optJSONObject("nutriments") ?: return null
        val kcal = n.number("energy-kcal_100g")
            ?: (n.number("energy-kj_100g") ?: n.number("energy_100g"))?.div(4.184)
        listOf(kcal, n.number("proteins_100g"), n.number("carbohydrates_100g"), n.number("fat_100g"), n.number("fiber_100g"))
    }
    if (values.all { it == null }) return null
    val food = Food(if (brand.isBlank()) name else "$name · $brand", values = values)
    val generic = us && text("dataType") in listOf("Foundation", "SR Legacy")
    return Candidate(food, name, brand, if (us) "USDA" else "OFF", text(if (us) "fdcId" else "code"),
        generic, when {
            us -> "g"
            // OFF's legacy 100g label also covers liquids. Never infer mass from it.
            text("nutrition_data_per").equals("100ml", ignoreCase = true) -> "mL"
            else -> "?"
        })
}

private class HttpFailure(val status: Int) : java.io.IOException()

private fun fetch(url: String, key: String? = null): List<Candidate> {
    val conn = URL(url).openConnection() as HttpURLConnection
    val json = try {
        conn.instanceFollowRedirects = false
        conn.connectTimeout = 5000
        conn.readTimeout = 8000
        conn.setRequestProperty("User-Agent", "MacroTrackerII/2.0 (https://github.com/kingkoolaid96/MacroTracker)")
        if (key != null) conn.setRequestProperty("X-Api-Key", key)
        val status = conn.responseCode
        if (status !in 200..299) throw HttpFailure(status)
        conn.inputStream.bufferedReader().use { JSONObject(it.readText()) }
    } finally {
        conn.disconnect()
    }
    val rows = json.getJSONArray(if (key != null) "foods" else "hits")
    return (0 until rows.length()).mapNotNull { rows.optJSONObject(it)?.candidate(key != null) }
}

// Called off the UI thread. Keep a deterministic request order regardless of network latency.
fun searchFoods(query: String, filter: Int, key: String): SearchBatch {
    val q = URLEncoder.encode(query.trim(), "UTF-8")
    val warnings = mutableListOf<String>()
    val requests = linkedMapOf<String, Callable<List<Candidate>>>()
    if (filter == 0 || filter == 1) {
        if (key.isBlank()) warnings.add("USDA skipped. Add a key in Settings.") else {
            val url = "https://api.nal.usda.gov/fdc/v1/foods/search?query=$q&pageSize=20"
            requests["USDA generic"] = Callable { fetch("$url&dataType=Foundation,SR%20Legacy", key.trim()) }
            requests["USDA unrestricted"] = Callable { fetch(url, key.trim()) }
        }
    }
    if (filter == 0 || filter == 2) {
        requests["Open Food Facts"] = Callable {
            fetch("https://search.openfoodfacts.org/search?q=$q&page_size=20&fields=code,product_name,brands,nutrition_data_per,nutriments")
        }
    }
    if (requests.isEmpty()) return SearchBatch(emptyList(), warnings)
    val pool = Executors.newFixedThreadPool(requests.size)
    val items = try {
        val results = pool.invokeAll(requests.values, 12, TimeUnit.SECONDS)
        requests.keys.zip(results).flatMap { (label, result) ->
            if (result.isCancelled) {
                warnings.add("$label timed out.")
                emptyList()
            } else try {
                result.get()
            } catch (e: java.util.concurrent.ExecutionException) {
                val status = (e.cause as? HttpFailure)?.status
                warnings.add(when (status) {
                    429 -> "$label rate limited (429). Try again later."
                    401, 403 -> "$label denied access ($status)." + if (label.startsWith("USDA")) " Check your key in Settings." else ""
                    else -> "$label unavailable. Try again later."
                })
                emptyList()
            }
        }
    } finally {
        pool.shutdownNow()
    }
    // The same FDC record can occur on both pages. Never collapse unidentified rows.
    val seen = mutableSetOf<Pair<String, String>>()
    return SearchBatch(items.filter { it.sourceId.isEmpty() || seen.add(it.source to it.sourceId) }, warnings)
}

fun lookup(query: String, us: Boolean, key: String): List<Food> =
    searchFoods(query, if (us) 1 else 2, key).items.map { it.food }
