#!/usr/bin/env bash
# Use only an explicitly selected disposable Android emulator. Does not install the APK.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ANDROID_SERIAL:?Select a disposable emulator with ANDROID_SERIAL}"
[[ "$ANDROID_SERIAL" == emulator-* && $(adb shell getprop ro.kernel.qemu) == 1 ]]
platform="$ANDROID_HOME/platforms/android-35/android.jar"
apk=build/MacroTracker-II.apk
work=$(mktemp -d build/storage.XXXXXXXX)
remote=/data/local/tmp/${work##*/}
trap 'rm -rf -- "$work"' EXIT
adb shell mkdir "$remote"
trap 'adb shell rm -rf "$remote"; rm -rf -- "$work"' EXIT
javac -proc:none --release 8 -d "$work" -classpath "$platform:build/app.jar:$KOTLIN_HOME/lib/kotlin-stdlib.jar" tests/SyncStorageProbe.java
"$ANDROID_HOME/build-tools/35.0.0/d8" --min-api 26 --lib "$platform" --output "$work/probe.jar" "$work/SyncStorageProbe.class"
adb push "$work/probe.jar" "$apk" "$remote/"
adb shell CLASSPATH="$remote/probe.jar:$remote/MacroTracker-II.apk" app_process /system/bin SyncStorageProbe "$remote/data"
