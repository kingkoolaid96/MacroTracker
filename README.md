# MacroTracker

> **Discontinued.** The original Flutter app (Mark I) is no longer maintained. [MacroTracker II](https://github.com/kingkoolaid96/MacroTracker/releases/tag/macrotracker-ii) is its official successor. This branch preserves the original source for reference.

MacroTracker is a local-first Flutter nutrition tracker built around personal calorie and nutrient goals, a compact dashboard, and an editable daily food log.

## Current features

- Calorie progress against a daily goal you set.
- Side-by-side nutrient meters with independent gram goals; choose which nutrients to show (including optional fiber) and reorder them.
- A daily food log with manual entry, Open Food Facts search, and USDA FoodData Central search. Create custom categories for the selected day and move foods between them; categories remain with that day's history and do not carry over to other days.
- Calorie-only additions logged as editable and removable food entries, without inventing macro values.
- Dated weight entries and weight history.

Android is the intended app target; the web build is currently useful as a preview, not a finished release.

## Food sources

Choose Open Food Facts, USDA, or manual entry on the food logging screen. Use **Manage food sources** to sign in with an Open Food Facts account and enter your own [USDA API key](https://fdc.nal.usda.gov/api-key-signup/). Manual entry remains available without either account or key.

On Android, the USDA key is held in encrypted platform secure storage and can be changed or removed in the app. If secure storage is unavailable, the app cannot use the key, but manual entries remain available. In the browser preview, the USDA key is held **only in memory** for the current session, not saved to browser storage, and must be re-entered after a reload or restart. An older preview may have left a key in site storage; clearing site data removes it, but also deletes the browser's local diary data, so back up anything you need first. The Open Food Facts password is not stored; its session is kept in memory, so signing in again is required after the app restarts. Open Food Facts searches are public upstream, but this app requires sign-in before searching. The browser preview does not support Open Food Facts sign-in.

If an Open Food Facts login times out, the app aborts the request and attempts to revoke any late session it receives. A network failure can still leave a server session active if its cookie never reaches the app. Similarly, if sign-out cannot be verified, the app removes its local session and reports the failure, but the server session may remain active.

## AI-assisted development

MacroTracker is heavily AI-coded: AI coding assistants generated substantial portions of the implementation and tests under human direction. The project is reviewed and tested as it develops; AI assistance does not replace credit to upstream contributors.

## Upstream project and attribution

MacroTracker is a separate app derived in part from [OpenNutriTracker](https://github.com/simonoppowa/OpenNutriTracker), the open-source nutrition tracker maintained by Simon Oppowa with contributions from its community. The OpenNutriTracker codebase was used as a code donor and reference. This project is not affiliated with or endorsed by OpenNutriTracker. Thank you to Simon Oppowa and all OpenNutriTracker contributors.

OpenNutriTracker is licensed under the GNU General Public License v3.0. MacroTracker is also distributed under GPL-3.0-only; see [`LICENSE`](LICENSE). Applicable upstream copyright and license notices are retained with reused code.

## License

GPL-3.0-only. See [`LICENSE`](LICENSE).
