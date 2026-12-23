package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.text.InputType
import android.view.*
import android.widget.*
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.concurrent.thread

fun Double.pretty()=String.format(Locale.US,"%.2f",this).trimEnd('0').trimEnd('.')
fun EditText.str()=text.toString().trim()
fun EditText.num()=str().replace(',','.').toDoubleOrNull()?.takeIf{it.isFinite() && it>=0}
fun color(s:String)=Color.parseColor("#"+s)
val bg=color("0B1922")
val card=color("142B36")
val soft=color("213E49")
val ink=color("F3F9F6")
val dim=color("ABC6CE")
val mint=color("83E6BF")
val gold=color("FFCE80")
val colors=listOf(mint,color("90D6FF"),gold,color("FFAB9C"),color("CBBAFF"))
val tabs=listOf("Today","Food","Weight","Settings")
val defaults=listOf("2800","185","335","80","30")

class Main:Activity(){
    lateinit var db:Diary
    lateinit var page:LinearLayout
    var day=LocalDate.now()
    var tab=0
    var meal="Breakfast"
    var apiKey=""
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
    fun LinearLayout.label(s:String,size:Int=15,c:Int=ink,bold:Boolean=false)=TextView(this@Main).also{
        it.text=s;it.textSize=size.toFloat();it.setTextColor(c)
        if(bold)it.setTypeface(Typeface.DEFAULT,Typeface.BOLD)
        put(it,5)
    }
    fun LinearLayout.action(s:String,primary:Boolean=false,run:()->Unit)=TextView(this@Main).also{
        it.text=s;it.setTextColor(if(primary)bg else ink);it.textSize=14f
        it.setTypeface(Typeface.DEFAULT,Typeface.BOLD);it.gravity=Gravity.CENTER
        it.background=shape(if(primary)mint else soft,14);it.minHeight=px(48)
        it.setPadding(px(5),px(7),px(5),px(7));it.isFocusable=true
        it.setOnClickListener{run()};put(it,7)
    }
    fun LinearLayout.field(hintText:String,s:String="",number:Boolean=true)=EditText(this@Main).also{
        if(number)it.inputType=InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL
        it.isSingleLine=true;it.hint=hintText;it.setText(s);it.setTextColor(ink);it.setHintTextColor(dim)
        it.minHeight=px(48);it.textSize=16f;put(it,4)
    }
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
        db=Diary(this)
        state?.let{day=LocalDate.parse(it.getString("day"));tab=it.getInt("tab");meal=it.getString("meal")?:meal}
        show(tab)
    }
    override fun onSaveInstanceState(out:Bundle){
        out.putString("day",day.toString());out.putInt("tab",tab);out.putString("meal",meal)
        super.onSaveInstanceState(out)
    }
    override fun onDestroy(){db.close();super.onDestroy()}
    fun show(index:Int=tab){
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
        nav.setPadding(px(10),px(6),px(10),px(10))
        tabs.forEachIndexed{i,s->nav.action(s,i==tab){if(i==0 && tab==0)day=LocalDate.now();show(i)}}
        root.put(nav)
        setContentView(root)
        page.label("☀   M A C R O T R A C K E R     /     II",12,mint,true)
        page.label(if(tab==0 && day!=LocalDate.now())"Diary" else tabs[tab],30,ink,true)
        if(tab!=3)page.row().apply{
            action("‹"){day=day.minusDays(1);show()}
            action(day.format(DateTimeFormatter.ofPattern("MMM d\n yyyy"))){
                DatePickerDialog(this@Main,{_,y,m,d->day=LocalDate.of(y,m+1,d);show()},day.year,day.monthValue-1,day.dayOfMonth).show()
            }
            action("›"){day=day.plusDays(1);show()}
        }
        when(tab){0->today();1->food();2->weight();3->settings()}
    }
    fun goal(i:Int)=db.get(names[i],defaults[i]).toDouble()
    fun order()=db.get("order","1234").map{it.digitToInt()}
    fun LinearLayout.meter(consumed:Double,g:Double,c:Int){
        val track=object:View(this@Main){
            val paint=Paint(Paint.ANTI_ALIAS_FLAG)
            override fun onDraw(canvas:Canvas){
                val h=height.toFloat()
                paint.color=soft
                canvas.drawRoundRect(0f,0f,width.toFloat(),h,h/2,h/2,paint)
                paint.color=c
                canvas.drawRoundRect(0f,0f,width*(consumed/g).coerceIn(0.0,1.0).toFloat(),h,h/2,h/2,paint)
            }
        }
        put(track,7,px(8))
    }
    fun today(){
        val entries=db.foods(day)
        val kcal=total(entries,0)
        val left=goal(0)-kcal
        page.panel().apply{
            label(if(left>=0)"CALORIES LEFT" else "OVER GOAL",12,dim,true)
            label(kotlin.math.abs(left).pretty(),39,if(left>=0)mint else gold,true)
            meter(kcal,goal(0),if(left>=0)mint else gold)
            label("${kcal.pretty()} eaten  /  ${goal(0).pretty()} kcal",14,dim)
            order().filter{it!=4 || db.get("fiber","true")=="true"}.chunked(2).forEach{pair->
                val line=row()
                pair.forEach{i->
                    val b=stack();line.put(b,14)
                    b.label(names[i],14,colors[i],true)
                    b.label("${total(entries,i).pretty()} / ${goal(i).pretty()} g",14)
                    b.meter(total(entries,i),goal(i),colors[i])
                }
            }
            if(entries.any{it.values.drop(1).contains(null)}) label("Totals include only known nutrients.",12,dim)
        }
        page.row().apply{action("+ Log food",true){show(1)};action("Quick calories"){edit(Food("Quick calories",meal,1.0,1.0,2),true)}}
        if(entries.isEmpty())page.panel().label("Nothing logged for this day yet. Add food or copy yesterday’s diary.",16,dim)
        entries.groupBy{it.meal}.forEach{(group,items)->
            page.panel().apply{
                label("$group   ·   ${total(items,0).pretty()} kcal",17,mint,true)
                items.forEach{f->
                    action("${f.title}   ·   ${f.value(0)!!.pretty()} kcal\n${f.amount.pretty()} ${units[f.unit]}   ·   ${f.value(1)?.pretty()?.plus(" g protein")?:"Protein unknown"}"){edit(f)}
                }
                action("+ Add to $group"){meal=group;show(1)}
            }
        }
        page.action("Copy previous day"){
            val old=db.foods(day.minusDays(1))
            if(old.isEmpty())toast("No food on the previous day")
            else confirm("Append ${old.size} entries to $day?","Copy"){
                db.transaction{old.forEach{db.save(day,it.copy(id=0))}};show()
            }
        }
    }
    fun edit(f:Food,quick:Boolean=false){
        val form=stack()
        form.setPadding(px(20),0,px(20),px(8))
        form.label("Food name",14,dim)
        val title=form.field("Food name",f.title,false)
        form.label("Meal or category",14,dim)
        val group=form.field("Meal or category",f.meal,false)
        val options=(listOf("Breakfast","Lunch","Dinner","Snack")+db.foods(day).map{it.meal}).distinct()
        form.action("Choose a meal"){AlertDialog.Builder(this).setItems(options.toTypedArray()){_,i->group.setText(options[i])}.show()}
        if(!quick)form.label("Amount eaten",14,mint,true)
        val amountRow=form.row()
        val qty=amountRow.field("Amount",f.amount.toString().removeSuffix(".0"))
        val unit=amountRow.choice(units,f.unit)
        val info=form.label("Grams per serving · Enter nutrients for this weight. Use 100 for a label per 100 g.",14,dim)
        val basis=form.field("Grams per serving",f.base.toString().removeSuffix(".0"))
        if(quick)listOf(amountRow,info,basis).forEach{it.visibility=View.GONE}
        val fields=names.mapIndexed{i,s->
            if(!quick || i==0){
                form.label(if(i==0)"Calories (kcal)" else "$s (g)",14,colors[i])
                form.field(if(i==0)"Required" else "Optional",f.values[i]?.toString()?.removeSuffix(".0")?:"")
            }else null
        }
        val dialog=AlertDialog.Builder(this).setTitle(if(f.id==0L)"Log food · $day" else "Edit food · $day")
            .setView(ScrollView(this).apply{addView(form)}).setNegativeButton("Cancel",null)
            .setPositiveButton("Save",null).apply{if(f.id!=0L)setNeutralButton("Delete",null)}.show()
        dialog.getButton(-1).setOnClickListener{
            val values=fields.map{it?.num()}
            val a=qty.num()?:0.0
            val b=basis.num()?:0.0
            if(title.str().isEmpty() || group.str().isEmpty() || a<=0 || b<=0 || values[0]==null ||
                fields.any{it!=null && it.str().isNotEmpty() && it.num()==null}){
                toast("Enter a food, meal, positive portion and serving size, and valid calories.")
                return@setOnClickListener
            }
            val item=Food(title.str(),group.str(),b,a,unit.selectedItemPosition,values,f.id)
            if(names.indices.any{item.value(it)?.isFinite()==false}){toast("Portion too large");return@setOnClickListener}
            db.save(day,item);meal=item.meal;dialog.dismiss();show(0)
        }
        if(f.id!=0L)dialog.getButton(-3).setOnClickListener{
            confirm("Remove ${f.title} from $day?","Delete"){
                db.writableDatabase.delete("foods","id=?",arrayOf(f.id.toString()));dialog.dismiss();show(0)
            }
        }
    }
    fun food(){
        page.action("+ Manual entry  ·  $meal",true){edit(Food("",meal))}
        val search=page.panel()
        search.label("Find a food",18,ink,true)
        val query=search.field("Food or brand","",false)
        val provider=search.choice(listOf("Open Food Facts","USDA FoodData Central"))
        search.label("Data from Open Food Facts (ODbL) or USDA FoodData Central. Verify against the label.",12,dim)
        val results=stack()
        val owner=page
        val button=search.action("Search online"){}
        button.setOnClickListener{
            val q=query.str()
            val us=provider.selectedItemPosition==1
            if(q.length<2){toast("Type at least two characters");return@setOnClickListener}
            if(us && apiKey.isBlank()){toast("Enter your USDA key in Settings first");return@setOnClickListener}
            val key=apiKey
            button.isEnabled=false;button.text="Searching…";results.removeAllViews()
            thread {
                val found=runCatching{lookup(q,us,key)}
                runOnUiThread{
                    if(!isDestroyed && owner===page){
                        button.isEnabled=true;button.text="Search online"
                        val list=found.getOrNull()
                        if(list==null)results.label("Search unavailable. Check connection or food source and try again.",14,gold)
                        else if(list.isEmpty())results.label("No matches with calories. Try another name.")
                        else {
                            results.label("Review the serving and values before saving.",13,dim)
                            list.forEach{item->results.action("${item.title}  ·  ${item.values[0]!!.pretty()} kcal / ${item.base.pretty()} g"){edit(item.copy(meal=meal))}}
                        }
                    }
                }
            }
        }
        search.put(results)
        page.label("Recent foods",19,ink,true)
        val recent=db.foods(null).distinctBy{it.title.lowercase()}.take(25)
        if(recent.isEmpty())page.label("Foods you log will appear here.",15,dim)
        recent.forEach{item-> page.action("${item.title}  ·  ${item.amount.pretty()} ${units[item.unit]}"){edit(item.copy(id=0,meal=meal))} }
    }
    fun weight(){
        val history=db.weights()
        val current=history.find{it.first==day}
        val form=page.panel()
        form.label("Weight in pounds",16,mint,true)
        val input=form.field("lb",current?.second?.pretty()?:"")
        form.action(if(current==null)"Save weight" else "Update weight",true){
            val w=input.num()
            if(w==null || w<=0)toast("Enter a positive weight")
            else {db.writableDatabase.execSQL("REPLACE INTO weights VALUES(?,?)",arrayOf(day.toString(),w));show()}
        }
        if(current!=null)form.action("Remove weigh-in"){confirm("Delete weight for $day?","Delete"){
            db.writableDatabase.delete("weights","day=?",arrayOf(day.toString()));show()
        }}
        if(history.size>=2){
            val points=history.take(30).reversed()
            val chart=page.panel()
            val diff=points.last().second-points.first().second
            chart.label("${if(diff>0)"+" else ""}${diff.pretty()} lb  ·  last ${points.size} entries",17,mint,true)
            chart.put(object:View(this){
                override fun onDraw(canvas:Canvas){
                    val min=points.minOf{it.second}
                    val span=(points.maxOf{it.second}-min).coerceAtLeast(0.1)
                    val p=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=mint;strokeWidth=px(2).toFloat()}
                    var x=0f;var y=0f
                    points.forEachIndexed{i,(date,w)->
                        val nx=px(5)+(width-px(10))*(date.toEpochDay()-points.first().first.toEpochDay()).toFloat()/(points.last().first.toEpochDay()-points.first().first.toEpochDay())
                        val ny=height-px(5)-(height-px(10))*((w-min)/span).toFloat()
                        if(i>0)canvas.drawLine(x,y,nx,ny,p)
                        canvas.drawCircle(nx,ny,px(3).toFloat(),p);x=nx;y=ny
                    }
                }
            },10,px(120))
            chart.label("${points.first().first}   →   ${points.last().first}",13,dim)
        }
        page.label("History",18,ink,true)
        history.forEach{(date,w)->page.action("$date     ·     ${w.pretty()} lb"){day=date;show()}}
    }
    fun settings(){
        val form=page.panel()
        form.label("Daily goals",19,mint,true)
        val inputs=names.mapIndexed{i,s->
            form.label(s+if(i==0)" (kcal)" else " (g)",14,colors[i])
            form.field(s,db.get(s,defaults[i]))
        }
        val fiber=CheckBox(this).apply{text="Show fiber";isChecked=db.get("fiber","true")=="true"}
        form.put(fiber)
        val sequence=order().toMutableList()
        val buttons=stack();form.put(buttons)
        fun refresh(){
            buttons.removeAllViews()
            sequence.forEachIndexed{i,n->buttons.action(names[n]+"    ↑"){
                sequence.removeAt(i);sequence.add(if(i==0)3 else i-1,n);refresh()
            }}
        }
        form.label("Tap a nutrient to move it up",14,dim);refresh()
        form.action("Save goals",true){
            if(inputs.any{(it.num()?:0.0)<=0})toast("Goals must be positive")
            else{
                db.transaction{
                    inputs.forEachIndexed{i,v->db.set(names[i],v.num().toString().removeSuffix(".0"))}
                    db.set("fiber",fiber.isChecked.toString());db.set("order",sequence.joinToString(""))
                }
                show(0)
            }
        }
        page.panel().apply{
            label("USDA FoodData Central",17,ink,true)
            label("Optional API key. Kept in memory until this screen’s activity closes. Searches send your query to the selected provider.",14,dim)
            val key=field("USDA key",apiKey,false)
            key.inputType=InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            key.isSaveEnabled=false
            action("Apply key"){apiKey=key.str();toast(if(apiKey.isBlank())"Key cleared" else "Key set for this session")}
        }
        page.panel().apply{
            label("Local data",18,ink,true)
            label("Mark II backups include your diary, weights and goals in readable JSON. Save privately.",14,dim)
            action("Export backup"){document(true)}
            action("Restore Mark II backup"){document(false)}
        }
    }
    fun document(export:Boolean){
        val intent=Intent(if(export)Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
        intent.addCategory(Intent.CATEGORY_OPENABLE)
        intent.type=if(export)"application/json" else "*/*"
        if(export)intent.putExtra(Intent.EXTRA_TITLE,"MacroTracker-II-${LocalDate.now()}.json")
        startActivityForResult(intent,if(export)10 else 11)
    }
    override fun onActivityResult(code:Int,result:Int,data:Intent?){
        super.onActivityResult(code,result,data)
        if(result!=RESULT_OK)return
        val uri=data?.data?:return
        if(code==10){
            runCatching{requireNotNull(contentResolver.openOutputStream(uri,"wt")).bufferedWriter().use{it.write(db.backup())}}
                .onSuccess{toast("Backup saved")}.onFailure{toast("Could not write backup")}
        } else if(code==11)confirm("Replace all Mark II entries, weights and goals? Export a backup first.","Restore"){
            runCatching{db.restore(requireNotNull(contentResolver.openInputStream(uri)).bufferedReader().use{it.readText()})}
                .onSuccess{toast("Restored");show(0)}.onFailure{toast("Restore failed. Diary unchanged.")}
        }
    }
}
