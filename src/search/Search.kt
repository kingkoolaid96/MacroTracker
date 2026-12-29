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

private class HttpFailure(val status: Int, val invalidKey: Boolean) : java.io.IOException()

// Only inspect the documented error code. Never echo response bodies or the key.
private fun invalidKey(conn: HttpURLConnection): Boolean = try {
    val buf = CharArray(4096)
    val body = conn.errorStream?.bufferedReader()?.use { reader ->
        var n = 0
        while (n < buf.size) {
            val count = reader.read(buf, n, buf.size - n)
            if (count <= 0) break
            n += count
        }
        String(buf, 0, n)
    }
    body != null && JSONObject(body).optJSONObject("error")?.optString("code") == "API_KEY_INVALID"
} catch (_: Exception) { false }

private fun fetch(url: String, key: String? = null): List<Candidate> {
    val conn = URL(url).openConnection() as HttpURLConnection
    val json = try {
        conn.instanceFollowRedirects = false
        conn.connectTimeout = 5000
        conn.readTimeout = 8000
        conn.setRequestProperty("User-Agent", "MacroTrackerII/2.0 (https://github.com/kingkoolaid96/MacroTracker)")
        if (key != null) conn.setRequestProperty("X-Api-Key", key)
        val status = conn.responseCode
        if (status !in 200..299) throw HttpFailure(status, key != null && (status == 401 || status == 403) && invalidKey(conn))
        conn.inputStream.bufferedReader().use { JSONObject(it.readText()) }
    } finally {
        conn.disconnect()
    }
    val rows = json.getJSONArray(if (key != null) "foods" else "hits")
    return (0 until rows.length()).mapNotNull { rows.optJSONObject(it)?.candidate(key != null) }
}

// Read on the worker for each USDA search. A transient Keystore failure must not
// poison an Activity-wide cache or trigger a write to the encrypted preference.
fun searchSaved(query: String, filter: Int, read: () -> String): SearchBatch {
    if (filter == 2) return searchFoods(query, filter, "")
    val key = try {
        read()
    } catch (_: Exception) {
        Thread.sleep(200)
        try {
            read()
        } catch (_: Exception) {
            val fallback = if (filter == 0) searchFoods(query, 2, "") else SearchBatch(emptyList())
            return fallback.copy(warnings = listOf(UsdaStatus.LOCKED.message) + fallback.warnings, usdaStatus = UsdaStatus.LOCKED)
        }
    }
    return searchFoods(query, filter, key)
}

// Called off the UI thread. Keep a deterministic request order regardless of network latency.
fun searchFoods(query: String, filter: Int, key: String): SearchBatch {
    val q = URLEncoder.encode(query.trim(), "UTF-8")
    val warnings = mutableListOf<String>()
    val requests = linkedMapOf<String, Callable<List<Candidate>>>()
    var usda: UsdaStatus? = null
    if (filter == 0 || filter == 1) {
        if (key.isBlank()) {
            usda = UsdaStatus.MISSING
            warnings.add(UsdaStatus.MISSING.message)
        } else {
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
    if (requests.isEmpty()) return SearchBatch(emptyList(), warnings, usda)
    val pool = Executors.newFixedThreadPool(requests.size)
    val items = try {
        val results = pool.invokeAll(requests.values, 12, TimeUnit.SECONDS)
        requests.keys.zip(results).flatMap { (label, result) ->
            val isUsda = label.startsWith("USDA")
            if (result.isCancelled) {
                if (isUsda && usda == null) usda = UsdaStatus.UNAVAILABLE
                warnings.add("$label timed out.")
                emptyList()
            } else try {
                result.get().also { if (isUsda) usda = UsdaStatus.CONNECTED }
            } catch (e: java.util.concurrent.ExecutionException) {
                val failure = e.cause as? HttpFailure
                val reason = when {
                    failure?.invalidKey == true -> UsdaStatus.INVALID
                    failure?.status == 429 -> UsdaStatus.LIMITED
                    failure?.status == 401 || failure?.status == 403 -> UsdaStatus.DENIED
                    else -> UsdaStatus.UNAVAILABLE
                }
                if (isUsda && usda != UsdaStatus.CONNECTED) usda = reason
                warnings.add(when (reason) {
                    UsdaStatus.INVALID -> reason.message
                    UsdaStatus.DENIED -> if (isUsda) "USDA denied access (${failure?.status}). Key still saved." else "$label denied access (${failure?.status})."
                    UsdaStatus.LIMITED -> "$label rate limited (429). Try again later."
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
    return SearchBatch(items.filter { it.sourceId.isEmpty() || seen.add(it.source to it.sourceId) }, warnings.distinct(), usda)
}

fun lookup(query: String, us: Boolean, key: String): List<Food> =
    searchFoods(query, if (us) 1 else 2, key).items.map { it.food }
