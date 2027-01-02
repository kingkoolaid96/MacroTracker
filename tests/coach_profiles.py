from pathlib import Path
main = Path('src/Main.kt').read_text()
assert 'profiles.attach(' in main and 'profiles.stop()' in main
controller = Path('src/ui/CoachProfiles.kt').read_text()
for marker in ('FLAG_SECURE', 'gate.live(', 'gate.clear()', 'SessionVault(', 'api.write(ticket.id', 'api.read(ticket.id', 'onLost(', 'postDelayed(', 'My diary', 'coachDashboard('):
    assert marker in controller, marker
for forbidden in ('main.db', 'Diary(', 'SharedPreferences', 'putExtra(', 'File('):
    assert forbidden not in controller, forbidden
assert 'coachAccess(session)' in Path('src/ui/AccountSettings.kt').read_text()
dashboard = Path('src/ui/CoachDashboard.kt').read_text()
for marker in ('coachEntry(', 'goalForm(', 'Log food', 'Log weight', 'Change history', 'diary.goalsAt(selected) ?: diary.current'):
    assert marker in dashboard, marker
assert 'CoachApi(account).history(ticket.id' in controller
assert 'history("", cursor)' in Path('src/ui/AccountSettings.kt').read_text()
print('Profile isolation and lifecycle wiring passed')
