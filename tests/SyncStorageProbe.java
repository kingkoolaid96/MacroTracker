import android.content.Context;
import android.content.ContextWrapper;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import dev.koolaid.macrotracker.rewrite.*;
import java.io.File;
import java.time.LocalDate;
import java.util.*;
import org.json.*;

// Pass a fresh directory under the disposable emulator's test root, never app data.
public class SyncStorageProbe extends ContextWrapper {
    private final File dir;
    SyncStorageProbe(File dir) { super(null); this.dir = dir; }
    public File getDatabasePath(String name) { return new File(dir, name); }
    public Context getApplicationContext() { return this; }
    public boolean isDeviceProtectedStorage() { return false; }
    static void check(boolean ok, String message) { if (!ok) throw new AssertionError(message); }

    // Export directly from the pre-upgrade database using v3's getString encoding.
    static void exportV3(SQLiteDatabase sql, JSONObject backup) throws JSONException {
        backup.put("macroTrackerII", 1);
        for (String table : Arrays.asList("foods", "weights", "settings", "library")) {
            JSONArray rows = new JSONArray();
            try (Cursor r = sql.rawQuery("SELECT * FROM " + table, null)) {
                while (r.moveToNext()) {
                    JSONArray row = new JSONArray();
                    for (int i = 0; i < r.getColumnCount(); i++)
                        row.put(r.isNull(i) ? JSONObject.NULL : r.getString(i));
                    rows.put(row);
                }
            }
            backup.put(table, rows);
        }
    }

    static Diary migrate(File dir, int first, JSONObject backup) throws JSONException {
        check(dir.mkdir(), "fresh directory required");
        SyncStorageProbe context = new SyncStorageProbe(dir);
        SQLiteDatabase sql = SQLiteDatabase.openOrCreateDatabase(context.getDatabasePath("diary.db"), null);
        sql.execSQL("CREATE TABLE foods(id INTEGER PRIMARY KEY,day TEXT,title TEXT,meal TEXT,base REAL,amount REAL,unit INTEGER,kcal REAL,p REAL,c REAL,f REAL,fiber REAL)");
        sql.execSQL("CREATE INDEX dates ON foods(day)");
        sql.execSQL("CREATE TABLE library AS SELECT * FROM foods WHERE 0");
        sql.execSQL("CREATE UNIQUE INDEX foodNames ON library(title COLLATE NOCASE)");
        sql.execSQL("ALTER TABLE library ADD COLUMN barcode TEXT");
        sql.execSQL("CREATE UNIQUE INDEX foodCodes ON library(barcode)");
        sql.execSQL("CREATE TABLE weights(day TEXT PRIMARY KEY,lb REAL)");
        sql.execSQL("CREATE TABLE settings(k TEXT PRIMARY KEY,v TEXT)");
        sql.execSQL("INSERT INTO settings VALUES('Calories','2222'),('visibleMacros','41')");
        sql.execSQL("INSERT INTO weights VALUES('2026-01-02',?)", new Object[]{171.12345678901235});
        for (int i = 0; i < 2; i++)
            sql.execSQL("INSERT INTO foods VALUES(?, '2026-01-02','Rice','Lunch',100,?,1,51.9,NULL,2,0,NULL)",
                new Object[]{first+i, 1.2345678901234567});
        sql.execSQL("INSERT INTO library SELECT *,NULL FROM foods LIMIT 1");
        sql.setVersion(3);
        if (backup != null) exportV3(sql, backup);
        sql.close();
        Diary db = new Diary(context);
        check(db.getWritableDatabase().getVersion() == 4, "migration");
        return db;
    }

