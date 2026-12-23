package dev.koolaid.macrotracker.rewrite

data class Label(val grams:Double?,val values:List<Double?>,val ambiguous:Boolean)

fun parseLabel(text:String):Label {
    val lines=text.lowercase().replace(Regex("(?<=\\d),(?=\\d)"),".")
        .lines().map{it.trim().replace(Regex("\\s+")," ")}.filter{it.isNotEmpty()}
    val gram=Regex("""(?<![\d.])([0-9]+(?:\.\d+)?)\s*(?:g|grams?)\b""")
    fun number(match:MatchResult?)=match?.groupValues?.get(1)?.toDoubleOrNull()?.takeIf{it.isFinite()}
    val per100=lines.any{Regex("""\bper\s*100\s*g\b""").containsMatchIn(it)}
    val serving=lines.indexOfFirst{Regex("""\bserving\s*size\b""").containsMatchIn(it)}
    val weight=if(serving<0)null else number(gram.find(lines[serving])?:lines.getOrNull(serving+1)?.takeIf{
        it.startsWith("(") || it.first().isDigit()
    }?.let{gram.find(it)})
    var ambiguous=(per100 && lines.any{"per serving" in it}) || lines.any{"per container" in it && "per serving" in it}
    fun nutrient(key:String):Double?{
        val prefix=Regex("""^\W*(?:$key)\s*[:.\-]?\s*""")
        val line=lines.firstOrNull{prefix.containsMatchIn(it)}?:return null
        val rest=line.replaceFirst(prefix,"")
        if(gram.findAll(rest).count()>1)ambiguous=true
        return number(gram.matchAt(rest,0))
    }
    val cal=lines.indexOfFirst{Regex("""^\W*calories\b(?!\s*from)""").containsMatchIn(it)}
    val kcal=if(cal>=0){
        val rest=lines[cal].substringAfter("calories").trim(' ',':','.')
        val amount=rest.ifEmpty{lines.getOrNull(cal+1).orEmpty()}
        if(Regex("""^\d+\s+\d+""").containsMatchIn(amount))ambiguous=true
        number(Regex("""^(\d+(?:\.\d+)?)(?:\s*kcal)?$""").find(amount))
    }else number(Regex("""\b(\d+(?:\.\d+)?)\s*kcal\b""").find(lines.joinToString("\n")))
    val values=listOf(kcal,nutrient("protein"),nutrient("total carbohydrates?|carbohydrates?|total carbs?"),nutrient("total fat|fat"),nutrient("dietary fib(?:er|re)|fib(?:er|re)"))
    return if(ambiguous)Label(null,List(5){null},true)
        else Label(if(per100)100.0 else weight?.takeIf{it>0},values,false)
}
