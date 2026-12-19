#!/usr/bin/env python3
"""Compile the production network-value validators and run their portable XCTest cases."""
from pathlib import Path
import os, subprocess, sys
root=Path(__file__).resolve().parents[1]
work=Path(sys.argv[1]).resolve();work.mkdir(parents=True,exist_ok=True)
dev=Path(os.environ.get('DEVELOPER_DIR','/Applications/Xcode.app/Contents/Developer'))
frameworks=dev/'Platforms/MacOSX.platform/Developer/Library/Frameworks'
libraries=dev/'Platforms/MacOSX.platform/Developer/usr/lib'
model=work/'Model.swift'
# SurfaceModel's icon list joins SurfacePaint.iconsTwo; take that one constant, not the UIKit painter.
icons=next(line.strip() for line in (root/'Sources/Surfaces/SurfaceGlyphs.swift').read_text().splitlines() if line.strip().startswith('static let iconsTwo:'))
model.write_text((root/'Sources/Surfaces/SurfaceModel.swift').read_text().split('  static func fit(')[0]+'}\nenum SurfacePaint {\n  '+icons+'\n}\n')
common=['xcrun','swiftc','-swift-version','5','-module-cache-path',str(work/'module-cache')]
controls=work/'Controls.swift';session=(root/'Sources/Session.swift').read_text()
controls.write_text('import Foundation\n'+session[session.index('struct Controls {'):session.index('enum SeatStore {')])
subprocess.run(common+['-emit-library','-emit-module','-enable-testing','-module-name','ControllerPlus',str(model),str(controls),str(root/'Sources/Localization.swift'),str(root/'Sources/PeerSignal.swift'),str(root/'Sources/AppEventTimebase.swift'),str(root/'Sources/Wire.swift'),'-emit-module-path',str(work/'ControllerPlus.swiftmodule'),'-o',str(work/'libControllerPlus.dylib')],check=True)
runner=work/'main.swift';runner.write_text('import XCTest\nlet suite=MaturityPortableTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun?.hasSucceeded == true ? 0 : 1)\n')
subprocess.run(common+['-I',str(work),'-L',str(work),'-lControllerPlus','-I',str(libraries),'-L',str(libraries),'-lXCTestSwiftSupport','-F',str(frameworks),'-Xlinker','-rpath','-Xlinker',str(work),'-Xlinker','-rpath','-Xlinker',str(libraries),'-Xlinker','-rpath','-Xlinker',str(frameworks),str(root/'tests/MaturityPortableTests.swift'),str(runner),'-o',str(work/'maturity-tests')],check=True)
subprocess.run([str(work/'maturity-tests')],check=True)
