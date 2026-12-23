# Mark II follow-up

## Small issues and polish

- Verify online searches on a device. An Open Food Facts test request from the build environment returned HTTP 503. USDA still needs an end-to-end test with a personal key.

- Rotating the device can dismiss an unsaved entry or reset search results. Save first.
- The selected day stays open across midnight. Tap Today twice from another tab to jump to the current date.
- The weight chart shows the last 30 measurements. Add axis labels and longer ranges.
- Large histories could benefit from paging. Import and export currently run on the UI thread.
- USDA credentials are session-only and may need re-entry after rotation.

## Later work

- Add a Mark I importer after validating against a real export. Never replace the original database.
- Consider separate saved recipes and an option to copy individual meal groups.
- Establish a stable release signing process before distributing production builds.
