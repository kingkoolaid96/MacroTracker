package dev.koolaid.macrotracker.rewrite

import android.content.*
import android.graphics.*
import android.media.ExifInterface
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.database.MatrixCursor
import android.provider.OpenableColumns
import com.googlecode.tesseract.android.TessBaseAPI
import java.io.File

val captureUri:Uri=Uri.parse("content://dev.koolaid.macrotracker.rewrite.capture/label.jpg")
fun Context.capture()=File(cacheDir,"label.jpg")

// Grant the camera access to a single temporary file, never the diary.
class CaptureProvider:ContentProvider(){
    override fun onCreate()=true
    override fun getType(uri:Uri)=if(uri==captureUri)"image/jpeg" else apkMime
    override fun openFile(uri:Uri,mode:String):ParcelFileDescriptor{
        if(uri!=captureUri){
            require(mode=="r")
            return ParcelFileDescriptor.open(updateFile(context!!.cacheDir,uri),ParcelFileDescriptor.MODE_READ_ONLY)
        }
        return ParcelFileDescriptor.open(context!!.capture(),ParcelFileDescriptor.parseMode(mode))
    }
    override fun query(uri:Uri,p:Array<out String>?,s:String?,a:Array<out String>?,o:String?):MatrixCursor{
        val keys=p?.toList()?:listOf(OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE)
        val file=if(uri==captureUri)context!!.capture() else updateFile(context!!.cacheDir,uri)
        return MatrixCursor(keys.toTypedArray()).apply{
            addRow(keys.map{when(it){OpenableColumns.DISPLAY_NAME->file.name;OpenableColumns.SIZE->file.length();else->null}})
        }
    }
    override fun delete(uri:Uri,s:String?,a:Array<out String>?)=0
    override fun insert(uri:Uri,v:ContentValues?):Uri?=null
    override fun update(uri:Uri,v:ContentValues?,s:String?,a:Array<out String>?)=0
}

fun Context.photoBitmap(uri:Uri):Bitmap{
    fun stream()=requireNotNull(contentResolver.openInputStream(uri))
    val opts=BitmapFactory.Options().apply{inJustDecodeBounds=true}
    stream().use{BitmapFactory.decodeStream(it,null,opts)}
    require(opts.outWidth>0 && opts.outHeight>0)
    while(maxOf(opts.outWidth,opts.outHeight)/opts.inSampleSize.coerceAtLeast(1)>2400)
        opts.inSampleSize=opts.inSampleSize.coerceAtLeast(1)*2
    opts.inJustDecodeBounds=false
    opts.inPreferredConfig=Bitmap.Config.ARGB_8888
    val raw=stream().use{requireNotNull(BitmapFactory.decodeStream(it,null,opts))}
    val orientation=runCatching{stream().use{ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION,1)}}.getOrDefault(1)
    val degrees=when(orientation){6->90f;3->180f;8->270f;else->0f}
    val image=Bitmap.createBitmap(raw,0,0,raw.width,raw.height,Matrix().apply{postRotate(degrees)},true)
    if(image!==raw)raw.recycle()
    return image
}
fun Context.readLabel(uri:Uri):Pair<Bitmap,String>{
    val image=photoBitmap(uri)
    val dir=File(filesDir,"tessdata").apply{mkdirs()}
    val model=File(dir,"eng.traineddata")
    if(model.length()!=4113088L){
        val temp=File.createTempFile("eng",".tmp",dir)
        assets.open("eng.traineddata").use{input->temp.outputStream().use{input.copyTo(it)}}
        check(temp.renameTo(model))
    }
    val engine=TessBaseAPI()
    try{
        check(engine.init(filesDir.absolutePath+"/","eng"))
        engine.setPageSegMode(6)
        engine.setImage(image)
        return image to engine.getUTF8Text().orEmpty()
    }finally{engine.recycle()}
}
