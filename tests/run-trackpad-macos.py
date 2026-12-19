#!/usr/bin/env python3
"""Run the iOS trackpad's XCTest suite without booting a simulator.
Only UIKit's frame driver and feedback are replaced with passive test doubles.
The production gesture implementation and the XCTest file are compiled together.
"""
from pathlib import Path
import os, subprocess, sys
root=Path(__file__).resolve().parents[1]
work=Path(sys.argv[1]).resolve();work.mkdir(parents=True,exist_ok=True)
developer=Path(os.environ.get('DEVELOPER_DIR','/Applications/Xcode.app/Contents/Developer'))
frameworks=developer/'Platforms/MacOSX.platform/Developer/Library/Frameworks'
libraries=developer/'Platforms/MacOSX.platform/Developer/usr/lib'
model=(root/'Sources/Surfaces/SurfaceModel.swift').read_text().split('  static func fit(')[0]+'}\n'
shim=work/'Platform.swift'
shim.write_text(model+'''
func CACurrentMediaTime() -> Double { ProcessInfo.processInfo.systemUptime }
@MainActor final class FrameLink {
 init(fps:Int, callback:@escaping (Double)->Void) {}
 func stop() {}
}
enum PressFeedback { enum Kind { case button }; static func press(_ kind:Kind) {} }
''')
source=work/'SurfaceTrackpad.swift'
source.write_text((root/'Sources/Surfaces/SurfaceTrackpad.swift').read_text().replace('import UIKit','import Foundation'))
common=['xcrun','swiftc','-swift-version','5','-module-cache-path',str(work/'module-cache')]
subprocess.run(common+['-emit-library','-emit-module','-enable-testing','-module-name','ControllerPlus',str(shim),str(source),'-emit-module-path',str(work/'ControllerPlus.swiftmodule'),'-o',str(work/'libControllerPlus.dylib')],check=True)
runner=work/'main.swift'
runner.write_text('import XCTest\nlet suite = TrackpadGestureTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun?.hasSucceeded == true ? 0 : 1)\n')
binary=work/'trackpad-tests'
subprocess.run(common+['-I',str(work),'-L',str(work),'-lControllerPlus','-I',str(libraries),'-L',str(libraries),'-lXCTestSwiftSupport','-F',str(frameworks),'-Xlinker','-rpath','-Xlinker',str(work),'-Xlinker','-rpath','-Xlinker',str(libraries),'-Xlinker','-rpath','-Xlinker',str(frameworks),str(root/'tests/TrackpadGestureTests.swift'),str(runner),'-o',str(binary)],check=True)
subprocess.run([str(binary)],env={**os.environ,'TRACKPAD_VECTORS':str(root/'tests/trackpad-vectors.json')},check=True)
