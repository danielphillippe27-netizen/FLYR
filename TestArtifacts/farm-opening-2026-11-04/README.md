# Bowmanville Farm opening verification — 2026-11-04

## Current under-five-second work

See [optimized measurements](sub5/measurements.json). Verification is still in progress. The latest online opening measured 2.825 seconds inside the app. An offline repeat exposed an unrelated first-building camera-order problem: the map opened on an isolated rural building instead of the saved residential coverage. A camera correction is building and must pass repeated online/offline checks before completion.

The current optimized metric starts at the actual Open farm area map action and ends after initial preparation is complete, no loading overlay remains, campaign buildings are rendered, and at least 20 saved house-number labels are returned by Mapbox's rendered-feature query. Temporary Mapbox suggestions are excluded. XCTest automation duration is recorded separately. The earlier Debug wall durations below are not directly comparable.

63 focused physical-device regression checks passed, covering shared label behavior, Campaign edits, townhouse status refresh, parcel linking and compact-index integrity/invalidation. Screenshots cover selected viewports; this is not an audit of every address or every Campaign editing action.

## Earlier Debug investigation (historical)

Physical iPhone 18 Pro Max, iOS 27.0.1, Debug build. Existing downloaded farm, cold app launch. Map time begins when tapping Open farm area map; navigation is excluded. XCTest synchronization is included, so this is a comparative UI measurement rather than a pure rendering benchmark.

- Baseline online opening: 33.50 s.
- Improved online: 15.43 s, repeat 15.09 s; final number-and-pan run 15.98 s. Another radio-restoration run took 19.61 s.
- Improved offline: 14.04 s; final number-and-pan run 14.31 s.
- Offline radios explicitly confirmed: Airplane Mode on, Wi-Fi off.
- Final opening plus three panned viewports had rendered house-number labels; screenshots inspected around Trudeau Drive, Galbraith Court, Mearns Avenue, Barley Mill Crescent and Concession Street East.
- 42 focused regression checks passed earlier; three final physical-device UI checks passed.
- Airplane Mode off / Wi-Fi on restored; app restarted without test keep-awake flag.

The main performance fix replaces repeated scans of all home-to-parcel links with a set built once. Shared address-label zoom/opacity rules make saved labels visible at opening zoom and align Farm/Campaign and temporary-label behavior. Campaign metadata, edit overlays, ownership and history remain in their existing paths.

Temporary Mapbox results remain session-only and new lookups need internet. This test verifies saved labels in sampled areas, not every address or an entire campaign editing flow on the phone. No App Store release was performed.
