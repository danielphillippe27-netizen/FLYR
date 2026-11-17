# Session responsiveness — November 5, 2026

## Changes

- Cache the geometry revision key once within a synchronous preparation snapshot, including nested per-home lookups. Correct optional-value cache handling and invalidate between snapshots.
- Reuse address-session target arrays until geometry changes. Remove duplicate parcel-target preparation after map corrections.
- Do not schedule optional address discovery on every camera frame. Wait for 350 ms of quiet after camera movement or a house tap, and recheck before automatic link commits. Resume from map idle, with the existing retry tick as fallback.
- Resolve home-card details from already loaded map rows before falling back to the complete disk bundle. Existing explicit-address and persisted-link selection rules remain in place.
- Persist session-start spans and debug render-cadence samples. Frame gaps are callback cadence during interaction, not GPU timings or an end-to-end FPS guarantee.

## Measurements

The connected iPhone's existing diagnostic log contained 19 local home-card loads, with a maximum of 1,479 ms, and three visible-address preparation samples, with a maximum of 2,578 ms. These are historical samples, not a controlled before/after run or proof of the sole cause of lag. See `recorded-phone-baseline.json`.

An optimized host Swift microbenchmark with 10,000 home lookups and a 100-point boundary reduced repeated cache-key construction from 120.28 ms to 0.48 ms. This measures that computation only; it is not the complete session-start time. See `key-benchmark.txt` and `benchmark/main.swift`.

## Validation status

Final Debug simulator build and selected regressions passed: 136 tests passed, three existing Bowmanville fixture-dependent tests skipped, zero failures. Suites: BuildingDataServiceTests, FarmLiveAddressSuggestionsTests, FarmMapPerformanceTests and SessionParcelAutoCompleteTargetTests. The new checks cover gesture quiet time, render-gap measurement, nested preparation reuse and optional nil cache values. `git diff --check` passed. Device session-start, pan/pinch and home-tap timing after these changes remains unverified. The initial simulator pass did not install or release the app. No commit, push or release was performed. Existing unrelated workspace edits were preserved.


## Physical-device attempt

After the user requested testing, a signed Debug device build completed and Xcode attempted the readiness UI test on the connected iPhone 18 Pro Max. The device initially reported that it was locked. The test then failed during launch/UI inspection with: `Not authorized for performing UI testing actions.` No session was started by this test and no post-change startup, house-tap or pan result was collected.

A read-only copy of the local session database contained zero unfinished local sessions before the attempt; remote active-session status was not established. The prepared `testBowmanvilleSessionInteraction` scenario is not yet executed or validated on-device. It starts a fresh session only when Start is available, pans three times, attempts a house-card selection without recording outcomes, and attempts to end only the newly created test session. The phone must allow UI automation before this can establish a result.


### Retry after unlock

The `testBowmanvilleSessionInteraction` target compiled successfully on the signed device build. The UI runner then failed before any test steps with `Timed out while enabling automation mode.` A direct device lock-state query reported `passcodeRequired: false` and `unlockedSinceBoot: true`. This attempt did not start a session or measure interactions. The user was asked to check the device's Enable UI Automation setting; its actual state has not yet been verified.


## Completed physical-device runs

After UI Automation was enabled, the signed Debug build was tested on the iPhone 18 Pro Max using the existing Bowmanville Farm (15,195 building targets). This is not a release-build benchmark or a controlled before/after comparison.

- Actual location run: first usable map with numbers 14,618 ms; session-manager activation 1,503 ms; target mapping 546 ms; maximum sampled interaction render gap 250 ms. Starting followed the real phone location outside farm geometry, so house taps missed and were not counted as a pass.
- Controlled run: XCTest temporarily simulated a location inside the farm, then restored real location in teardown. First usable map with numbers 13,165 ms; session-manager activation 1,765 ms; local session persistence 6 ms; subsequent synchronous target mapping 527 ms for 29,300 merged targets. The test's broader start-control wall time was 6.41 seconds and includes automation/prompt probing overhead.
- Controlled house tap: address query 3 ms; complete tap resolution 226 ms; local card load 160 ms (one address). The card was verified onscreen. These are separate spans, not a single tap-to-visible latency claim.
- Controlled interaction render sample: 84 intervals, five over 50 ms, maximum 254 ms. This measures render callback cadence around movement/taps, not pure GPU frame time or pan-only FPS.
- Both test sessions were ended through the app and their summaries closed. Initial cleanup required correcting ambiguous tab-bar selectors and the End button's oversized accessibility bounds. No home outcomes were deliberately recorded; automatic completion was off in the first session's saved payload.

