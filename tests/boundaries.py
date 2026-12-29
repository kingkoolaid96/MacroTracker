"""Run from the repository root. Android UI code must go through Diary."""
from pathlib import Path
import re

for file in Path("src").rglob("*.kt"):
    if file.name == "Diary.kt":
        continue
    for line_no, line in enumerate(file.read_text().splitlines(), 1):
        assert not re.search(r"\b(writableDatabase|readableDatabase|execSQL|rawQuery)\b", line), (
            file, line_no, "Move SQL into Diary"
        )
print("SQLite boundary checks passed")
