package dev.koolaid.macrotracker.rewrite

import android.content.*
import android.database.sqlite.*
import android.database.Cursor
import java.io.ByteArrayOutputStream
import java.time.LocalDate
import java.util.UUID
import org.json.*

class Diary(ctx: Context) : SQLiteOpenHelper(ctx, "diary.db", null, 4) {
    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            "CREATE TABLE foods(id INTEGER PRIMARY KEY,day TEXT, title TEXT,meal TEXT,base REAL,amount REAL,unit INTEGER,kcal REAL,p REAL,c REAL,f REAL,fiber REAL)"
        )
        createLibrary(db)
        addBarcodes(db)
        db.execSQL("CREATE INDEX dates ON foods(day)")
        db.execSQL("CREATE TABLE weights(day TEXT PRIMARY KEY,lb REAL)")
        db.execSQL("CREATE TABLE settings(k TEXT PRIMARY KEY,v TEXT)")
        createSyncTables(db)
    }

    private fun createLibrary(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE library AS SELECT * FROM foods WHERE 0")
        db.execSQL("CREATE UNIQUE INDEX foodNames ON library(title COLLATE NOCASE)")
    }

    override fun onUpgrade(db: SQLiteDatabase, a: Int, b: Int) {
        check(a in 1..3 && b == 4)
        if (a == 1) createLibrary(db)
        if (a < 3) addBarcodes(db)
        createSyncTables(db)
    }

    // Cursor.getString rounds SQLite REALs on Android. Read binary doubles first.
    private fun Cursor.cells(start: Int = 0, end: Int = columnCount) = JSONArray(
        (start until end).map {
            when (getType(it)) {
                Cursor.FIELD_TYPE_NULL -> JSONObject.NULL
                Cursor.FIELD_TYPE_FLOAT -> getDouble(it).toString()
                else -> getString(it)
            }
        }
    )

    private fun createSyncTables(db: SQLiteDatabase) {
        // Allocate new local editor handles here, not via foods' reusable ROWID.
        db.execSQL("CREATE TABLE foodIds(id INTEGER PRIMARY KEY AUTOINCREMENT,uuid TEXT UNIQUE NOT NULL)")
        db.execSQL("CREATE TRIGGER forgetFood AFTER DELETE ON foods BEGIN DELETE FROM foodIds WHERE id=OLD.id; END")
        db.execSQL("CREATE TABLE goalHistory(day TEXT PRIMARY KEY,value TEXT NOT NULL)")
        db.execSQL("CREATE TABLE syncChunks(part INTEGER PRIMARY KEY,data BLOB NOT NULL)")
        assignLegacyIds(db)
    }

    // Legacy copies can have different row numbers, and identical meals are legitimate.
    private fun assignLegacyIds(db: SQLiteDatabase) {
        val counts = mutableMapOf<String, Int>()
        db.rawQuery("SELECT * FROM foods ORDER BY id", null).use { r ->
            while (r.moveToNext()) {
                // Match v3 backup rounding only for identity, never for stored or synced values.
                val content = JSONArray((1 until r.columnCount).map {
                    if (r.isNull(it)) JSONObject.NULL else r.getString(it)
                }).toString()
                val occurrence = counts[content] ?: 0
                counts[content] = occurrence + 1
                val uuid = UUID.nameUUIDFromBytes("food:$occurrence:$content".toByteArray())
                db.execSQL("INSERT INTO foodIds VALUES(?,?)", arrayOf(r.getLong(0), uuid.toString()))
            }
        }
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

    private fun foodValues(day: LocalDate, f: Food, saved: Boolean): ContentValues {
        val row =
            ContentValues().apply {
                if (saved && f.code.isNotEmpty()) {
                    require(barcode(f.code) == f.code)
                    put("barcode", f.code)
                }
                if (saved && f.id != 0L) put("id", f.id)
                put("day", day.toString())
                put("title", f.title)
                put("meal", f.meal)
                put("base", f.base)
                put("amount", f.amount)
                put("unit", f.unit)
                listOf("kcal", "p", "c", "f", "fiber").forEachIndexed { i, key ->
                    put(key, f.values[i])
                }
            }
        return row
    }

    private fun insertFood(row: ContentValues, uuid: String) {
        val db = writableDatabase
        val id = db.insertOrThrow("foodIds", null, ContentValues().apply { put("uuid", uuid) })
        row.put("id", id)
        db.insertOrThrow("foods", null, row)
    }

    fun save(day: LocalDate, f: Food, saved: Boolean = false) {
        val row = foodValues(day, f, saved)
        when {
            saved -> writableDatabase.replaceOrThrow("library", null, row)
            f.id == 0L -> transaction { insertFood(row, UUID.randomUUID().toString()) }
            // An editor can outlive a delete or restore. Never insert on a stale edit.
            else -> writableDatabase.update("foods", row, "id=?", arrayOf(f.id.toString()))
        }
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
            storeHistory(LocalDate.now(), checkNotNull(currentGoals()))
        }

    fun weights() =
        readableDatabase.rawQuery("SELECT * FROM weights ORDER BY day DESC", null).use { r ->
            buildList {
                while (r.moveToNext()) add(LocalDate.parse(r.getString(0)) to r.getDouble(1))
            }
        }

    fun transaction(block: () -> Unit) = atomic(block)

    private fun <T> atomic(block: () -> T): T {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val result = block()
            db.setTransactionSuccessful()
            return result
        } finally {
            db.endTransaction()
        }
    }

    fun chooseIcon(title: String, icon: FoodIcon?) {
        if (icon == null) writableDatabase.delete("settings", "k=?", arrayOf(iconKey(title)))
        else set(iconKey(title), icon.name)
    }

    // Split UTF-8 bytes, not characters: a single JSON document can exceed CursorWindow.
    fun syncState(): String? = atomic {
        readableDatabase.rawQuery("SELECT data FROM syncChunks ORDER BY part", null).use { r ->
            if (!r.moveToFirst()) return@use null
            val bytes = ByteArrayOutputStream()
            do { bytes.write(r.getBlob(0)) } while (r.moveToNext())
            bytes.toString("UTF-8")
        }
    }

    fun putSyncState(state: String) = transaction {
        val db = writableDatabase
        val bytes = state.toByteArray()
        val chunk = 256 * 1024
        db.delete("syncChunks", null, null)
        for (start in bytes.indices step chunk) {
            val part = bytes.copyOfRange(start, minOf(bytes.size, start + chunk))
            db.execSQL("INSERT INTO syncChunks VALUES(?,?)", arrayOf(start, part))
        }
    }

    private fun currentGoals(): String? {
        val targets = names.map { get(it, "").ifEmpty { null } }
        val missing = get("noTargets", "-")
        if (missing == "-" && targets.all { it == null }) return null
        return JSONArray(targets.map { it ?: JSONObject.NULL }).put(if (missing == "-") "" else missing).toString()
    }

    // ISO dates sort chronologically. The legacy baseline applies only before the first change.
    fun goalsAt(day: LocalDate): String? = atomic {
        readableDatabase.rawQuery(
            "SELECT value FROM goalHistory WHERE day<=? ORDER BY day DESC LIMIT 1", arrayOf(day.toString()),
        ).use { if (it.moveToFirst()) it.getString(0) else currentGoals() }
    }

    fun goalsOn(day: LocalDate): String? =
        readableDatabase.rawQuery("SELECT value FROM goalHistory WHERE day=?", arrayOf(day.toString())).use {
            if (it.moveToFirst()) it.getString(0) else null
        }

    fun saveDatedGoals(day: LocalDate, value: String, expected: String?): Boolean = atomic {
        if (goalsOn(day) != expected) return@atomic false
        require(SyncWire.valid("goals:$day", value))
        val row = JSONArray(value)
        require(row.length() == 8 && !row.isNull(0))
        storeHistory(day, row.toString())
        true
    }

    private fun storeHistory(day: LocalDate, value: String) {
        writableDatabase.execSQL("REPLACE INTO goalHistory VALUES(?,?)", arrayOf(day.toString(), value))
    }

    // Also cover direct SQLite imports that bypass save(). Never omit an unmapped row.
    private fun ensureFoodIds() {
        val db = writableDatabase
        val missing = db.rawQuery("SELECT id FROM foods WHERE id NOT IN (SELECT id FROM foodIds)", null).use { r ->
            buildList { while (r.moveToNext()) add(r.getLong(0)) }
        }
        for (id in missing) db.execSQL("INSERT INTO foodIds VALUES(?,?)", arrayOf(id, UUID.randomUUID().toString()))
    }

    fun syncRecords(): Map<String, String> = atomic {
        ensureFoodIds()
        buildMap {
            readableDatabase.rawQuery("SELECT foods.*,uuid FROM foods JOIN foodIds USING(id) ORDER BY id", null).use { r ->
                while (r.moveToNext()) put("food:${r.getString(12)}", r.cells(1, 12).toString())
            }
            for ((day, pounds) in weights()) put("weight:$day", JSONArray().put(pounds.toString()).toString())
            currentGoals()?.let { put("goals:current", it) }
            readableDatabase.rawQuery("SELECT day,value FROM goalHistory", null).use { r ->
                while (r.moveToNext()) put("goals:${r.getString(0)}", r.getString(1))
            }
        }
    }

    private fun uuid(text: String) = text.also { require(UUID.fromString(it).toString() == it) }

    private fun validMissing(s: String) = s.all { it in '0'..'4' } && s.toSet().size == s.length

    private fun readFood(r: JSONArray, start: Int): Food {
        val food = Food(
            r.getString(start + 1), r.getString(start + 2), r.getDouble(start + 3),
            r.getDouble(start + 4), r.getInt(start + 5),
            List(5) { if (r.isNull(start + 6 + it)) null else r.getDouble(start + 6 + it) },
        )
        require(food.title.isNotBlank() && food.unit in 0..2 && food.values[0] != null)
        require(food.values.filterNotNull().all { it >= 0 && it.isFinite() })
        require(names.indices.all { food.value(it)?.isFinite() != false })
        return food
    }

    fun applySync(id: String, value: String?) = transaction {
        val db = writableDatabase
        val key = id.substringAfter(':', "")
        val row = value?.let {
            require(it.toByteArray().size <= 4096)
            JSONArray(it).also { a -> require((0 until a.length()).all { i -> a.isNull(i) || a.get(i) is String }) }
        }
        when (id.substringBefore(':')) {
            "food" -> {
                val local = db.rawQuery("SELECT id FROM foodIds WHERE uuid=?", arrayOf(uuid(key))).use {
                    if (it.moveToFirst()) it.getLong(0) else null
                }
                if (row == null) {
                    if (local != null) deleteEntry(local)
                } else {
                    require(row.length() == 11 && (0..6).none { row.isNull(it) })
                    require(row.getString(5) in listOf("0", "1", "2"))
                    val fields = foodValues(LocalDate.parse(row.getString(0)), readFood(row, 0), false)
                    if (local == null) insertFood(fields, key)
                    else db.update("foods", fields, "id=?", arrayOf(local.toString()))
                }
            }
            "weight" -> {
                val day = LocalDate.parse(key)
                if (row == null) deleteWeight(day) else {
                    require(row.length() == 1)
                    val pounds = row.getDouble(0)
                    require(pounds > 0 && pounds.isFinite())
                    saveWeight(day, pounds)
                }
            }
            "goals" -> {
                require(SyncWire.valid(id, value))
                if (key == "current") {
                    (names + "noTargets").forEachIndexed { i, name ->
                        if (row == null || row.isNull(i)) db.delete("settings", "k=?", arrayOf(name))
                        else set(name, row.getString(i))
                    }
                } else {
                    val day = LocalDate.parse(key)
                    if (row == null) db.delete("goalHistory", "day=?", arrayOf(key))
                    else storeHistory(day, row.toString())
                }
            }
            else -> throw IllegalArgumentException("Unknown diary record")
        }
    }

    fun backup(): String = atomic {
        ensureFoodIds()
        val result = JSONObject().put("macroTrackerII", 1)
        for (t in listOf("foods", "weights", "settings", "library", "foodIds", "goalHistory")) {
            val rows = JSONArray()
            val order = if (t == "foods" || t == "foodIds") " ORDER BY id" else ""
            readableDatabase.rawQuery("SELECT * FROM $t$order", null).use { r ->
                while (r.moveToNext()) {
                    if (t == "settings" && !exportSetting(r.getString(0))) continue
                    if (t == "foodIds") rows.put(r.getString(1)) else rows.put(r.cells())
                }
            }
            result.put(t, rows)
        }
        result.toString()
    }

    private fun exportSetting(key: String) = key in names || key.startsWith("icon:") ||
        key in listOf("order", "visibleMacros", "fiber", "noTargets")

    fun restore(data: String) = transaction {
        syncState()?.let { require(!JSONObject(it).getBoolean("enabled")) }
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
        val ids = if (root.has("foodIds")) root.getJSONArray("foodIds") else null
        require(ids == null || ids.length() == root.getJSONArray("foods").length())
        var index = 0
        rows("foods", 12) { r ->
            val row = foodValues(LocalDate.parse(r.getString(1)), readFood(r, 1), false)
            insertFood(row, if (ids == null) UUID.randomUUID().toString() else uuid(ids.getString(index++)))
        }
        if (ids == null) {
            writableDatabase.delete("foodIds", null, null)
            assignLegacyIds(writableDatabase)
        }
        if (root.has("library")) rows("library", 12) { r ->
            val food = readFood(r, 1)
            save(LocalDate.parse(r.getString(1)), if (r.isNull(12)) food else food.copy(code = r.getString(12)), true)
        }
        if (!root.has("goalHistory")) root.put("goalHistory", JSONArray())
        rows("goalHistory", 2) { r ->
            val day = r.getString(0)
            val history = r.getString(1)
            require(day != "current" && SyncWire.valid("goals:$day", history))
            writableDatabase.execSQL("INSERT INTO goalHistory VALUES(?,?)", arrayOf(day, JSONArray(history).toString()))
        }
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
                "visibleMacros" -> require(validMacros(v))
                "noTargets" -> require(validMissing(v))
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
