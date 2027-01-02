"""JVM goal editing regression and Android integration boundaries. Run from repo root."""
from pathlib import Path
import os
import subprocess
import tempfile

ui = Path('src/ui')
form = ui / 'GoalForm.kt'
assert form.exists(), 'Missing reusable goal form'
manager = (ui / 'MacroManager.kt').read_text()
dashboard = (ui / 'Dashboard.kt').read_text()
assert 'GoalValues(db.goalsAt(day))' in dashboard and 'db.get("noTargets"' not in dashboard
for token in ('db.goalsOn(', 'db.goalsAt(', 'db.saveDatedGoals(', 'goalWeights(', 'GoalConfirmation(',
              'setOnDragListener', 'visibleMacros', 'db.transaction', 'draft.goalSnapshot'):
    assert token in manager, token
assert 'db.saveGoals(' not in manager and 'db.set("noTargets"' not in manager
print('Owner dated goals and local layout wiring passed')

probe = r'''package dev.koolaid.macrotracker.rewrite
import org.json.JSONArray

fun main() {
    val legacy = GoalValues("""["2111.89","123.456","200",null,"25","24"]""")
    check(legacy[0] == 2111.89 && legacy[1] == 123.456 && legacy[2] == null && legacy[4] == null)
    check(legacy[6] == null && legacy[7] == null)
    check(GoalValues(null)[0] == defaults[0].toDouble())
    val partial = GoalValues("""["1900",null,null,null,null,"14"]""")
    check(partial[1] == null && partial[4] == null)
    check(partial[2] == defaults[2].toDouble() && partial[3] == defaults[3].toDouble())
    val updated = JSONArray(partial.encode(mapOf(0 to "1950")))
    check(updated.get(0) == "1950" && updated.get(5) == "14")
    check(updated.isNull(1) && updated.isNull(4))
    check(updated.get(2) == defaults[2] && updated.get(3) == defaults[3])
    val saved = legacy.encode(mapOf(2 to "150", 3 to "", 6 to "165.25", 7 to "-,5"))
    check(SyncWire.valid("goals:2024-02-29", saved))
    val precise = GoalValues("""["2000","101",null,null,null,"234","167.1234567890123456789","-0.001"]""")
    val edited = JSONArray(precise.encode(mapOf(0 to "2100")))
    check(edited.get(6) == "167.1234567890123456789" && edited.get(7) == "-0.001")
    val row = JSONArray(saved)
    check(row.length() == 8 && row.get(0) == "2111.89" && row.get(1) == "123.456")
    check(row.get(2) == "150" && row.isNull(3) && row.isNull(4) && row.get(5) == "34")
    check(row.get(6) == "165.25" && row.get(7) == "-0.5")
    val current = GoalValues(saved)
    check(current[7] == -0.5)
    val maintain = JSONArray(current.encode(mapOf(6 to "", 7 to "0")))
    check(maintain.isNull(6) && maintain.get(7) == "0")
    check(JSONArray(current.encode(mapOf(7 to "+.25"))).get(7) == "0.25")
    check(JSONArray(current.encode(mapOf(7 to ""))).isNull(7))
    for ((i, text) in listOf(0 to "", 0 to "0", 1 to "-1", 2 to "2.1", 6 to "-1", 6 to "0",
            6 to "1.999", 7 to "--2", 7 to "NaN", 7 to "1e1", 7 to "0.111")) {
        check(current.invalid(mapOf(i to text)) == i) { "$i accepted $text" }
    }
    val replace = GoalConfirmation(true)
    check(!replace.ready(saved) && !replace.ready("changed") && replace.ready("changed"))
    check(GoalConfirmation(false).ready(saved))
}
'''
app = Path('build/app.jar').resolve()
android = Path(os.environ['ANDROID_HOME']) / 'platforms/android-35/android.jar'
compiler = Path(os.environ['KOTLIN_HOME']) / 'bin/kotlinc'
with tempfile.TemporaryDirectory() as d:
    fixture = Path(d) / 'Probe.kt'
    fixture.write_text(probe)
    jar = Path(d) / 'goals.jar'
    cp = f'build/json.jar:{app}:{android}'
    subprocess.run(['flock', Path.home() / 'MacroTracker/coach-compile.lock', compiler, form, 'src/sync/SyncWire.kt', fixture,
                    f'-Xfriend-paths={app}', '-cp', cp, '-include-runtime', '-d', jar], check=True)
    subprocess.run(['java', '-cp', f'{jar}:{cp}', 'dev.koolaid.macrotracker.rewrite.ProbeKt'], check=True)
for token in ('db.', 'AlertDialog', 'ScreenDraft', 'restored', 'page.', 'CoachApi('):
    assert token not in form.read_text(), token
for token in ('fun Main.goalForm(', 'IME_FLAG_NO_PERSONALIZED_LEARNING', 'isSaveEnabled = false',
              'isAttachedToWindow', 'Confirm replacement'):
    assert token in form.read_text(), token
print('Goal editing checks passed')
