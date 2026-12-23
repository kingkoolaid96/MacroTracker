package dev.koolaid.macrotracker.rewrite

import com.google.zxing.*
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.oned.UPCEReader

fun barcode(raw:String):String?{
    val digits=raw.replace(" ","").replace("-","")
    if(digits.length !in listOf(8,12,13,14) || digits.any{it !in '0'..'9'} || digits.all{it=='0'})return null
    val sum=digits.reversed().mapIndexed{i,c->c.digitToInt()*(if(i%2==0)1 else 3)}.sum()
    if(sum%10!=0)return null
    return when{
        digits.length==14 && digits.startsWith("0")->barcode(digits.drop(1))
        digits.length==13 && digits.startsWith("0")->digits.drop(1)
        else->digits
    }
}

fun decodeCode(pixels:IntArray,w:Int,h:Int):String?{
    val formats=listOf(BarcodeFormat.EAN_13,BarcodeFormat.EAN_8,BarcodeFormat.UPC_A,BarcodeFormat.UPC_E)
    val hints=mapOf(DecodeHintType.POSSIBLE_FORMATS to formats, DecodeHintType.TRY_HARDER to true)
    fun decode(src:LuminanceSource):String?{
        val result=try{MultiFormatReader().decode(BinaryBitmap(HybridBinarizer(src)),hints)}
            catch(_:ReaderException){return null}
        return barcode(if(result.barcodeFormat==BarcodeFormat.UPC_E)UPCEReader.convertUPCEtoUPCA(result.text) else result.text)
    }
    decode(RGBLuminanceSource(w,h,pixels))?.let{return it}
    val rotated=IntArray(pixels.size)
    for(y in 0 until h)for(x in 0 until w)rotated[x*h+h-y-1]=pixels[y*w+x]
    return decode(RGBLuminanceSource(h,w,rotated))
}
