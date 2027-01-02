import android.content.Context;
import android.content.ContextWrapper;
import dev.koolaid.macrotracker.rewrite.*;
import java.io.File;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;

// Run like sync-storage.sh with SyncStorageProbe replaced by SyncPauseProbe.
public final class SyncPauseProbe extends ContextWrapper {
    private final File dir;
    private SyncPauseProbe(File dir) { super(null); this.dir = dir; }
    public File getDatabasePath(String name) { return new File(dir, name); }
    public Context getApplicationContext() { return this; }
    public boolean isDeviceProtectedStorage() { return false; }

    public static void main(String[] args) throws Exception {
        File dir = new File(args[0]);
        if (!dir.mkdir()) throw new AssertionError("fresh directory required");
        PersonalSyncCore core = PersonalSyncCore.INSTANCE;
        AccountSession session = new AccountSession("https://sync.invalid", "local", "");
        for (boolean offline : new boolean[]{false, true}) {
            checkPause(dir, core, session, offline);
        }
        System.out.println("Signed-in and offline sync pause serialization and restore passed");
    }

    private static void checkPause(File dir, PersonalSyncCore core, AccountSession session, boolean offline) throws Exception {
        try (Diary db = new Diary(new SyncPauseProbe(dir))) {
            SyncLedger ledger = SyncLedger.Companion.open(null, SyncTypesKt.syncOwner(session));
            ledger.enable();
            db.putSyncState(ledger.encode());
            String backup = db.backup();
            try {
                db.restore(backup);
                throw new AssertionError("enabled restore allowed");
            } catch (IllegalArgumentException expected) { /* explicit pause required */ }
            FutureTask<Void> pause = new FutureTask<>(() -> {
                if (offline) core.pauseOffline(db);
                else core.pause(db, session);
                return null;
            });
            Thread worker = new Thread(pause, "pause");
            // Hold the exchange monitor across the simulated prepare-to-send gap.
            synchronized (core) {
                worker.start();
                long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
                while (!pause.isDone() && worker.getState() != Thread.State.BLOCKED) {
                    if (System.nanoTime() >= deadline) throw new AssertionError("pause did not contend");
                    Thread.yield();
                }
                if (pause.isDone() || !core.status(db, session).getEnabled())
                    throw new AssertionError("pause bypassed exchange monitor");
            }
            pause.get(5, TimeUnit.SECONDS);
            if (core.status(db, session).getEnabled()) throw new AssertionError("pause not persisted");
            String paused = db.syncState();
            db.restore(backup);
            if (!paused.equals(db.syncState()) || !core.status(db, session).getBound())
                throw new AssertionError("restore lost binding");
        }
    }
}
