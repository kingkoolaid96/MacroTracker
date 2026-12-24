import dev.koolaid.macrotracker.rewrite.*
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
fun main(){
    val bytes="fixture".toByteArray()
    val hash=MessageDigest.getInstance("SHA-256").digest(bytes).joinToString(""){"%02x".format(it)}
    val data="""{"tag_name":"macrotracker-ii","draft":false,"assets":[{"name":"MacroTracker-II-11.apk","state":"uploaded","size":7,"digest":"sha256:$hash"}]}"""
    val candidate=release(JSONObject(data),10)!!
    check(candidate.code==11 && release(JSONObject(data),11)==null && release(JSONObject(data),12)==null)
    for(bad in listOf("011","-1","invalid","999999999999"))check(runCatching{release(JSONObject(data.replace("11.apk","$bad.apk")),10)}.isFailure)
    for(bad in listOf(data.replace("macrotracker-ii","android-update-13"),data.replace("false","true"),data.replace("uploaded","pending"),data.replace(":7,",":999999999,"),data.replace(hash,"")))check(runCatching{release(JSONObject(bad),10)}.isFailure)
    fun verify(b:ByteArray)=candidate.copyChecked(b.inputStream(),ByteArrayOutputStream())
    verify(bytes)
    for(bad in listOf(bytes+1.toByte(),bytes.drop(1).toByteArray(),"altered".toByteArray()))check(runCatching{verify(bad)}.isFailure)
    println("Update metadata and download checks passed")
}
