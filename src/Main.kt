package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.text.InputType
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.view.*
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.*
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import kotlin.concurrent.thread

fun EditText.str()=text.toString().trim()
private fun EditText.num(places:Int=0)=numericValue(str(),tag as? Double,places)
private fun EditText.draftText():String?=if(tag is Double)null else text.toString()
private fun EditText.bindNumber(original:Double?,places:Int=0):EditText=apply{
    // Use a numeric keyboard, but keep pasted text intact for validation, including <1 labels.
    setRawInputType(InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL)
    setSelectAllOnFocus(true)
    setText(original?.displayNumber(places).orEmpty())
    tag=original
    addTextChangedListener(object:android.text.TextWatcher{
        override fun beforeTextChanged(s:CharSequence?,start:Int,count:Int,after:Int){}
        override fun onTextChanged(s:CharSequence?,start:Int,before:Int,count:Int){tag=null}
        override fun afterTextChanged(s:android.text.Editable?){}
    })
}
val tabs=listOf("Diary","Add food","Weight","Settings")
val defaults=listOf("2800","185","335","80","30")

class Main:Activity(){
    override fun attachBaseContext(base:Context){super.attachBaseContext(base.themedBase())}
    private val palette by lazy { Meadow(this) }
    private val bg get()=palette.bg
    private val card get()=palette.card
    private val ink get()=palette.ink
    private val dim get()=palette.dim
    private val accent get()=palette.accent
    private val gold get()=palette.gold

