# iOS daily quality plan

Scope: public WolfGrid iOS app. Make small local, reviewable changes; preserve concurrent work. No automatic release. Complete verification of one slice before starting another.

## Interface rules

- Reuse existing design components before introducing alternatives.
- Use semantic type styles that grow with Dynamic Type; allow labels to wrap.
- Interactive controls should offer at least a 44 × 44 point hit region.
- Give primary and secondary actions consistent hierarchy; put secondary home tools in the Tools menu.
- Respect Reduce Motion without removing meaningful press feedback.
- Communicate status through text or symbols as well as colour.
- Verify light/dark appearance, large text, VoiceOver and outdoor readability on core screens before claiming accessibility completion.

## Prioritized backlog

1. Shared button foundation: minimum touch areas, disabled feedback and Reduce Motion support.
2. Audit farm opening and session-start screens against those rules; consolidate existing controls without changing field behaviour.
3. Home-card hierarchy, text growth and status semantics; preserve inline units and Tools placement.
4. End-session and save/sync feedback: clear progress, recovery and consistent sheets.
5. Extract a presentation-only responsibility from the large campaign map view, backed by behaviour checks. First inspect pending edits and isolate a stable boundary.
6. Separate GPS, session, outcome persistence and sync responsibilities one at a time, only where evidence shows problematic coupling. Protect offline replay, conflict handling, undo and GPS evidence with regression tests.

## Daily cycle

Inspect current source and pending work → select one slice → document acceptance and rollback → implement → run relevant checks → review diff → record evidence and next step. Do not rewrite the app, duplicate pending fixes or treat a build as physical-device verification.

## 2026-11-07 — shared button foundation

Baseline: main at `6fada2be3`, with substantial unrelated local changes in map/session/offline code. `Shared/UI/Buttons.swift` was clean before this slice. Existing shared styles repeat press behaviour, apply scale even with Reduce Motion, lack explicit disabled appearance, and do not guarantee minimum hit dimensions. Usage includes campaign context, empty-state actions, challenge and QR workflows; core map controls often use independent styles and are not automatically standardized by this change.

Planned scope: only `WolfGrid/Shared/UI/Buttons.swift` and this log. Keep public style names and existing action semantics. Centralize shared press feedback in a private modifier and add minimum dimensions inside each style before its background.

Acceptance: all four styles retain their colours and padding; at least 44 × 44 point untransformed layout and hit regions; Reduce Motion disables press scaling; disabled controls have distinct opacity and do not trigger the supplementary haptic; labels can grow vertically. Existing native Button disabled/action behaviour remains in charge.

Rollback: reverse only this slice's button-file diff; preserve unrelated work. No database or data-format changes.

Implemented: four styles now provide minimum dimensions and share a private feedback modifier. Reduce Motion suppresses scale and press animation; disabled controls use a distinct opacity and guard the supplementary haptic. Style names, colours, padding and Button action closures are unchanged. No map/session/offline files were edited.

Verification: full `WolfGrid` Debug simulator build passed for the generic iOS Simulator destination with automatic package resolution disabled and code signing disabled. Log: `/tmp/wolfgrid-daily-quality-20261107-build.log`. Scoped `git diff --check` passed. Reviewed all four style call sites in this file and the source diff. No new automated test was added for this reversible visual change. No simulator was booted; interactive hit testing, screenshots, large-text layout, VoiceOver, haptics and physical-device appearance remain unverified. A successful build is not evidence that those checks pass. Changes are local and uncommitted; not installed or released.

Next: verify these foundations, then audit farm/session-start controls before adopting consistent styling there.


## 2026-11-07 — follow-up: visual checks and session-start actions

Shared-button visual check: isolated simulator harness compiled the actual shared button, font, colour, animation and haptic sources, bundling the Inter fonts. The harness supplies the accent from the app's accentDefault because asset-generated symbols are unavailable outside the app target. Light/default and dark/accessibility3 screenshots inspected: labels grow and wrap, outlines remain visible, and disabled appearance is distinct. This does not establish VoiceOver, touch accuracy, physical haptics or outdoor contrast. No account, session or production data was used.

Next slice acceptance (before edits): preserve the three quick-action closures and their order; extract only presentation into a dependency-free SessionQuickActionButton; retain existing colours and shapes; support semantic text growth and switch the action group to a vertical layout at xxxLarge and accessibility sizes; disable shrinking under Reduce Motion. Leave farm business logic, loading, navigation and session persistence untouched. Scope: SessionStartView.swift, new SessionQuickActionButton.swift, isolated preview artifacts and this log. Rollback: reverse only this slice's presentation diff and remove the new component after restoring its callers.

Implemented: extracted SessionQuickActionButton and its card style into a presentation-only file; SessionStartView retains all three action closures, their order, entitlement checks and navigation state. The quick-action group uses a vertical layout at xxxLarge and accessibility text sizes; labels use semantic subheadline typography and wrap without shrinking. Card feedback now respects Reduce Motion while retaining opacity feedback. This extraction improves separation, not total line count.

Verification: full WolfGrid Debug simulator build passed (`/tmp/wolfgrid-daily-quality-followup-build.log`); scoped diff whitespace check passed. Reviewed the before/after source diff for unchanged action closures. Actual components rendered in a network-free iPhone 17 Pro / iOS 26.3 preview; light/default and dark/accessibility3 screenshots inspected. Evidence and reproducible preview: `TestArtifacts/daily-quality-2026-11-07/`. These are component checks, not full authenticated screen or end-to-end navigation verification. No new automated regression test for this presentation-only extraction. Changes remain local, uncommitted and unreleased; no main app installed on a phone.

