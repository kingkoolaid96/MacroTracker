# MacroTracker II

Native Kotlin and Android SQLite. The test application ID is `dev.koolaid.macrotracker.rewrite`. Installs alongside Mark I. Android 8 or newer. GPL-3.0-only. AI-assisted development.

## Using the test build

- **Diary** shows the selected date. Tap its date to open the calendar, an entry to edit or delete, or Back to today to return to the current date. Copying the previous day appends all its foods.
- **Add food** supports manual entry, recent foods and optional online lookup. Choose a meal, then tap a recent food, search online or enter it manually. The preview updates as you edit the portion. Choose the amount eaten in grams, ounces by weight, or servings. Set the grams per serving and enter nutrition for one such serving. For 245 g dry rice with a label per 100 g, enter 245 g eaten and 100 g per serving. Use dry values for dry weight. Quick calories leave other nutrients unknown.
- **Weight** stores one measurement per date in pounds. Select a history entry to correct or delete it.
- **Settings** changes goals, nutrient order and fiber visibility. Export readable JSON to a private location before uninstalling or changing builds. Restore replaces all Mark II data in one transaction. Mark I files are unsupported.

Data stays on the device unless exported or an online search is requested. Search sends the query to [Open Food Facts](https://world.openfoodfacts.org/data) (ODbL) or [USDA FoodData Central](https://fdc.nal.usda.gov/). USDA requires your own API key in Settings. The key is kept in activity memory and excluded from backups. Check serving units on labels, especially liquids. No tracking SDKs or background sync.

## Build a test APK

Use Linux, JDK 21, zip, Android SDK platform 35 and build tools 35.0.0, and the Kotlin 2.0.21 command line distribution. Set ANDROID_HOME and KOTLIN_HOME to their installation roots. Run `bash build.sh`. The script tests portion math, compiles the app, packages it with Android SDK tools and verifies the signature on `build/MacroTracker-II.apk`.

The test keystore is local to the build machine. It is for testing only. Android requires the same signing key for in-place upgrades. Export before uninstalling if switching keys.

## Phone smoke test

1. In airplane mode log 245 g at 370 kcal per 100 g. Expect 906.5 kcal. Edit to 122.5 g, then add a 120 kcal quick entry. Expect 573.25 kcal and unchanged protein after the quick entry.
2. Reopen the app, copy the day forward and edit a copy. Confirm the original day is unchanged.
3. Log two dated weights. Export, delete a test entry and restore. Check both dates and weights.
4. With internet enabled, try both food sources. Review per-100-g data before saving.

See [follow-up items](FOLLOW_UP.md).

## Scan a nutrition label (Alpha 3)

Open **Add food → Scan nutrition label**. Take a close-up with the system camera or choose an existing photo. Use one upright English nutrition column and include its serving size. Tap the preview to enlarge it. Give the food a name and check grams, calories, protein, carbs, fat and fiber. Unknown values stay blank. Check decimals carefully. This version expects a serving weight in grams and does not convert liquid volumes.

**Save food** stores a reusable food under **Add food → My foods**. Clear **Also log this portion in the diary** to save without eating it. Replacing a saved name does not change past entries. New backups include saved foods. Restoring an older backup without a food library leaves saved foods alone.

OCR runs locally. The app grants the system camera access to a temporary photo and deletes that file after processing. Existing photos remain in place. Photos are excluded from the database and backups.

This APK targets ARM64 Android phones. The build needs curl, unzip and sha256sum. The first build downloads checksum-pinned Tesseract4Android and English tessdata_fast via ocr.sh. Bundling these adds about 5 MB and enables offline recognition without Play Services, a server or a separate model download. See THIRD_PARTY.txt.

For device testing, scan in airplane mode, correct a value and save without logging. Reopen My foods and log half a serving. Verify that the diary shows half of each saved nutrient. Export and restore a backup and check My foods.
