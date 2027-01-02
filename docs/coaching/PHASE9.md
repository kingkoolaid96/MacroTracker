# Phase 9 · limited coaching alpha review

**Scope:** Phases 1–4 only. Planning, advanced analytics, feedback and notifications are deferred. This is not a pass of the full nine-phase gate, real-phone acceptance, or approval for clients. See [operations](OPERATIONS.md) and [two-installation collaboration evidence](PHASE4.md).

## Revisions and results · 2027-01-02

- Android 2.0.0-alpha28, signed v2/v3, 6,444,145 bytes, SHA-256 `842fa63c36ddec822bcc30e3869a680486dca24ebd7d1aa2827a8648efeb1a31`. Code/test tree `16f1ddc7b48d4c0cddb83ef486932e5dd9a1b2e7` before documentation. Server [4466e3d](https://github.com/kingkoolaid96/MacroTracker-Server/commit/4466e3dad89bc1f47d3f33e5f69a7cddde449600).
- Android 11/API 30 emulator: installed the published Alpha 23 matching its release digest, disabled Wi-Fi and mobile data, saved 416 kcal, a 2,460 kcal goal and 172.75/173.25 lb on adjacent days. Verified after restart, upgraded without uninstall using `adb install -r`, compared the installed APK hash and observed all values after two more offline restarts. Manual-only update text and plaintext export confirmation appeared. Cancellation left the diary intact.
- JVM, dashboard, goal form, entry, source guards, Android storage and sync probes passed. Signed-in and offline pauses serialized with exchange; restore worked after pause. Preserve local owner binding on pause. One trusted owner per Android profile: logging out does not erase or conceal the diary. Manual JSON backups are not encrypted.
- PostgreSQL 17: all nine Go packages passed race tests, vet and module verification. The 51-request HTTPS matrix passed again. Replacement session recovery preserved identity and diary, invalidated both prior sessions and refused reuse of the old recovery code. Linked passkeys must be enrolled again after recovery. Revocation and recovery races are covered by transaction tests. Independent static re-review found no remaining material issues in the reviewed changes.
- `tests/phase9_restore.sh` rejected the wrong key and restored two synthetic owners, five records including a tombstone, seven events, attribution and active/revoked permissions. Handler comparisons and a subsequent edit with audit passed. Not an off-site recovery test.

## Limits

Manual sideload only. The same package replaces the existing installation, not a second app. Save a private export first; do not uninstall or assume downgrade compatibility. The normal updater channel is not used. Hosting and invitations are separate. Storage encryption is deferred for the personal pilot: anyone with disk or local archive access may read records. Keep off-site copies encrypted. Verify actual backup coverage before reliance. Physical-device passkeys, mail delivery, two-phone acceptance, incident and deletion workflows and all deferred features remain outstanding.