The full test remains FAILED because opening exceeded the existing five-second limit. The controlled run verified session activation, three pans, one house card, and session cleanup. These measurements do not establish that the lag is fixed. Main remaining work includes the campaign-wide mapping block after activation and repeated full map-source work during opening.

Evidence: `phone-session-run.log`, `phone-controlled-run.log`, `phone-house-card.png`, `phone-active-pan.png`. XCTest result: `/tmp/wolfgrid-farm-perf-build/Logs/Test/Test-WolfGrid-2026.11.05_21-12-46--0500.xcresult`.


## Follow-up fixes after the physical-device measurements

- Reuse the offline verification already completed by prefetch rather than immediately running the same package and tile checks twice.
- Prepare session mappings in ordered 128-target batches with cooperative suspension between batches; preserve first-alias precedence. Cancel superseded workers and retry from current geometry if runtime links change. No preparation snapshot spans an await.
- Prepare parcel relationship indexes and parcel auto-completion geometry on background workers; validate session identity, mode, geometry and runtime links before installation.
- Do not clear default feature state for newly introduced parcels. Continue resetting previously linked or selected lots and replaying affected saved states.
- Cache parcel-to-address selection indexes and resolve townhouse fallback searches lazily.
- Keep the 350 ms render-interaction measurement window, but require two seconds of quiet before optional discovery, automatic reconciliation and subsequent full source updates.

Intermediate physical-device passes: session-manager activation 701 and 732 ms (previous controlled pass 1,765 ms). First parcel-link installation fell from 255 to 43 ms; subsequent link updates measured 1–2 ms. Mapping batches measured a maximum of 18 ms before later geometry changes. These measurements are from Debug builds and are not end-to-end touch latency or a release benchmark.

The first intermediate run verified a house card (tap resolution 207 ms, local details 33 ms), three pans and session cleanup; largest sampled render gap was 162 ms. The second run exposed another full-source-refresh hitch (651 ms) and its house taps reached an unresolved-property picker; that run is not a house-selection pass. Further maintenance gating and background parcel preparation followed. Opening still exceeded the five-second test budget.

Selected simulator regressions after the final production-source edits: 140 executed, 137 passed, three fixture-dependent skips, zero failures. The address-membership assertion was then made order-independent to match the existing target model and passed in a focused rerun. New regressions cover initial parcel reset work, parcel aliases, ambiguous auto-completion ownership, address membership and maintenance quiet time.

Intermediate evidence: `fix-pass-1.log`, `fix-pass-2.log`. Final device validation and cleanup follow below.


### Later Debug passes and sync invalidation

The later Debug runs still failed the five-second opening budget (14.720 and 14.626 seconds) and sampled large interaction render gaps (up to 846 and 994 ms). Both verified house selection, ended their own sessions through the UI, and reset simulated location. These runs do not establish smooth panning. Evidence: `fix-pass-3.log`, `fix-pass-4.log`.

Changed the session mapping signature and map-status refresh key to use `geometryGeneration`, not the broader sync/save generation. Acknowledging a saved correction should not invalidate unchanged map geometry. The existing acknowledgement regression verifies that distinction. After this final source change, CampaignMapEditingTests and FarmLiveAddressSuggestionsTests passed 100 tests with zero failures.

The interrupted second test session was confirmed ended in the local database at 2026-11-06T02:54:17.373Z with zero doors, after the app's ten-minute inactivity timeout. Recovery attempts initially encountered the temporary restoration cover and then a map outside the test farm. The temporary recovery-only test was removed from source; normal walkthrough cleanup now dismisses an unresolved-address picker before ending its own session.

