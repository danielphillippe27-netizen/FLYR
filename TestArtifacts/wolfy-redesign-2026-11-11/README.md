# Wolfy five-stage redesign

Updated Home / Customize Wolf assets and animation playback. Door thresholds remain 0, 100, 500, 2,500 and 10,000.

- Shorter pup muzzle; progressively smaller eyes and stronger brows for Street, Alpha and Legend.
- Matte body material, stage-dependent tail and ear motion, blinking, eased looking/sniffing, 12-second seamless idle.
- Stage-matched celebration assets now play for reactions; removed Home's flat view bounce/rotation.
- Customize Wolf includes a scrollable five-stage evolution list with rendered thumbnails, door requirements, current/unlocked/locked states and accessibility labels.
- Existing map renderer and its asset bundle are unchanged. Export with `--home-only --skip-thumbnails` for this scope.

Validation: both simulator builds succeeded; all five idle and celebration meshes passed finite/bounded/ground-contact checks, idle endpoint continuity and bundled SHA-256 checks. Customize Wolf rendered in the iPhone 17 Pro simulator with the Alpha debug fixture. Real account / physical-device acceptance remains untested; no phone installation or release performed.

Editable Blender sources: `art/wolfy-v2/character/{stage}/{stage}.blend`.
Reproduce: Blender `build_character.py`, then `export_ios_stages.py -- --home-only --skip-thumbnails`. Stage thumbnails in Assets.xcassets are copied from the generated stage PNGs.

`pup-and-legend-motion.mp4` is an offline Blender preview; `customize-simulator.png` is the actual simulator UI.