    static void datedGoals(File dir) throws JSONException {
        check(dir.mkdir(), "fresh goals directory");
        SyncStorageProbe context = new SyncStorageProbe(dir);
        Diary db = new Diary(context);
        LocalDate start = LocalDate.parse("2028-02-29"), future = start.plusDays(5);
        String baseline = "[\"1900\",null,null,null,null,\"14\"]";
        String past = "[\"2000\",null,null,null,null,\"1234\"]";
        String plan = "[\"2100\",\"110\",\"222\",\"66\",\"24\",\"\",\"157.12345678901235\",\"-0.75\"]";
        String revised = "[\"2010\",null,null,null,null,\"1234\",null,\"0\"]";
        check(db.saveDatedGoals(future, plan, null), "schedule while offline");
        check(db.goalsAt(start) == null && !db.syncRecords().containsKey("goals:current"), "default changed");
        db.applySync("goals:current", baseline);
        db.applySync("goals:"+start, past);
        check(baseline.equals(db.goalsAt(start.minusDays(1))), "legacy fallback");
        check(past.equals(db.goalsAt(future.minusDays(1))) && db.goalsOn(future.minusDays(1)) == null, "future bleed");
        check(plan.equals(db.goalsAt(future)) && plan.equals(db.goalsAt(future.plusDays(99))), "inclusive range");
        check(!db.saveDatedGoals(start, revised, null) && past.equals(db.goalsOn(start)), "unconfirmed replacement");
        check(db.saveDatedGoals(start, revised, past), "replace legacy row");
        check(!db.saveDatedGoals(start, plan, past) && revised.equals(db.goalsOn(start)), "stale replacement");
        for (String invalid : Arrays.asList(past, plan.replace("\"2100\"", "null"),
                plan.replace("157.12345678901235", "0"), plan.replace("-0.75", "NaN"))) {
            try { db.saveDatedGoals(start, invalid, revised); throw new AssertionError("invalid goal saved"); }
            catch (IllegalArgumentException expected) { check(revised.equals(db.goalsOn(start)), "invalid write"); }
        }
        try { db.applySync("goals:current", plan); throw new AssertionError("extended legacy baseline"); }
        catch (IllegalArgumentException expected) { check(baseline.equals(db.goalsAt(start.minusDays(1))), "fallback changed"); }
        Map<String,String> records = db.syncRecords();
        check(records.size()==3 && plan.equals(records.get("goals:"+future)), "export precision");
        String backup = db.backup();
        db.close();
        db = new Diary(context);
        check(records.equals(db.syncRecords()), "offline restart");
        db.applySync("goals:"+future, null);
        check(revised.equals(db.goalsAt(future)), "deleted change still active");
        db.applySync("goals:"+future, records.get("goals:"+future));
        check(records.equals(db.syncRecords()), "extended sync round trip");
        db.applySync("goals:"+start, null);
        db.restore(backup);
        check(records.equals(db.syncRecords()) && revised.equals(db.goalsAt(start)), "extended backup restore");
        try { db.restore(backup.replace("-0.75", "Infinity")); throw new AssertionError("invalid weekly change restored"); }
        catch (IllegalArgumentException expected) { check(records.equals(db.syncRecords()), "invalid restore not rolled back"); }
        db.close();
    }

