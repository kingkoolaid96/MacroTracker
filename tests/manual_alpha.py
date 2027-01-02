"""Source guards for coaching-only Android wiring. Run from the repository root."""
from pathlib import Path
import re
import xml.etree.ElementTree as ET

src = Path("src")
main = (src / "Main.kt").read_text()
settings = (src / "ui/Settings.kt").read_text()

flow = (src / "ui/UpdateFlow.kt").read_text()
assert "checkUpdates(false)" in main and '"Settings •"' in main
assert "updates.onChange = null" in main
assert 'action("Check for updates") { checkUpdates(true) }' in settings
assert 'action("Download update", true)' in settings and 'installUpdate(it)' in settings
assert 'Manual installation only' not in settings
assert 'discover(installed.code().toInt())' in flow
assert 'verifiedInstaller(item)' in flow and 'file.readFully().contentEquals(data)' in flow
assert 'startActivity(intent)' in flow

# Visibility and launch must be limited to a single trusted APK handler.
manifest = ET.parse("AndroidManifest.xml")
a = "{http://schemas.android.com/apk/res/android}"
queries = manifest.findall("queries/*")
assert len(queries) == 1 and queries[0].tag == "intent", "expected narrow installer query"
assert [(node.tag, node.attrib) for node in queries[0]] == [
    ("action", {a + "name": "android.intent.action.VIEW"}),
    ("data", {a + "scheme": "content", a + "mimeType": "application/vnd.android.package-archive"}),
]
installer = (src / "updates/Updates.kt").read_text().split("fun Activity.verifiedInstaller")[1].split("const val apkMime")[0]
for term in ("queryIntentActivities(intent,", "MATCH_DEFAULT_ONLY or PackageManager.MATCH_SYSTEM_ONLY",
             "it.exported && it.enabled && it.applicationInfo.enabled",
             'checkPermission("android.permission.INSTALL_PACKAGES", it.packageName) == PackageManager.PERMISSION_GRANTED ||',
             'checkSignatures("android", it.packageName) == PackageManager.SIGNATURE_MATCH',
             ".single()", "return intent.setClassName(handler.packageName, handler.name)"):
    assert term in installer, term
assert installer.count("return ") == 1 and "FLAG_GRANT_READ_URI_PERMISSION" in installer

# All instances serialize AtomicFile access, never downloads or document I/O.
assert "\nprivate val checkpointLock = Any()" in flow, "missing process-wide checkpoint lock"
assert "private fun Main.checkpoint()" in flow
assert "fun Main.readCheckpoint() = synchronized(checkpointLock) { checkpoint().readFully() }" in flow
assert "fun Main.hasCheckpoint() = synchronized(checkpointLock) {" in flow
prepare = flow.split("private fun Main.prepareInstaller")[1].split("internal fun Main.installUpdate")[0]
before, locked = prepare.split("synchronized(checkpointLock) {")
assert "verifiedInstaller(item)" in before and "checkpoint()" not in before
for term in ("file.startWrite()", "file.finishWrite(output)", "file.failWrite(output)",
             "file.readFully().contentEquals(data)"):
    assert term in locked.split("\n    }")[0], term
assert "checkpoint()" not in main + settings
assert re.search(r'if \(code == 12\) \{\s*task\(.*?val bytes = readCheckpoint\(\).*?openOutputStream', main, re.S)
assert re.search(r'thread \{\s*val .*?hasCheckpoint\(\).*?runOnUiThread', settings, re.S)

# Both the current diary and old checkpoints require consent before the picker.
assert 'action("Export backup") { confirmExport() }' in settings
assert 'action("Export pre-update backup") { confirmExport(previous = true) }' in settings
warning = settings.split("private fun Main.confirmExport(")[1].split("private fun Main.document(")[0]
for term in ("plaintext", "not encrypted", "health diary", "cloud", "anyone with access"):
    assert term in warning.lower(), term
assert re.search(r'confirm\(.*?"Export anyway",?\s*\)\s*\{\s*document\(true, previous\)\s*\}',
                 warning, re.S)
assert settings.count("document(") == 3 and settings.count("ACTION_CREATE_DOCUMENT") == 1
assert 'action("Restore Mark II backup") { document(false) }' in settings
assert "ACTION_OPEN_DOCUMENT" in settings and "db.restore(" in main

# Keep the existing Account action discoverable to offline users.
assert 'action("Account") { accountSettings() }' in settings
assert "pause sync" in settings.lower() and "offline" in settings.lower()
print("Update and export source guards passed")
