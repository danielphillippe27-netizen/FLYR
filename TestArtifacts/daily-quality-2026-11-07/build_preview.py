"""Build a network-free simulator preview using actual app UI sources."""
from pathlib import Path
import plistlib
import shutil
import subprocess

root = Path(__file__).resolve().parents[2]
app = Path('/tmp/WolfGridQualityPreview.app')
app.mkdir(exist_ok=True)
fonts = list((root / 'WolfGrid/Fonts').glob('Inter-*.ttf'))
for font in fonts:
    shutil.copy(font, app / font.name)
(app / 'Info.plist').write_bytes(plistlib.dumps({
    'CFBundleIdentifier': 'app.wolfgrid.qualitypreview',
    'CFBundleName': 'Quality Preview', 'CFBundleExecutable': 'QualityPreview',
    'CFBundlePackageType': 'APPL', 'CFBundleVersion': '1',
    'CFBundleShortVersionString': '1.0', 'MinimumOSVersion': '17.0',
    'UILaunchScreen': {}, 'UIAppFonts': [font.name for font in fonts],
}))
sources = [
    'TestArtifacts/daily-quality-2026-11-07/PreviewApp.swift',
    'WolfGrid/Shared/UI/Buttons.swift', 'WolfGrid/Shared/UI/Fonts.swift',
    'WolfGrid/Shared/UI/Colors.swift', 'WolfGrid/Shared/UI/Animations.swift',
    'WolfGrid/Shared/Utils/HapticManager.swift', 'WolfGrid/DesignSystem/Typography.swift',
    'WolfGrid/Features/Map/Views/SessionQuickActionButton.swift',
]
sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'], text=True).strip()
subprocess.run(['xcrun', '--sdk', 'iphonesimulator', 'swiftc', '-parse-as-library', '-sdk', sdk,
                '-target', 'arm64-apple-ios17.0-simulator', *[str(root / p) for p in sources],
                '-o', str(app / 'QualityPreview')], check=True)
print(app)
