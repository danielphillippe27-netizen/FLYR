# Field reliability repairs — November 6, 2026

Scope: native WolfGrid iOS. User reports and screenshots cover Sailors Landing, Port Darlington Road and Caspian Square. Existing working-tree edits were retained. No production records were rewritten; no commit, deployment, device installation or App Store release was performed.

## Changes

- Status sync: acknowledge only the local edit corresponding to a completed sync. An older response must not overwrite a newer dirty campaign status or clear a newer Farm outcome's pending flag. Network reads preserve a newer cached revision. Failed acknowledgement storage remains retryable.
- Door credit: Do Not Knock produces no visit event, does not increment local visit count and removes local session door/conversation credit when replacing a visited outcome.
- Rendering: compatibility manual-pin layers remain hidden; the normal address layers display pins in address mode. Unit overlays own their colors and the uncovered parent roof remains neutral.
- Geometry stability: merged parcel polygons use deterministic ring/edge ordering so unchanged geometry does not trigger spurious source replacements.
- Selection: switching units clears previous slice selection. Selecting an address suppresses whole-roof highlighting and its selection height increase.
- Parcels: current explicit address parcel links supersede stale tile links. Older pins without explicit parcel links can match one unoccupied containing parcel. Multiple candidate homes or overlapping parcel matches stay unresolved.
- Reverse-geocoded townhomes: even a single known address can have its roof segment clipped to its parcel. Partial coverage does not hide the remainder of the building.
- Condo / Units: existing unit-entry action is named explicitly. An unresolved building address can be filled by Mapbox reverse geocoding, remains editable, and users can add units incrementally. Shared-civic-address condo units do not create artificial townhome slices. Unit labels/records provide the grouping; this does not introduce a separate persistent building classification field.

## Validation

Final result: **60 passed, 0 failed, 3 skipped** on iPhone 17 Pro / iOS 26.3.1 Simulator. Build and test succeeded; `git diff --check` passed. The skipped checks require unavailable local Bowmanville fixtures. See `test-summary.json` and `simulator-tests.log`. Result bundle: `/tmp/WolfGrid-field-repair/Logs/Test/Test-WolfGrid-2026.11.06_22-06-30--0500.xcresult`.

Tests cover local SQLite persistence and delayed acknowledgements, status event semantics, session door counts, polygon clipping, ambiguous parcel inference, actual Mapbox layer visibility, and unit-label handling.

## Remaining device/data checks

- Verify the exact photographed rows in the user's signed-in campaign on the phone, including existing historical parcel conflicts. Synthetic geometry tests do not establish correctness of those saved links.
- Mark attempted then talked with delayed connectivity; switch views and reopen the campaign. Confirm the latest state survives and sync completes.
- In building mode, tap adjacent townhome parcels repeatedly in top-down and pitched views; verify one unit highlight and no pin cylinders. Switch to address mode and verify one marker per saved home.
- Add Do Not Knock to an untouched home and to an already visited home; check current session credit and the reopened session summary.
- Use Condo / Units on an unresolved building, check the suggested address, add one unit, then return to add another. Live geocoder responses and device interaction were not exercised by the simulator unit suite.

## Build storage

The external SSD filled during the initial build. Generated Index.noindex and Build/Intermediates.noindex caches from DerivedData-map-toggle were moved to /tmp/WolfGrid-relocated-build-cache; source files were preserved. Verification builds use /tmp/WolfGrid-field-repair. Initial failed/intermediate builds are not release evidence.
