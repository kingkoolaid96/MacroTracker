# Android sideload updates

This is an experimental Android APK channel, not Google Play. The package is
`org.macrotracker.macro_tracker`. Users of older builds without the updater must
first install an updater-capable APK manually over their existing installation.
Every APK must have a strictly increasing Android `versionCode` and the same
signing identity; channel update APKs must use a code of at least 3.

Update discovery, download, installer approval and data preservation were tested
through consecutive updates on a disposable API 30 x86_64 emulator. This does
not establish behavior on a physical device, ARM64, other Android versions or
OEM installers. Back up app data before trying experimental builds.

## Signing and first installation

In-place updates require the same package and signing identity. The previously
distributed APK's certificate SHA-256 is
`c7fda3f7d75f09e2350645e1823dabed814cf8c191f3b89e07215c6d336f0c73`.
The matching debug keystore is retained outside the repository; set
`MACROTRACKER_HOME` to its parent workspace so it is available at
`$MACROTRACKER_HOME/Signing/debug.keystore`. Protect it and keep a secure
backup. Do not commit or upload a keystore, signing credentials, or private
keys. Losing or changing the key prevents ordinary in-place updates; uninstalling
to install a differently signed app may delete app data. Back up data before
testing. A same-key update is intended to preserve data, but is not a substitute
for a backup.

This is an Android debug signing setup, **not a production signing guarantee**.
The standard debug-key mechanism is not a strong production-key-management
scheme; a debug APK may also be debuggable. The current Gradle release
configuration uses a debug signing config. Configure the build environment to
use the retained key securely; do not assume another machine's automatically
generated debug key matches it. Verify each built APK's actual certificate.
Changing to a stronger key is a separate migration problem, not an in-place
upgrade by default.

For the first manual update, use an updater-capable arm64 APK with a versionCode
higher than the installed build and the matching signing key. A verified build 2
can serve as a bootstrap, or a newer channel APK can be installed directly.
Check it manually, for example (adjust paths):

```sh
SDK_TOOLS="$ANDROID_HOME/build-tools/36.0.0"
APK=/absolute/path/to/bootstrap-build-2.apk
"$SDK_TOOLS/aapt" dump badging "$APK"
"$SDK_TOOLS/apksigner" verify --verbose --print-certs "$APK"
```

Confirm package, a versionCode greater than the installed build, exactly one
signer, successful signature verification and the fingerprint above. The update
preparation tool below intentionally rejects build 2 but accepts channel builds
from 3 onward. Install the verified APK manually over the existing app, without
uninstalling. Android may require permission and confirmation. Stop if package
or signature verification or installation fails; confirm the app's version and
data on the device. Older builds cannot use in-app updates until an
updater-capable APK is installed.

## Prepare a future update locally

Build a complete arm64 APK from the intended source and matching key. Set its
Android versionCode higher than every released and installed version (first
possible channel code: 3); the tool cannot know previous releases. For example,
once the build environment is configured, `flutter build apk --debug
--target-platform android-arm64 --build-name 1.0.0 --build-number 3` selects
build 3; it produces a **debug** APK and does not itself guarantee the key.
For the retained key, setting
`ANDROID_USER_HOME="$MACROTRACKER_HOME/Signing"` makes Android's debug signing
configuration use the retained `debug.keystore`; still verify the final APK's
certificate, because environment and Gradle settings can change. Do not assume
the requested Flutter build number is the packaged Android version code:
`--split-per-abi` changes the code. For example, build number 2 produced ARM64
version code 2002 here. Always inspect the APK and use the actual code in the
release tag; a later update must exceed the installed code.
Avoid overwriting a previously prepared artifact. An input filename can be any
name:

```sh
SDK_TOOLS="$ANDROID_HOME/build-tools/36.0.0"
APK=/absolute/path/to/update-build-3.apk
python3 -B tool/android_update_release.py --verify "$APK" \
  --aapt "$SDK_TOOLS/aapt" --apksigner "$SDK_TOOLS/apksigner"
```

On success, the JSON reports `version_code`, `tag`, `asset_name`, `size_bytes`
and `sha256`. The verifier checks size (maximum 500 MiB), ZIP integrity, a
nonempty `lib/arm64-v8a/libflutter.so`, package and version from `aapt`, and a
successful `apksigner verify` with the single expected certificate. It computes
the APK's SHA-256. It rejects detected changes during verification; use a
trusted, non-writable-by-others directory and keep the file unchanged thereafter.
It does not prove the app is functional, safe, built from the claimed source,
compatible with every device, or newer than already-published builds. It does
not write a release or call GitHub. The `--publish` flag is not implemented and
fails without publishing.

For a future upload, make a private scratch copy named exactly
`MacroTracker-update-arm64.apk` and **re-run the verifier on that copy**. Record
its size, SHA-256 and tag from the JSON; do not alter it afterward. Run the
unit tests offline with:

```sh
PYTHONDONTWRITEBYTECODE=1 python3 -B test/tool/test_android_update_release.py -v
```

