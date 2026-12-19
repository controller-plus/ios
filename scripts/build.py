#!/usr/bin/env python3
"""Build a local native iOS .app using the installed Xcode SDK. No simulator download."""
from pathlib import Path
import subprocess,sys,shutil,plistlib,os
root=Path(__file__).resolve().parents[1]
# Keep builds on a chosen volume without moving simulator data or changing the source tree.
output=Path(os.environ.get('CONTROLLER_PLUS_BUILD_DIR',str(root/'build'))).expanduser().resolve()
xcframework=root/'Frameworks'/'LibDataChannel.xcframework'
if not xcframework.is_dir():
 subprocess.run(['bash',str(root/'scripts'/'build_datachannel.sh')],check=True,cwd=root)
kind='iphoneos' if '--device' in sys.argv else 'iphonesimulator'
with (xcframework/'Info.plist').open('rb') as f:library_info=plistlib.load(f)
variant=None if kind=='iphoneos' else 'simulator'
library=next(item for item in library_info['AvailableLibraries'] if item['SupportedPlatform']=='ios' and item.get('SupportedPlatformVariant')==variant and 'arm64' in item['SupportedArchitectures'])
library_dir=xcframework/library['LibraryIdentifier']
sdk=subprocess.check_output(['xcrun','--sdk',kind,'--show-sdk-path'],text=True).strip()
target='arm64-apple-ios17.0'+('' if kind=='iphoneos' else '-simulator')
app=output/kind/'Controller+.app';app.mkdir(parents=True,exist_ok=True)
command=['xcrun','swiftc','-parse-as-library','-swift-version','5','-target',target,'-sdk',sdk,'-O','-module-name','ControllerPlus','-o',str(app/'controller-plus')]+[str(p) for p in sorted((root/'Sources').rglob('*.swift'))]
command+=['-I',str(library_dir/library['HeadersPath']),str(library_dir/library['LibraryPath']),'-lc++','-module-cache-path',str(output/'module-cache')]
if kind=='iphonesimulator':
 # Simulator entitlements live in a __TEXT,__entitlements section (as Xcode does), so the Keychain
 # works for paired computers and seats while the signature stays ad-hoc.
 ent=output/kind/'simulator.entitlements'
 with ent.open('wb') as f:plistlib.dump({'application-identifier':'SIMULATOR.controller.plus','keychain-access-groups':['SIMULATOR.controller.plus']},f)
 command+=['-Xlinker','-sectcreate','-Xlinker','__TEXT','-Xlinker','__entitlements','-Xlinker',str(ent)]
subprocess.run(command,check=True,env={**os.environ,"SDKROOT":sdk})
with (root/'Info.plist').open('rb') as f:info=plistlib.load(f)
info['CFBundleExecutable']='controller-plus'
info['CFBundleIdentifier']='controller.plus'
info['CFBundleName']='Controller+'
info['CFBundleSupportedPlatforms']=['iPhoneOS' if kind=='iphoneos' else 'iPhoneSimulator']
info['ControllerPlusPreRelease']='--release' not in sys.argv
# Usage data (docs/usage-data-builds.md): off unless these are set, as Xcode build settings or here.
for key,setting in (('ControllerPlusAnalyticsURL','CONTROLLER_PLUS_ANALYTICS_URL'),('ControllerPlusUsageReporting','CONTROLLER_PLUS_USAGE_REPORTING')):
 info[key]=os.environ.get(setting,'')
with (app/'Info.plist').open('wb') as f:plistlib.dump(info,f)
icon_info=output/kind/'icon-info.plist'
subprocess.run(['xcrun','actool','--compile',str(app),'--platform',kind,'--minimum-deployment-target','17.0','--app-icon','AppIcon','--output-partial-info-plist',str(icon_info),str(root/'Assets.xcassets')],check=True,stdout=subprocess.DEVNULL,env={**os.environ,'SDKROOT':sdk})
if icon_info.exists():
 with icon_info.open('rb') as f:info.update(plistlib.load(f))
 with (app/'Info.plist').open('wb') as f:plistlib.dump(info,f)
# Resources/<tag>.lproj (the permission prompts' InfoPlist.strings) and Resources/Localization
# (the word catalogs, cp-<tag>.json) are copied as folders, as Xcode does.
for file in (root/'Resources').iterdir():
 if file.is_file():shutil.copy2(file,app/file.name)
 elif file.is_dir():shutil.copytree(file,app/file.name,dirs_exist_ok=True)
# Every language with prompts or words must be in CFBundleLocalizations (Settings offers those per app).
languages=set(info.get('CFBundleLocalizations',[]))
present={p.stem for p in (root/'Resources').glob('*.lproj')}|{p.stem[3:] for p in (root/'Resources'/'Localization').glob('cp-*.json')}
if present-languages:sys.exit('Languages missing from CFBundleLocalizations in Info.plist: '+', '.join(sorted(present-languages)))
if kind=='iphonesimulator':subprocess.run(['codesign','--force','--sign','-',str(app)],check=True)
print(app)