    private fun buttonSkin(primary:Boolean=false,active:Boolean=false)=android.graphics.drawable.StateListDrawable().apply{
        val normal=if(primary)accent else if(active)palette.selected else palette.divider
        addState(intArrayOf(android.R.attr.state_pressed),shape(if(primary)palette.pressed else palette.selected,14))
        addState(intArrayOf(android.R.attr.state_focused),shape(normal,14).apply{setStroke(px(3),if(primary)palette.onAction else palette.focus)})
        addState(intArrayOf(),shape(normal,14))
    }
    // Only in memory across configuration changes. Never write drafts or account data to backups.
    private data class Editor(val food:Food,val quick:Boolean,val photo:Bitmap?,val scan:Label?,val source:String?,
        val values:List<String?>,val meal:String,val unit:Int,val expanded:Boolean,val log:Boolean,val scroll:Int)
    private class Draft {
        var editor:Editor?=null
        var goals:List<String?>?=null
        var layout:MacroLayout?=null
        var weight:String?=null
        var query=""
        var search:SearchUi?=null
        var section=0
        var scroll=0
        var pendingKey=""
        var lastUsda:UsdaStatus?=null
        var session:OffSession?=null
        var barcode:String?=null
    }
    private var activeSearch:SearchUi?=null
    private var restored:Draft?=null
    private var pageDraft:((Draft)->Unit)?=null
    private var editorDraft:(()->Editor)?=null
    private var barcodeDraft:(()->String)?=null
    override fun onRetainNonConfigurationInstance()=Draft().also{
        pageDraft?.invoke(it)
        macroDraft?.invoke(it)
        it.editor=editorDraft?.invoke()
        it.barcode=barcodeDraft?.invoke()
        it.session=account
        it.lastUsda=lastUsda
        it.scroll=(page.parent as? ScrollView)?.scrollY?:0
    } as Any
    lateinit var db:Diary
    lateinit var page:LinearLayout
    var day=LocalDate.now()
    var tab=0
    var meal="Breakfast"
    private val usda by lazy{UsdaKey(this)}
    private var lastUsda:UsdaStatus?=null
    private var loggedCount=0
    private var loggedKcal=0.0
    private var sessionDay=day
    private var refreshEntry:(()->Unit)?=null
    private lateinit var sessionSummary:TextView
    private fun updateSummary(){
        sessionSummary.text=if(loggedCount==0) "Log one or more foods" else "$loggedCount logged · ${loggedKcal.displayNumber()} kcal"
    }
    private fun hideKeyboard(view:View){
        getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(view.windowToken,0)
    }
    private fun EditText.finishTyping(search:(()->Unit)?=null){
        imeOptions=if(search==null) EditorInfo.IME_ACTION_DONE else EditorInfo.IME_ACTION_SEARCH
        setOnEditorActionListener { v,action,event ->
            val enter=event?.keyCode==KeyEvent.KEYCODE_ENTER || event?.keyCode==KeyEvent.KEYCODE_NUMPAD_ENTER
            if(!enter && action!=EditorInfo.IME_ACTION_SEARCH && action!=EditorInfo.IME_ACTION_DONE && action!=EditorInfo.IME_NULL) false
            else {
                if(event==null || (event.action==KeyEvent.ACTION_DOWN && event.repeatCount==0)){
                    hideKeyboard(v)
                    search?.invoke()
                }
                true
            }
        }
    }
    fun px(n:Int)=(n*resources.displayMetrics.density).toInt()
    fun shape(c:Int,r:Int=18)=GradientDrawable().apply{setColor(c);cornerRadius=px(r).toFloat()}
    fun stack(horizontal:Boolean=false)=LinearLayout(this).apply{
        orientation=if(horizontal)LinearLayout.HORIZONTAL else LinearLayout.VERTICAL
        if(horizontal)gravity=Gravity.CENTER_VERTICAL
    }
    fun LinearLayout.put(v:View,gap:Int=0,h:Int=-2){
        val row=orientation==LinearLayout.HORIZONTAL
        addView(v,LinearLayout.LayoutParams(if(row)0 else -1,h,if(row)1f else 0f).apply{
            if(row)leftMargin=px(if(childCount==0)0 else gap) else topMargin=px(gap)
        })
    }
    fun LinearLayout.row()=stack(true).also{put(it,5)}
    fun LinearLayout.panel()=stack().also{
        it.background=shape(card);it.setPadding(px(16),px(12),px(16),px(16));put(it,12)
    }
    fun LinearLayout.label(s:CharSequence,size:Int=15,c:Int=ink,bold:Boolean=false)=TextView(this@Main).also{
        it.text=s;it.textSize=size.toFloat();it.setTextColor(c)
        if(bold)it.setTypeface(Typeface.DEFAULT,Typeface.BOLD)
        put(it,5)
    }
    fun LinearLayout.action(s:String,primary:Boolean=false,run:()->Unit)=TextView(this@Main).also{
        it.text=s;it.setTextColor(if(primary)palette.onAction else ink);it.textSize=14f
        it.setTypeface(Typeface.DEFAULT,Typeface.BOLD);it.gravity=Gravity.CENTER
        it.background=buttonSkin(primary);it.minHeight=px(48)
        it.setPadding(px(5),px(7),px(5),px(7));it.isFocusable=true
        it.setOnClickListener{run()};put(it,7)
    }
    fun LinearLayout.field(hintText:String,s:String="",number:Boolean=true)=EditText(this@Main).also{
        if(number)it.inputType=InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL
        it.isSingleLine=true;it.hint=hintText;it.setText(s);it.setTextColor(ink);it.setHintTextColor(dim)
        it.finishTyping();it.setSelectAllOnFocus(number);it.minHeight=px(48);it.textSize=16f;put(it,4)
    }
    fun LinearLayout.numberRow(caption: String, hint: String, value: Double?): EditText {
        val row = stack(true)
        row.setPadding(px(12), px(3), px(12), px(3))
        put(row, 8)
        val title = row.label(caption, 15, ink, true)
        val input = row.field(hint, number=false).bindNumber(value).apply {
            id = View.generateViewId()
            background = null
            setPadding(0, 0, 0, 0)
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            setTextColor(ink)
            setHintTextColor(dim)
        }
        title.labelFor = input.id
        fun highlight(active: Boolean) {
            row.background = shape(if (active) palette.selected else bg, 12).apply {
                setStroke(px(if (active) 2 else 1), if (active) palette.focus else dim)
            }
            title.setTextColor(ink)
        }
        highlight(input.hasFocus())
        input.setOnFocusChangeListener { _, focused -> highlight(focused) }
        row.setOnClickListener {
            input.requestFocus()
            input.selectAll()
            getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                .showSoftInput(input, android.view.inputmethod.InputMethodManager.SHOW_IMPLICIT)
        }
        return input
    }
    fun nutrientCaption(i: Int) = names[i] + if (i == 0) " (kcal)" else " (g)"
    fun LinearLayout.choice(options:List<String>,selected:Int=0)=Spinner(this@Main).also{
        it.adapter=ArrayAdapter(this@Main,android.R.layout.simple_spinner_dropdown_item,options)
        it.setSelection(selected);it.minimumHeight=px(48);put(it,4)
    }
    fun toast(s:String)=Toast.makeText(this,s,Toast.LENGTH_LONG).show()
    fun confirm(msg:String,yes:String,run:()->Unit){
        AlertDialog.Builder(this).setMessage(msg).setNegativeButton("Cancel",null).setPositiveButton(yes){_,_->run()}.show()
    }
    override fun onCreate(state:Bundle?){
        super.onCreate(state)
        restored=lastNonConfigurationInstance as? Draft
        lastUsda=restored?.lastUsda
        account=restored?.session
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility=if(palette.night)0 else View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
        db=Diary(this)
        state?.let{pendingCode=it.getString("pendingCode").orEmpty();pendingName=it.getString("pendingName").orEmpty();day=LocalDate.parse(it.getString("day"));tab=it.getInt("tab");meal=it.getString("meal")?:meal}
        loggedCount=state?.getInt("loggedCount")?:0
        loggedKcal=state?.getDouble("loggedKcal")?:0.0
        sessionDay=day
        show(tab)
        restored?.let{ draft ->
            val scroll=page.parent as ScrollView
            scroll.post{scroll.scrollTo(0,draft.scroll)}
            draft.editor?.let{edit(it.food,it.quick,it.photo,it.scan,it.source)}
            if(draft.barcode!=null)barcodeMenu()
            if(draft.layout!=null)manageMacros()
        }
        restored=null
        checkUpdates(false)
    }
    override fun onSaveInstanceState(out:Bundle){
        out.putString("day",day.toString());out.putInt("tab",tab);out.putString("meal",meal)
        out.putString("pendingCode",pendingCode);out.putString("pendingName",pendingName)
        out.putInt("loggedCount",loggedCount);out.putDouble("loggedKcal",loggedKcal)
        super.onSaveInstanceState(out)
    }
    override fun onDestroy(){activeSearch?.onReady=null;db.close();super.onDestroy()}
    private var macroDraft:((Draft)->Unit)?=null
    fun show(index:Int=tab){
        currentFocus?.let{hideKeyboard(it)}
        if(index!=1 || tab!=1 || sessionDay!=day){loggedCount=0;loggedKcal=0.0;sessionDay=day}
        updateView=null
        activeSearch?.onReady=null
        activeSearch=null
        pageDraft=null
        refreshEntry=null
        tab=index
        val root=stack()
        root.setBackgroundColor(bg)
        root.setOnApplyWindowInsetsListener{v,w->
            @Suppress("DEPRECATION")
            v.setPadding(w.systemWindowInsetLeft,w.systemWindowInsetTop,w.systemWindowInsetRight,w.systemWindowInsetBottom)
            w
        }
        page=stack()
        page.setPadding(px(18),px(14),px(18),px(22))
        val scroller=ScrollView(this)
        scroller.addView(page)
        root.addView(scroller,LinearLayout.LayoutParams(-1,0,1f))
        val nav=stack(true)
        nav.setPadding(px(6),px(4),px(6),px(6))
        nav.setBackgroundColor(card)
        if(tab!=1)tabs.forEachIndexed{i,s->
            nav.action(if(i==3 && update!=null)"Settings •" else s){show(i)}.apply{
                background=buttonSkin(active=i==tab)
                setTextColor(if(i==tab)ink else dim)
                isSelected=i==tab
            }
        }
        if(tab==1){
            nav.setPadding(px(16),px(4),px(12),px(8))
            sessionSummary=nav.label("",14,ink,true)
            (sessionSummary.layoutParams as LinearLayout.LayoutParams).weight=2f
            sessionSummary.accessibilityLiveRegion=View.ACCESSIBILITY_LIVE_REGION_POLITE
            updateSummary()
            nav.action("Done",true){show(0)}
        }
        root.put(nav)
        setContentView(root)
        if(tab==0){
            page.put(MeadowHeader(this,palette))
        }else page.label(tabs[tab],28,ink,true)
        val history = if (tab == 2) db.weights() else emptyList()
        if (tab == 2) weightTrend(history)
        if(tab!=3 && tab!=1){
            val dates=page.row()
            val prev=dates.action("‹"){day=day.minusDays(1);show()}
            val current=dates.action(dateLabel()){
                DatePickerDialog(this,{_,y,m,d->day=LocalDate.of(y,m+1,d);show()},day.year,day.monthValue-1,day.dayOfMonth).show()
            }
            val next=dates.action("›"){day=day.plusDays(1);show()}
            prev.contentDescription="Previous day";next.contentDescription="Next day"
            prev.textSize=24f;next.textSize=24f
            (current.layoutParams as LinearLayout.LayoutParams).weight=4f
            current.setTextColor(accent)
            if(day!=LocalDate.now())page.action("Back to today"){day=LocalDate.now();show()}
        }
        when(tab){0->today();1->food();2->weight(history);3->settings()}
    }
    fun dateLabel():String{
        val today=LocalDate.now()
        val prefix=when(day){today->"Today";today.minusDays(1)->"Yesterday";today.plusDays(1)->"Tomorrow";else->day.format(DateTimeFormatter.ofPattern("EEE"))}
        return prefix+" · "+day.format(DateTimeFormatter.ofPattern(if(day.year==today.year)"MMM d" else "MMM d, yyyy"))
    }
    @Deprecated("Platform back navigation")
    override fun onBackPressed(){
        if(tab!=0)show(0) else super.onBackPressed()
    }
    private fun iconButton(f:Food):TextView = TextView(this).apply {
        textSize=27f
        gravity=Gravity.CENTER
        background=shape(bg,14)
        isFocusable=true
        fun renderIcon(){
            val icon=foodIcon(f.title,db.get(iconKey(f.title),""))
            text=icon.symbol
            contentDescription="Change icon for ${f.title}: ${icon.label}"
        }
        renderIcon()
        setOnClickListener {
            val icons=FoodIcon.values()
            val choices=icons.map { "${it.symbol}   ${it.label}" } + "Automatic"
            AlertDialog.Builder(this@Main).setTitle("Icon for ${f.title}")
                .setItems(choices.toTypedArray()){ _, i ->
                    db.chooseIcon(f.title,icons.getOrNull(i))
                    if(tab==0)show(0) else refreshEntry?.invoke()
                }.setNegativeButton("Cancel",null).show()
        }
    }
    fun LinearLayout.foodLine(f:Food,add:Boolean){
        val r=row()
        r.setPadding(0,px(9),0,px(9))
        r.addView(iconButton(f),LinearLayout.LayoutParams(px(48),px(48)))
        val desc=stack()
        r.put(desc,10)
        desc.label(f.title,16,ink,true)
        val ranges=mutableListOf<Triple<Int,Int,Int>>()
        val detail=SpannableString(f.entryLabel { i,start,end -> ranges.add(Triple(i,start,end)) })
        for((i,start,end) in ranges){
            detail.setSpan(ForegroundColorSpan(palette.labels[i]),start,end,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        desc.label(detail,13,dim)
        val right=r.label(f.value(0)!!.displayNumber()+" kcal   ›",14,palette.calories,true)
        right.gravity=Gravity.END
        right.layoutParams=LinearLayout.LayoutParams(-2,-2)
        right.setPadding(px(8),0,0,0)
        r.isFocusable=true
        r.setOnClickListener{ edit(if(add)f.copy(id=0,meal=meal) else f) }
        r.contentDescription=(if(add)"Add " else "Edit ")+f.title+", "+desc.getChildAt(1).let{(it as TextView).text}+", "+right.text
        put(View(this@Main).apply{setBackgroundColor(palette.divider)},0,px(1))
    }
    fun quick(){edit(Food("Quick calories",meal,1.0,1.0,2),true)}
    fun goal(i:Int)=db.get(names[i],defaults[i]).toDouble()
    private fun layoutPrefs()=macroLayout(db.get("order","1234"),db.get("fiber","true")=="true",
        db.get("visibleMacros","legacy").takeUnless{it=="legacy"})
    private fun manageMacros(){
        var layout=restored?.layout?:layoutPrefs()
        val untargeted=db.get("noTargets","")
        val form=stack().apply{setPadding(px(16),px(4),px(16),px(12))}
        val energy=form.numberRow("Calories (kcal)","Required",goal(0))
        val inputs=mutableMapOf(0 to energy)
        form.label("Check to show on the diary. Leave grams blank to track without a goal.",14,dim)
        val list=stack()
        form.put(list,6)
        val rows=mutableMapOf<Int,LinearLayout>()
        fun move(id:Int,to:Int){
            if(layout.order.indexOf(id)==to)return
            layout=layout.moved(id,to)
            val row=rows.getValue(id)
            list.removeView(row);list.addView(row,to)
        }
        for(i in layout.order){
            val line=list.row()
            rows[i]=line
            line.background=shape(bg,12)
            val check=CheckBox(this).apply{
                text=names[i];textSize=15f;setTextColor(ink);minHeight=px(48)
                isChecked=i in layout.enabled
                setOnCheckedChangeListener{_,on->layout=layout.copy(enabled=if(on)layout.enabled+i else layout.enabled-i)}
            }
            line.put(check)
            val amount=line.field("None",number=false).bindNumber(if(i.toString() in untargeted)null else goal(i))
            amount.contentDescription="${names[i]} goal in grams"
            amount.gravity=Gravity.END or Gravity.CENTER_VERTICAL
            amount.layoutParams=LinearLayout.LayoutParams(px(70),-2)
            inputs[i]=amount
            line.label("g",14,dim).layoutParams=LinearLayout.LayoutParams(px(16),-2)
            val handle=line.action("☰"){move(i,(layout.order.indexOf(i)+3)%4)}
            handle.layoutParams=LinearLayout.LayoutParams(px(48),px(48))
            handle.contentDescription="Move ${names[i]} up"
            handle.setOnLongClickListener{v->
                v.startDragAndDrop(ClipData.newPlainText("Reorder",""),View.DragShadowBuilder(v),i,0)
            }
            line.setOnDragListener{_,event->
                val id=event.localState as? Int ?: return@setOnDragListener false
                when(event.action){
                    DragEvent.ACTION_DRAG_ENTERED->line.background=shape(palette.selected,12)
                    DragEvent.ACTION_DRAG_ENDED,DragEvent.ACTION_DRAG_EXITED->line.background=shape(bg,12)
                    DragEvent.ACTION_DROP->move(id,layout.order.indexOf(i))
                }
                true
            }
        }
        form.label("Drag ☰ to reorder or tap it to move up. Hiding a counter keeps its goal and history.",13,dim)
        restored?.goals?.forEachIndexed{i,v->if(v!=null)inputs.getValue(i).setText(v)}
        val dialog=AlertDialog.Builder(this).setTitle("Macros & goals")
            .setView(ScrollView(this).apply{addView(form)}).setNegativeButton("Cancel",null)
            .setPositiveButton("Save",null).show()
        dialog.window?.setBackgroundDrawable(android.graphics.drawable.InsetDrawable(shape(card,22),px(8)))
        macroDraft={draft->draft.layout=layout;draft.goals=names.indices.map{inputs.getValue(it).draftText()}}
        dialog.setOnDismissListener{macroDraft=null}
        dialog.getButton(-2).setTextColor(dim)
        dialog.getButton(-1).setTextColor(accent)
        dialog.getButton(-1).setOnClickListener{
            val missing=mutableListOf<Int>()
            val goals=mutableMapOf<String,String>()
            for((id,input) in inputs){
                if(id!=0 && input.str().isEmpty()){missing.add(id);continue}
                val value=input.num()
                if(value==null || value<=0){
                    input.requestFocus();input.error="Enter a positive whole number";return@setOnClickListener
                }
                goals[names[id]]=value.toString().removeSuffix(".0")
            }
            db.transaction{
                goals.forEach{(name,value)->db.set(name,value)}
                db.set("noTargets",missing.joinToString(""))
                db.set("visibleMacros",layout.visible.joinToString(""))
                db.set("order",layout.order.joinToString(""))
                db.set("fiber",(4 in layout.enabled).toString())
            }
            dialog.dismiss()
            if(tab==0)show(0) else toast("Macros saved")
        }
    }
    fun LinearLayout.meter(consumed:Double,g:Double,c:Int){
        val track=object:View(this@Main){
            val paint=Paint(Paint.ANTI_ALIAS_FLAG)
            override fun onDraw(canvas:Canvas){
                val h=height.toFloat()
                paint.color=palette.divider
                canvas.drawRoundRect(0f,0f,width.toFloat(),h,h/2,h/2,paint)
                paint.color=c
                canvas.drawRoundRect(0f,0f,width*(consumed/g).coerceIn(0.0,1.0).toFloat(),h,h/2,h/2,paint)
            }
        }
        put(track,7,px(8))
    }
    private fun showContributors(entries:List<Food>, index:Int){
        val unit=if(index==0)"kcal" else "g"
        val items=contributors(entries,index)
        val missing=entries.count{it.value(index)==null}
        val body=stack().apply{setPadding(px(20),px(4),px(20),px(12))}
        body.label("${total(entries,index).displayNumber()} $unit logged · ${day.format(DateTimeFormatter.ofPattern("MMM d"))}",16,accent,true)
        if(items.isEmpty())body.label("No known contributions for this day.",15,dim)
        items.forEach{(title,value)->
            val line=body.row()
            val icon=foodIcon(title,db.get(iconKey(title),""))
            line.addView(TextView(this).apply{text=icon.symbol;textSize=22f;gravity=Gravity.CENTER},px(38),px(44))
            line.label(title,15,ink,true)
            line.label("${value.displayNumber()} $unit",16,palette.labels[index],true).apply{
                layoutParams=LinearLayout.LayoutParams(-2,-2)
                setPadding(px(10),0,0,0)
            }
            body.put(View(this).apply{setBackgroundColor(palette.divider)},4,px(1))
        }
        if(missing>0)body.label("Entries without ${names[index].lowercase()} data: $missing. Not counted.",13,dim)
        val dialog=AlertDialog.Builder(this).setTitle("${names[index]} by food")
            .setView(ScrollView(this).apply{addView(body)}).setPositiveButton("Done",null).show()
        dialog.window?.setBackgroundDrawable(android.graphics.drawable.InsetDrawable(shape(card,22),px(12)))
        dialog.getButton(-1).setTextColor(accent)
    }
    fun today(){
        val entries=db.foods(day)
        val kcal=total(entries,0)
        val left=goal(0)-kcal
        val target=goal(0)
        page.panel().apply{
            val hero=row()
            hero.isFocusable=true
            hero.setOnClickListener{showContributors(entries,0)}
            val summary=stack()
            hero.put(summary)
            summary.label(if(left>=0)"Calories left" else "Calories over goal",15,dim,true)
            summary.label(kotlin.math.abs(left).displayNumber(),38,if(left>=0)palette.calories else palette.error,true)
            summary.label(kcal.displayNumber()+" eaten of "+target.displayNumber()+" kcal",14,dim)
            hero.addView(object:View(this@Main){
                val brush=Paint(Paint.ANTI_ALIAS_FLAG)
                override fun onDraw(canvas:Canvas){
                    val d=width.toFloat()
                    val pct=(kcal/target).coerceIn(0.0,1.0).toFloat()
                    brush.style=Paint.Style.STROKE;brush.strokeCap=Paint.Cap.ROUND;brush.strokeWidth=px(8).toFloat()
                    brush.color=palette.divider
                    canvas.drawCircle(d/2,d/2,d/2-px(6),brush)
                    brush.color=if(left>=0)palette.calories else palette.error
                    val pad=px(6).toFloat()
                    if(pct>0)canvas.drawArc(pad,pad,d-pad,d-pad,-90f,360*pct,false,brush)
                    brush.style=Paint.Style.FILL;brush.textSize=px(17).toFloat();brush.textAlign=Paint.Align.CENTER
                    brush.typeface=Typeface.DEFAULT_BOLD
                    canvas.drawText(if(left<0)"Over" else "${(100*pct).toInt()}%",d/2,d/2-(brush.ascent()+brush.descent())/2,brush)
                }
            },px(80),px(80))
            // A small glyph with a full touch target, independent of the calorie summary.
            hero.addView(ImageButton(this@Main).apply{
                setImageResource(R.drawable.edit_macros)
                setColorFilter(dim)
                scaleType=ImageView.ScaleType.CENTER
                setPadding(0,0,0,0)
                background=android.graphics.drawable.RippleDrawable(
                    android.content.res.ColorStateList.valueOf(palette.pressed),null,shape(ink,24))
                contentDescription="Edit macros and goals"
                setOnClickListener{manageMacros()}
            },LinearLayout.LayoutParams(px(48),px(48)).apply{
                gravity=Gravity.TOP
                marginEnd=-px(12)
                topMargin=-px(10)
            })
            val noTargets=db.get("noTargets","")
            layoutPrefs().visible.chunked(2).forEach{pair->
                val line=row()
                pair.forEach{i->
                    val b=stack();line.put(b,14)
                    b.isFocusable=true
                    b.setOnClickListener{showContributors(entries,i)}
                    b.label(names[i]+"  ›",14,palette.labels[i],true)
                    val amount=total(entries,i)
                    val grams=if(i.toString() in noTargets)null else goal(i)
                    b.label(macroText(amount,grams),14)
                    if(grams!=null)b.meter(amount,grams,palette.fills[i])
                }
                if(pair.size==1)line.put(Space(this@Main),14,0)
            }
        }
        page.row().apply{action("+ Add food",true){show(1)};action("Quick calories"){quick()}}
        page.label("Meals",20,ink,true)
        val groups=entries.groupBy{it.meal}
        val meals=(standard+groups.keys).distinct()
        meals.forEach{group->
            val items=groups[group].orEmpty()
            if(items.isEmpty()){
                page.action("+  Add "+group.lowercase()){meal=group;show(1)}.apply{
                    gravity=Gravity.CENTER_VERTICAL;setPadding(px(16),0,0,0);background=shape(card);setTextColor(accent)
                }
            }else page.panel().apply{
                val header=row()
                header.label(group,18,ink,true)
                header.label(total(items,0).displayNumber()+" kcal",15,dim,true).gravity=Gravity.END
                items.forEach{foodLine(it,false)}
                action("+ Add to "+group){meal=group;show(1)}
            }
        }
        if(db.foods(day.minusDays(1)).isNotEmpty())page.action("Copy meals from "+day.minusDays(1).format(DateTimeFormatter.ofPattern("MMM d"))){
            val old=db.foods(day.minusDays(1))
            confirm("Add ${old.size} foods to ${dateLabel()}? Existing foods will stay.","Copy"){
                db.transaction{old.forEach{db.save(day,it.copy(id=0))}};show()
            }
        }
    }
    val standard=listOf("Breakfast","Lunch","Dinner","Snack")
    fun selectMeal(current:String,selected:(String)->Unit){
        val options=(standard+db.foods(day).map{it.meal}+current).distinct()
        AlertDialog.Builder(this).setTitle("Choose meal").setItems((options+"+ New meal").toTypedArray()){_,i->
            if(i<options.size)selected(options[i]) else {
                val name=EditText(this).apply{hint="Meal name";isSingleLine=true;finishTyping()}
                AlertDialog.Builder(this).setTitle("New meal").setView(name).setPositiveButton("Use meal"){_,_->if(name.str().isNotEmpty())selected(name.str())}.setNegativeButton("Cancel",null).show()
            }
        }.show()
    }
    val off=Off()
    var account:OffSession?=null
    var pendingCode=""
    var pendingName=""

    fun <T> task(title:String,failure:String,work:()->T,done:(T)->Unit){
        val dialog=AlertDialog.Builder(this).setTitle(title).setView(ProgressBar(this)).setCancelable(false).show()
        thread{
            val answer=runCatching{work()}
            runOnUiThread{
                if(isDestroyed || isFinishing)return@runOnUiThread
                dialog.dismiss()
                answer.onSuccess(done).onFailure{toast((it as? SignInFailure)?.notice?:failure)}
            }
        }
    }
    fun login(after:()->Unit){
        val form=stack()
        form.setPadding(px(18),px(8),px(18),0)
        form.label("Only needed to publish a product. Your password goes to Open Food Facts and is never saved. The session stays in memory.",14,dim)
        val name=form.field("OFF username (not email)","",false)
        val password=form.field("Password","",false)
        password.inputType=InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        password.isSaveEnabled=false
        password.importantForAutofill=View.IMPORTANT_FOR_AUTOFILL_NO
        val dialog=AlertDialog.Builder(this).setTitle("Open Food Facts").setView(form)
            .setNegativeButton("Cancel",null).setPositiveButton("Sign in",null).show()
        dialog.getButton(-1).setOnClickListener{
            val user=name.str()
            val secret=password.text.toString()
            if(user.isEmpty() || secret.isEmpty()){toast("Enter your username and password");return@setOnClickListener}
            if('@' in user){name.error="Use your OFF username, not your email address";return@setOnClickListener}
            password.text.clear();dialog.dismiss()
            task("Signing in…","Could not reach Open Food Facts or read its response. Try again later.",{off.login(user,secret)}){
                account=it;toast("Signed in as "+it.user);after()
            }
        }
    }
    fun barcodeMenu(){
        val form=stack()
        form.setPadding(px(20),0,px(20),0)
        form.label("Photograph the full barcode in focus. If it isn’t saved here, only the number goes to Open Food Facts.",14,dim)
        val digits=form.field("Or enter barcode digits",restored?.barcode.orEmpty())
        digits.inputType=InputType.TYPE_CLASS_NUMBER
        val d=AlertDialog.Builder(this).setTitle("Scan barcode").setView(form)
            .setPositiveButton("Camera"){_,_->takeLabel(32)}
            .setNeutralButton("Photo"){_,_->
                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply{
                    addCategory(Intent.CATEGORY_OPENABLE);type="image/*"
                },33)
            }.setNegativeButton("Look up",null).show()
        barcodeDraft={digits.text.toString()}
        d.setOnDismissListener{barcodeDraft=null}
        d.getButton(-2).setOnClickListener{
            val code=barcode(digits.str())
            if(code==null)digits.error="Check the full barcode and last digit"
            else {d.dismiss();lookupCode(code)}
        }
    }
    fun readBarcode(uri:android.net.Uri){
        task("Reading barcode…","Could not open the photo. Try entering the digits.",{
            try{
                val picture=applicationContext.photoBitmap(uri)
                val w=picture.width;val h=picture.height
                val pixels=IntArray(w*h)
                picture.getPixels(pixels,0,w,0,0,w,h);picture.recycle()
                decodeCode(pixels,w,h)
            }finally{if(uri==captureUri)capture().delete()}
        }){code->
            if(code==null){toast("No readable UPC or EAN. Retake or type the digits.");barcodeMenu()}
            else lookupCode(code)
        }
    }
    fun lookupCode(code:String){
        val saved=db.foods(null,true).find{it.code==code}
        if(saved!=null){toast("Found in My foods");edit(saved.copy(meal=meal,id=0));return}
        task("Checking Open Food Facts…","Could not check barcode.",{runCatching{off.find(code)}}){answer->
            val p=answer.getOrNull()
            val food=p?.food
            if(food!=null){edit(food.copy(meal=meal),source="Open Food Facts · per 100 g");return@task}
            val reason=when{
                answer.isFailure->"OFF unavailable. You can save this barcode offline and check again later."
                p==null->"No match on Open Food Facts. Add the nutrition from the package."
                else->"Found ${p.name}, but calories are missing. Enter the label locally."
            }
            AlertDialog.Builder(this).setTitle(code).setMessage(reason)
                .setPositiveButton("Scan label"){_,_->scanMenu(code,p?.name.orEmpty())}
                .setNeutralButton("Manual"){_,_->edit(Food(p?.name.orEmpty(),meal,code=code),source="Package label")}
                .setNegativeButton("Cancel",null).show()
        }
    }
    fun offer(f:Food){
        task("Checking for an existing product…","OFF unavailable. Your food is still saved locally.",{off.find(f.code)}){existing->
            if(existing!=null){toast("Already on Open Food Facts. No changes made.");return@task}
            if(account==null)login{review(f)} else review(f)
        }
    }
    fun review(f:Food){
        val session=account?:return
        val values=contribution(f)
        val details=buildString{
            append("Public contribution as "+session.user+"\n\n")
            append(f.title+"\nBarcode "+f.code+"\nPer "+values["serving_size"]+" serving\n")
            nutrients.forEachIndexed{i,k->
                val key="nutriment_"+k
                values[key]?.let{append(names[i]+": "+it+" "+values[key+"_unit"]+"\n")}
            }
            append("\nCheck the English product name, barcode and values against the package. Publish only data you verified. Photos, meals and your diary stay private.")
        }
        confirm(details,"Publish to OFF"){
            task("Publishing…","Publication unconfirmed. Check OFF before retrying.",{off.publish(f,session)}){
                toast(if(it)"Product submitted to Open Food Facts" else "Already on OFF. No changes made.")
            }
        }
    }
    fun scanMenu(code:String="",name:String=""){
        pendingCode=code;pendingName=name
        AlertDialog.Builder(this).setTitle("Scan nutrition label")
            .setMessage("Fill the frame with one English nutrition panel. Include the serving weight and calories. Keep it upright and avoid glare. Photos are read on this device.")
            .setPositiveButton("Camera"){_,_->takeLabel()}
            .setNeutralButton("Choose photo"){_,_->
                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply{
                    addCategory(Intent.CATEGORY_OPENABLE);type="image/*"
                },31)
            }.setNegativeButton("Cancel",null).show()
    }
    fun takeLabel(request:Int=30){
        runCatching{
            capture().delete()
            startActivityForResult(Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE).apply{
                putExtra(android.provider.MediaStore.EXTRA_OUTPUT,captureUri)
                clipData=ClipData.newRawUri("Nutrition label",captureUri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            },request)
        }.onFailure{toast("Camera unavailable. Choose a photo instead.")}
    }
    fun recognize(uri:android.net.Uri){
        val spinner=AlertDialog.Builder(this).setTitle("Reading nutrition label…")
            .setView(ProgressBar(this)).setNegativeButton("Cancel",null).show()
        thread{
            val result=runCatching{applicationContext.readLabel(uri)}
            if(uri==captureUri)capture().delete()
            runOnUiThread{
                if(isDestroyed || isFinishing || !spinner.isShowing)return@runOnUiThread
                spinner.dismiss()
                result.onSuccess{(picture,text)->
                    val label=parseLabel(text)
                    edit(Food(pendingName,meal,label.grams?:0.0,1.0,2,label.values,code=pendingCode),photo=picture,scan=label)
                }.onFailure{
                    AlertDialog.Builder(this).setMessage("Couldn’t read this photo. Try a clear close-up of the label.")
                        .setPositiveButton("Try again"){_,_->scanMenu(pendingCode,pendingName)}
                        .setNegativeButton("Enter manually"){_,_->edit(Food(pendingName,meal,code=pendingCode),source="Package label")}.show()
                }
            }
        }
    }
    fun edit(f:Food,quick:Boolean=false,photo:Bitmap?=null,scan:Label?=null,source:String?=null){
        val saving=scan!=null || source!=null
        val form=stack()
        form.setPadding(px(18),px(4),px(18),px(14))
        if(f.code.isNotEmpty())form.label((source?:"Barcode")+"  ·  "+f.code,14,accent,true)
        if(photo!=null && scan!=null){
            val warning=when{
                scan.ambiguous->"Multiple columns detected. Enter values for one column below."
                scan.values.all{it==null}->"No values recognized. Retake the photo or fill in the fields."
                scan.grams==null->"Check values and enter the missing serving weight in grams."
                else->"Check the serving weight and each number against the photo before saving."
            }
            form.label(warning,15,gold,true)
            val picture=ImageView(this).apply{
                setImageBitmap(photo);adjustViewBounds=true;maxHeight=px(170)
                contentDescription="Nutrition label. Tap to enlarge."
                setOnClickListener{maxHeight=if(maxHeight==px(170))px(1600) else px(170);requestLayout()}
            }
            form.put(picture,8)
            form.action("Retake or choose another photo"){
                (form.tag as? AlertDialog)?.dismiss();scanMenu(f.code,f.title)
            }
        }
        var selected=f.meal
        val picker=form.action("Meal   ·   $selected   ▾"){}
        picker.setOnClickListener{selectMeal(selected){selected=it;picker.text="Meal   ·   $it   ▾"}}
        val titleLabel=form.label("Food name",14,dim)
        val title=form.field("e.g. Brown rice",f.title,false)
        val portion=form.label("Amount eaten",15,accent,true)
        val amountRow=form.row()
        val qty=amountRow.field("Amount",number=false).bindNumber(f.amount,if(f.unit==0)0 else 2)
        val unit=amountRow.choice(listOf("grams","ounces","servings"),f.unit)
        val preview=form.label("",15,palette.calories,true)
        val details=stack()
        val volume=f.base==0.0 && f.unit==2 && !saving && !quick
        val simple=f.values[0]!=null && !quick && !saving && !volume
        var toggleDetails:View?=null
        if(simple){
            val toggle=form.action("Edit nutrition facts  ▾"){}
            toggleDetails=toggle
            details.visibility=View.GONE
            toggle.setOnClickListener{
                val open=details.visibility!=View.VISIBLE
                details.visibility=if(open)View.VISIBLE else View.GONE
                toggle.text=if(open)"Hide nutrition facts  ▴" else "Edit nutrition facts  ▾"
            }
        }
        form.put(details)
        val info=details.label("Label values per serving",17,ink,true)
        val help=details.label("Enter the grams and calories for one serving. Other nutrients are optional.",13,dim)
        val basis=details.numberRow("Serving weight (g)", "Grams",
            f.base.takeIf{it>0})
        if(volume){
            portion.text="Amount eaten · 1 serving = 100 mL"
            help.text="Enter the measured weight of 100 mL in grams. Do not assume 100 g. If unknown, cancel."
        }
        if(f.values.any{it!=null && it%1.0!=0.0} || f.base%1.0!=0.0)
            help.text=help.text.toString()+" Unedited values keep their full precision."
        if(quick)listOf(titleLabel,title,portion,amountRow,info,help,basis.parent as View,preview).forEach{it.visibility=View.GONE}
        val fields=names.indices.map { i ->
            if (!quick || i == 0) {
                details.numberRow(nutrientCaption(i), if (i == 0) "Required" else "Optional",
                    f.values[i])
            } else null
        }
        fun amountValue():Double? {
            val selectedUnit=unit.selectedItemPosition
            val places=if(selectedUnit==0)0 else 2
            if(selectedUnit!=f.unit && qty.tag is Double) {
                // Never reinterpret a hidden fraction as another unit.
                if(qty.str().toDoubleOrNull()!=f.amount) return null
                return numericValue(qty.str(),null,places)
            }
            return qty.num(places)
        }
        fun update(){
            val amount=amountValue()?:0.0
            val base=basis.num()?:0.0
            val kcal=fields[0]?.num()
            val u=unit.selectedItemPosition
            preview.text=if(amount>0 && base>0 && kcal!=null && u in 0..2){
                Food("",base=base,amount=amount,unit=u,values=fields.map{it?.num()}).macroPreview()
            }else if(volume) "Enter the weight of 100 mL below" else "Enter the portion and label calories"
        }
        val listener=object:android.text.TextWatcher{
            override fun onTextChanged(s:CharSequence?,start:Int,before:Int,count:Int){update()}
            override fun beforeTextChanged(s:CharSequence?,start:Int,count:Int,after:Int){}
            override fun afterTextChanged(s:android.text.Editable?){}
        }
        (listOf(qty,basis)+fields.filterNotNull()).forEach{it.addTextChangedListener(listener);it.setSelectAllOnFocus(true)}
        unit.onItemSelectedListener=object:AdapterView.OnItemSelectedListener{
            override fun onItemSelected(p:AdapterView<*>?,v:View?,i:Int,id:Long){update()}
            override fun onNothingSelected(p:AdapterView<*>?){}
        }
        update()
        val heading=when{source=="Manual entry"->"Save to My foods";source!=null->"Check product";scan!=null->"Check label";quick->"Quick calories";f.id!=0L->"Edit food";else->"Add food"}
        val logNow=CheckBox(this).apply{text="Also log this portion in the diary";isChecked=true}
        if(saving)form.addView(logNow,1)
        val dialog=AlertDialog.Builder(this).setTitle(heading+" · "+day.format(DateTimeFormatter.ofPattern("MMM d")))
            .setView(ScrollView(this).apply{addView(form)}).setNegativeButton("Cancel",null)
            .setPositiveButton(if(saving)"Save food" else if(f.id==0L)"Log" else "Save",null).apply{if(f.id!=0L)setNeutralButton("Delete",null)}.show()
        dialog.window?.setBackgroundDrawable(android.graphics.drawable.InsetDrawable(shape(card,22),px(12)))
        listOf(-1,-2,-3).forEach{dialog.getButton(it)?.setTextColor(if(it == -1)accent else dim)}
        form.tag=dialog
        val inputs=listOfNotNull(title,qty,basis)+fields.filterNotNull()
        val scroll=form.parent as ScrollView
        restored?.editor?.let{ draft ->
            inputs.zip(draft.values).forEach{(input,text)->if(text!=null)input.setText(text)}
            unit.setSelection(draft.unit);selected=draft.meal;picker.text="Meal   ·   $selected   ▾"
            if(simple && draft.expanded)toggleDetails?.performClick()
            logNow.isChecked=draft.log
            scroll.post{scroll.scrollTo(0,draft.scroll)}
        }
        editorDraft={Editor(f,quick,photo,scan,source,inputs.map{it.draftText()},selected,
            unit.selectedItemPosition,details.visibility==View.VISIBLE,logNow.isChecked,scroll.scrollY)}
        dialog.setOnDismissListener{editorDraft=null}
        if(quick){
            fields[0]?.requestFocus()
            dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE)
        }else if(f.id!=0L && restored?.editor==null){
            // Only a freshly opened diary edit, never a restored draft or new food.
            qty.requestFocus()
            qty.selectAll()
            dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE or
                WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        }
        dialog.getButton(-1).setOnClickListener{
            hideKeyboard(form)
            fun invalid(input:EditText,message:String){
                details.visibility=View.VISIBLE
                input.requestFocus();input.error=message
            }
            if(title.str().isEmpty())return@setOnClickListener invalid(title,"Name this food")
            val a=amountValue()?:0.0
            val b=basis.num()?:0.0
            if(a<=0)return@setOnClickListener invalid(qty,if(unit.selectedItemPosition==0)"Enter a positive whole number of grams" else "Enter an amount with up to two decimals")
            if(b<=0)return@setOnClickListener invalid(basis,"Enter whole grams per serving")
            fields.forEachIndexed{i,v->if(v!=null && (i==0 || v.str().isNotEmpty()) && v.num()==null)
                return@setOnClickListener invalid(v,"Enter a whole number of zero or more")}
            val item=Food(title.str(),selected,b,a,unit.selectedItemPosition,fields.map{it?.num()},f.id,f.code)
            if(names.indices.any{item.value(it)?.isFinite()==false}){toast("Portion too large");return@setOnClickListener}
            if(saving && db.foods(null,true).any{it.title.equals(item.title,true) && it.code.isNotEmpty() && it.code!=item.code}){
                return@setOnClickListener invalid(title,"Another barcode uses this name. Include the brand or package size.")
            }
            fun commit(){
                db.transaction{
                    if(saving)db.save(day,item.copy(amount=1.0,unit=2),true)
                    if(logNow.isChecked)db.save(day,item)
                }
                meal=item.meal;dialog.dismiss()
                if(saving)toast(if(logNow.isChecked)"Saved and logged" else "Saved to My foods")
                if(tab==1 && f.id==0L){
                    if(logNow.isChecked){
                        activeSearch?.apply{remember(item);onReady?.invoke()}
                        loggedCount++
                        loggedKcal+=item.value(0)!!
                        updateSummary()
                    }
                    refreshEntry?.invoke()
                }else show(if(logNow.isChecked)0 else 1)
                if(saving && item.code.isNotEmpty() && source?.startsWith("Open Food Facts")!=true){
                    AlertDialog.Builder(this).setTitle("Saved on this phone")
                        .setMessage("Optionally check whether this food can be added to Open Food Facts. You’ll review the public details before publishing.")
                        .setNegativeButton("Keep local",null).setPositiveButton("Review contribution"){_,_->offer(item)}.show()
                }
            }
            if(saving && db.foods(null,true).any{it.title.equals(item.title,true) || (item.code.isNotEmpty() && it.code==item.code)})
                confirm("Replace the saved food named ${item.title}? Earlier diary entries stay unchanged.","Replace"){commit()}
            else commit()
        }
        if(f.id!=0L)dialog.getButton(-3).setOnClickListener{
            confirm("Remove ${f.title} from $day?","Delete"){
                db.writableDatabase.delete("foods","id=?",arrayOf(f.id.toString()));dialog.dismiss();show(0)
            }
        }
    }
    fun food(){
        val context=page.row()
        context.action(dateLabel()){
            DatePickerDialog(this,{_,y,m,d->day=LocalDate.of(y,m+1,d);show()},day.year,day.monthValue-1,day.dayOfMonth).show()
        }.apply{setTextColor(accent);background=shape(card,12)}
        val picker=context.action("$meal  ▾"){}
        picker.setOnClickListener{selectMeal(meal){meal=it;picker.text="$meal  ▾"}}
        page.label("Add directly",14,dim,true)
        page.row().apply{
            action("Manual entry"){edit(Food("",meal),source="Manual entry")}
            action("Quick calories"){quick()}
            action("Scan"){AlertDialog.Builder(this@Main).setTitle("Scan a package")
                .setItems(arrayOf("Scan barcode","Scan nutrition label")){_,i->if(i==0)barcodeMenu() else scanMenu()}.show()}
        }
        page.label("Choose a food",18,ink,true).apply{setPadding(0,px(12),0,0)}
        val mode=page.row()
        val search=page.panel()
        val history=page.panel()
        val foods=page.panel()
        val online=mode.action("Online"){}
        val local=mode.action("Recent"){}
        val library=mode.action("My foods"){}
        val line=search.row()
        val query=line.field("Food or brand",restored?.query.orEmpty(),false).apply{setSelectAllOnFocus(true)}
        (query.layoutParams as LinearLayout.LayoutParams).weight=2f
        val button=line.action("Search",true){}
        val ui=restored?.search?:SearchUi()
        activeSearch=ui
        val provider=search.choice(listOf("All sources","USDA FoodData Central","Open Food Facts"),ui.filter)
        val results=stack()
        var section=0
        fun switch(index:Int){
            section=index
            hideKeyboard(query)
            listOf(search,history,foods).forEachIndexed{i,panel->panel.visibility=if(i==index)View.VISIBLE else View.GONE}
            listOf(online,local,library).forEachIndexed{i,v->
                val active=i==index
                v.setTextColor(if(active)ink else dim)
                v.background=buttonSkin(active=active)
                v.isSelected=active
            }
        }
        refreshEntry={
            picker.text="$meal  ▾"
            foods.removeAllViews()
            val saved=db.foods(null,true)
            if(saved.isEmpty())foods.label("Use Manual entry or Scan to save a food here.",15,dim)
            saved.forEach{item->
                foods.action(item.title+" · "+item.values[0]!!.displayNumber()+" kcal / "+item.base.displayNumber()+" g"){
                    edit(item.copy(meal=meal,id=0))
                }
                if(item.code.isNotEmpty())foods.action("Check OFF / contribute · "+item.code){offer(item)}
                foods.action("Remove"){confirm("Remove ${item.title} from My foods? The diary will stay unchanged.","Remove"){
                    db.writableDatabase.delete("library","title=?",arrayOf(item.title));refreshEntry?.invoke()
                }}
            }
            history.removeAllViews()
            fun loadRecent(offset:Int){
                val recent=db.foods(null,recentOffset=offset)
                if(recent.isEmpty() && offset==0)history.label("Foods you log will appear here.",15,dim)
                recent.take(25).forEach{history.foodLine(it,true)}
                if(recent.size>25)history.action("Show older foods"){
                    history.removeViewAt(history.childCount-1)
                    loadRecent(offset+25)
                }
            }
            loadRecent(0)
        }
        refreshEntry?.invoke()
        local.setOnClickListener{switch(1)}
        library.setOnClickListener{switch(2)}
        online.setOnClickListener{switch(0)}
        fun choose(candidate:Candidate){
            fun open(unit:String){candidate.forDiary(meal,unit)?.let{edit(it)}}
            if(candidate.basis!="?")return open(candidate.basis)
            AlertDialog.Builder(this).setTitle("Check the package label")
                .setMessage("${candidate.food.title}\nOpen Food Facts did not specify the basis. Which matches these values?")
                .setPositiveButton("Per 100 g"){_,_->open("g")}
                .setNeutralButton("Per 100 mL"){_,_->open("mL")}
                .setNegativeButton("Cancel",null).show()
        }
        fun render(){
            button.isEnabled=!ui.loading
            button.text=if(ui.loading)"…" else "Search"
            results.removeAllViews()
            ui.warnings.forEach{results.label(it,14,palette.error)}
            val groups=ui.groups?:return
            if(groups.isEmpty()){
                if(ui.warnings.isEmpty())results.label("No matches with calories. Try another name.")
                return
            }
            results.label("Expand a group, then choose a label. Nutrition can vary.",13,dim)
            groups.forEach{group->
                val grouped=group.alternatives.isNotEmpty()
                if(grouped)results.action(ui.heading(group)){ui.toggle(group);render()}.apply{
                    setTextColor(accent)
                    gravity=Gravity.START or Gravity.CENTER_VERTICAL
                }
                ui.visible(group).forEach{item->
                    results.action(ui.listing(item)){choose(item)}.apply{
                        gravity=Gravity.START or Gravity.CENTER_VERTICAL
                        setPadding(px(if(grouped)24 else 12),px(10),px(12),px(10))
                    }
                }
            }
        }
        ui.onReady={ui.lastUsda?.let{lastUsda=it};render()}
        render()
        switch(restored?.section?:0)
        pageDraft={d->
            d.query=query.text.toString();d.search=ui;d.section=section
        }
        query.addTextChangedListener(object:android.text.TextWatcher{
            override fun beforeTextChanged(s:CharSequence?,start:Int,count:Int,after:Int){}
            override fun onTextChanged(s:CharSequence?,start:Int,before:Int,count:Int){
                ui.changed(ui.filter);render()
            }
            override fun afterTextChanged(s:android.text.Editable?){}
        })
        provider.onItemSelectedListener=object:AdapterView.OnItemSelectedListener{
            override fun onItemSelected(p:AdapterView<*>?,v:View?,i:Int,id:Long){
                if(i!=ui.filter){ui.changed(i);render()}
            }
            override fun onNothingSelected(p:AdapterView<*>?){}
        }
        query.finishTyping{if(button.isEnabled)button.performClick()}
        button.setOnClickListener{
            hideKeyboard(query)
            val q=query.str()
            if(q.length<2){toast("Type at least two characters");return@setOnClickListener}
            val filter=provider.selectedItemPosition
            val diary=db.foods(null) // Active diary, newest IDs first; never sent to providers.
            if(filter!=ui.filter)ui.changed(filter)
            val request=ui.start()
            render()
            thread {
                val (groups,batch)=try{
                    val found=searchSaved(q,filter){usda.read()}
                    rankFoods(q,found.items,diary) to found
                }catch(_:Exception){
                    emptyList<FoodGroup>() to SearchBatch(emptyList(),listOf("Search unavailable. Check your connection and try again."))
                }
                // Match against local history only after providers return. Never send diary data.
                val matches=runCatching{Diary(applicationContext).use{it.matchingHistory(batch.items)}}.getOrDefault(diary)
                runOnUiThread{ui.finish(request,groups,batch.warnings,batch.usdaStatus,matches)}
            }
        }
        search.put(results)
        search.label("Open Food Facts (ODbL) and USDA FoodData Central. Check portions against the label.",12,dim)
    }
    fun weightTrend(history: List<Pair<LocalDate, Double>>) {
        val today = LocalDate.now()
        val points = recentWeights(history, today)
        val rate = weeklyChange(points)
        val summary = when {
            rate == null -> "No average yet"
            kotlin.math.abs(rate) < 0.005 -> "Stable · 0 lb/wk"
            rate < 0 -> "Avg loss\n${(-rate).pretty()} lb/wk"
            else -> "Avg gain\n${rate.pretty()} lb/wk"
        }
        page.panel().apply {
            row().apply {
                label("30-day trend", 17, ink, true)
                label(summary, 15, accent, true).gravity = Gravity.END
            }
            if (points.isNotEmpty()) put(WeightChart(this@Main, points, today, palette), 8, px(150))
            if (rate == null) label(if (points.isEmpty())
                "Log a weight to start your chart." else
                "Log another day to see your weekly average.", 14, dim)
        }
    }
    fun weight(history: List<Pair<LocalDate, Double>>){
        val current=history.find{it.first==day}
        val form=page.panel()
        form.label("Weight in pounds",16,accent,true)
        val input=form.field("lb",number=false).bindNumber(current?.second,2)
        restored?.weight?.let{input.setText(it)}
        pageDraft={it.weight=input.draftText()}
        form.action(if(current==null)"Save weight" else "Update weight",true){
            val w=input.num(2)
            if(w==null || w<=0)toast("Enter a positive weight with up to two decimals")
            else {db.writableDatabase.execSQL("REPLACE INTO weights VALUES(?,?)",arrayOf(day.toString(),w));show()}
        }
        if(current!=null)form.action("Remove weigh-in"){confirm("Delete weight for $day?","Delete"){
            db.writableDatabase.delete("weights","day=?",arrayOf(day.toString()));show()
        }}
        if(history.size>=2){
            val points=history.take(30).reversed()
            val change=page.panel()
            val diff=points.last().second-points.first().second
            change.label("${if(diff>0)"+" else ""}${diff.pretty()} lb  ·  last ${points.size} entries",17,accent,true)
            change.label("${points.first().first}   →   ${points.last().first}",13,dim)
        }
        page.label("History",18,ink,true)
        history.forEach{(date,w)->page.action("$date     ·     ${w.pretty()} lb"){day=date;show()}}
    }
    private var update:Update?=null
    private var checking=false
    private var updateStatus="Check for a newer build on GitHub."
    private var updateView:(()->Unit)?=null
    private val installed by lazy{packageManager.getPackageInfo(packageName,0)}
    private fun checkUpdates(manual:Boolean){
        if(checking)return
        checking=true;updateStatus="Checking GitHub…";updateView?.invoke()
        thread{
            val answer=runCatching{discover(installed.code().toInt())}
            runOnUiThread{
                if(isDestroyed || isFinishing)return@runOnUiThread
                checking=false
                update=answer.getOrNull()
                updateStatus=when{
                    answer.exceptionOrNull() is java.io.FileNotFoundException->"No Mark II release published yet."
                    answer.isFailure->"Could not check GitHub. Try again later."
                    update==null->"No newer build available."
                    else->"Build ${update!!.code} available."
                }
                updateView?.invoke()
                if(!manual && update!=null && tab!=3 && hasWindowFocus())toast("Update available in Settings")
            }
        }
    }
    private fun checkpoint()=android.util.AtomicFile(java.io.File(noBackupFilesDir,"before-update.json"))
    private fun prepareInstaller(item:Update):Intent {
        val intent=verifiedInstaller(item)
        val data=Diary(applicationContext).use { diary ->
            var json=""
            diary.transaction { json=diary.backup() }
            json.toByteArray()
        }
        val file=checkpoint()
        val output=file.startWrite()
        try { output.write(data);file.finishWrite(output) }
        catch(e:Exception){file.failWrite(output);throw e}
        check(file.readFully().contentEquals(data))
        return intent
    }
    private fun installUpdate(item:Update){
        if(!packageManager.canRequestPackageInstalls()){
            confirm("Allow MacroTracker II to install updates, then return and tap Download again.","Open settings"){
                runCatching{startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,android.net.Uri.parse("package:$packageName")))}
                    .onFailure{toast("Open Android settings and allow installs from MacroTracker II.")}
            }
            return
        }
        task("Preparing update…","Could not prepare the update. Nothing was installed.",{prepareInstaller(item)}){intent->
            runCatching{startActivity(intent)}.onFailure{toast("Could not open the Android installer. Retry from Settings.")}
        }
    }
    fun settings(){
        page.panel().apply{
            label("Appearance",18,ink,true)
            label(if(palette.night)"Moonmeadow" else "Sunmeadow",14,dim)
            val options=row()
            val current=mode()
            listOf("System","Light","Dark").forEach{choice->
                val active=choice==current
                options.action(choice){
                    if(!active){
                        if(appearance().edit().putString("mode",choice).commit())recreate()
                        else toast("Could not save appearance")
                    }
                }.apply{
                    isSelected=active
                    background=buttonSkin(active=active)
                    setTextColor(ink)
                }
            }
        }
        page.panel().apply{
            label("Updates  ·  ${installed.versionName}",17,ink,true)
            val status=label(updateStatus,14,dim)
            val download=action("Download update",true){update?.let{installUpdate(it)}}
            val check=action("Check for updates"){checkUpdates(true)}
            updateView={
                status.text=updateStatus;check.isEnabled=!checking
                download.visibility=if(update!=null && !checking)View.VISIBLE else View.GONE
            }
            updateView?.invoke()
        }
        page.panel().apply{
            label("Open Food Facts",18,ink,true)
            val user=account?.user
            if(user==null){
                label("Search and scan without an account. Sign in to contribute missing products.",14,dim)
                action("Sign in to OFF"){login{show()}}
            }else{
                label("Signed in as "+user,15,ink)
                action("Sign out on this device"){account=null;show()}
            }
        }
        page.action("Macros & goals  ›"){manageMacros()}
        page.panel().apply{
            label("USDA FoodData Central",17,ink,true)
            fun status()=when{
                !usda.hasSavedKey()->"No USDA key saved. Optional for Open Food Facts."
                else->lastUsda?.message ?: "Key saved securely on this device. Search to check the connection."
            }
            val notice=label(status(),14,dim)
            val key=field("Enter or replace key",restored?.pendingKey.orEmpty(),false)
            pageDraft={d->
                d.pendingKey=key.text.toString()
            }
            key.inputType=InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            key.isSaveEnabled=false
            key.importantForAutofill=View.IMPORTANT_FOR_AUTOFILL_NO
            fun store(value:String){
                hideKeyboard(key)
                runCatching{if(value.isEmpty())usda.remove() else usda.save(value)}.onSuccess{
                    lastUsda=null;key.text.clear();notice.text=status()
                    toast(if(value.isEmpty())"USDA key removed" else "USDA key saved")
                }.onFailure{toast("Could not change the saved key. Please retry.")}
            }
            row().apply{
                action("Save key",true){if(key.str().isEmpty())toast("Enter a key first") else store(key.str())}
                action("Remove key"){confirm("Remove the saved USDA key?","Remove"){store("")}}
            }
        }
        page.panel().apply{
            label("Local data",18,ink,true)
            label("Backups include your diary, recent foods, My foods, icons, weights and goals. Save privately. Uninstalling removes local copies.",14,dim)
            action("Export backup"){document(true)}
            if(checkpoint().baseFile.exists())action("Export pre-update backup"){document(true,true)}
            action("Restore Mark II backup"){document(false)}
        }
    }
    fun document(export:Boolean,previous:Boolean=false){
        val intent=Intent(if(export)Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
        intent.addCategory(Intent.CATEGORY_OPENABLE)
        intent.type=if(export)"application/json" else "*/*"
        if(export)intent.putExtra(Intent.EXTRA_TITLE,"MacroTracker-II-${if(previous)"before-update-" else ""}${LocalDate.now()}.json")
        startActivityForResult(intent,if(previous)12 else if(export)10 else 11)
    }
    override fun onActivityResult(code:Int,result:Int,data:Intent?){
        super.onActivityResult(code,result,data)
        if(code==30 || code==32){
            revokeUriPermission(captureUri,Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if(result!=RESULT_OK)capture().delete() else if(code==32)readBarcode(captureUri) else recognize(captureUri)
            return
        }
        if(result!=RESULT_OK)return
        val uri=data?.data?:return
        if(code==33){readBarcode(uri);return}
        if(code==31){recognize(uri);return}
        if(code==10 || code==12){
            runCatching{requireNotNull(contentResolver.openOutputStream(uri,"wt")).bufferedWriter().use{it.write(if(code==12)String(checkpoint().readFully()) else db.backup())}}
                .onSuccess{toast("Backup saved")}.onFailure{toast("Could not write backup")}
        } else if(code==11)confirm("Replace diary, weights, goals and any saved foods included in this backup? Export a backup first.","Restore"){
            runCatching{db.restore(requireNotNull(contentResolver.openInputStream(uri)).bufferedReader().use{it.readText()})}
                .onSuccess{toast("Restored");show(0)}.onFailure{toast("Restore failed. Diary unchanged.")}
        }
    }
}
