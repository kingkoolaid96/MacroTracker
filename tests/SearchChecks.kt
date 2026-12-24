import dev.koolaid.macrotracker.rewrite.lookup
import java.net.*

// Standalone JVM test: intercept HTTPS in this process only.
fun main(){
    URL.setURLStreamHandlerFactory { scheme -> if(scheme!="https") null else object:URLStreamHandler(){
        override fun openConnection(url:URL)=object:HttpURLConnection(url){
            override fun connect(){}
            override fun disconnect(){}
            override fun usingProxy()=false
            override fun getInputStream():java.io.InputStream{
                if(url.path=="/cgi/search.pl") throw java.io.IOException("HTTP 503")
                if(url.host=="api.nal.usda.gov") return """{"foods":[{"description":"Rice","foodNutrients":[{"nutrientId":1008,"value":130}]}]}""".byteInputStream()
                check(url.host=="search.openfoodfacts.org" && url.path=="/search")
                check(url.query.contains("q=a+%26+b") && !url.query.contains("private-key"))
                return """{"hits":[
                    {"product_name":"Apple","brands":["xx:Farm","xx:Orchard"],"nutriments":{"energy-kcal_100g":52,"fat_100g":0}},
                    {"product_name":"Water","nutriments":{"energy-kcal_100g":0}},
                    {"product_name":"Unknown","nutriments":{}}
                ]}""".byteInputStream()
            }
        }
    }}
    val foods=lookup("a & b",false,"private-key")
    check(foods.map{it.title}==listOf("Apple · Farm, Orchard","Water"))
    check(foods.first().values==listOf(52.0,null,null,0.0,null))
    check(lookup("rice",true,"private-key").single().values.first()==130.0)
    println("Search checks passed")
}