    public static void main(String[] args) throws Exception {
        File dir = new File(args[0]);
        JSONObject legacy = new JSONObject();
        Diary db = migrate(dir, 42, legacy);
        LocalDate day = LocalDate.parse("2026-01-02");
        Map<String,String> migrated = db.syncRecords();
        check(migrated.size() == 4 && migrated.containsKey("goals:current"), "duplicates and current goals");
        check(migrated.get("weight:"+day).equals("[\"171.12345678901235\"]"), "weight precision");
        datedGoals(new File(dir, "dated"));
        Diary other = migrate(new File(dir, "copy"), 1, null);
        check(migrated.equals(other.syncRecords()), "deterministic migration independent of rowid");
        double exported = legacy.getJSONArray("foods").getJSONArray(0).getDouble(5);
        check(exported != 1.2345678901234567, "fixture must exercise v3 REAL rounding");
        other.restore(legacy.toString());
        check(migrated.keySet().equals(other.syncRecords().keySet()), "legacy backup identity");
        check(other.foods(day,false,null).get(0).getAmount() == exported, "v3 restored amount");
        other.close();
        Food old = db.foods(day,false,null).get(1);
        check(old.getId()==43 && old.getAmount()==1.2345678901234567, "in-place migration");
        db.save(day.plusDays(1),old,false);
        Map<String,String> moved = db.syncRecords();
        check(moved.keySet().equals(migrated.keySet()), "identity changed by edit");
        String key = null;
        for (String id : moved.keySet()) if (!moved.get(id).equals(migrated.get(id))) key = id;
        check(key != null && key.startsWith("food:") && new JSONArray(moved.get(key)).getDouble(4)==old.getAmount(), "food precision");
        db.applySync(key, null);
        db.copyMeals(day,Collections.singletonList(old));
        db.save(day.plusDays(1),old,false);
        db.deleteEntry(old.getId());
        check(db.foods(day,false,null).size()==2 && db.foods(day.plusDays(1),false,null).isEmpty(), "stale edit/delete");
        check(!db.syncRecords().containsKey(key), "reused UUID");
        db.applySync(key,moved.get(key));
        db.applySync(key,migrated.get(key));
        check(db.foods(day,false,null).size()==3, "remote insert/update");
        String goals = "[\"1888\",null,null,null,null,\"14\"]";
        db.applySync("goals:current", goals);
        db.applySync("goals:"+day, goals);
        check(db.syncRecords().size()==6 && db.get("visibleMacros","").equals("41"), "remote history or layout");
        db.saveGoals(Collections.singletonMap("Protein","137"),Arrays.asList(4),
            new MacroLayout(Arrays.asList(4,2,1,3),new HashSet<>(Arrays.asList(1,4))));
        Map<String,String> before = db.syncRecords();
        check(before.get("goals:current").equals(before.get("goals:"+LocalDate.now())), "effective goals");
        String paused = "{\"enabled\":false,\"owner\":\"private-marker\"}";
        char[] large = new char[900000];
        Arrays.fill(large, '\u2603');
        String state = new JSONObject().put("history",new String(large)).toString();
        db.putSyncState(state);
        check(state.equals(db.syncState()), "state exceeds CursorWindow");
        db.putSyncState(paused);
        db.set("providerCredential","private-provider");
        String backup = db.backup();
        check(!backup.contains("private-marker") && !backup.contains("private-provider"), "state leaked");
        db.close();
        Diary reopened = new Diary(new SyncStorageProbe(dir));
        check(paused.equals(reopened.syncState()) && before.equals(reopened.syncRecords()), "durable state");
        reopened.putSyncState("{\"enabled\":true}");
        try { reopened.restore(legacy.toString()); throw new AssertionError("enabled restore"); }
        catch (IllegalArgumentException expected) { check(before.equals(reopened.syncRecords()), "blocked restore changed data"); }
        reopened.putSyncState(paused);
        reopened.applySync("goals:"+day,null);
        reopened.applySync("goals:current",null);
        reopened.applySync("weight:"+day,null);
        check(reopened.syncRecords().size()==before.size()-3,"tombstones");
        Food prior = reopened.foods(day,false,null).get(0);
        reopened.restore(backup);
        reopened.save(day.plusDays(2),prior,false);
        reopened.deleteEntry(prior.getId());
        check(before.equals(reopened.syncRecords()) && paused.equals(reopened.syncState()), "owner restore");
        JSONObject broken = new JSONObject(backup);
        broken.getJSONArray("foodIds").put(1,"invalid-uuid");
        try { reopened.restore(broken.toString()); throw new AssertionError("invalid UUID accepted"); }
        catch (IllegalArgumentException expected) {
            check(before.equals(reopened.syncRecords()) && paused.equals(reopened.syncState()), "partial restore");
        }
        check(reopened.foods(null,true,null).size()==1 && reopened.getReadableDatabase().isDatabaseIntegrityOk(), "library/integrity");
        reopened.close();
        System.out.println("Android SQLite sync: v3 migration, identity, precision, history, restart and restore passed");
    }
}
