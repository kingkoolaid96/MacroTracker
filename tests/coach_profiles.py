from pathlib import Path
main = Path('src/Main.kt').read_text()
assert 'profiles.attach(' in main and 'profiles.stop()' in main
controller = Path('src/ui/CoachProfiles.kt').read_text()
for marker in ('FLAG_SECURE', 'gate.live(', 'gate.clear()', 'SessionVault(', 'api.edit(ticket.id', 'api.read(ticket.id', 'onLost(', 'postDelayed(', 'My diary', 'coachDashboard('):
    assert marker in controller, marker
for forbidden in ('main.db', 'Diary(', 'SharedPreferences', 'putExtra(', 'File('):
    assert forbidden not in controller, forbidden
assert 'coachAccess(session)' in Path('src/ui/AccountSettings.kt').read_text()
print('Profile isolation and lifecycle wiring passed')
