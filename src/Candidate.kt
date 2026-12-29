package dev.koolaid.macrotracker.rewrite

data class Candidate(val food: Food, val name: String, val brand: String, val source: String, val sourceId: String, val generic: Boolean, val basis: String = "g")
data class SearchBatch(val items: List<Candidate>, val warnings: List<String> = emptyList())
data class FoodGroup(val title: String, val primary: Candidate, val alternatives: List<Candidate>, val produceTitle: String? = null)
