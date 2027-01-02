import android.content.Context;
import android.content.ContextWrapper;
import dev.koolaid.macrotracker.rewrite.*;
import java.io.*;
import java.time.LocalDate;
import java.util.*;
import org.json.*;

/** Runs in a fresh shell process per step, never in the installed app. */
public final class SyncReplicaProbe extends ContextWrapper {
    private static final LocalDate DAY = LocalDate.of(2024, 2, 29);
    private static final LocalDate ARCHIVE = DAY.minusDays(7);
    private static final PersonalSyncCore CORE = PersonalSyncCore.INSTANCE;
    private final File dir;
    private final boolean a;
    private final AccountSession session;
    private final Diary db;
    private static String stage = "startup";

    private SyncReplicaProbe(File dir, boolean a, AccountSession session) {
        super(null);
        this.dir = dir;
        this.a = a;
        this.session = session;
        db = new Diary(this);
    }
    public File getDatabasePath(String name) { return new File(dir, name); }
    public Context getApplicationContext() { return this; }
    public boolean isDeviceProtectedStorage() { return false; }

    private static void check(boolean ok, String label) {
        if (!ok) { stage = label; throw new AssertionError(); }
    }
    private SyncStatus status() { return CORE.status(db, session); }
    private void flush() {
        stage = "sync";
        SyncStatus s = CORE.run(db, session);
        check(s.getEnabled() && s.getBound() && !s.getFailed() && s.getLastSuccess() > 0, "transport");
        check(s.getPending() == 0 && s.getConflicts().isEmpty(), "not settled");
    }
    private static Food food(String name, double amount, long id) {
        return new Food(name, "Lunch", 100.125, amount, 0,
            Arrays.asList(99.8125, 5.0625, null, 0.0, 0.125), id, "");
    }
    private Food find(LocalDate date, String name) {
        for (Food f : db.foods(date, false, null)) if (name.equals(f.getTitle())) return f;
        stage = "missing food";
        throw new AssertionError();
    }
    private void goals(String kcal) {
        Map<String,String> targets = new HashMap<>();
        targets.put("Calories", kcal);
        targets.put("Protein", "123.25");
        db.saveGoals(targets, Arrays.asList(4), new MacroLayout(Arrays.asList(4,2,1,3),
            new HashSet<>(Arrays.asList(1, a ? 4 : 2))));
    }
    private void seed() {
        check(!status().getBound() && !status().getEnabled(), "not fresh");
        db.save(DAY, food(a ? "private A" : "private B", 1, 0), true);
        if (a) {
            for (int i=0; i<17; i++) db.save(ARCHIVE, food("archive " + i, 10.125+i, 0), false);
            db.save(DAY, food("shared", 100.25, 0), false);
            db.save(DAY, food("second", 11.25, 0), false);
            db.saveWeight(DAY, 171.0625);
            goals("2190");
        }
        check(!status().getEnabled() && !status().getBound(), "implicit opt-in");
    }
    private void firstEdit() {
        baseline();
        LocalDate moved = DAY.plusDays(a ? -1 : 1);
        db.save(moved, food("shared", a ? 101.375 : 102.625, find(DAY,"shared").getId()), false);
        db.save(DAY, food(a ? "only A" : "only B", a ? 25.125 : 31.875, 0), false);
        db.saveWeight(moved, a ? 170.125 : 172.875);
        db.saveWeight(DAY, a ? 173.25 : 174.75);
        goals(a ? "2210" : "2290");
        pending();
    }
    private void secondEdit() {
        verify(false);
        Food shared = find(DAY.plusDays(1), "shared");
        Food second = find(DAY, "second");
        if (a) {
            db.save(DAY.plusDays(1), food("shared", 130.125, shared.getId()), false);
            db.deleteEntry(second.getId());
            db.saveWeight(DAY, 180.125);
        } else {
            db.deleteEntry(shared.getId());
            db.save(DAY, food("second", 44.625, second.getId()), false);
            db.deleteWeight(DAY);
        }
        pending();
    }
    private void pending() {
        SyncStatus s = status();
        check(s.getEnabled() && s.getBound() && s.getPending() > 0 && s.getConflicts().isEmpty(), "offline queue");
    }
    private void conflicts(boolean reverse, boolean resolve) throws Exception {
        SyncStatus s = resolve ? status() : CORE.run(db, session);
        check(!s.getFailed() && s.getConflicts().size() >= 3, "conflicts missing");
        Set<String> expected = new HashSet<>(Arrays.asList("shared", "weight:"+DAY,
            reverse ? "second" : "goals:current"));
        for (SyncConflict c : s.getConflicts()) {
            String key = c.getId();
            JSONArray l = c.getLocal()==null ? null : new JSONArray(c.getLocal());
            JSONArray r = c.getRemote()==null ? null : new JSONArray(c.getRemote());
            boolean local;
            if (key.startsWith("food:")) {
                key = (l==null ? r : l).getString(1);
                if (!reverse) {
                    check(l.getString(0).equals(DAY.plusDays(1).toString()) && l.getDouble(4)==102.625 &&
                        r.getString(0).equals(DAY.minusDays(1).toString()) && r.getDouble(4)==101.375, "date sides");
                } else if (key.equals("shared")) check(r==null && l.getDouble(4)==130.125, "edit/delete");
                else check(l==null && r.getDouble(4)==44.625, "delete/edit");
                local = !reverse || key.equals("second");
            } else if (key.startsWith("goals:")) {
                check(!reverse && l.getString(0).equals("2290") && r.getString(0).equals("2210"), "goal sides");
                local = true;
            } else {
                check(reverse ? l.getDouble(0)==180.125 && r==null :
                    l.getDouble(0)==174.75 && r.getDouble(0)==173.25, "weight sides");
                local = false;
            }
            check(expected.remove(key), "unexpected conflict");
            if (resolve) CORE.resolve(db, session, c, local);
        }
        check(expected.isEmpty(), "wrong conflicts");
        if (resolve) { flush(); verify(reverse); }
    }
    private void day(LocalDate d, Food... expected) {
        List<Food> actual = db.foods(d, false, null);
        check(actual.size()==expected.length, "day count");
        double amount = 0;
        for (Food f : expected) {
            Food got = find(d, f.getTitle());
            check(got.equals(food(f.getTitle(), f.getAmount(), got.getId())), "precision or nutrients");
            amount += f.getAmount();
        }
        for (int i=0; i<5; i++) {
            double nutrient = new double[]{99.8125,5.0625,0,0,0.125}[i];
            check(Math.abs(ModelKt.total(actual,i)-nutrient*amount/100.125)<1e-9, "daily totals");
        }
    }
    private void history(int count) {
        Food[] archive = new Food[17];
        for (int i=0; i<17; i++) archive[i] = food("archive "+i,10.125+i,0);
        day(ARCHIVE, archive);
        check(db.foods(null,false,null).size()==count && db.foods(null,false,0).size()==count, "history or duplicates");
        List<Food> library = db.foods(null,true,null);
        check(library.size()==1 && library.get(0).getTitle().equals(a ? "private A" : "private B"), "library isolation");
        check(db.get("Protein", "").equals("123.25") && db.get("noTargets", "").equals("4"), "other goals");
    }
    private void baseline() {
        history(19);
        day(DAY, food("shared",100.25,0), food("second",11.25,0));
        check(db.weights().equals(Arrays.asList(new kotlin.Pair<>(DAY,171.0625))) &&
            db.get("Calories", "").equals("2190"), "baseline");
    }
    private void verify(boolean end) {
        history(end ? 19 : 21);
        Food x = food("only A",25.125,0), y = food("only B",31.875,0);
        day(DAY.minusDays(1));
        if (end) { day(DAY,x,y); day(DAY.plusDays(1)); }
        else { day(DAY,x,y,food("second",11.25,0)); day(DAY.plusDays(1),food("shared",102.625,0)); }
        List<kotlin.Pair<LocalDate,Double>> weights = new ArrayList<>();
        weights.add(new kotlin.Pair<>(DAY.plusDays(1),172.875));
        if (!end) weights.add(new kotlin.Pair<>(DAY,173.25));
        weights.add(new kotlin.Pair<>(DAY.minusDays(1),170.125));
        check(db.weights().equals(weights), "weight history");
        check(db.get("Calories", "").equals("2290") &&
            db.get("visibleMacros", "").equals(a ? "41" : "21"), "goals or local layout");
    }

