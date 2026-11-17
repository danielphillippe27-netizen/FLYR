# Isolated iOS interaction checks — November 10, 2026

Run `python3 run.py [simulator-udid]` with existing XcodeGen/Xcode. The runner creates a temporary Xcode project, copies the current seven UI-only app sources and Inter fonts, and runs XCTest against synthetic counters. No main WolfGrid app, session services, authentication, location or network code is included. It does not change signing or install dependencies.

## Evidence

- First run exposed fixture issues: a hard Dynamic Type environment override prevented the auditor from changing size; a 44-point frame was represented as 43.999999999999986. Corrected the fixture, using the native preferred-content-size argument and 0.01-point rounding tolerance.
- Before fix: Primary action remained `None: 0` after tapping, reproduced again with a three-second predicate wait. Other quick-action callbacks worked.
- After fix: all four shared button callbacks fired once in sequence, exposed at least 44-point frames (within rounding tolerance), and disabled activation left the counter unchanged. `testSharedButtonsAndDisabledAction` passed.
- Large/dark quick-action interaction plus full automated accessibility audit passed.
- Default/light quick-action callbacks passed, but the full audit reports contrast on Quick Start. This failure remains visible, not filtered. The attached screenshot shows black on yellow; specified-colour calculations do not resolve the auditor's report. Do not call the full suite green.

The fix replaces the supplementary shared-style tap recognizer with native pressed-state observation. Haptics now occur on press-down; real-device vibration and drag-cancel feel are not verified.

Scope limits: actual component tests, not full authenticated session-start navigation, manual VoiceOver operation, outdoor viewing or phone validation. Previous standalone preview screenshots are under the November 7 artifact directory. `contrast-audit/` preserves the automated failure screenshot and description.


Full WolfGrid simulator build passed after the fix (`wolfgrid-quality-20261110-app-build.log`). Two test invocations hung after recording completed suite results while logging IDE OS-build parsing errors; their owned xcodebuild processes were stopped after logs were saved. Assertion-level results are available, but do not report a successful overall UI-test command. Source is local and uncommitted, not phone-installed or released.