Next priority: measure and improve Quick Start white-on-yellow contrast, then verify the full session-start screen across text sizes and VoiceOver. Shared-button interactive touch and physical-device checks remain open. Continue to preserve unfinished map, farm and sync work.


## 2026-11-07 — Quick Start contrast

Acceptance before edits: preserve yellow fill, actions, layout and other cards; change Quick Start foreground to opaque black in light and dark appearance. Target at least 4.5:1 for its normal-sized text, including the current pressed opacity over black/white surfaces. Add an optional foreground parameter (default white) to the extracted component and pass black only at Quick Start's production/preview callers. Rollback: remove that argument and restore the component's white foreground. No session behaviour changes.

Measured using WCAG sRGB relative luminance: white/yellow 2.14:1; black/yellow 9.82:1. With the card's 0.85 pressed opacity composited over black/white, black/yellow remains 7.15:1 / 7.92:1. Other cards remain unchanged: white/blue 6.45:1; white/green 6.31:1. Guidance: https://www.w3.org/WAI/WCAG21/Understanding/contrast-minimum.html . These are specified-colour calculations, not an app-wide accessibility certification or outdoor device measurement.

Verification: full WolfGrid Debug simulator build passed (`/tmp/wolfgrid-quick-start-contrast-build.log`). Isolated component preview compiled and light/default plus dark/accessibility3 screenshots were inspected: `actions-contrast-light.png` and `actions-contrast-large-dark.png` in `TestArtifacts/daily-quality-2026-11-07/`. Source changes are limited to the foreground parameter and Quick Start caller; actions, layout and fills unchanged. No automated tests added for this reversible colour change. Full-screen VoiceOver, real-device and outdoor checks remain pending. Local, uncommitted, not released.

Next: full session-start accessibility/layout verification, then audit farm-opening controls; preserve unrelated map/session/offline edits.


## 2026-11-07 09:03 Toronto — scheduled verification checkpoint

Rechecked current worktrees, pending presentation changes and the next verification dependency. Previous colour/layout changes remain local. No new product changes made on this run: the plan requires finishing verification before another slice.

Full-screen verification is still open. SessionStartView starts data loading through its existing task, and no isolated session-start navigation fixture was found in the inspected app/UI-test entry points. Existing location-card UI tests explicitly skip because their navigation fixture is not implemented; those are not verification evidence for this screen. Avoided launching the authenticated app against production data. Native Simulator access through the available computer-use tool failed for both its name and full Xcode application path, so interactive accessibility/VoiceOver results cannot be claimed. Existing component screenshots and successful builds remain the evidence; they do not close the full-screen/VoiceOver checks.

Next run: establish a genuinely isolated full-screen fixture or an available supported simulator accessibility interaction route before continuing screen polish. No user action required at this checkpoint; do not repeatedly rebuild unchanged sources or invent a new daily change.


## 2026-11-10 — isolated interaction verification

SSD accessible again. Rechecked dirty tree and worktrees; preserve all concurrent app changes. Native computer-use Simulator access still unavailable. Existing XcodeGen and simulator tools are available, so improve verification with an isolated XCTest UI harness built only from the actual shared UI sources and synthetic actions. No production app/services or credentials included.

Acceptance before implementation: exercise each quick-action label/action exactly once, reject disabled activation, verify minimum shared-button frames, and run an accessibility audit on quick-action components at default and accessibility text sizes. This is component verification, not whole-screen navigation or actual VoiceOver-user testing. Scope only new TestArtifacts/daily-quality-2026-11-10 files and this log. Rollback: remove this standalone harness; no application-source change.

Results: regression reproduced and fixed in shared Buttons.swift (details below). All four shared button activations and disabled-action checks passed after removing the extra tap recognizer; they failed before, including with a three-second state-update wait. Large/dark quick-action interaction and automated accessibility audit passed. Default/light quick-action audit still fails contrast on Quick Start; retained failure and screenshots for investigation. Full app simulator build passed. The full UI suite is not green.

Xcode test execution finished (three tests, two passed and one audit failure after the fix), but two test invocations stalled during result finalization for minutes with IDE OS-build parsing errors. Stopped only those owned test processes after saving logs; do not interpret their command exits as clean test completion. Assertion-level results above are recorded in the logs. Product changes are local/uncommitted, not installed on the phone or released. No production data accessed. Next: resolve the default/light contrast audit discrepancy and add a full-screen isolated fixture; manual VoiceOver and physical haptics remain open.


Harness findings: fixed Dynamic Type overrides in the first harness prevented the system auditor from changing size; removed the override and used native preferred-content-size launch arguments. Added 0.01-point tolerance for floating-point frame rounding (43.999999999999986). After correcting the harness, shared Primary button activation still failed twice, including a three-second state-update wait; quick-action activation passed. The existing supplementary TapGesture in the shared style is a concrete suspect. Default/light quick-action audit also reports contrast for Quick Start despite specified-colour calculations; retain this as unresolved, not a false pass. Large/dark quick-action audit passed.

Bounded fix acceptance: replace the shared style's gesture recognizer with observation of native Button pressed state for haptics. Native Button alone must dispatch each action exactly once; all four styles and disabled activation tested. Haptic timing intentionally moves to press-down; actual vibration still needs device verification. Scope expands only to Buttons.swift. Rollback restores only that gesture block, preserving earlier visual improvements and unrelated changes.