    // Persist and transmit the real batch, then deliberately skip accept(). The next
    // process must replay these operation IDs, not allocate new server revisions.
    private void loseResponse() throws Exception {
        pending();
        SyncLedger ledger = SyncLedger.Companion.open(db.syncState(), SyncTypesKt.syncOwner(session));
        SyncBatch batch = SyncWire.INSTANCE.batch(ledger.getCursor(), ledger.prepare(db.syncRecords()));
        check(!batch.getOps().isEmpty(), "empty retry fixture");
        ledger.restrictTo(batch);
        db.putSyncState(ledger.encode());
        JSONObject page = new AccountApi(session.getServer()).call("POST", "/v1/sync",
            SyncWire.INSTANCE.request(batch), session.getToken());
        JSONArray acks = page.getJSONArray("acks");
        check(acks.length()==batch.getOps().size() && !page.getBoolean("more"), "lost response batch");
        for (int i=0;i<acks.length();i++) check(acks.getJSONObject(i).getBoolean("applied"), "not committed");
        try (DataOutputStream out = new DataOutputStream(new FileOutputStream(new File(dir,"revision")))) {
            out.writeLong(page.getLong("cursor"));
        }
    }
    private void publishFirst() throws Exception {
        pending(); flush();
        try (DataInputStream in = new DataInputStream(new FileInputStream(new File(dir,"revision")))) {
            check(SyncLedger.Companion.open(db.syncState(), SyncTypesKt.syncOwner(session)).getCursor()
                == in.readLong(), "replay created revision");
        }
    }

