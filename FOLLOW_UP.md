# Mark II follow-up

## Small issues and polish

- Verify online searches on a device. An Open Food Facts test request from the build environment returned HTTP 503. USDA still needs an end-to-end test with a personal key.

- Rotating the device can dismiss an unsaved entry or reset search results. Save first.
- The selected day stays open across midnight. Tap Back to today to return to the current date.
- The weight chart shows the last 30 measurements. Add axis labels and longer ranges.
- Large histories could benefit from paging. Import and export currently run on the UI thread.
- Check narrow navigation labels at high font scales and revisit the existing onBackPressed and scaledDensity deprecation warnings later.
- Recheck live GitHub delivery after the Mark II channel is published. Older builds need one manual update. Consider cleaning old verified download files in a future release; Android may evict cache contents.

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
