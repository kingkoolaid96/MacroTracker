package dev.koolaid.macrotracker.rewrite

import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

private fun JSONObject.number(key:String)=optDouble(key,Double.NaN).takeIf{it.isFinite() && it>=0}

fun lookup(query:String,us:Boolean,key:String):List<Food>{
    fun encode(s:String)=URLEncoder.encode(s,"UTF-8")
    val q=encode(query)
    val url=if(us)"https://api.nal.usda.gov/fdc/v1/foods/search?api_key=${encode(key)}&query=$q&pageSize=20"
        else "https://world.openfoodfacts.org/cgi/search.pl?search_terms=$q&search_simple=1&action=process&json=1&page_size=20&fields=product_name,brands,nutriments"
    val conn=URL(url).openConnection() as HttpURLConnection
    conn.connectTimeout=10000
    conn.readTimeout=15000
    conn.setRequestProperty("User-Agent","MacroTrackerII/2.0 (https://github.com/kingkoolaid96/MacroTracker)")
    val json=try{conn.inputStream.bufferedReader().use{JSONObject(it.readText())}}finally{conn.disconnect()}
    val items=json.getJSONArray(if(us)"foods" else "products")
    return buildList{
        repeat(items.length()){i->
            val obj=items.getJSONObject(i)
            val title=obj.optString(if(us)"description" else "product_name").trim()
            if(title.isBlank())return@repeat
            val brand=obj.optString(if(us)"brandOwner" else "brands").trim()
            val values=if(us){
                val nutrients=obj.optJSONArray("foodNutrients")?:return@repeat
                val byId=mutableMapOf<Int,Double?>()
                repeat(nutrients.length()){j->
                    val row=nutrients.getJSONObject(j)
                    byId[row.optInt("nutrientId")]=row.number("value")
                }
                listOf(byId[1008]?:byId[2048]?:byId[2047],byId[1003],byId[1005],byId[1004],byId[1079])
            }else{
                val n=obj.optJSONObject("nutriments")?:return@repeat
                listOf("energy-kcal","proteins","carbohydrates","fat","fiber").map{n.number(it+"_100g")}
            }
            if(values.first()!=null)add(Food(if(brand.isBlank())title else "$title · $brand",values=values))
        }
    }
}
