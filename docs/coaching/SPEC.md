# MacroTracker II — Coach Mode specification

Design only · [Delivery roadmap](ROADMAP.md) · [Server repository](https://github.com/kingkoolaid96/MacroTracker-Server)

The diary belongs to the person logging. A coach can monitor progress, correct records and plan meals without taking control away from that person. Start with personal use, then friends and family, and eventually invited clients. Use one Android app, not separate client and coach editions.

## Profiles and navigation

| Active profile | Landing screen | Coaching dashboard |
| --- | --- | --- |
| My diary, including when I have a coach | Existing diary | Never visible |
| Someone who granted me access | Their individual dashboard | Visible only to me as their coach |
| No accessible shared diaries | Existing diary, no profile switcher | None |

Open on My diary after a cold start. No global coaching tab or aggregate client dashboard. Keep the active person's name visible throughout shared views and provide a one-tap return to My diary. Reuse the diary, weight history, charts, meal editor and goal screens. Switching clears the previous profile's visible data and scopes searches, recents, drafts, history and queued writes to the correct diary. A delayed save must never follow a profile switch.

Example: I open A's dashboard, review yesterday's meals, then switch to B. I see B's dashboard, not A's notes or yesterday's editor. Returning home removes all coaching controls. If A also coaches B, that grants me no access to B.

## Relationships and rights

Registration and diary sharing are different invitations. The owner invites a specific coach using an expiring, single-use QR or code, verifies the recipient, confirms permissions and can change or revoke them. Show the recipient exactly what will be shared. A coach can leave. No shared passwords or transitive access.

| Action | Owner | Viewing coach | Editing coach |
| --- | --- | --- | --- |
| Read food, portions, totals, weight, goals and history | Yes | Yes | Yes |
| Log, correct or remove food and weight | Yes | No | Yes |
| Change targets and assign plans | Yes | No | Yes |
| Manage access or export the full diary | Yes | No | No |
| Open a coaching dashboard or private notes | No | Own only | Own only |

Private notes, layouts and coach templates are coach-owned, separate from diary records. Two coaches never see each other's private content. Shared feedback and check-ins are scoped to the participating pair; viewing access alone does not authorize posting. The owner always retains editing rights. **No goal locking, approval gates or coach veto.**

Goal changes include effective dates, author, previous and new values. Support calories, tracked nutrients, target weight and weekly change. Future targets must not rewrite earlier adherence. Resolve overlapping changes explicitly. Day-specific schedules are a follow-up design decision.

## Three ways to manage meals

1. **Direct logging:** record consumed food immediately on behalf of the owner, including past dates. Record the actor and preserve the original portion and nutrient precision.
2. **Planning:** schedule foods, meals or days. Visually distinguish planned from eaten and keep totals separate. Confirm one item or all remaining items, change amounts, substitute or skip. Preserve the original plan for comparison. Confirmation creates one linked consumed record, even after a retry. Skipped and pending items never count as intake.
3. **Templates:** save meals, whole days or weeks from scratch or from diary entries. Copy to dates, schedule repeats and assign independent copies to multiple people. Customizing one assignment never changes the source or another diary. Changing a recurring series must preserve completed meals. Personal planning uses the same tools without requiring a coach.

## Individual dashboards

Enable, hide and reorder widgets per coach–client pair. Save reusable layout templates without client data. Offer date ranges and comparisons with previous periods. Each widget identifies its time window, units and data coverage.

- Daily intake versus targets, weekly averages, calorie and nutrient adherence.
- Weight trend, rate of change and progress toward target weight.
- Logging consistency, planned versus consumed meals, recent activity, check-ins and private notes.
- Optional maintenance estimate (TDEE) from recorded intake and smoothed weight trend. Proposed default: 28 days. Distinguish absent, partial and confirmed days; never assume missing intake is zero. Suppress unreliable estimates, explain why and show coverage and confidence when available. Validate the method and minimum data requirements before release. Never adjust targets automatically.

## Feedback and notifications

- Private notes stay off client devices, shared exports, activity feeds and notifications. Attach shared comments and replies to days, meals, weigh-ins or target changes. No standalone chat.
- Coaches build reusable, schedulable questionnaires with ratings, numbers, yes/no, choices and free text. Retain the question version with each response so edits do not rewrite past answers. Clients answer from their normal app, without dashboard access.
- Provide an in-app inbox with read state plus Android push without mandatory Google Play Services. Independent event/channel settings and quiet hours. Cover invitations, replies, assignments, goal changes, due/submitted check-ins and disconnection. Notify relevant recipients, not the actor. No routine logging pings. Use generic lock-screen text; validate current access and destination before opening a link.

## Data and trust boundaries

Standalone Kotlin/SQLite logging, goals, weight and history stay offline and account-free. Synchronization is optional and independently useful for a single person's devices. Support custom server addresses, invitation-only accounts, passkeys and username/password linked to one identity, verified recovery and device sign-out. Joining a server must not discard local records. Keep provider credentials and device preferences local.

Use HTTPS, encrypted storage and backups, and server-enforced authorization. **Not end-to-end encrypted:** trusted server operators can read records. Disclose this before sync. Never include real diaries, credentials or deployment secrets in public development material. Owner export and recovery must not expose another user's private material.

Use stable record and operation IDs, revisions, deletion markers and transactional retries. Merge independent edits; surface competing edits and delete/edit races instead of silently overwriting them. Show pending, failed and last-synced states. Respect diary calendar dates across time zones. The owner can always work offline. Proposed first release: require a live permission check for shared views and edits; never let a stale queued write bypass revocation. Drop shared data on loss of access. Revocation cannot recall information already seen.

## Scope limits

Nutrition and body weight only. No additional fitness metrics, direct messaging, goal locks or automated coaching alerts. End-to-end encryption and commercial billing are outside this release. This specification does not authorize a deployment or publication of an APK.
