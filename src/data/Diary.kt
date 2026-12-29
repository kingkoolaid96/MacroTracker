package dev.koolaid.macrotracker.rewrite

import android.content.*
import android.database.sqlite.*
import java.time.LocalDate
import org.json.*

class Diary(ctx: Context) : SQLiteOpenHelper(ctx, "diary.db", null, 3) {
    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            "CREATE TABLE foods(id INTEGER PRIMARY KEY,day TEXT, title TEXT,meal TEXT,base REAL,amount REAL,unit INTEGER,kcal REAL,p REAL,c REAL,f REAL,fiber REAL)"
        )
        createLibrary(db)
        addBarcodes(db)
        db.execSQL("CREATE INDEX dates ON foods(day)")
        db.execSQL("CREATE TABLE weights(day TEXT PRIMARY KEY,lb REAL)")
        db.execSQL("CREATE TABLE settings(k TEXT PRIMARY KEY,v TEXT)")
    }

    private fun createLibrary(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE library AS SELECT * FROM foods WHERE 0")
        db.execSQL("CREATE UNIQUE INDEX foodNames ON library(title COLLATE NOCASE)")
    }

    override fun onUpgrade(db: SQLiteDatabase, a: Int, b: Int) {
        check(a in 1..2 && b == 3)
        if (a == 1) createLibrary(db)
        addBarcodes(db)
    }

    private fun addBarcodes(db: SQLiteDatabase) {
        db.execSQL("ALTER TABLE library ADD COLUMN barcode TEXT")
        db.execSQL("CREATE UNIQUE INDEX foodCodes ON library(barcode)")
    }

    fun set(k: String, v: String) =
        writableDatabase.execSQL("REPLACE INTO settings VALUES(?,?)", arrayOf(k, v))

    fun get(k: String, default: String) =
        readableDatabase.rawQuery("SELECT v FROM settings WHERE k=?", arrayOf(k)).use {
            if (it.moveToFirst()) it.getString(0) else default
        }

    fun foods(day: LocalDate?, saved: Boolean = false, recentOffset: Int? = null): List<Food> {
        val table = if (saved) "library" else "foods"
        val q =
            if (recentOffset != null) {
                require(!saved && day == null && recentOffset >= 0)
                // Choose the latest entry for each name before paging, even across long runs of
                // repeats.
                "WHERE id IN (SELECT MAX(id) FROM foods WHERE title <> 'Quick calories' GROUP BY title COLLATE NOCASE) ORDER BY id DESC LIMIT 26 OFFSET $recentOffset"
            } else if (saved) "ORDER BY title COLLATE NOCASE"
            else if (day == null) "ORDER BY id DESC LIMIT 300" else "WHERE day=? ORDER BY id"
        return readableDatabase
            .rawQuery("SELECT * FROM $table $q", day?.let { arrayOf(it.toString()) })
            .use { r ->
                buildList {
                    while (r.moveToNext()) add(
                        Food(
                            r.getString(2),
                            r.getString(3),
                            r.getDouble(4),
                            r.getDouble(5),
                            r.getInt(6),
                            List(5) { if (r.isNull(7 + it)) null else r.getDouble(7 + it) },
                            r.getLong(0),
                            if (saved) r.getString(12).orEmpty() else "",
                        )
                    )
                }
            }
    }

    fun matchingHistory(items: List<Candidate>): List<Food> {
        val titles =
            items.flatMap { listOf(it.food.title, "${it.food.title} · 100 mL serving") }.distinct()
        if (titles.isEmpty()) return emptyList()
        val slots = titles.joinToString(",") { "?" }
        return readableDatabase
            .rawQuery(
                "SELECT DISTINCT title,base,kcal,p,c,f,fiber FROM foods WHERE title IN ($slots)",
                titles.toTypedArray(),
            )
            .use { r ->
                buildList {
                    while (r.moveToNext()) add(
                        Food(
                            r.getString(0),
                            base = r.getDouble(1),
                            values = List(5) { if (r.isNull(2 + it)) null else r.getDouble(2 + it) },
                        )
                    )
                }
            }
    }

    fun save(day: LocalDate, f: Food, saved: Boolean = false) {
        val row =
            ContentValues().apply {
                if (saved && f.code.isNotEmpty()) {
                    require(barcode(f.code) == f.code)
                    put("barcode", f.code)
                }
                if (f.id != 0L) put("id", f.id)
                put("day", day.toString())
                put("title", f.title)
                put("meal", f.meal)
                put("base", f.base)
                put("amount", f.amount)
                put("unit", f.unit)
                listOf("kcal", "p", "c", "f", "fiber").forEachIndexed { i, key ->
                    f.values[i]?.let { put(key, it) }
                }
            }
        writableDatabase.replaceOrThrow(if (saved) "library" else "foods", null, row)
    }

    fun deleteEntry(id: Long) {
        writableDatabase.delete("foods", "id=?", arrayOf(id.toString()))
    }

    fun deleteSavedFood(title: String) {
        writableDatabase.delete("library", "title=?", arrayOf(title))
    }

    fun saveWeight(day: LocalDate, pounds: Double) {
        writableDatabase.execSQL(
            "REPLACE INTO weights VALUES(?,?)",
            arrayOf(day.toString(), pounds),
        )
    }

    fun deleteWeight(day: LocalDate) {
        writableDatabase.delete("weights", "day=?", arrayOf(day.toString()))
    }

    fun copyMeals(day: LocalDate, entries: List<Food>) = transaction {
        entries.forEach { save(day, it.copy(id = 0)) }
    }

    fun commitFood(day: LocalDate, item: Food, saveToLibrary: Boolean, logNow: Boolean) =
        transaction {
            if (saveToLibrary) save(day, item.copy(amount = 1.0, unit = 2), saved = true)
            if (logNow) save(day, item)
        }

    fun saveGoals(goals: Map<String, String>, missing: List<Int>, layout: MacroLayout) =
        transaction {
            goals.forEach { (name, value) -> set(name, value) }
            set("noTargets", missing.joinToString(""))
            set("visibleMacros", layout.visible.joinToString(""))
            set("order", layout.order.joinToString(""))
            set("fiber", (4 in layout.enabled).toString())
        }

    fun weights() =
        readableDatabase.rawQuery("SELECT * FROM weights ORDER BY day DESC", null).use { r ->
            buildList {
                while (r.moveToNext()) add(LocalDate.parse(r.getString(0)) to r.getDouble(1))
            }
        }

    fun transaction(block: () -> Unit) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            block()
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun chooseIcon(title: String, icon: FoodIcon?) {
        if (icon == null) writableDatabase.delete("settings", "k=?", arrayOf(iconKey(title)))
        else set(iconKey(title), icon.name)
    }

    fun backup(): String {
        val result = JSONObject().put("macroTrackerII", 1)
        for (t in listOf("foods", "weights", "settings", "library")) {
            val rows = JSONArray()
            readableDatabase.rawQuery("SELECT * FROM $t", null).use { r ->
                while (r.moveToNext()) rows.put(
                    JSONArray(
                        List(r.columnCount) {
                            if (r.isNull(it)) JSONObject.NULL else r.getString(it)
                        }
                    )
                )
            }
            result.put(t, rows)
        }
        return result.toString()
    }

    fun restore(data: String) = transaction {
        val root = JSONObject(data)
        require(root.getInt("macroTrackerII") == 1)
        fun rows(table: String, size: Int, insert: (JSONArray) -> Unit) {
            val list = root.getJSONArray(table)
            writableDatabase.delete(table, null, null)
            repeat(list.length()) {
                val row = list.getJSONArray(it)
                require(row.length() == size || (table == "library" && row.length() == 13))
                insert(row)
            }
        }
        fun readFood(r: JSONArray, saved: Boolean) {
            val f =
                Food(
                    r.getString(2),
                    r.getString(3),
                    r.getDouble(4),
                    r.getDouble(5),
                    r.getInt(6),
                    List(5) { if (r.isNull(it + 7)) null else r.getDouble(it + 7) },
                )
            require(
                f.title.isNotBlank() &&
                    f.values[0] != null &&
                    f.values.filterNotNull().all { it >= 0 && it.isFinite() }
            )
            require(f.value(0)!!.isFinite())
            save(
                LocalDate.parse(r.getString(1)),
                if (saved && !r.isNull(12)) f.copy(code = r.getString(12)) else f,
                saved,
            )
        }
        rows("foods", 12) { readFood(it, false) }
        if (root.has("library")) rows("library", 12) { readFood(it, true) }
        rows("weights", 2) { r ->
            val w = r.getDouble(1)
            require(w > 0 && w.isFinite())
            writableDatabase.execSQL(
                "INSERT INTO weights VALUES(?,?)",
                arrayOf(LocalDate.parse(r.getString(0)).toString(), w),
            )
        }
        rows("settings", 2) { r ->
            val key = r.getString(0)
            val v = r.getString(1)
            when (key) {
                "order" -> require(v.toSet() == setOf('1', '2', '3', '4') && v.length == 4)
                "visibleMacros",
                "noTargets" -> require(validMacros(v))
                "fiber" -> require(v in listOf("true", "false"))
                else ->
                    if (key.startsWith("icon:") && key.length > 5)
                        require(FoodIcon.values().any { it.name == v })
                    else require(key in names && v.toDouble() > 0 && v.toDouble().isFinite())
            }
            set(key, v)
        }
    }
}
