package dev.koolaid.macrotracker.rewrite

data class Candidate(val food: Food, val name: String, val brand: String, val source: String, val sourceId: String, val generic: Boolean, val basis: String = "g")
enum class UsdaStatus(val message: String) {
    MISSING("No USDA key saved. Add a key in Settings."),
    LOCKED("USDA: could not unlock the saved key. Unlock your device and search again."),
    INVALID("USDA reports an invalid key. Check the saved key in Settings."),
    DENIED("USDA denied access. Your saved key was not removed."),
    LIMITED("USDA rate limited (429). Try again later."),
    UNAVAILABLE("USDA unavailable. Check your connection and try again."),
    CONNECTED("USDA connected on the last search. Key saved securely on this device.")
}
data class SearchBatch(val items: List<Candidate>, val warnings: List<String> = emptyList(),
    val usdaStatus: UsdaStatus? = null)
data class FoodGroup(val title: String, val primary: Candidate, val alternatives: List<Candidate>, val produceTitle: String? = null)
