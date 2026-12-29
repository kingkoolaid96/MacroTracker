# MacroTracker II

**[Download MacroTracker II for Android](https://github.com/kingkoolaid96/MacroTracker/releases/tag/macrotracker-ii)** · [Active development](https://github.com/kingkoolaid96/MacroTracker/tree/rewrite)

MacroTracker II is the officially maintained version. The [original Flutter app (Mark I)](https://github.com/kingkoolaid96/MacroTracker/tree/legacy) is discontinued. MacroTracker II installs separately and does not automatically transfer your Mark I diary.

Native Kotlin and Android SQLite. The test application ID is `dev.koolaid.macrotracker.rewrite`. Installs alongside Mark I. Android 8 or newer. GPL-3.0-only. AI-assisted development.

## Using the test build

- **Diary** shows the selected date. Tap its date to open the calendar, an entry to edit or delete, or Back to today to return to the current date. Copying the previous day appends all its foods.
- **Add food** keeps the selected day and meal open for multiple entries. Log saves each portion immediately. Done returns to the diary without saving a second time. Choose Online, Recent or My foods, or use Manual entry, Quick calories or Scan. Enter searches from the search box and dismisses the keyboard without submitting in other fields. Choose a meal, then tap a recent food, search online or enter it manually. Tap a diary total to rank foods by their contribution for that date. Repeated portions of the same name are combined. The preview shows calories, protein, carbs, fat and fiber for the amount entered. Missing values show a dash. Manual entry saves to My foods; uncheck Also log to save without logging. Recent pages through distinct diary foods, newest first. Tap the large icon at left to set a category for that food name or return to Automatic. Tap the name to edit the entry. Calories and grams display as whole numbers, truncated after calculation. A positive value below one shows as <1. Ounces, servings and pounds use at most two decimal places. Unedited values retain their original precision. Choose the amount eaten in grams, ounces by weight, or servings. Set the grams per serving and enter nutrition for one such serving. For 245 g dry rice with a label per 100 g, enter 245 g eaten and 100 g per serving. Use dry values for dry weight. Quick calories leave other nutrients unknown.
- **Weight** stores one measurement per date in pounds. The chart covers today and the previous 29 calendar days. The average in lb/week uses a straight line fitted to all weigh-ins in that window, with actual dates for spacing. The separate total below the form covers the last 30 entries. Select a history entry to correct or delete it.
- Tap the pencil in the upper-right corner of the diary summary or open **Macros & goals** in Settings. Check protein, carbs, fat or fiber to show it. Drag the handle or tap to move up. Leave a gram target blank for a total without a meter. Calories remain pinned. Tap Save to apply. Hidden counters retain their goals and logged data. Manual JSON export is available in Settings. Restore replaces all Mark II data in one transaction. Mark I files are unsupported.

Starting with Alpha 16, installing a future update through Settings first saves a private recovery copy. Export it under Local data → Export pre-update backup before the next update replaces it. It cannot survive uninstall or clearing app storage.

Data stays on the device unless exported or an online search is requested. By default, Online searches both configured sources. Use the source filter to limit where the query goes: [Open Food Facts](https://world.openfoodfacts.org/data) (ODbL) or [USDA FoodData Central](https://fdc.nal.usda.gov/). Without a USDA key, combined search uses Open Food Facts alone. Add your own USDA key in Settings to include generic and branded USDA results. Ranking uses your diary on this device, without sending your history. Plain foods with matching names can share one heading across suppliers, including common singular/plural forms. This is a name-based browsing aid, not a claim that the labels are nutritionally interchangeable. Variety and preparation words matter; explicit brand matches and recognized processed products stay supplier-specific. A group heading only expands or collapses the listings. Choose a specific label to see your portion; single results open directly. Unambiguous matches to previously logged names, bases and nutrient values appear first inside the group. Older diary entries do not identify provider IDs, so indistinguishable matches are not marked. Values are never averaged. If a source is unavailable, check the results from the remaining source or use Recent, My foods or manual entry offline. Save the key once in Settings. The replacement field stays blank. Each USDA search reads the saved key and retries a failed unlock once. Settings reports the last USDA search status; a rate limit or connection failure does not require re-entering the key. Android Keystore protects it on this device across restarts and in-place updates. It is excluded from diary backups. Use Remove key to forget it. Clearing app storage or uninstalling removes local data. Check serving units on labels, especially liquids. No tracking SDKs or background sync.

## Android updates

On launch and from Settings → Updates, the app checks the public GitHub release tagged `macrotracker-ii`. No diary contents or credentials are sent to GitHub. No service, scheduled polling or automatic installs. Allow installs from this app if prompted, then tap Download update again. Android asks before replacing the app. To retry after cancellation, return to Settings. Never uninstall to work around an update failure.

Maintainers: reserve this release for Mark II. Publish exactly one uploaded asset `MacroTracker-II-<versionCode>.apk` with the GitHub SHA-256 digest. Keep the channel tag, use a strictly increasing decimal Android version code, and sign with the existing Mark II key outside Git. Do not use a temporary test key. Verify the public metadata, download, certificate and installed version. A missing channel is shown separately from a current version. Legacy tags are not considered.

## Source layout and checks

`src/Main.kt` owns the Android lifecycle, navigation and shared view helpers. Screen functions in `src/ui/` extend `Main` in the same Kotlin package. `LoggingSession` holds the current Add food count and unrounded calorie total; `Drafts` holds in-memory form state. These are not diary records.

Use `src/data/Diary.kt` for SQLite reads and writes. Keep multi-row operations such as saving and logging a food in one transaction. `src/nutrition/` separates calculations from presentation. Provider queries, result grouping and ranking live in `src/search/`; barcode and label processing in `src/scanning/`; release and APK verification in `src/updates/`.

Run `python3 tests/boundaries.py` and `python3 tests/meadow.py` from the repository root. `bash build.sh` runs the Kotlin checks and builds the APK. With a disposable emulator selected via `ANDROID_SERIAL`, run `bash tests/storage.sh` after building to exercise the actual Android SQLite implementation. It uses a temporary synthetic database outside the installed app and does not install or reset it.

## Build a test APK

Use Linux, JDK 21, zip, Android SDK platform 35 and build tools 35.0.0, and the Kotlin 2.0.21 command line distribution. Set ANDROID_HOME and KOTLIN_HOME to their installation roots. Run `bash build.sh`. The script tests portion math, compiles the app, packages it with Android SDK tools and verifies the signature on `build/MacroTracker-II.apk`.

The test keystore is local to the build machine. It is for testing only. Android requires the same signing key for in-place upgrades. Export before uninstalling if switching keys.

## Phone smoke test

1. In airplane mode log 245 g at 370 kcal per 100 g. Expect 906 kcal displayed (906.5 internally). Edit to 123 g, then add a 120 kcal quick entry. Expect 575 kcal displayed (575.1 internally) and unchanged protein after the quick entry.
2. Reopen the app, copy the day forward and edit a copy. Confirm the original day is unchanged.
3. Log two dated weights. Export, delete a test entry and restore. Check both dates and weights.
4. With internet enabled, try both food sources. Review per-100-g data before saving.

See [follow-up items](FOLLOW_UP.md).

## Scan a nutrition label (Alpha 3)

Open **Add food → Scan → Scan nutrition label**. Take a close-up with the system camera or choose an existing photo. Use one upright English nutrition column and include its serving size. Tap the preview to enlarge it. Give the food a name and check grams, calories, protein, carbs, fat and fiber. Unknown values stay blank. Check decimals carefully. This version expects a serving weight in grams and does not convert liquid volumes.

**Save food** stores a reusable food under **Add food → My foods**. Clear **Also log this portion in the diary** to save without eating it. Replacing a saved name does not change past entries. New backups include saved foods. Restoring an older backup without a food library leaves saved foods alone.

OCR runs locally. The app grants the system camera access to a temporary photo and deletes that file after processing. Existing photos remain in place. Photos are excluded from the database and backups.

This APK targets ARM64 Android phones. The build needs curl, unzip and sha256sum. The first build downloads checksum-pinned Tesseract4Android and English tessdata_fast via ocr.sh. Bundling these adds about 5 MB and enables offline recognition without Play Services, a server or a separate model download. See THIRD_PARTY.txt.

For device testing, scan in airplane mode, correct a value and save without logging. Reopen My foods and log half a serving. Verify that the diary shows half of each saved nutrient. Export and restore a backup and check My foods.

## Barcodes and Open Food Facts (Alpha 4)

- **Add food → Scan → Scan barcode** opens the camera, an existing photo or manual number entry. Photograph one entire UPC or EAN code with space on both sides. ZXing decodes it on the phone. Type UPC-A, EAN-8, EAN-13 or GTIN-14 numbers including the check digit. For UPC-E, use the camera or enter the expanded UPC-A.
- My foods is checked first, even offline. A miss sends the barcode to Open Food Facts (OFF). No login is required. Verify the product and its per-100-g values. Check units carefully on liquids. Save it for the next scan. Clear the logging checkbox to save without adding calories to the diary.
- For missing products, scan the English nutrition panel or enter label values manually. If the lookup failed, save locally and retry later from **My foods → Check OFF / contribute**. A barcode can also be saved from a manual lookup.
- **Settings → Sign in to OFF** accepts an existing OFF username and password. Credentials go directly to OFF over HTTPS. The returned session is held only in activity memory. Rotation or closing the activity can clear it. Signing out locally drops the session on this device. No OFF credentials are included in backups.
- **Review contribution** checks for an existing product. Only missing products are eligible. Confirm the barcode, English name, serving weight and each known nutrient against the packaging. **Publish to OFF** submits these fields and an edit comment publicly under your account. Photos, portion eaten, diary, weight and goals are excluded. The app rechecks for an existing product before posting. There is no automatic publishing or retry. If the result is uncertain, verify the public listing first.
- Backups preserve saved barcodes. Old backups remain importable.

The build fetches checksum-pinned ZXing Core 3.5.3 (Apache 2.0) for local decoding without Google Play Services. The org.json jar is only for JVM tests. Barcode tests generate UPC and EAN images and rotate them. OFF tests use simulated HTTP responses without submitting data. For phone testing, try a known barcode twice, using airplane mode on the second scan. Then save an unknown item locally without publishing.
