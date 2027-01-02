#!/usr/bin/env bash
# source ~/MacroTracker/phase1/env.sh; cd ~/MacroTracker/coaching-app
# Parent builds matching build/app.jar + build/MacroTracker-II.apk once.
# Optional before boots: bash tests/sync-replica.sh build
# Use two persistent disposable AVDs (one running at a time), same fresh synthetic
# owner, trusted fixture HTTPS origin. Restore any adb reverse mapping each boot.
# Set ANDROID_SERIAL for each boot. MT_SESSION_FILE points to a local mode-600
# temporary one-line JSON {"server":"https://...","accountId":"...","token":"..."}.
# No shell tracing. Remove host file after testing. Separate tokens per AVD OK.
# In order, one line per boot (each step reopens SQLite in a fresh app_process):
# bash tests/sync-replica.sh A seed baseline
# bash tests/sync-replica.sh B seed baseline edit1
# bash tests/sync-replica.sh A edit1 lost publish1
# bash tests/sync-replica.sh B conflict1 resolve1 edit2
# bash tests/sync-replica.sh A pull1 edit2
# bash tests/sync-replica.sh B publish2
# bash tests/sync-replica.sh A conflict2 resolve2 finish paused
# bash tests/sync-replica.sh B finish paused
# A lost deliberately discards the committed response before local acceptance.
# Optional: after A edit1, interrupt fixture transport, run A interrupted,
# restore transport then A lost publish1. No network calls by edit1/edit2 themselves.
# Repeat with new synthetic owner + fresh overlays, or run A reset and B reset
# on their respective stopped-test replicas before reseeding with the new owner.
set +x
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
replica=${1:?expected build, A or B}
shift
if [[ $replica != build ]]; then
    [[ $replica == A || $replica == B ]] && (( $# )) || exit 2
    [[ ${ANDROID_SERIAL:-} =~ ^emulator-[0-9]+$ ]] || { echo 'Disposable emulator required' >&2; exit 2; }
    device() { adb -s "$ANDROID_SERIAL" "$@"; }
    [[ $(device shell getprop ro.kernel.qemu | tr -d '\r') == 1 ]] || exit 2
    remote=/data/local/tmp/mt-phase2-$replica
    if [[ $# == 1 && $1 == reset ]]; then
        device shell "rm -rf '$remote' && test ! -e '$remote'"
        exit
    fi
    for action in "$@"; do
        case $replica:$action in
            ?:seed|?:baseline|?:edit1|?:edit2|?:interrupted|?:finish|?:paused|\
            A:lost|A:publish1|A:pull1|A:conflict2|A:resolve2|B:conflict1|B:resolve1|B:publish2) ;;
            *) echo 'Invalid replica step' >&2; exit 2 ;;
        esac
    done
    session=${MT_SESSION_FILE:?provide synthetic session file}
    [[ -f $session && ! -L $session && -O $session && -s $session && $(stat -c %a -- "$session") == 600 ]] || {
        echo 'Expected owner-only session file' >&2; exit 2;
    }
fi
platform="$ANDROID_HOME/platforms/android-35/android.jar"
apk=build/MacroTracker-II.apk
cache=$HOME/MacroTracker/phase2/replica-probes
mkdir -p "$cache"
key=$(sha256sum tests/{SyncReplicaProbe.java,sync-replica.sh} build/app.jar "$apk" | sha256sum | cut -d' ' -f1)
probe=$cache/$key.jar
if [[ ! -s $probe ]]; then
    (
        flock 9
        [[ ! -s $probe ]] || exit 0
        work=$(mktemp -d "$cache/work.XXXXXXXX")
        trap 'rm -rf -- "$work"' EXIT
        javac -proc:none --release 8 -d "$work" -classpath "$platform:build/app.jar:$KOTLIN_HOME/lib/kotlin-stdlib.jar" tests/SyncReplicaProbe.java
        "$ANDROID_HOME/build-tools/35.0.0/d8" --min-api 26 --lib "$platform" --output "$work/probe.jar" "$work"/*.class
        mv "$work/probe.jar" "$probe"
    ) 9>"$HOME/MacroTracker/coach-compile.lock"
fi
[[ $replica != build ]] || exit 0
device shell "umask 077; test ! -L '$remote' && mkdir -p '$remote' && chmod 700 '$remote' && test ! -L '$remote/data'"
# A fast emulator shutdown can persist directory entries but lose file contents.
bin=$remote/$key
expected=$(sha256sum "$probe" "$apk" | cut -d' ' -f1)
verified() {
    [[ $(device shell "cd '$bin' && sha256sum '$key.jar' MacroTracker-II.apk" 2>/dev/null | tr -d '\r' | cut -d' ' -f1) == "$expected" ]]
}
if ! verified; then
    device shell "umask 077; mkdir -p '$bin'"
    device push "$probe" "$apk" "$bin/" >/dev/null
    verified || { echo 'Replica artifact mismatch' >&2; exit 1; }
fi
for action in "$@"; do
    # No device session file, command-line credential or pseudo-terminal echo.
    device shell -T "umask 077; CLASSPATH='$bin/$key.jar:$bin/MacroTracker-II.apk' app_process /system/bin SyncReplicaProbe $replica $action" <"$session" |
        grep -Fx "PASS $replica $action"
done
device shell sync
