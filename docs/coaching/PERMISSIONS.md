# Coaching permissions

Policy and required checks, not test results. See [SPEC](SPEC.md) and [CHECKLIST](CHECKLIST.md). Deny unlisted actions. Columns refer to one owner's diary and one selected coach–owner pair. A second coach can use **their own** direct grant, never the selected pair's rights. Registration, knowing an ID and coaching another coach confer no access.

## Phase 3 · direct access only

| Resource / action | Owner | Viewer | Editor | Second coach | Unrelated |
| --- | --- | --- | --- | --- | --- |
| List links (never codes) | Own | Own | Own | Own only | None here |
| Invite, confirm, change role, revoke | Yes | No | No | No | No |
| Leave selected link | No | Yes | Yes | No | No |
| Read food, portions, totals, weight, goals and history | Yes | Yes | Yes | Own grant | No |
| Correct/delete existing food or weight | Yes | No | Yes | Own editor grant only | No |
| Create food/weight or change goals | Yes | No | No | No | No |
| Full diary export, recovery, personal sync | Yes | No | No | No | No |
| Open shared dashboard shell | Never on self | Own pair | Own pair | Own pair only | No |

**Grant lifecycle.** Invite a specific registered account, never self. Only that recipient may preview owner and scope and accept the single-use code within 15 minutes. Neither invitation nor acceptance grants diary access. The owner verifies the recipient and confirms the exact proposed `viewer` or `editor` role. Allow one active grant per pair. Only the owner can promote or downgrade an active grant; both rotate its UUID. Owner revocation at any stage or coach departure ends the link. Rejoining requires a fresh invitation and confirmation; old IDs and codes never revive.

**Enforcement.** Authenticate every HTTPS POST. Derive identities from session and link, not request claims. Require the current active direct grant and matching coach on every read page and edit. Serialize edits against role changes and revocation; check record ownership and positive base revision, and record the actor. Deny stale rights even on retries (403); report stale revisions only to authorized editors (409). Never fall back to personal sync.

**Offline and revocation.** For this gate, require live authorization for shared views and edits. Keep shared data in memory only, with no offline writes or replay queue. Clear shared views and drafts on stop, switch, disconnect or loss of rights; discard late responses and reauthorize before reopening. Revocation cannot recall information already seen. Personal logging, goals, weight and history remain available offline without an account. Long-term retention after disconnect remains undecided.

## Phase 4 · expanded consent

Phase 3 history means diary records, not superseded values. Change history requires explicit `history:true` for either shared role. Owners see coach identity; peers see relative attribution, not another coach’s username. Android confirmation includes change history for both roles and `collaborative:true` for editors. Only expanded editors may create shared food or weight records or write dated goals. Legacy grants default to neither new permission; role changes rotate the ID and reset omitted rights. Reinvite if needed. Owners can always replace goals. See [evidence](PHASE4.md).

## Future phases · not Phase 4 grants

| Resource / action | Owner | Viewer | Editor | Second coach | Unrelated |
| --- | --- | --- | --- | --- | --- |
| 5 · Schedule/assign plans | Yes | No | Yes | Own editor grant only | No |
| 5–7 · Manage private coach templates, pair layouts and notes | No | Own only | Own only | Own only | No |
| 7 · Read pair comments, replies and check-ins | Yes | Own pair | Own pair | No | No |
| 7 · Post comments/replies | Yes | No | Yes | No | No |
| 7 · Schedule check-ins / submit answers | Answer only | Neither | Schedule only | Neither | Neither |
| 7 · Comment/check-in attachments | Parent rights | Read only | Parent rights | No | No |
| 8 · Read inbox, open destination | Own only | Own only | Own only | Own only | No |

Bind comments to the pair and day, meal, weigh-in or target change. Check both pair and parent on every attachment metadata read, download and upload; require permission to post that specific parent content to attach. No standalone file access. Keep notes off owner devices, exports, restores, activity and notifications. Reusable layouts contain no client data; template assignments are independent copies. Recheck current rights and profile on notification open.

## Required gate checks

- **Gate 3, API:** Exercise every allow and denial above as resources land, including swapped link/record IDs, indirect grants, expired/reused/wrong-recipient codes, unconfirmed links and revoked sessions. Race edits with downgrade, revoke and leave; retry old IDs after promotion and regrant. Verify unchanged records on denial and owner continuity.
- **Gate 3, devices:** Cold-start on My diary; hide the switcher without accessible diaries. Check persistent profile name and one-tap return. Switch A → B → home during slow reads/saves; verify no leaked history, searches, recents, drafts or misdirected writes. Disconnect mid-edit, reconnect and try a stale notification fixture. Verify offline owner edits survive restart.
- **Later gates:** Probe cross-pair attachments and private layouts directly; inspect owner and second-coach responses, devices, exports and restores for notes. Repeat stale routing with real notification links in Phase 8.
