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
compile -classpath "$stdlib" src/Model.kt src/Label.kt tests/Checks.kt -d build/tests.jar
java -cp "build/tests.jar:$stdlib" ChecksKt
compile -classpath "$platform:$stdlib:build/ocr/classes.jar" src/*.kt -d build/app.jar
"$tools/aapt2" compile --dir res -o build/resources.zip
"$tools/aapt2" link -I "$platform" --manifest AndroidManifest.xml -o build/unsigned.apk build/resources.zip
"$tools/d8" --min-api 26 --lib "$platform" --output build build/app.jar "$stdlib" build/ocr/classes.jar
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
