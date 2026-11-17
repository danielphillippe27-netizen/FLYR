# False automatic visits — November 5, 2026

User reported approximately eight unvisited homes recorded in Bowmanville Farm.

## Findings

The current door-knocking path used wall-clock dwell and a delayed recheck of the same still-fresh GPS fix. One fix could therefore establish five seconds of dwell. Target selection excludes completed homes, allowing a stationary user to advance to another nearby target. Flyer mode had the same wall-clock evidence problem, retained dwell during fast fixes, and could overlap asynchronous persistence calls.

The new location pipeline's raw/display separation and accuracy gate do not independently prove a visit. The fix is in visit evidence, not display smoothing. ScoredVisitEngine is not the active door-knocking completion path investigated here.

## Local changes

AutoRecordEvidence requires three distinct increasing GPS timestamps spanning at least five seconds, no inter-sample gap over three seconds, and a cluster within eight metres of its starting fix. Poor accuracy and fast fixes reset evidence. Timer reads cannot advance it.

After automatic completion, another target requires displacement of at least ten metres or the combined reported uncertainty, whichever is larger. Retrying the same target after a save failure remains possible. Session changes clear this anchor. Both door-knocking and flyer modes use the gate. Flyer mode clears fast-update dwell and serializes completion persistence.

This deliberately favors avoiding false visits. Closely spaced homes may require manual recording. These thresholds need an outdoor device walk; a GPS cluster still cannot prove that a door was knocked.

## Read-only production inspection

Farm: 39485cea-1cb5-46d2-bcaa-af7e0bdbba7b (Bowmanville Farm).
Session: b8426db8-939a-4dee-a44e-8dcd960fe8c5.
November 5, 4:25:11–4:47:16 p.m. America/Toronto; door_knocking.

Summary reports 19 doors/completions. Seven session events cover six distinct addresses. The associated farm-touch records cover the same six addresses: 50 and 54 Crows Nest Lane; 123, 127, 131 and 135 Yacht Drive. The first address has both no_answer and talked events. The remaining five have no_answer outcomes. Event source metadata names the outcome RPC, not automatic versus manual entry. The final session setting has auto_complete_enabled=false; it does not establish the setting throughout the session.

The records do not identify the eight reported false visits reliably. Do not equate the summary/history difference with eight false visits or delete these six records by inference. User confirmed all six listed addresses were actually visited; preserve every one of those outcomes. The approximately eight false visits remain unidentified. Reading the connected phone's local database timed out. No production records were changed.

## Verification

Final simulator build and 43 tests passed: 9 evidence tests, 22 GPS pipeline tests, 5 route geometry tests, and 7 existing parcel/flyer/door auto-record integration tests. The door integration fixture uses demo mode; production evidence behavior is covered by the new evidence-unit tests, not a physical GPS walk. No device installation, push, or release performed by this investigation.
