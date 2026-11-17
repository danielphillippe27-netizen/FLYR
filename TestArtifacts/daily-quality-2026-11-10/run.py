"""Build/run isolated UI checks. Requires existing XcodeGen and iOS simulator."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import sys

here = Path(__file__).resolve().parent
root = here.parents[1]
work = Path(tempfile.mkdtemp(prefix='wolfgrid-quality-ui-'))
(work/'App').mkdir(); (work/'Tests').mkdir()
files = ['WolfGrid/Shared/UI/Buttons.swift','WolfGrid/Shared/UI/Fonts.swift',
         'WolfGrid/Shared/UI/Colors.swift','WolfGrid/Shared/UI/Animations.swift',
         'WolfGrid/Shared/Utils/HapticManager.swift','WolfGrid/DesignSystem/Typography.swift',
         'WolfGrid/Features/Map/Views/SessionQuickActionButton.swift']
for name in files: shutil.copy(root/name, work/'App'/Path(name).name)
shutil.copy(here/'PreviewApp.swift',work/'App/PreviewApp.swift')
shutil.copy(here/'InteractionTests.swift',work/'Tests/InteractionTests.swift')
fonts=list((root/'WolfGrid/Fonts').glob('Inter-*.ttf'))
for font in fonts: shutil.copy(font,work/'App'/font.name)
spec={
 'name':'QualityChecks', 'options':{'deploymentTarget':{'iOS':'17.0'}},
 'settings':{'base':{'CODE_SIGNING_ALLOWED':'NO','SWIFT_VERSION':'5.0'}},
 'targets':{
  'QualityPreview':{'type':'application','platform':'iOS','sources':['App'],
   'settings':{'base':{'PRODUCT_BUNDLE_IDENTIFIER':'app.wolfgrid.qualitychecks','GENERATE_INFOPLIST_FILE':'YES','INFOPLIST_KEY_UILaunchScreen_Generation':'YES'}},
   'info':{'path':'AppInfo.plist','properties':{'UIAppFonts':[f.name for f in fonts]}}},
  'QualityUITests':{'type':'bundle.ui-testing','platform':'iOS','sources':['Tests'],
   'dependencies':[{'target':'QualityPreview'}],
   'settings':{'base':{'GENERATE_INFOPLIST_FILE':'YES','PRODUCT_BUNDLE_IDENTIFIER':'app.wolfgrid.qualitychecks.tests'}}}
 },
 'schemes':{'QualityChecks':{'build':{'targets':{'QualityPreview':'all','QualityUITests':['test']}},'test':{'targets':['QualityUITests']}}}
}
(work/'project.json').write_text(json.dumps(spec))
subprocess.run(['xcodegen','generate','--spec',str(work/'project.json')],cwd=work,check=True)
print('Isolated project:',work,flush=True)
device=sys.argv[1] if len(sys.argv)>1 else '045BBDF8-B4AD-4C68-BDAF-535D8ECACFFC'
result=work/'Results.xcresult'
proc=subprocess.run(['xcodebuild','test','-project',str(work/'QualityChecks.xcodeproj'),'-scheme','QualityChecks','-destination',f'platform=iOS Simulator,id={device}','-parallel-testing-enabled','NO','-resultBundlePath',str(result),'CODE_SIGNING_ALLOWED=NO'],cwd=work)
print('Result bundle:',result,flush=True)
sys.exit(proc.returncode)
