# MacroTracker II · Coach Mode delivery checklist

Source: `kingkoolaid96/MacroTracker` · `feature/coaching` · [ROADMAP](https://github.com/kingkoolaid96/MacroTracker/blob/e499630e952570a4880cd65bbae1dcb59c23d1d7/docs/coaching/ROADMAP.md) (phase numbers and decision gates) · [SPEC](https://github.com/kingkoolaid96/MacroTracker/blob/e499630e952570a4880cd65bbae1dcb59c23d1d7/docs/coaching/SPEC.md) (section names below). [Phase 1 engineering evidence](PHASE1.md); no deployment or APK publication authorized.

Use synthetic records only. Keep one Android app on `feature/coaching`; version the API contract with MacroTracker-Server. For every check, record build/API revision, fixture, expected vs actual result and test evidence; include device/OS for Android runs. At every phase, cold-start offline without an account and verify local food, weight, goals and history survive restart. Tests are not user acceptance.

## Before implementation · unresolved decisions

- [ ] Confirm production recovery policy; the test implementation uses Go, PostgreSQL and a rotating one-time recovery code.
- [ ] Decide shared offline policy (live authorization for every shared view/edit proposed) and retention after disconnect. Owner offline access and dropping shared data on loss of rights are fixed.
- [ ] Agree how users resolve competing edits and delete/edit conflicts; no silent overwrite.

## 1. Backend and identity — [isolated engineering gate](PHASE1.md)

SPEC: Data and trust boundaries; Relationships and rights.

- [x] Define versioned self-hosted API and migrations; verify fresh creation and upgrade with synthetic data.
- [x] Support custom server addresses and HTTPS; verify encrypted storage and backups. Disclose before sync that trusted operators can read records; no end-to-end encryption.
- [x] Separate registration from sharing; reject missing, invalid and reused enrollment invites. Enrollment alone grants no shared diary.
- [x] Link passkeys and username/password to one account; verify each returns the same identity.
- [x] Implement device sessions and sign-out; deny unauthenticated, unrelated and revoked-session requests at the API.
- [x] **Gate 1:** Recover on another device via verified recovery; compare account IDs and record ownership, confirm no duplicate account and no access via revoked session.

## 2. Optional personal sync — [isolated engineering gate](PHASE2.md)

SPEC: Data and trust boundaries.

- [x] Upgrade populated Android SQLite in place. Compare offline food, portions, weight, goals and histories before/after restart; keep provider credentials and device preferences local.
- [x] Reconcile existing local and server records on opt-in; test joining with data on both sides without loss or duplication.
- [x] Persist stable record/operation IDs, revisions and deletion markers. Retry interrupted transactions and lost acknowledgments; verify one effect per operation.
- [x] Show pending, failed and last-synced states; induce failure, restart offline, then retry successfully.
- [x] Merge independent edits; exercise same-record edits and delete/edit races through the proposed resolution UI. Verify both replicas converge.
- [x] Export and restore the owner's diary; compare contents and exclude others' private material. Repeat after Phase 7.
- [x] **Gate 2:** On two Android devices for one owner, edit both offline, restart, reconnect A→B then repeat B→A with retries. Compare totals, precision, units, diary dates across time zones, history, deletions and resolved conflicts. Also verify never-enrolled use.

## 3. Coaching access — [isolated engineering gate](PHASE3.md) · [permission matrix](PERMISSIONS.md)

SPEC: Profiles and navigation; Relationships and rights; Data and trust boundaries.

- [x] Before sharing, map every resource/action to owner, viewer, editor, second coach and unrelated account, including comment/check-in attachments. Require direct API allow/deny tests as each resource lands.
- [x] Issue expiring single-use QR/code for a specific coach. Show recipient scope; require owner verification and permission confirmation. Reject expired, reused, mismatched and unconfirmed grants.
- [x] Allow owner changes/revocation and coach departure. Deny indirect access through another coach; no shared passwords.
- [x] Verify both roles read food, portions, totals, weight, goals and history. Deny viewer mutations and both coaches' access management/full export; preserve owner edits.
- [x] Cold-start on My diary even with a coach. Hide switcher without accessible diaries; never show coaching controls at home. No global tab or aggregate dashboard.
- [x] Open each shared profile on its own dashboard shell. Keep name and one-tap return visible; reuse diary, weight, chart, meal and goal screens.
- [x] Switch A→B→home during slow reads and saves. Clear old views/editors; isolate searches, recents, drafts, history and queued writes. Verify delayed saves never target B instead of A.
- [x] Disconnect during shared use; enforce the live-only test policy. Revoke or downgrade mid-edit, reconnect and replay stale writes: API denies unauthorized changes. Drop inaccessible data; owner still logs offline. Explain revocation cannot recall seen data.
- [x] **Gate 3:** Run the role matrix against API and devices, including coach departure and a stale notification destination fixture. Verify no unauthorized reads/writes or profile leaks; repeat with real links in Phase 8.

## 4. Collaborative management — [engineering evidence](PHASE4.md)

SPEC: Relationships and rights; Three ways to manage meals.

- [x] Let owner/editor log, correct and remove consumed foods and weights, including past dates. Preserve original portion and nutrient precision; record actor.
- [x] Store author, effective date and old/new values for calories, tracked nutrients, target weight and weekly change. Resolve overlaps explicitly.
- [x] Apply historical targets by diary date; test future changes against prior adherence. Day-specific schedules remain an unresolved follow-up.
- [x] **Gate 4:** Compare both devices after corrections and deletions; verify attribution, viewer denial and immediate owner override of every target without locks, approvals or veto.

## 5. Planning — requires Gate 4

SPEC: Three ways to manage meals.

- [ ] Schedule foods, meals and days personally without a coach or as an authorized editor. Deny viewer assignments. Separate planned and consumed displays and totals.
- [ ] Support amount changes, substitutions, skips, single confirmation and confirm-all remaining. Preserve original plan; link exactly one consumed entry per confirmed item.
- [ ] Create meal/day/week templates from scratch and diary entries. Keep coach templates private; copy to dates and assign independent copies.
- [ ] Schedule repeats; edit a series and compare completed meals before/after.
- [ ] **Gate 5:** Assign to two diaries, customize one, skip and partially confirm, then retry confirm-all from both phones. Compare IDs and totals: no duplicates, no pending/skipped intake, no changes to source or other assignment.

## 6. Analytics — requires Gate 5

SPEC: Individual dashboards; ROADMAP decision gates.

- [ ] **Open before analytics and push:** Approve TDEE method, minimum data and coverage thresholds, incomplete-day marking and self-hostable push transport. A 28-day estimate window is proposed, not fixed.
- [ ] Enable, hide and reorder widgets per pair. Save coach-owned layout templates without client data; test reuse across clients and isolation between coaches.
- [ ] Add date ranges and previous-period comparisons; label window, units and coverage per widget.
- [ ] Check daily intake vs targets, weekly averages, calorie/nutrient adherence, weight trend, rate and target progress against known histories.
- [ ] Check logging consistency, planned vs consumed meals and recent activity. Verify notes and check-in widgets after Phase 7 supplies data.
- [ ] Estimate optional TDEE from intake and smoothed weight. Separate absent, partial and confirmed days; never zero-fill missing intake. Explain suppression; show coverage and confidence when available.
- [ ] **Gate 6:** Compare known synthetic trends, missing days and sparse weights to approved expectations. Confirm independent layouts, suppression below thresholds and unchanged goals.

## 7. Feedback — requires Gate 6

SPEC: Feedback and notifications; Relationships and rights.

- [ ] Isolate private notes by coach; exclude from client devices, shared exports, activity and notification payloads.
- [ ] Attach pair-only comments/replies to days, meals, weigh-ins and target changes. Deny viewer-only posting and cross-pair access, including attachments. No standalone chat.
- [ ] Build reusable scheduled questionnaires with ratings, numbers, yes/no, choices and free text. Accept client answers in the normal app without dashboard access.
- [ ] Bind each response to its question version; edit questions and compare old answers with the original wording.
- [ ] **Gate 7:** Inspect owner and second-coach API responses, devices, exports and restored data for leaked notes. Verify pair-specific notes/check-in widgets and reject unauthorized check-in attachments.

## 8. Notifications — requires Gate 7 and approved Phase 6 transport

SPEC: Feedback and notifications.

- [ ] Implement inbox/read state and Android push without mandatory Google Play Services; apply independent event/channel preferences and quiet hours.
- [ ] Verify invitations, replies, assignments, goal changes, due/submitted check-ins and disconnection reach relevant recipients only. Exclude actor, routine logs and private notes.
- [ ] Use generic lock-screen text. Recheck access and destination on tap; deny stale, revoked and wrong-profile destinations without displaying data.
- [ ] **Gate 8:** On Android without Google services, test inbox only, push only, both and neither. Verify quiet hours, offline catch-up, no duplicates per channel, read state, locked-screen privacy and revoked links.

## 9. Release review — requires Gates 1–8

[Limited alpha evidence](PHASE9.md) covers Phases 1–4. Full rollout remains blocked.

SPEC: Data and trust boundaries; Scope limits; ROADMAP decision gates.

- [ ] Review privacy, API authorization and security before public exposure. Check public material contains no real diaries, credentials or deployment secrets.
- [x] Restore an encrypted backup in isolation; compare records, rights and private-data separation. Repeat new-device account recovery.
- [x] Upgrade a populated install in place on Android; identify tested build and compare retained records, goals and histories after offline restart.
- [ ] **Two-device acceptance:** Pair owner and coach phones; test view-only denial, promotion, attributed edits, plans, dashboard, feedback and notifications. Revoke during an edit, retry offline work on reconnect and open an old link. Verify owner continuity and no remaining coach access.
- [ ] **Deployment gate:** Document TLS, storage encryption, secrets, backup rotation/restore, rate limits, updates and incident response. Obtain separate infrastructure approval before deployment.
- [ ] **Rollout gate:** Review consent, retention, export and deletion obligations. Record user acceptance separately from device evidence; require explicit release approval before publication. Stage personal use → invited friends/family → wider invited clients.

Nutrition and body weight only. No additional fitness metrics, automated coaching alerts or commercial billing.