## Update discovery limitations

Requests use GitHub's maximum of 100 releases per page. Single-page checks make
one request; multi-page checks traverse all pages twice, comparing ordered release
records (including identities and metadata) and validated pagination state.
Observable changes, partial results, errors, timeouts and rate limits fail the
check; they do not mean the app is up to date. Published releases and
prereleases in the `android-update-` channel must have a canonical positive
decimal version code no greater than 2100000000; invalid or unsupported channel
tags fail the check rather than concealing an update. Drafts and tags outside
that exact prefix are ignored. Valid channel releases at or below the installed
version are ignored even if their other metadata is malformed.

A check is bounded to 25 pages per pass, at most 50 requests total, 2 MiB per
response and 16 MiB of retained comparison strings. A validated advertised last
page above 25 fails immediately. If a next page is still needed at page 25,
including when a full page has no Link header, the check fails closed rather
than requesting page 26. Even exactly 2,500 records can fail if no last page
was advertised, because a full final page without a next link cannot establish
completeness without another request. An HTTP 200 response also fails if its
declared content length or streamed body exceeds 2 MiB, as does a check whose
retained comparison strings exceed 16 MiB. For any of these structural limits,
the UI reports that the release history is too large and maintainer action is
required; retrying alone cannot fix unchanged release data.

This is a bounded safeguard, not unlimited discovery or a guarantee of available
quota. GitHub's nominal unauthenticated limit is 60 requests per hour per shared
IP; other applications, devices, checks or retries can consume it, and the
remaining quota can be lower. Repeated checks may exceed the hourly allowance
and fail until it resets; the app does not track a shared hourly quota. Comparing
full records can cause safe false failures when unrelated fields change. GitHub
offset pagination provides no snapshot: even matching passes cannot prove
consistency if records change between reads or after the check completes.

## Manual GitHub release (future authorization required; untested)

The following is a checklist, not an automated or tested publisher. No release,
tag, commit, or push is authorized by merely running the verifier. If any check
fails, stop; do not replace assets, overwrite a release/tag, or delete a draft.
Resolve the issue explicitly. In particular, do not treat a failed or inaccessible
remote lookup as proof that a tag is absent.

1. With separate authorization, ensure the source worktree is clean and the
   exact source commit used for the build is recorded. Check the intended GitHub
   repository `kingkoolaid96/MacroTracker` and branch via fresh remote reads;
   its branch tip must equal that local commit. Check all existing releases and
   tags, and confirm the emitted `android-update-<versionCode>` tag is unused.
   Choose a code higher than every previous build. Do not modify `main` as part
   of this checklist.
2. Create a **draft prerelease** for the emitted tag, targeting the exact build
   commit, and upload only the verified scratch copy, exactly named
   `MacroTracker-update-arm64.apk`. Recheck for competing tag/release creation;
   manual checks are subject to races and are not an atomic reservation.
3. Before publishing, fetch the draft's GitHub API metadata using an account
   able to read drafts. Confirm draft/prerelease status, tag and target commit;
   exactly one asset, its exact name, `state` of `uploaded`, byte size, and
   GitHub `digest` equal to `sha256:` plus the local SHA-256. Independently read
   the **remote tag ref**, peel annotated tags to the underlying commit, and
   verify that commit equals the recorded source commit **before publishing**;
   a draft's `target_commitish` is not proof of where an existing tag points.
   If the remote tag does not yet exist, cannot be resolved, or points elsewhere,
   stop. Any separate tag creation requires explicit authorization, followed by
   a fresh remote resolution and the same checks. If the digest is missing or
   any field differs, stop and leave the draft intact. These manual checks can
   race with changes after the reads and do not reserve or lock the tag/release.
4. Only after those checks and explicit authorization, publish the draft as a
   prerelease. Re-fetch the release and remote tag; confirm published/non-draft
   status, tag, tag-resolved commit, target, exactly one uploaded asset, name,
   size and digest again. If anything differs, stop and report it; do not
   silently delete or overwrite anything. API metadata checks do not prove a
   downloaded copy installed successfully.

GitHub metadata and its digest come from the same service, so a compromised
repository or GitHub account can replace both; the digest primarily detects
corruption and substitution relative to that metadata. The signing key is a
separate trust boundary, and its compromise defeats that protection. Android
still requires the user's installer approval for each update; this is not a
silent installer. Validate download, signer/package/version checks, permission
handling, confirmation, data preservation, failure paths, and restart behavior
on a real device before relying on the channel. The current handoff opens a
trusted Android system installer and does not wait for a result or reserve a
fixed installer slot. If a prompt is lost, return to the app and retry; retrying
may require network access. Android can evict a cached APK at any time. An APK
already offered to an installer is never overwritten or proactively deleted by
the app; retained APKs can occupy storage until Android or the user clears the
cache. Clearing it can interrupt a pending installation. Legacy URI-backed files
remain isolated from the new handoff cache.
