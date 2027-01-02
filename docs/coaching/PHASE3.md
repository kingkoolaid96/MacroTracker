# Phase 3 — direct coaching access

Isolated engineering gate, not user acceptance or authorization to deploy. See [permissions](PERMISSIONS.md). The test policy requires live access, keeps shared views in memory only and does not queue edits offline. The server checks every shared request. An open view rechecks after 10 seconds with a 20-second lease; network loss, backgrounding, expiry or failed verification closes it. Revocation cannot retract information already seen.

## Build and fixtures

- [Server a7aa580](https://github.com/kingkoolaid96/MacroTracker-Server/commit/a7aa5807a51de2045f5b141faf1ae7a0e1a57a3d), PostgreSQL 17, loopback TLS and synthetic accounts only. All nine packages passed race tests, vet and module verification. Coverage: coaching 90.7%, personal sync 90.6%. The anonymous endpoint regression changed from 404 before registration to 401 after wiring.
- Two persistent Google APIs Android 11 / API 30 x86_64 emulator images, run sequentially. Alpha 25 → signed Alpha 26 in place on both. Both installed hashes matched `aa9f377eedc1670aef42905c19a3930e4896149d6c79e4db73846481213ec64a`, 6,423,665 bytes, APK v2/v3 verified. Existing Android deprecation warnings remain. No physical device or public updater test.
- `build.sh` JVM suites passed, including CoachApiChecks and ProfileGateChecks. Run `python3 tests/coach_dashboard.py` separately with the Android environment after building. Dashboard model, account, access, profile wiring, theme and SQL boundary checks passed. Some UI checks are source guards, not behavioral tests.

## Observed outcomes

1. `tests/phase3_https.py` passed 55 requests for consent, role isolation, conflicting revisions, rotation, revoke, regrant and departure. PostgreSQL tests covered expiry, single consumption, indirect access denial, and blocked writes versus revocation. No owner backup endpoint was added. Future resource checks remain due as those endpoints land.
2. Owner UI created a single-use code for a registered coach. Acceptance via HTTPS left the link pending until owner verification. Confirming viewer, changing to editor and revoking were exercised on Android. The reverse fixture used Android to enter a code and accept, then API confirmation. The coach opened the resulting view-only dashboard. After revocation and coach departure, all four accounts returned empty link lists and the switcher disappeared.
3. Cold start and return showed the personal diary, not a dashboard. Offline signed-out restart preserved a 327 kcal meal. `tests/storage.sh` and `tests/sync-storage.sh` passed on both images, covering local food, weights, goals, history, restore and migration. Shared mode reuses nutrition and chart logic with isolated controls, not the personal SQLite editor. Search, recents and queued writes are not offered in a shared profile.
4. Switching out of A’s food editor showed B’s food, no A content and no editor actions. A weight correction read back as 176.75 lb on A and 175.25 on B. A live downgrade and later a revocation during an open editor returned to My diary. Dropping connectivity and backgrounding also closed shared data.
5. A disposable table lock delayed a read and then a save in separate runs. A waiting PostgreSQL lock was verified before switching. After release, B remained view-only, home remained personal, and the late correction went only to A (177.25 vs B’s unchanged 175.25). The JVM gate rejected stale grant destinations and A→B→A callbacks. Real notification routing remains Phase 8.

Current scope is existing synchronized food and weight corrections or removals, not new shared entries, target changes, plans or the full history UI. Those follow in later phases. Profiles display the registered email. No production policy or release decision is implied.
