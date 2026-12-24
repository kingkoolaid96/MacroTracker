package dev.koolaid.macrotracker.rewrite

import android.content.Context
import android.content.res.Configuration
import android.graphics.*
import android.view.View

internal fun Context.appearance()=getSharedPreferences("appearance",Context.MODE_PRIVATE)
internal fun Context.mode()=appearance().getString("mode","System")?.takeIf { it=="Light" || it=="Dark" } ?: "System"
internal fun Context.themedBase():Context {
    val night=when(mode()){
        "Light" -> Configuration.UI_MODE_NIGHT_NO
        "Dark" -> Configuration.UI_MODE_NIGHT_YES
        else -> return this
    }
    return createConfigurationContext(Configuration().apply{uiMode=night})
}

class Meadow(c:Context){
    val night=c.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
    val bg=c.getColor(R.color.sunmeadow_canvas)
    val card=c.getColor(R.color.sunmeadow_surface)
    val selected=c.getColor(R.color.sunmeadow_selected)
    val divider=c.getColor(R.color.sunmeadow_divider)
    val ink=c.getColor(R.color.sunmeadow_ink)
    val dim=c.getColor(R.color.sunmeadow_muted)
    val accent=c.getColor(R.color.sunmeadow_action)
    val pressed=c.getColor(R.color.sunmeadow_pressed)
    val onAction=c.getColor(R.color.sunmeadow_on_action)
    val focus=c.getColor(R.color.sunmeadow_focus)
    val gold=c.getColor(R.color.sunmeadow_warning)
    val error=c.getColor(R.color.sunmeadow_error)
    val calories=c.getColor(R.color.sunmeadow_calories)
    val fills=listOf(calories,c.getColor(R.color.sunmeadow_protein),c.getColor(R.color.sunmeadow_carbs),c.getColor(R.color.sunmeadow_fat),c.getColor(R.color.sunmeadow_fiber))
    val labels=listOf(calories,c.getColor(R.color.sunmeadow_protein_text),c.getColor(R.color.sunmeadow_carbs_text),c.getColor(R.color.sunmeadow_fat_text),c.getColor(R.color.sunmeadow_fiber_text))
}

// Decorative only. The activity draws the title and live diary values separately.
class MeadowHeader(c:Context,private val palette:Meadow):View(c){
    private val brush=Paint(Paint.ANTI_ALIAS_FLAG)
    private val sky=c.getColor(R.color.sunmeadow_sky)
    private val sun=c.getColor(R.color.sunmeadow_sun)
    private val cloud=c.getColor(R.color.sunmeadow_cloud)
    private val grass=c.getColor(R.color.sunmeadow_grass)
    private val hills=c.getColor(R.color.sunmeadow_hills)
    init{importantForAccessibility=IMPORTANT_FOR_ACCESSIBILITY_NO}
    override fun onMeasure(widthMeasureSpec:Int,heightMeasureSpec:Int){
        val w=MeasureSpec.getSize(widthMeasureSpec)
        setMeasuredDimension(w,w/3)
    }
    override fun onDraw(canvas:Canvas){
        canvas.save()
        canvas.scale(width/300f,height/100f)
        canvas.clipPath(Path().apply{addRoundRect(0f,0f,300f,100f,25f,25f,Path.Direction.CW)})
        canvas.drawColor(sky)
        fun dot(x:Float,y:Float,r:Float,color:Int){brush.color=color;canvas.drawCircle(x,y,r,brush)}
        dot(235f,38f,26f,sun)
        if(palette.night){
            dot(225f,30f,23f,sky)
            for(i in 1..15)dot((i*53%295).toFloat(),(i*19%45+4).toFloat(),if(i%3==0)2f else 1f,sun)
        }
        for(x in listOf(30f,141f,280f)){
            val y=if(x==141f)22f else 44f
            dot(x,y,13f,cloud);dot(x+14,y+4,10f,cloud)
            canvas.drawRoundRect(x-22,y+3,x+30,y+14,6f,6f,brush)
        }
        brush.color=grass
        canvas.drawPath(Path().apply{moveTo(0f,78f);quadTo(184f,31f,300f,64f);lineTo(300f,100f);lineTo(0f,100f);close()},brush)
        brush.color=if(palette.night)palette.focus else cloud
        for(x in listOf(80f,112f)){
            canvas.save();canvas.translate(x,if(x==80f)32f else 49f)
            if(x==112f)canvas.scale(.72f,.72f)
            canvas.drawRect(-2f,0f,2f,58f,brush)
            canvas.rotate(12f)
            repeat(3){canvas.drawPath(Path().apply{moveTo(0f,0f);lineTo(-3f,-7f);lineTo(0f,-26f);lineTo(2f,-6f);close()},brush);canvas.rotate(120f)}
            canvas.restore()
        }
        brush.color=hills
        canvas.drawPath(Path().apply{moveTo(0f,74f);cubicTo(100f,42f,185f,123f,300f,68f);lineTo(300f,100f);lineTo(0f,100f);close()},brush)
        if(palette.night)for(i in 1..8)dot(i*33f,(76+i*13%18).toFloat(),1.8f,sun)
        canvas.restore()
    }
}
