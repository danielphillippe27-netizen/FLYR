# Daily quality UI evidence — November 7, 2026

An isolated SwiftUI app renders the actual shared button and session quick-action source files. It has no account, networking, map or session services. The preview uses the app Inter fonts and supplies `Color.accent` from `accentDefault` rather than compiling the asset catalog. The action preview repeats the screen's horizontal/vertical arrangement; these are component screenshots, not full authenticated Start Session screenshots.

Build from this directory with `python3 build_preview.py`. Install `/tmp/WolfGridQualityPreview.app` on an available arm64 iPhone simulator using `xcrun simctl install DEVICE_ID /tmp/WolfGridQualityPreview.app`, then launch `app.wolfgrid.qualitypreview`. Optional launch arguments: `--actions`, `--large` (accessibility3), `--dark`. Terminate the preview before relaunching with new arguments. Screenshots were captured on the iPhone 17 Pro simulator running iOS 26.3. No main WolfGrid app was launched or installed.

Inspected images:
- `buttons-light.png`: default text, all four shared styles, disabled state and wrapped long label.
- `buttons-large-dark.png`: accessibility3, dark appearance; labels grow and wrap without clipping in the captured viewport.
- `actions-light.png`: actual extracted quick-action components in the normal horizontal layout.
- `actions-large-dark.png`: accessibility3 vertical layout with complete action labels.

Limits: no touch-target measurement, VoiceOver interaction, physical haptic check, outdoor readability test or end-to-end session navigation. Original white-on-yellow Quick Start contrast was subsequently measured and corrected; see the contrast follow-up below. Preview text uses synthetic actions and no real user data.


## Contrast follow-up

`actions-contrast-light.png` and `actions-contrast-large-dark.png` show Quick Start with black text and icon on its unchanged yellow fill. Both inspected in the isolated simulator preview. Calculated normal label contrast improves from 2.14:1 to 9.82:1 using the specified sRGB colours and WCAG relative luminance. Pressed-state compositing over black/white retains at least 7.15:1. This does not measure outdoor viewing conditions or certify the entire screen.
