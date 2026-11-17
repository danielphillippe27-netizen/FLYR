# iOS saved house note retention

Scope: local campaign-address notes during ordinary status changes. This is one confirmed defect, not a complete field-state audit.

## Defect and correction

`CampaignRepository.updateStatusLocally` previously replaced both the cached notes column and the encoded status row with the incoming optional note. A status-only edit therefore removed an existing note locally. The canonical outcome RPC preserves an existing note when the incoming note is blank, except for an intentional reset to `none`.

The local save now follows that rule, including `untouched` (which maps to `none`). Bulk edits preserve each address's own note. Supplied replacement notes are trimmed as in the SQL RPC. The outgoing queued payload remains the original edit; it does not resend preserved cached notes over newer server notes.

No database migration is needed. This does not recover notes already lost from a local cache, change draft autosaving, or change the server.

## Automated checks

Two repository regression tests cover:

- A saved note followed by a status-only change, closing the database connection, and reopening from disk.
- Latest status, visit count, stored note column, encoded row, and queued mutations after reopen.
- An older acknowledgement arriving after the later edit, followed by the current acknowledgement and a stale read.
- Bulk changes with omitted, empty, and space-only notes; separate notes remain attached to the correct homes.
- Replacement notes and intentional `none` / `untouched` resets.

The two regression tests failed on the pre-fix build with 14 assertion failures. The isolated simulator uses iOS 18.6 because the shared iOS 26.3 simulator failed to start its test runner.

Post-fix result: **24 tests passed, 3 skipped, zero failures** across `FarmMapPerformanceTests`, `AddressStatusPersistedRPCTests`, and `CampaignMutationConflictTests`. The app and tests compiled successfully. No phone installation or release was performed.

Result bundle: `/Users/danielphillippe/Library/Developer/Xcode/DerivedData/WolfGrid-eabkxnkqglobihekqxiqfahnukpo/Logs/Test/Test-WolfGrid-2026.11.06_22-12-37--0500.xcresult`.

These are local database and simulated acknowledgement tests. They do not exercise a real network reconnect, live server retry deduplication, or physical-phone UI restoration.

## Phone acceptance check

Use a test campaign with downloaded offline data and two test homes.

1. Save a different note on each home and record their current visit counts.
2. Disable connectivity. Change one status, then make a bulk status-only change to both homes.
3. Close and reopen each card. Confirm the latest status and each home's original note.
4. Lock/unlock the phone and switch away from and back to the app; check again.
5. Force-close and relaunch while still offline; check both homes again.
6. Reconnect. Wait for queued work to finish, then reopen and refresh both homes. Confirm notes and statuses remain and each intended visit is counted once.
7. Intentionally reset one test home. Confirm its note clears and the other home's note remains.

Record app version/build, campaign and test-home identifiers, interruption, expected/actual result, and whether the work was pending sync. Do not put client note contents in diagnostic logs.
