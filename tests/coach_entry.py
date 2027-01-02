"""Focused Kotlin form checks; run after sourcing phase1/env.sh and building app.jar."""
import os
from pathlib import Path
import subprocess
import tempfile

source = Path("src/ui/CoachEntry.kt")
assert source.exists(), "missing inline coach entry form"
probe = r'''package dev.koolaid.macrotracker.rewrite
import java.time.LocalDate
import org.json.JSONArray

fun main() {
    val day = LocalDate.parse("2024-02-29")
    fun rejected(block: () -> Unit) {
        check(runCatching(block).exceptionOrNull() is IllegalArgumentException)
    }
    val (key, value) = coachWeightRecord(day, "176,25")
    check(key == "weight:2024-02-29" && value == """["176.25"]""")
    for (bad in listOf("", "0", "-5", "NaN", "175.125", "1e2"))
        rejected { coachWeightRecord(day, bad) }
    fun food(title: String = "Rice", base: String = "85", amount: String = "1.25", unit: Int = 1,
             kcal: String = "120", protein: String = "") =
        coachFoodRecord(day, title, "Late lunch", base, amount, unit, listOf(kcal, protein, "24", "0", ""))
    val (id, data) = food()
    check(id.startsWith("food:") && SyncWire.valid(id, data) && id != food().first)
    check(data == """["2024-02-29","Rice","Late lunch","85.0","1.25","1","120.0",null,"24.0","0.0",null]""")
    val grams = JSONArray(food(amount = "65", unit = 0).second)
    check(grams.getDouble(4) == 65.0 && grams.getString(5) == "0")
    val serving = JSONArray(food(amount = ".5", unit = 2, kcal = "0").second)
    check(serving.getDouble(4) == 0.5 && serving.getString(5) == "2" && serving.getDouble(6) == 0.0)
    rejected { food(title = " ") }
    rejected { food(title = "a".repeat(4096)) }
    rejected { food(unit = 0) }
    rejected { food(unit = 3) }
    rejected { food(amount = "1.001") }
    rejected { food(amount = "0") }
    rejected { food(base = "0") }
    rejected { food(base = "85.1") }
    rejected { food(kcal = "") }
    rejected { food(kcal = "2.5") }
    rejected { food(protein = "-1") }
    rejected { food(protein = "1.5") }
    rejected { food(amount = "1" + "0".repeat(307), unit = 2) }
    println("coach entry checks passed")
}
'''

app = Path("build/app.jar").resolve()
android = Path(os.environ["ANDROID_HOME"]) / "platforms/android-35/android.jar"
compiler = Path(os.environ["KOTLIN_HOME"]) / "bin/kotlinc"
with tempfile.TemporaryDirectory() as d:
    fixture = Path(d) / "Probe.kt"
    fixture.write_text(probe)
    jar = Path(d) / "probe.jar"
    cp = f"build/json.jar:{app}:{android}"
    subprocess.run(["flock", Path.home() / "MacroTracker/coach-compile.lock", compiler, source,
                    fixture, f"-Xfriend-paths={app}", "-cp", cp, "-include-runtime", "-d", jar], check=True)
    subprocess.run(["java", "-cp", f"{jar}:{cp}", "dev.koolaid.macrotracker.rewrite.ProbeKt"], check=True)

ui = source.read_text()
for token in ("fun Main.coachEntry(", "Log weight", "Log food", "Serving weight (g)", "Cancel", "isAttachedToWindow",
              "IME_FLAG_NO_PERSONALIZED_LEARNING", "isSaveEnabled = false", "IMPORTANT_FOR_AUTOFILL_NO"):
    assert token in ui, token
for forbidden in ("db.", "Dialog", "SharedPreferences", "CoachApi(", "setContentView(",
                  "ScreenDraft", "Main.day", "page.", "pageDraft"):
    assert forbidden not in ui, forbidden
