# Bowmanville Farm status recovery — November 6, 2026

The user confirmed that the missing home colours belong to the same round, and did not intend a new cycle.

The Farm Map entry point selected a cycle from calendar windows; the noon session was assigned cycle 3 while the server's active cycle was 2. Earlier saved outcomes were in cycle 1. iOS did not decode `active_cycle_number`.

The fix preserves the server's active cycle in Farm decoding and offline serialization and uses it for newly opened map/session contexts and unspecified touch assignments. Explicit historical touch assignments remain intact. Legacy offline caches default to cycle 1 instead of inventing a new calendar cycle.

Production recovery moved only this farm's cycle-2/3 touches back to cycle 1 and restored its active cycle to 1. All 137 outcome records remain. The cycle-status RPC now returns 95 distinct marked homes. The cycle guard trigger is enabled after the transaction. `before.json` is a private local recovery snapshot; do not publish it. `after.json` contains aggregate verification only.

Validation: five FarmListLoadingTests passed on iPhone 17 Pro simulator, including active-cycle database decoding/offline roundtrip and legacy-cache fallback. Device build/installation tracked separately in the chat.

Device build succeeded; corrected Debug app installed on the connected iPhone 18 Pro Max (bundle `com.danielphillippe.FLYR`). The restored map colours still require a visual check after ending any existing session and reopening the farm.
