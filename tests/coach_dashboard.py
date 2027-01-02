"""Run from checkout after sourcing phase1/env.sh with a built app.jar and json.jar."""
import os
from pathlib import Path
import subprocess
import tempfile

source = Path("src/ui/CoachDashboard.kt")
assert source.exists(), "missing shared dashboard"
probe = r'''package dev.koolaid.macrotracker.rewrite
import java.time.LocalDate
import org.json.JSONArray

fun main() {
    val day = LocalDate.parse("2024-02-29")
    val link = CoachLink("grant", "owner-1", "coach_2", "viewer", "active", "coach")
    val food = CoachRow("food:00000000-1111-2222-3333-444444444444", 4,
        """["2024-02-29","Rice","Lunch","100","50.125","0","200","3.14159",null,"0",null]""")
    val weight = CoachRow("weight:$day", 5, """["160.125"]""")
    val goal = CoachRow("goals:2024-02-28", 2, """["2100","110",null,null,null,"1"]""")
    val rows = listOf(food, weight, goal, goal.copy(id="goals:current", rev=6,
        value="""["2200",null,null,null,null,""]"""), CoachRow("weight:2024-03-01", 7, null))
    val view = SharedDiary(link, rows)
    val item = view.meals.getValue(day).single()
    check(item.first === food && item.second.meal == "Lunch")
    check(item.second.value(0) == 100.25 && item.second.value(2) == null)
    check(view.weights[day]?.second == 160.125 && view.weights.size == 1)
    check(view.days == listOf(day, day.minusDays(1)))
    check(view.goalsAt(day)?.get(0) == 2100.0 && view.goalsAt(day)?.get(1) == null)
    check(view.goalsAt(day.minusDays(2)) == null && view.current?.first() == 2200.0)
    check(view.current?.get(2) == defaults[2].toDouble())
    check(SharedDiary(link, emptyList()).days.isEmpty())
    for (bad in listOf(link.copy(side="owner"), link.copy(state="accepted"),
                       link.copy(role="unknown"), link.copy(owner=link.coach))) {
        check(runCatching { SharedDiary(bad, rows) }.exceptionOrNull() is IllegalArgumentException)
    }
    val editor = SharedDiary(link.copy(role="editor"), rows)
    check(!view.canEdit(food) && !view.canEdit(weight))
    check(editor.canEdit(food) && editor.canEdit(weight) && !editor.canEdit(goal))
    check(!editor.canEdit(weight.copy(rev=8)) && !editor.canEdit(rows.last()))
    val changed = JSONArray(editor.correct(food, mapOf(4 to "75", 9 to "")))
    check(changed.getString(4) == "75.0" && changed.isNull(9) && changed.isNull(8))
    check(changed.getString(7) == "3.14159" && changed.getString(2) == "Lunch")
    check(JSONArray(editor.correct(food, mapOf(6 to "210"))).getString(4) == "50.125")
    check(JSONArray(editor.correct(weight, mapOf(0 to "159,25"))).getDouble(0) == 159.25)
    fun rejected(block: () -> Unit) {
        check(runCatching(block).exceptionOrNull() is IllegalArgumentException)
    }
    rejected { editor.correct(weight, mapOf(0 to "160.125")) }
    rejected { editor.correct(weight, emptyMap()) }
    rejected { view.correct(food, mapOf(4 to "50")) }
    rejected { editor.correct(goal, mapOf(0 to "1200")) }
    rejected { editor.correct(food, mapOf(4 to "3.5")) }
    rejected { editor.correct(food, mapOf(6 to "")) }
    rejected { editor.correct(food, mapOf(5 to "2")) }
    for (bad in listOf("0", "-1", "NaN", "159.253", ""))
        rejected { editor.correct(weight, mapOf(0 to bad)) }
    val today = day.plusDays(30)
    val chart = SharedDiary(link, rows + listOf(
        weight.copy(id="weight:${day.plusDays(1)}"), weight.copy(id="weight:$today"),
        weight.copy(id="weight:${today.plusDays(1)}")))
    check(chart.trend(today).map { it.first } == listOf(day.plusDays(1), today))
    println("shared dashboard checks passed")
}
'''

home = Path.home() / "MacroTracker"
app = Path("build/app.jar").resolve()
android = Path(os.environ["ANDROID_HOME"]) / "platforms/android-35/android.jar"
compiler = Path(os.environ["KOTLIN_HOME"]) / "bin/kotlinc"
with tempfile.TemporaryDirectory() as d:
    fixture = Path(d) / "Probe.kt"
    fixture.write_text(probe)
    jar = Path(d) / "probe.jar"
    api = Path("src/coaching/CoachApi.kt")
    cp = f"build/json.jar:{app}:{android}"
    subprocess.run(["flock", home / "coach-compile.lock", compiler, source, fixture, api, "src/account/AccountApi.kt",
                    f"-Xfriend-paths={app}", "-cp", cp, "-include-runtime", "-d", jar], check=True)
    subprocess.run(["java", "-cp", f"{jar}:{cp}", "dev.koolaid.macrotracker.rewrite.ProbeKt"], check=True)

# Android host contract: rendering and editing must not escape the supplied subtree.
ui = source.read_text()
for token in ("fun Main.coachDashboard(", "WeightChart(", "Previous day", "Newer dates", "Next day",
              "History", "Save correction", "Confirm deletion", "isAttachedToWindow",
              "IME_FLAG_NO_PERSONALIZED_LEARNING", "isSaveEnabled = false"):
    assert token in ui, token
for forbidden in ("db.", "AlertDialog", "DatePickerDialog", "SharedPreferences", "CoachApi(",
                  "setContentView(", "ScreenDraft", "Main.day", "page."):
    assert forbidden not in ui, forbidden
