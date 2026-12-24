package dev.koolaid.macrotracker.rewrite

import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

class SignInFailure(val notice:String):Exception()
class OffSession(val user:String, val cookie:String)
class Reply(val http:Int,val json:JSONObject,val cookies:List<String> = emptyList())
class Product(val name:String, val food:Food?)
typealias Request = (String,Map<String,String>?,String?)->Reply

private fun sendOff(path:String,form:Map<String,String>?,cookie:String?):Reply{
    val c=URL("https://world.openfoodfacts.org"+path).openConnection() as HttpURLConnection
    try{
        c.connectTimeout=10000;c.readTimeout=15000;c.instanceFollowRedirects=false;c.useCaches=false
        c.setRequestProperty("User-Agent","MacroTrackerII/2.0 (https://github.com/kingkoolaid96/MacroTracker)")
        c.setRequestProperty("Accept","application/json")
        if(cookie!=null)c.setRequestProperty("Cookie",cookie)
        if(form!=null){
            fun enc(s:String)=URLEncoder.encode(s,"UTF-8")
            val body=form.entries.joinToString("&"){enc(it.key)+"="+enc(it.value)}.toByteArray()
            c.requestMethod="POST";c.doOutput=true
            c.setRequestProperty("Content-Type","application/x-www-form-urlencoded; charset=UTF-8")
            c.setFixedLengthStreamingMode(body.size)
            c.outputStream.use{it.write(body)}
        }
        val status=c.responseCode
        if(path=="/cgi/auth.pl" && status!=200){
            when(status){
                401,403->if(c.contentType?.startsWith("application/json",true)==true)
                    return Reply(status,JSONObject(requireNotNull(c.errorStream).bufferedReader().use{it.readText()}))
                429->throw SignInFailure("Too many Open Food Facts requests. Try again later.")
            }
            throw SignInFailure("Open Food Facts sign-in unavailable (HTTP $status). Try again later.")
        }
        val stream=if(status==404)c.errorStream else if(status==200)c.inputStream else error("Request failed")
        val json=requireNotNull(stream).bufferedReader().use{JSONObject(it.readText())}
        val cookies=c.headerFields.filterKeys{it.equals("Set-Cookie",true)}.values.flatten()
        return Reply(status,json,cookies)
    }finally{c.disconnect()}
}

class Off(private val request:Request=::sendOff){
    fun login(user:String,password:String):OffSession{
        val response=request("/cgi/auth.pl",mapOf("body" to "1","user_id" to user,"password" to password),null)
        val status=response.json.optInt("status",-1)
        if(status==0 && response.http in listOf(200,401,403))
            throw SignInFailure("OFF rejected sign-in. Check your username (not email) and password.")
        val name=response.json.optString("user_id","").trim()
        if(response.http!=200 || status!=1 || name.isEmpty() || name=="null" || response.json.has("error"))
            throw SignInFailure("Open Food Facts returned an unexpected sign-in response.")
        val cookie=response.cookies.map{it.substringBefore(';').trim()}.firstOrNull{
            it.startsWith("session=") && it.length>8 && it.none{ch->ch=='\r'||ch=='\n'}
        }?:throw SignInFailure("OFF did not return a usable session. Try signing in later.")
        return OffSession(name,cookie)
    }
    // Only an explicit product-not-found response permits a contribution.
    fun find(code:String):Product?{
        require(barcode(code)==code)
        val r=request("/api/v2/product/$code.json?fields=code,product_name,brands,nutriments",null,null)
        val data=r.json
        if(r.http in listOf(200,404) && data.optInt("status",-1)==0 &&
            data.optString("status_verbose").contains("product not found",true))return null
        check(r.http==200 && data.getInt("status")==1)
        val p=data.getJSONObject("product")
        check(barcode(p.optString("code",data.optString("code")))==code)
        val title=listOf("product_name","brands").map{p.optString(it).trim()}.filter{it.isNotBlank() && it!="null"}.joinToString(" · ")
        val n=p.optJSONObject("nutriments")
        val values=nutrients.map{n?.optDouble(it+"_100g",Double.NaN)?.takeIf{v->v.isFinite() && v>=0}}
        return Product(title,if(values[0]==null)null else Food(title,values=values,code=code))
    }
    fun publish(f:Food,session:OffSession):Boolean{
        val form=contribution(f)
        if(find(f.code)!=null)return false
        val r=request("/cgi/product_jqm2.pl",form,session.cookie)
        check(r.http==200 && r.json.getInt("status")==1)
        return true
    }
}
val nutrients=listOf("energy-kcal","proteins","carbohydrates","fat","fiber")
fun contribution(f:Food):Map<String,String>{
    require(f.code.isNotEmpty() && barcode(f.code)==f.code && f.title.isNotBlank())
    require(f.base>0 && f.base.isFinite() && f.values[0]!=null)
    val fields=linkedMapOf("code" to f.code,"product_name_en" to f.title,"lang" to "en",
        "serving_size" to f.base.toBigDecimal().stripTrailingZeros().toPlainString()+" g",
        "nutrition_data_per" to "serving","comment" to "Nutrition copied from package via MacroTracker II")
    nutrients.forEachIndexed{i,key->
        f.values[i]?.let{
            require(it.isFinite() && it>=0)
            fields["nutriment_"+key]=it.toBigDecimal().stripTrailingZeros().toPlainString()
            fields["nutriment_"+key+"_unit"]=if(i==0)"kcal" else "g"
        }
    }
    return fields
}
