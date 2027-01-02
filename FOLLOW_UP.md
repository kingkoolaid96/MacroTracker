# Mark II follow-up

## Coaching access follow-ups

- Expose history and collaboration flags in link listings to hide unsupported actions on legacy grants instead of relying on server denial. Consider same-role reauthorization with fresh consent and grant rotation. Keep recurring schedules separate from effective dates.

- Consider dismissing the secure access-management dialog and its invitation code on backgrounding, as shared diaries already do. Test physical-device lifecycle and untouched fractional fields through the actual keyboard.
- Consider optional profile labels instead of registered email. Repeat stale-destination checks against actual notification links when Phase 8 lands.

## Personal sync follow-ups

- Consider earlier cancellation between pages while preserving serialized pause. Refresh after dialog dismissal without replacing editor drafts.
- Define recovery for a server restored behind the device cursor or returning a missing record for a positive base. Keep rejecting inconsistent acknowledgments until reconciled.
- Automate the separate pause probe, add direct v1/v2 fixtures and malformed dated-goal restore coverage, and repeat export privacy checks when coach notes exist.

## Account follow-ups

- Measure slow Android Keystore reads and writes and move remaining blocking work off the UI thread if needed.
- Distinguish devices with custom labels and clarify the signed-out state when a session has been remotely revoked.
- Recheck Credential Manager bundles and cancellation on a physical Android 14+ device with an associated test domain. Confirm recovery code handling after process death separately from rotation.

## Small issues and polish

- Recheck provider performance on slow networks. Live Open Food Facts has been exercised on Android; successful USDA use was reported by the owner.

- Recheck rotation during entry, search and camera handoff. In-memory drafts do not survive process death.
- The selected day stays open across midnight. Tap Back to today to return to the current date.
- The weight chart uses 30 calendar days, not the last 30 entries. Consider longer ranges.
- Recent foods are paged. Large saved-food libraries and weight histories still load in full. Import and export run on the UI thread.
- Check narrow navigation labels at high font scales and revisit the existing onBackPressed and scaledDensity deprecation warnings later.
- Recheck the in-app installation flow after updater changes. Android may evict cached downloads.

## Later work

- Add a Mark I importer after validating against a real export. Never replace the original database.
- Consider separate saved recipes and an option to copy individual meal groups.
- Establish a stable release signing process before distributing production builds.

## Scanner

- Test on-device camera handoff, rotation during review, and images with glare or curved packaging.
- Improve column detection and add cropping. Single-column English panels with gram weights are the initial target.
- Consider optional builds for other CPU architectures.

## Alpha 4

- Test camera capture on curved packages and verify in-memory OFF login on a physical device. Monitor OFF migration away from its session endpoint.
- Consider continuous scanning and an option to attach a barcode to an existing saved food.
- The current OFF publishing flow only adds missing products. It does not correct existing listings or upload package photos.
