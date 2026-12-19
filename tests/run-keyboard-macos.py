#!/usr/bin/env python3
"""Compile production keyboard and model with XCTest; no simulator or input posting."""
from pathlib import Path
import os,subprocess,sys
root=Path(__file__).resolve().parents[1]
work=Path(sys.argv[1]).resolve();work.mkdir(parents=True,exist_ok=True)
dev=Path(os.environ.get('DEVELOPER_DIR','/Applications/Xcode.app/Contents/Developer'))
frameworks=dev/'Platforms/MacOSX.platform/Developer/Library/Frameworks'
libraries=dev/'Platforms/MacOSX.platform/Developer/usr/lib'
model=work/'Model.swift';model.write_text((root/'Sources/Surfaces/SurfaceModel.swift').read_text().split('  static func fit(')[0]+'}\n')
keyboard=work/'Keyboard.swift'
source=(root/'Sources/Surfaces/SurfaceKeyboard.swift').read_text()
source=source.replace('static let shared = SurfaceKeyboard()', 'static let shared = SurfaceKeyboard(data:try! Data(contentsOf:URL(fileURLWithPath:'+repr(str(root/'Resources/keyboards.json')).replace("'",'"')+')))')
keyboard.write_text(source)
test=work/'Tests.swift'
source=(root/'tests/KeyboardTests.swift').read_text().replace('Bundle(for:Self.self).url(forResource:"keyboard-vectors",withExtension:"json")','URL(fileURLWithPath:'+repr(str(root/'tests/keyboard-vectors.json')).replace("'",'"')+')')
test.write_text(source)
common=['xcrun','swiftc','-swift-version','5','-module-cache-path',str(work/'module-cache')]
subprocess.run(common+['-emit-library','-emit-module','-enable-testing','-module-name','ControllerPlus',str(model),str(keyboard),str(root/'Sources/Localization.swift'),'-emit-module-path',str(work/'ControllerPlus.swiftmodule'),'-o',str(work/'libControllerPlus.dylib')],check=True)
runner=work/'main.swift';runner.write_text('import XCTest\nlet suite=KeyboardTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun?.hasSucceeded == true ? 0 : 1)\n')
subprocess.run(common+['-I',str(work),'-L',str(work),'-lControllerPlus','-I',str(libraries),'-L',str(libraries),'-lXCTestSwiftSupport','-F',str(frameworks),'-Xlinker','-rpath','-Xlinker',str(work),'-Xlinker','-rpath','-Xlinker',str(libraries),'-Xlinker','-rpath','-Xlinker',str(frameworks),str(test),str(runner),'-o',str(work/'keyboard-tests')],check=True)
subprocess.run([str(work/'keyboard-tests')],check=True)
