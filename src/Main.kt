package dev.koolaid.macrotracker.rewrite

import android.app.*
import android.content.*
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.text.InputType
import android.view.*
import android.view.inputmethod.InputMethodManager
import android.widget.*
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import kotlin.concurrent.thread

val tabs = listOf("Diary", "Add food", "Weight", "Settings")
val defaults = listOf("2800", "185", "335", "80", "30")

class Main : Activity() {
    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base.themedBase())
    }

    internal val palette by lazy { Meadow(this) }
    private val bg
        get() = palette.bg

    internal val card
        get() = palette.card

    internal val ink
        get() = palette.ink

    internal val dim
        get() = palette.dim

    internal val accent
        get() = palette.accent

    internal val gold
        get() = palette.gold

    internal fun buttonSkin(primary: Boolean = false, active: Boolean = false) =
        android.graphics.drawable.StateListDrawable().apply {
            val normal = if (primary) accent else if (active) palette.selected else palette.divider
            addState(
                intArrayOf(android.R.attr.state_pressed),
                shape(if (primary) palette.pressed else palette.selected, 14),
            )
            addState(
                intArrayOf(android.R.attr.state_focused),
                shape(normal, 14).apply {
                    setStroke(px(3), if (primary) palette.onAction else palette.focus)
                },
            )
            addState(intArrayOf(), shape(normal, 14))
        }

    internal var activeSearch: SearchUi? = null
    internal var restored: ScreenDraft? = null
    internal var pageDraft: ((ScreenDraft) -> Unit)? = null
    internal var editorDraft: (() -> EditorDraft)? = null
    internal var barcodeDraft: (() -> String)? = null

    internal var accountDialog: AccountDialog? = null
    private class Retained(val draft: ScreenDraft, val pending: AccountPending<AccountDialog>?)

    override fun onRetainNonConfigurationInstance(): Any = Retained(
        ScreenDraft().also {
            pageDraft?.invoke(it)
            macroDraft?.invoke(it)
            it.editor = editorDraft?.invoke()
            it.barcode = barcodeDraft?.invoke()
            it.session = account
            it.lastUsda = lastUsda
            it.scroll = (page.parent as? ScrollView)?.scrollY ?: 0
        }, retainAccount(),
    )

    lateinit var db: Diary
    lateinit var page: LinearLayout
    var day = LocalDate.now()
    var tab = 0
    var meal = "Breakfast"
    internal val usda by lazy { UsdaKey(this) }
    internal var lastUsda: UsdaStatus? = null
    private lateinit var logging: LoggingSession

    internal fun recordLoggedFood(item: Food) {
        logging.record(item.value(0)!!)
        updateSummary()
    }

    internal var refreshEntry: (() -> Unit)? = null
    private lateinit var sessionSummary: TextView

    private fun updateSummary() {
        sessionSummary.text =
            if (logging.count == 0) "Log one or more foods"
            else "${logging.count} logged · ${logging.kcal.displayNumber()} kcal"
    }

    internal fun hideKeyboard(view: View) {
        getSystemService(InputMethodManager::class.java)
            .hideSoftInputFromWindow(view.windowToken, 0)
    }

    fun px(n: Int) = (n * resources.displayMetrics.density).toInt()

    fun shape(c: Int, r: Int = 18) =
        GradientDrawable().apply {
            setColor(c)
            cornerRadius = px(r).toFloat()
        }

    fun stack(horizontal: Boolean = false) =
        LinearLayout(this).apply {
            orientation = if (horizontal) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL
            if (horizontal) gravity = Gravity.CENTER_VERTICAL
        }

    fun LinearLayout.put(v: View, gap: Int = 0, h: Int = -2) {
        val row = orientation == LinearLayout.HORIZONTAL
        addView(
            v,
            LinearLayout.LayoutParams(if (row) 0 else -1, h, if (row) 1f else 0f).apply {
                if (row) leftMargin = px(if (childCount == 0) 0 else gap) else topMargin = px(gap)
            },
        )
    }

    fun LinearLayout.row() = stack(true).also { put(it, 5) }

    fun LinearLayout.panel() =
        stack().also {
            it.background = shape(card)
            it.setPadding(px(16), px(12), px(16), px(16))
            put(it, 12)
        }

    fun LinearLayout.label(s: CharSequence, size: Int = 15, c: Int = ink, bold: Boolean = false) =
        TextView(this@Main).also {
            it.text = s
            it.textSize = size.toFloat()
            it.setTextColor(c)
            if (bold) it.setTypeface(Typeface.DEFAULT, Typeface.BOLD)
            put(it, 5)
        }

    fun LinearLayout.action(s: String, primary: Boolean = false, run: () -> Unit) =
        TextView(this@Main).also {
            it.text = s
            it.setTextColor(if (primary) palette.onAction else ink)
            it.textSize = 14f
            it.setTypeface(Typeface.DEFAULT, Typeface.BOLD)
            it.gravity = Gravity.CENTER
            it.background = buttonSkin(primary)
            it.minHeight = px(48)
            it.setPadding(px(5), px(7), px(5), px(7))
            it.isFocusable = true
            it.setOnClickListener { run() }
            put(it, 7)
        }

    fun LinearLayout.field(hintText: String, s: String = "", number: Boolean = true) =
        EditText(this@Main).also {
            if (number)
                it.inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL
            it.isSingleLine = true
            it.hint = hintText
            it.setText(s)
            it.setTextColor(ink)
            it.setHintTextColor(dim)
            it.finishTyping()
            it.setSelectAllOnFocus(number)
            it.minHeight = px(48)
            it.textSize = 16f
            put(it, 4)
        }

    fun LinearLayout.numberRow(caption: String, hint: String, value: Double?): EditText {
        val row = stack(true)
        row.setPadding(px(12), px(3), px(12), px(3))
        put(row, 8)
        val title = row.label(caption, 15, ink, true)
        val input =
            row.field(hint, number = false).bindNumber(value).apply {
                id = View.generateViewId()
                background = null
                setPadding(0, 0, 0, 0)
                gravity = Gravity.END or Gravity.CENTER_VERTICAL
                setTextColor(ink)
                setHintTextColor(dim)
            }
        title.labelFor = input.id
        fun highlight(active: Boolean) {
            row.background =
                shape(if (active) palette.selected else bg, 12).apply {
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

    fun LinearLayout.choice(options: List<String>, selected: Int = 0) =
        Spinner(this@Main).also {
            it.adapter =
                ArrayAdapter(this@Main, android.R.layout.simple_spinner_dropdown_item, options)
            it.setSelection(selected)
            it.minimumHeight = px(48)
            put(it, 4)
        }

    fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_LONG).show()

    fun confirm(msg: String, yes: String, run: () -> Unit) {
        AlertDialog.Builder(this)
            .setMessage(msg)
            .setNegativeButton("Cancel", null)
            .setPositiveButton(yes) { _, _ -> run() }
            .show()
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val retained = lastNonConfigurationInstance as? Retained
        restored = retained?.draft
        lastUsda = restored?.lastUsda
        account = restored?.session
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility =
            if (palette.night) 0
            else View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
        db = Diary(this)
        state?.let {
            pendingCode = it.getString("pendingCode").orEmpty()
            pendingName = it.getString("pendingName").orEmpty()
            day = LocalDate.parse(it.getString("day"))
            tab = it.getInt("tab")
            meal = it.getString("meal") ?: meal
        }
        logging =
            LoggingSession(
                day,
                state?.getInt("loggedCount") ?: 0,
                state?.getDouble("loggedKcal") ?: 0.0,
            )
        show(tab)
        restored?.let { draft ->
            val scroll = page.parent as ScrollView
            scroll.post { scroll.scrollTo(0, draft.scroll) }
            draft.editor?.let { edit(it.food, it.quick, it.photo, it.scan, it.source) }
            if (draft.barcode != null) barcodeMenu()
            if (draft.layout != null) manageMacros()
        }
        restored = null
        retained?.pending?.let { resumeAccount(it) }
        if (state == null && retained == null) PersonalSync.foreground(this)
        checkUpdates(false)
    }

    override fun onSaveInstanceState(out: Bundle) {
        out.putString("day", day.toString())
        out.putInt("tab", tab)
        out.putString("meal", meal)
        out.putString("pendingCode", pendingCode)
        out.putString("pendingName", pendingName)
        out.putInt("loggedCount", logging.count)
        out.putDouble("loggedKcal", logging.kcal)
        super.onSaveInstanceState(out)
    }

    private val profiles = CoachProfiles(this)
    internal fun refreshCoaches() = profiles.refresh()

    override fun onStart() {
        super.onStart()
        profiles.start()
    }

    override fun onStop() {
        profiles.stop()
        super.onStop()
    }

    override fun onDestroy() {
        destroyAccount()
        activeSearch?.onReady = null
        db.close()
        super.onDestroy()
    }

    internal var macroDraft: ((ScreenDraft) -> Unit)? = null

    fun show(index: Int = tab) {
        currentFocus?.let { hideKeyboard(it) }
        logging.navigate(day, stayingInAddFood = index == 1 && tab == 1)
        updates.onChange = null
        activeSearch?.onReady = null
        activeSearch = null
        pageDraft = null
        refreshEntry = null
        tab = index
        val root = stack()
        root.setBackgroundColor(bg)
        root.setOnApplyWindowInsetsListener { v, w ->
            @Suppress("DEPRECATION")
            v.setPadding(
                w.systemWindowInsetLeft,
                w.systemWindowInsetTop,
                w.systemWindowInsetRight,
                w.systemWindowInsetBottom,
            )
            w
        }
        page = stack()
        page.setPadding(px(18), px(14), px(18), px(22))
        val scroller = ScrollView(this)
        scroller.addView(page)
        root.addView(scroller, LinearLayout.LayoutParams(-1, 0, 1f))
        val nav = stack(true)
        nav.setPadding(px(6), px(4), px(6), px(6))
        nav.setBackgroundColor(card)
        if (tab != 1)
            tabs.forEachIndexed { i, s ->
                nav.action(if (i == 3 && updates.available != null) "Settings •" else s) { show(i) }
                    .apply {
                        background = buttonSkin(active = i == tab)
                        setTextColor(if (i == tab) ink else dim)
                        isSelected = i == tab
                    }
            }
        if (tab == 1) {
            nav.setPadding(px(16), px(4), px(12), px(8))
            sessionSummary = nav.label("", 14, ink, true)
            (sessionSummary.layoutParams as LinearLayout.LayoutParams).weight = 2f
            sessionSummary.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            updateSummary()
            nav.action("Done", true) { show(0) }
        }
        root.put(nav)
        setContentView(root)
        if (tab == 0) {
            page.put(MeadowHeader(this, palette))
        } else page.label(tabs[tab], 28, ink, true)
        profiles.attach(if (tab == 0) page else null)
        val history = if (tab == 2) db.weights() else emptyList()
        if (tab == 2) weightTrend(history)
        if (tab != 3 && tab != 1) {
            val dates = page.row()
            val prev =
                dates.action("‹") {
                    day = day.minusDays(1)
                    show()
                }
            val current =
                dates.action(dateLabel()) {
                    DatePickerDialog(
                            this,
                            { _, y, m, d ->
                                day = LocalDate.of(y, m + 1, d)
                                show()
                            },
                            day.year,
                            day.monthValue - 1,
                            day.dayOfMonth,
                        )
                        .show()
                }
            val next =
                dates.action("›") {
                    day = day.plusDays(1)
                    show()
                }
            prev.contentDescription = "Previous day"
            next.contentDescription = "Next day"
            prev.textSize = 24f
            next.textSize = 24f
            (current.layoutParams as LinearLayout.LayoutParams).weight = 4f
            current.setTextColor(accent)
            if (day != LocalDate.now())
                page.action("Back to today") {
                    day = LocalDate.now()
                    show()
                }
        }
        when (tab) {
            0 -> today()
            1 -> food()
            2 -> weight(history)
            3 -> settings()
        }
    }

    fun dateLabel(): String {
        val today = LocalDate.now()
        val prefix =
            when (day) {
                today -> "Today"
                today.minusDays(1) -> "Yesterday"
                today.plusDays(1) -> "Tomorrow"
                else -> day.format(DateTimeFormatter.ofPattern("EEE"))
            }
        return prefix +
            " · " +
            day.format(
                DateTimeFormatter.ofPattern(if (day.year == today.year) "MMM d" else "MMM d, yyyy")
            )
    }

    @Deprecated("Platform back navigation")
    override fun onBackPressed() {
        if (tab != 0) show(0) else super.onBackPressed()
    }

    fun quick() {
        edit(Food("Quick calories", meal, 1.0, 1.0, 2), true)
    }

    val standard = listOf("Breakfast", "Lunch", "Dinner", "Snack")
    val off = Off()
    var account: OffSession? = null
    var pendingCode = ""
    var pendingName = ""

    fun <T> task(title: String, failure: String, work: () -> T, done: (T) -> Unit) {
        val dialog =
            AlertDialog.Builder(this)
                .setTitle(title)
                .setView(ProgressBar(this))
                .setCancelable(false)
                .show()
        thread {
            val answer = runCatching { work() }
            runOnUiThread {
                if (isDestroyed || isFinishing) return@runOnUiThread
                dialog.dismiss()
                answer.onSuccess(done).onFailure {
                    toast((it as? SignInFailure)?.notice ?: failure)
                }
            }
        }
    }

    internal val updates = UpdateState()
    internal val installed by lazy { packageManager.getPackageInfo(packageName, 0) }

    override fun onActivityResult(code: Int, result: Int, data: Intent?) {
        super.onActivityResult(code, result, data)
        if (code == 30 || code == 32) {
            revokeUriPermission(
                captureUri,
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
            if (result != RESULT_OK) capture().delete()
            else if (code == 32) readBarcode(captureUri) else recognize(captureUri)
            return
        }
        if (result != RESULT_OK) return
        val uri = data?.data ?: return
        if (code == 33) {
            readBarcode(uri)
            return
        }
        if (code == 31) {
            recognize(uri)
            return
        }
        if (code == 12) {
            task(
                "Saving backup…",
                "Could not write backup",
                {
                    val bytes = readCheckpoint()
                    requireNotNull(contentResolver.openOutputStream(uri, "wt")).use { it.write(bytes) }
                },
            ) { toast("Backup saved") }
        } else if (code == 10) {
            runCatching {
                    requireNotNull(contentResolver.openOutputStream(uri, "wt"))
                        .bufferedWriter()
                        .use { it.write(db.backup()) }
                }
                .onSuccess { toast("Backup saved") }
                .onFailure { toast("Could not write backup") }
        } else if (code == 11)
            confirm(
                "Replace diary, weights, goals and any saved foods in this backup? Pause sync and export first. Resuming sync will send these changes, including deletions.",
                "Restore",
            ) {
                runCatching {
                        db.restore(
                            requireNotNull(contentResolver.openInputStream(uri))
                                .bufferedReader()
                                .use { it.readText() }
                        )
                    }
                    .onSuccess {
                        toast("Restored")
                        show(0)
                    }
                    .onFailure { toast("Restore failed. Diary unchanged.") }
            }
    }
}
