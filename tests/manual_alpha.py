"""Source guards for coaching-only Android wiring. Run from the repository root."""
from pathlib import Path
import re

src = Path("src")
main = (src / "Main.kt").read_text()
settings = (src / "ui/Settings.kt").read_text()

# Leave the public updater library intact but unreachable from the coaching app.
for path in src.rglob("*.kt"):
    if path.parent == src / "updates":
        continue
    forbidden = re.search(r"\b(checkUpdates|installUpdate|discover|verifiedInstaller)\b|"
                          r"api\.github\.com|/releases/download/|\.download\s*\(", path.read_text())
    assert not forbidden, (path, forbidden.group())
assert "Manual installation only" in settings
assert "Check for updates" not in settings and "Download update" not in settings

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
print("Manual alpha source guards passed")
