# Working on MacroTracker

- Target Android only. Use Kotlin, platform UI and SQLite. Preserve the solarpunk palette, readable meters and compact dashboard.
- Keep logging, history, weight and goals usable offline without accounts. Network calls belong in optional food search. Keep credentials out of logs and exports.
- Prefer direct, readable code. Add abstractions for concrete needs only. Explain each new dependency, its size cost and why platform APIs are insufficient.
- Aim for a release APK under 10 MB and about 5,000 lines of app source. Measure release size. Keep tests and readability even if targets slip.
- Test portion conversions, missing nutrients, date boundaries, editing and deleting entries, persistence, database upgrades and backup round trips. Use synthetic fixtures. Never commit real diary data or signing keys.
- Use transactions for imports. Validate before replacing data. Preserve the previous database on failure.
- Retain GPL-3.0-only and applicable attribution. Do not bring over Flutter build files or generated artifacts.
- Work on rewrite. Leave main and default branch settings alone until the owner requests a switch.
