# Coach Mode delivery roadmap

[Product specification](SPEC.md) · [Server](https://github.com/kingkoolaid96/MacroTracker-Server)

[Phase 1 passed isolated engineering tests](PHASE1.md). [Phase 2 passed isolated personal sync tests](PHASE2.md). [Phase 3 passed direct-access tests](PHASE3.md). [Phase 4 passed collaborative management tests](PHASE4.md). Phases 5–8 are deferred. [Phase 9 limited alpha review](PHASE9.md) covers Phases 1–4 only. Each checkbox requires evidence, not just code. Use synthetic records throughout. Keep app changes on the coaching branch and version the API contract with the server. Preserve the standalone Android experience at every milestone.

| Phase | Deliverable | Exit test |
| --- | --- | --- |
| 1. Backend and identity | Self-hosted API, migrations, invitation-only enrollment, passkeys and username/password, device sessions and recovery | Reject reused invites, unauthorized access and revoked sessions. Recover a test account on a new device without duplicating it. |
| 2. Optional personal sync | SQLite upgrade, initial reconciliation, food, weight and goal history, owner export and restore | Upgrade a populated offline install. Sync two devices, edit both offline, reconnect in different orders and retry requests. Verify totals, units, dates, deletions and conflicts; preserve standalone operation. |
| 3. Coaching access | Pairing, role grants, revocation, switcher and per-person dashboard shell | Test owner, viewer, editor, second coach and unrelated account. Switch during a slow read, revoke during an edit and reopen a stale notification. No cross-diary data or unauthorized writes. |
| 4. Collaborative management | Direct logging, weight corrections, effective-dated goals and change history | Changes appear on both devices with correct actor. Owner can override any target. Previous dates retain their original targets. |
| 5. Planning | Planned and consumed states, meal/day/week templates, copies and recurrence | Assign to two diaries, customize one, partially confirm then retry confirm-all on both phones. Verify no duplicates, no skipped calories and no template mutation. |
| 6. Analytics | Custom dashboards, historical comparisons, layout templates and optional TDEE | Verify independent layouts, missing days, insufficient weight data and known synthetic trends. Estimates never change goals. |
| 7. Feedback | Private notes, contextual replies and scheduled check-ins | Confirm notes are absent from owner and second-coach responses and exports. Edit a questionnaire and verify old answers retain their original questions. |
| 8. Notifications | Inbox, push, quiet hours, routing and channel preferences | Test both channels separately and together on Android without Google services. Check duplicate delivery, lock-screen privacy, offline catch-up and revoked links. |
| 9. Release review | Security and privacy review, recovery drill, migration and two-device acceptance | Restore an encrypted backup in isolation. Exercise pairing through revocation on two devices, update in place and verify retained records. Record user acceptance separately. |

## Decision gates

- [ ] Before implementation: agree on server stack (proposed Go and PostgreSQL), identity recovery, shared offline policy, retention after disconnect and conflict UI.
- [x] Before shared data: pass personal sync independently. Specify permission checks for every resource, including attachments to comments and check-ins. Test denial at the API, not just hidden buttons.
- [ ] Before analytics and push: approve TDEE methodology, coverage thresholds and a self-hostable push transport. Define how incomplete days are marked.
- [ ] Before deployment: obtain separate infrastructure approval. Document TLS, storage encryption, secrets, backup rotation and restore, rate limits, updates and incident response. Review security before any public exposure.
- [ ] Before client rollout: review consent, retention, export and deletion obligations. Obtain explicit release approval. Start with personal use, then invited friends and family before wider use.