    // Independent, read-only full traversal: deleted values must still exist on the wire.
    private long audit() throws Exception {
        AccountApi api = new AccountApi(session.getServer());
        Map<String,String> remaining = new HashMap<>(db.syncRecords());
        long cursor = 0;
        int live = 0, dead = 0, weights = 0;
        boolean deletedWeight = false;
        Set<String> seen = new HashSet<>(), snapshots = new HashSet<>();
        while (true) {
            JSONObject page = api.call("POST", "/v1/sync", new JSONObject().put("cursor",cursor)
                .put("ops",new JSONArray()),session.getToken());
            JSONArray rows = page.getJSONArray("changes");
            check(rows.length()<=16 && rows.length()>0, "pagination");
            for (int i=0;i<rows.length();i++) {
                JSONObject row = rows.getJSONObject(i);
                String id = row.getString("id");
                check(seen.add(id) && row.getLong("rev")>cursor && row.has("value"), "revision");
                cursor = row.getLong("rev");
                if (row.isNull("value")) check(!remaining.containsKey(id), "local resurrection");
                else check(row.getString("value").equals(remaining.remove(id)), "server/local mismatch");
                if (id.startsWith("food:")) {
                    if (row.isNull("value")) dead++; else live++;
                } else if (id.equals("weight:"+DAY)) deletedWeight = row.isNull("value");
                else if (id.startsWith("weight:") && !row.isNull("value")) weights++;
                else if (id.startsWith("goals:") && !id.equals("goals:current")) {
                    LocalDate.parse(id.substring(6));
                    snapshots.add(new JSONArray(row.getString("value")).getString(0));
                } else check(id.equals("goals:current"), "unexpected record");
            }
            check(cursor==page.getLong("cursor"), "cursor");
            if (!page.getBoolean("more")) break;
        }
        check(remaining.isEmpty() && live==19 && dead==2 && deletedWeight && weights==2, "wire tombstones");
        check(snapshots.containsAll(Arrays.asList("2210","2290")), "dated goal history");
        return cursor;
    }
    private void roundTrip() throws Exception {
        String data = db.backup();
        check(!data.contains(session.getToken()) && !data.contains(session.getAccountId()), "backup leaked session");
        SyncReplicaProbe copy = new SyncReplicaProbe(new File(dir,"restore"),a,session);
        check(copy.dir.isDirectory() || copy.dir.mkdir(), "restore dir");
        try {
            copy.db.restore(data);
            copy.verify(true);
            check(db.syncRecords().equals(copy.db.syncRecords()), "restored identities or snapshots");
            check(!copy.status().getBound(), "backup linked account");
        } finally { copy.db.close(); }
    }
    private void step(String action) throws Exception {
        stage = action;
        switch(action) {
            case "seed": seed(); break;
            case "baseline":
                check(!status().getBound(), "pre-opt-in");
                CORE.enable(db,session); flush(); baseline(); break;
            case "edit1": firstEdit(); break;
            case "edit2": secondEdit(); break;
            case "interrupted":
                pending();
                try { CORE.run(db,session); throw new AssertionError("unexpected success"); }
                catch (Exception offline) { check(offline instanceof AccountFailure && ((AccountFailure)offline).getStatus()==0, "transport only"); }
                check(status().getFailed(), "expected persistent transport failure");
                pending(); break;
            case "lost": loseResponse(); break;
            case "publish1": publishFirst(); break;
            case "publish2": pending(); flush(); break;
            case "conflict1": case "conflict2": pending(); conflicts(a,false); break;
            case "resolve1": case "resolve2": conflicts(a,true); break;
            case "pull1": flush(); verify(false); break;
            case "finish":
                flush(); verify(true);
                long rev = audit();
                flush(); verify(true);
                check(audit()==rev, "retry wrote revisions");
                roundTrip();
                CORE.pause(db,session);
                break;
            case "paused":
                check(!status().getEnabled() && status().getBound(), "pause persistence");
                verify(true); break;
            default: throw new AssertionError();
        }
        check(db.getReadableDatabase().isDatabaseIntegrityOk(), "database integrity");
    }
    public static void main(String[] args) {
        try {
            boolean a = args[0].equals("A");
            check(a || args[0].equals("B"), "replica");
            TimeZone.setDefault(TimeZone.getTimeZone(a ? "GMT+14:00" : "GMT-12:00"));
            File root = new File("/data/local/tmp/mt-phase2-"+args[0]);
            File dir = new File(root,"data");
            check(dir.getCanonicalFile().equals(dir), "unsafe path");
            check(args[1].equals("seed") ? dir.mkdir() : dir.isDirectory(), "seed once per fresh pair");
            BufferedReader in = new BufferedReader(new InputStreamReader(System.in,"UTF-8"));
            JSONObject input = new JSONObject(in.readLine());
            String server = new AccountApi(input.getString("server")).getServer();
            AccountSession session = new AccountSession(server,input.getString("accountId"),input.getString("token"));
            SyncReplicaProbe probe = new SyncReplicaProbe(dir,a,session);
            try { probe.step(args[1]); } finally { probe.db.close(); }
            System.out.println("PASS " + args[0] + " " + args[1]);
        } catch (Throwable t) {
            // Never log exception text, payloads, account identifiers or session material.
            System.err.println("FAIL " + stage + " " + t.getClass().getSimpleName());
            for (StackTraceElement e : t.getStackTrace()) if (e.getClassName().equals("SyncReplicaProbe"))
                System.err.println("probe line " + e.getLineNumber());
            System.exit(1);
        }
    }
}
