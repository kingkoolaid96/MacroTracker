package dev.koolaid.macrotracker.rewrite

import java.io.*
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import org.json.JSONObject

private const val repo="kingkoolaid96/MacroTracker"
private const val channel="macrotracker-ii"
private const val metadata="https://api.github.com/repos/$repo/releases/tags/$channel"
private const val assets="https://github.com/$repo/releases/download/$channel/"

// One dedicated release, separate from the old Flutter prereleases.
fun release(json:JSONObject,installed:Int):Update?{
    require(json.getString("tag_name")==channel && !json.getBoolean("draft"))
    val files=json.getJSONArray("assets")
    require(files.length()==1)
    val file=files.getJSONObject(0)
    val name=file.getString("name")
    val code=requireNotNull(Regex("MacroTracker-II-([1-9][0-9]*)[.]apk").matchEntire(name)).groupValues[1].toInt()
    val digest=file.getString("digest")
    val size=file.getLong("size")
    require(digest.matches(Regex("sha256:[0-9a-f]{64}")) && size in 1..32_000_000L && file.getString("state")=="uploaded")
    return if(code>installed)Update(code,size,digest.substringAfter(':')) else null
}

private fun transfer(address:String,max:Long,out:OutputStream){
    val deadline=System.nanoTime()+60_000_000_000L
    var url=URL(address)
    repeat(4){
        val c=url.openConnection() as HttpURLConnection
        try{
            c.instanceFollowRedirects=false;c.useCaches=false;c.connectTimeout=8000;c.readTimeout=12000
            c.setRequestProperty("User-Agent","MacroTracker-II")
            c.setRequestProperty("Accept-Encoding","identity")
            when(c.responseCode){
                301,302,303,307,308->{
                    url=URL(url,requireNotNull(c.getHeaderField("Location")))
                    require(url.protocol=="https" && url.host in setOf("github.com","release-assets.githubusercontent.com","objects.githubusercontent.com") && url.port in listOf(-1,443))
                }
                200->{
                    require(c.contentLengthLong<=max)
                    c.inputStream.use{input->
                        val buf=ByteArray(16384);var total=0L
                        while(true){
                            val n=input.read(buf);if(n<0)break
                            total+=n;require(total<=max && System.nanoTime()<deadline)
                            out.write(buf,0,n)
                        }
                    }
                    return
                }
                404->throw FileNotFoundException()
                else->throw IOException()
            }
        }finally{c.disconnect()}
    }
    throw IOException()
}
fun discover(installed:Int):Update?{
    val out=ByteArrayOutputStream()
    transfer(metadata,256000,out)
    return release(JSONObject(out.toString("UTF-8")),installed)
}
class Update(val code:Int,val size:Long,val hash:String){
    fun copyChecked(input:InputStream,out:OutputStream){
        val digest=MessageDigest.getInstance("SHA-256")
        val count=java.security.DigestInputStream(input,digest).copyTo(out)
        require(count==size && digest.digest().joinToString(""){"%02x".format(it)}==hash)
    }
    fun download(dir:File):File{
        val target=File(dir,"update-$hash.apk")
        if(!target.exists()){
            val tmp=File.createTempFile("update-",".part",dir)
            try{
                tmp.outputStream().use{transfer(assets+"MacroTracker-II-$code.apk",size,it)}
                tmp.inputStream().use{copyChecked(it,sink)}
                check(tmp.renameTo(target))
            }finally{tmp.delete()}
        }else target.inputStream().use{copyChecked(it,sink)}
        return target
    }
    private val sink=object:OutputStream(){override fun write(b:Int){};override fun write(b:ByteArray,off:Int,len:Int){}}
}
