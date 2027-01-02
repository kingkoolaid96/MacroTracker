"""Source checks for Settings → Account → Personal sync. No network or account required."""
from pathlib import Path

ui = Path("src/ui/AccountSettings.kt").read_text()
connected = ui.split("private fun connected(")[1].split("private fun ")[0]
assert "No diary sync yet" not in ui
assert 'action("Personal sync") { syncSettings(session) }' in connected
assert 'action("Log out")' in connected and 'action("Devices")' in connected
assert '"Personal sync"' not in Path("src/Main.kt").read_text().split("val tabs =")[1].splitlines()[0]
assert "PersonalSync." not in connected

route = ui.split("private fun syncSettings(")[1].split("private data class Device")[0]
for guard in ("main.applicationContext", "request(title, { work(context) }", "pending.remember { syncSettings(session, notice = notice)",
              "live() && isAttachedToWindow && pending.busy == null", "IllegalStateException", "Back to account", "session.server", "session.accountId", "syncPanel("):
    assert guard in route, guard
panel = Path("src/ui/PersonalSync.kt").read_text()
for detail in ("food", "weight", "goals", "library", "trust", "merge", "without replacing",
               "account and server", "paused", "pending", "failed", "last successful", "retry sync"):
    assert detail in panel.lower(), detail
for call in ("enable", "pause", "run", "status"):
    assert f"PersonalSync.{call}(context, session)" in panel
assert 'if (!status.enabled)' in panel
assert 'status.lastSuccess' in panel and 'status.failed' in panel and 'status.pending' in panel
for unsafe in (".message", "session.token", "Log.", "SharedPreferences", "Bundle"):
    assert unsafe not in panel + route

# A record is a choice between two revisions, never a generic bulk overwrite.
for side, decision in (("local", "true"), ("remote", "false")):
    assert f"syncDescription(conflict.id, conflict.{side})" in panel
    assert f'action("Keep {side}") {{ resolve({decision}) }}' in panel
assert "PersonalSync.resolve(context, session, conflict, keepLocal)" in panel
for value in ('"food"', '"weight"', '"goals"', 'Deleted', 'lb', 'kcal', 'units[', 'names[',
              'getString(0)', 'substringAfter', 'No target', 'isNull(', 'getString(5)'):
    assert value in panel, value
for entry in ("chooseServer", "restore", "showSync"):
    body = ui.split(f"private fun {entry}(")[1].split("private fun ")[0]
    assert 'offlinePause()' in body, entry
pause = ui.split("private fun LinearLayout.offlinePause()")[1].split("private fun ")[0]
assert 'action("Pause sync offline")' in pause and 'request("Pausing…", { PersonalSync.pauseOffline(context) })' in pause
assert 'vault' not in pause and 'AccountApi' not in pause and 'restore' in pause
print("Personal sync UI source checks passed")
