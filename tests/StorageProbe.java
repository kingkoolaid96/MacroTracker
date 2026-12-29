import android.content.ContextWrapper;
import android.content.Context;
import android.database.sqlite.SQLiteDatabase;
import dev.koolaid.macrotracker.rewrite.*;
import java.io.File;
import java.util.*;
import java.time.LocalDate;
public class StorageProbe extends ContextWrapper {
  final File dir;
  StorageProbe(File dir){super(null);this.dir=dir;}
  public File getDatabasePath(String name){return new File(dir,name);}
  public Context getApplicationContext(){return this;}
  public boolean isDeviceProtectedStorage(){return false;}
  public static void main(String[] args) throws Exception {
    File dir=new File(args[0]); if(!dir.mkdir()) throw new AssertionError();
    Diary db=new Diary(new StorageProbe(dir));
    SQLiteDatabase sql=db.getWritableDatabase();
    sql.execSQL("INSERT INTO settings VALUES('Calories','2345')");
    sql.execSQL("INSERT INTO settings VALUES('icon:rice','PACKAGE')");
    db.set("visibleMacros","41");db.set("noTargets","4");db.set("order","4213");
    sql.beginTransaction();
    try {
      for (int i = 0; i < 350; i++) {
        sql.execSQL("INSERT INTO foods(day,title,meal,base,amount,unit,kcal) " +
            "VALUES(\'2026-01-02\',?,\'Lunch\',100,150,0,51.9)",
            new Object[]{i < 30 ? "food" + i : "Rice"});
      }
      sql.setTransactionSuccessful();
    } finally {
      sql.endTransaction();
    }
    sql.execSQL("INSERT INTO library SELECT *,NULL FROM foods WHERE id=1");
    String snapshot = db.backup();
    db.restore(snapshot);
    List<Food> secondPage = db.foods(null, false, 25);
    if (db.foods(null, false, 0).size() != 26 || secondPage.size() != 6 ||
        !secondPage.get(5).getTitle().equals("food0")) throw new AssertionError("Recent paging");
    if (!db.get("Calories", "").equals("2345") || !db.get("icon:rice", "").equals("PACKAGE") ||
        db.foods(null, true, null).size() != 1) throw new AssertionError("Restored library and goals");
    if (!db.get("visibleMacros", "").equals("41") || !db.get("noTargets", "").equals("4") ||
        !db.get("order", "").equals("4213")) throw new AssertionError("Restored macro layout");
    String before = db.backup();
    for (String invalid : Arrays.asList(snapshot.replace("\"41\"", "\"44\""),
                                        snapshot.replace("PACKAGE", "BAD"))) {
      try {
        db.restore(invalid);
        throw new AssertionError("Invalid restore accepted");
      } catch (IllegalArgumentException expected) {
        if (!db.backup().equals(before)) throw new AssertionError("Restore was not atomic");
      }
    }
    if (!sql.isDatabaseIntegrityOk()) throw new AssertionError("SQLite integrity");
    // Mutations use a disposable directory, never the installed application's database.
    LocalDate date = LocalDate.of(2026,1,2);
    LocalDate next = date.plusDays(1);
    db.saveWeight(date,171.25);
    db.saveWeight(next,175.5);
    db.saveWeight(date,171.75);
    db.deleteWeight(next);
    if (db.weights().size()!=1 || db.weights().get(0).getSecond()!=171.75) throw new AssertionError();
    db.deleteSavedFood("food0");
    List<Food> original = db.foods(date,false,null);
    if (!db.foods(null,true,null).isEmpty() || original.size()!=350) throw new AssertionError();
    db.copyMeals(next,original.subList(0,2));
    Food copy = db.foods(next,false,null).get(0);
    if (copy.getId()==original.get(0).getId() || copy.getValues().get(0)!=51.9) throw new AssertionError();
    db.deleteEntry(copy.getId());
    if (db.foods(next,false,null).size()!=1 || db.foods(date,false,null).size()!=350) throw new AssertionError();
    Food test = new Food("Test oat", "Lunch",100.0,150.0,0,Arrays.asList(60.0,2.0,null,0.0,null),0L,"");
    db.commitFood(next,test,true,true);
    if(db.foods(next,false,null).size()!=2 || db.foods(null,true,null).get(0).getUnit()!=2) throw new AssertionError();
    db.saveGoals(Collections.singletonMap("Protein","137"),Arrays.asList(3),
        new MacroLayout(Arrays.asList(4,2,1,3),new HashSet<>(Arrays.asList(1,4))));
    db.close();
    db = new Diary(new StorageProbe(dir));
    if(!db.get("Protein","").equals("137") || !db.get("visibleMacros","").equals("41") ||
       !db.get("noTargets","").equals("3") || db.foods(next,false,null).get(1).getAmount()!=150.0 ||
       !db.getReadableDatabase().isDatabaseIntegrityOk()) throw new AssertionError();
    db.close();
    System.out.println("Android SQLite: diary, library, recents, weights, goals, copy, delete, rollback and reopen passed");
  }
}
