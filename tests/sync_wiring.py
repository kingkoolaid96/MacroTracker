"""Keep optional sync off the diary UI thread and outside credential storage."""
from pathlib import Path
src = Path('src/sync/PersonalSyncCore.kt')
assert src.exists(), 'sync coordinator missing'
logic = src.read_text()
assert '"/v1/me"' in logic and '"/v1/sync"' in logic
assert 'it.syncOwner()' in logic or 'session.syncOwner()' in logic
assert 'db.transaction' in logic and 'db.putSyncState' in logic
assert '.prepare(' in logic and '.accept(' in logic
assert 'state.enabled' in logic
assert '@Synchronized\n    fun pause(db:' in logic, 'pause must share the exchange monitor'
assert '@Synchronized\n    internal fun exchange(' in logic
send = logic.split('val reply = api.call("POST", "/v1/sync"', 1)[0].rstrip()
assert send.endswith('check(current() && state(db, session).enabled)'), 'recheck opt-in at dispatch'
assert 'SessionVault(' in logic
assert 'db.backup(' not in logic and 'db.restore(' not in logic
main = Path('src/Main.kt').read_text()
assert 'PersonalSync.foreground(' in main
assert '@Synchronized\n    fun pauseOffline(db: Diary) = db.transaction {' in logic, 'offline pause must wait for exchange'
assert 'SyncLedger.pauseOffline(db.syncState())?.let(db::putSyncState)' in logic
assert 'Diary(context.applicationContext).use { PersonalSyncCore.pauseOffline(it) }' in logic
assert 'require(!JSONObject(it).getBoolean("enabled"))' in Path('src/data/Diary.kt').read_text()
print('Personal sync wiring guards passed')
