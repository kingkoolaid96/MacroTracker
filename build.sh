#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
: "${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK directory}"
: "${KOTLIN_HOME:?Set KOTLIN_HOME to the Kotlin compiler directory}"
tools="$ANDROID_HOME/build-tools/35.0.0"
platform="$ANDROID_HOME/platforms/android-35/android.jar"
stdlib="$KOTLIN_HOME/lib/kotlin-stdlib.jar"
compile() {
    java -cp "$KOTLIN_HOME/lib/*" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect -jvm-target 1.8 "$@"
}
source ocr.sh
fetch build/zxing.jar https://repo.maven.apache.org/maven2/com/google/zxing/core/3.5.3/core-3.5.3.jar 8d8064c1636fdaef7189dd9055c7d59950a8940a12f2293956446ec3c109fd82
# org.json is only used for JVM tests. Android has its own implementation.
fetch build/json.jar https://repo.maven.apache.org/maven2/org/json/json/20240303/json-20240303.jar 3cf6cd6892e32e2b4c1c39e0f52f5248a2f5b37646fdfbb79a66b46b618414ed
compile -classpath "$stdlib:build/zxing.jar:build/json.jar" src/scanning/Barcode.kt src/search/Off.kt src/nutrition/Model.kt src/nutrition/Formatting.kt src/ui/LoggingSession.kt src/scanning/Label.kt src/search/Search.kt src/search/Candidate.kt src/search/Ranking.kt src/search/SearchUi.kt tests/RankingChecks.kt tests/SearchUiChecks.kt src/updates/Releases.kt tests/UpdateChecks.kt tests/SearchChecks.kt tests/Checks.kt -d build/tests.jar
java -cp "build/tests.jar:$stdlib:build/zxing.jar:build/json.jar" ChecksKt
java -cp "build/tests.jar:$stdlib:build/json.jar" SearchChecksKt
for suite in RankingChecksKt SearchUiChecksKt UpdateChecksKt; do
    java -cp "build/tests.jar:$stdlib:build/json.jar" "$suite"
done
compile -classpath "build/json.jar:$platform:$stdlib" src/account/*.kt src/coaching/*.kt tests/CoachApiChecks.kt tests/ProfileGateChecks.kt src/sync/SyncTypes.kt src/sync/SyncLedger.kt src/sync/SyncWire.kt tests/SyncWireChecks.kt tests/SyncLedgerChecks.kt tests/AccountApiChecks.kt tests/AccountPasskeyChecks.kt tests/AccountPendingChecks.kt -d build/account-tests.jar
for suite in dev.koolaid.macrotracker.rewrite.ProfileGateChecksKt dev.koolaid.macrotracker.rewrite.CoachApiChecksKt AccountApiChecksKt dev.koolaid.macrotracker.rewrite.AccountPasskeyChecksKt dev.koolaid.macrotracker.rewrite.AccountPendingChecksKt dev.koolaid.macrotracker.rewrite.SyncWireChecksKt dev.koolaid.macrotracker.rewrite.SyncLedgerChecksKt; do
    java -cp "build/account-tests.jar:$stdlib:build/json.jar:$platform" "$suite"
done
mkdir -p build/generated build/rclasses
"$tools/aapt2" compile --dir res -o build/resources.zip
"$tools/aapt2" link -I "$platform" --manifest AndroidManifest.xml --java build/generated -o build/unsigned.apk build/resources.zip
javac --release 8 -classpath "$platform" -d build/rclasses build/generated/dev/koolaid/macrotracker/rewrite/R.java
jar cf build/resources.jar -C build/rclasses .
compile -classpath "$platform:$stdlib:build/ocr/classes.jar:build/zxing.jar:build/resources.jar" src/*.kt src/*/*.kt -d build/app.jar
"$tools/d8" --min-api 26 --lib "$platform" --output build build/resources.jar build/app.jar "$stdlib" build/ocr/classes.jar build/zxing.jar
(cd build && zip -q unsigned.apk classes.dex lib/arm64-v8a/*.so assets/*)
"$tools/zipalign" -f 4 build/unsigned.apk build/aligned.apk
key="${HOME}/.android/macrotracker-test.keystore"
if [[ ! -f "$key" ]]; then
    mkdir -p "$HOME/.android"
    (umask 077; keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=MacroTracker Test")
fi
"$tools/apksigner" sign --ks "$key" --ks-pass pass:android --out build/MacroTracker-II.apk build/aligned.apk
"$tools/apksigner" verify --verbose build/MacroTracker-II.apk
"$tools/aapt" dump badging build/MacroTracker-II.apk | grep -E '^(package|sdkVersion|targetSdkVersion|launchable-activity)'
sha256sum build/MacroTracker-II.apk