An optimized Release build with `FARM_OPENING_PROBE` is being validated separately. Do not compare its numbers to Debug as proof that all improvement came from source changes. The probe keeps numeric timings and test accessibility hooks; Release compiler optimization remains enabled.


### Optimized build and active-gesture measurement

The first optimized device pass activated the session manager in 389 ms (814 ms from the farm Start handler), resolved the selected roof in 61 ms and loaded local details in 87 ms. Initial opening was 6.786 seconds, still over the unchanged five-second budget. Session start, six direction-changing pans, house card, cleanup and GPS reset were verified; the opening assertion remained the only failure. See `optimized-phone.log`.

The original render-cadence counter can include a pause between gestures if no non-interacting render callback arrives to clear its timestamp. Added a separate counter driven by the native pan recognizer's began/ended/cancelled states, while retaining the broad counter. The gesture counter measures successive rendered-frame callback intervals strictly within an active drag; it does not measure first-touch latency or GPU time.

Before the walking-route cache fix, six optimized drags had maximum intervals of 19.5, 21.9, 19.1, 69.0, 18.7 and 153.1 ms (70 intervals total; two over 50 ms). Start-handler-to-active was 809 ms; house resolution 38 ms; local details 17 ms; opening 6.398 seconds. See `optimized-active-pan-before-route-cache.log`.

A 60-second all-process Instruments trace failed to finish saving and was stopped; it is not used as evidence. A subsequent short trace ended early after a device-disconnection report but yielded 1.294 seconds of samples. Its matching dSYM identified repeated whole-farm walking-route construction from ordinary CampaignMapView body evaluation (70–74 ms inclusive main-thread CPU). See `main-thread-profile.txt`.

The final production fix retains the walking route in the existing geometry-keyed cache, preserving invalidation for source/coordinate/relationship edits and the existing route-scoped/demo fallbacks. CampaignMapEditingTests and FarmLiveAddressSuggestionsTests passed 100 tests again after this change. Final optimized phone result follows below.


## Final installed build and verification

The optimized Release + FARM_OPENING_PROBE build, including the walking-route cache, was installed and tested on the physical iPhone. The final test verified a fresh session, six active drags, the 6 LADD CRT house card, ending the session and closing its summary. Simulated location was reset. The app was then relaunched normally without the UI-test environment so the test's idle-timer override is not retained. No App Store/TestFlight release, commit or push was performed.

Final native measurements:

- Farm Start handler to manager-active: 132.6 ms; manager-only activation 97 ms. These are app instrumentation boundaries, not XCTest's 3.69-second wall time including waits and prompt checks.
- Mapping's longest 128-target batch: 1 ms.
- Six active-drag maximum intervals: 72.8, 29.4, 19.9, 17.3, 59.5, 33.6 ms. 87 intervals total, three over 50 ms. The worst active-drag interval fell from 153.1 ms in the preceding optimized pass to 72.8 ms, but these short samples do not establish a universal frame-rate guarantee. Occasional small hitches remain.
- House resolution: 81 ms; local card data: 17 ms. The card was visually checked in `optimized-final-house-card.png`. The stale-GPS banner in that screenshot reflects the stationary simulated test fix, not validation of real field GPS.
- Initial map opening: 7.586 seconds, still above the unchanged five-second test budget. Consequently the full UI test remains FAILED solely on the opening assertion. Startup/interaction/cleanup verification succeeded. Initial opening performance remains unfinished.
- After the walking-route source fix, the 100 selected shared map/cache/sync regressions passed with zero failures. Earlier broader suites passed 137 tests with three missing-fixture skips. `git diff --check` passed.

Evidence: `optimized-final-phone.log`, `optimized-final-house-card.png`. XCTest result: `/tmp/wolfgrid-farm-perf-build/Logs/Test/Test-WolfGrid-2026.11.05_22-33-51--0500.xcresult`. The build is left installed on the phone.
