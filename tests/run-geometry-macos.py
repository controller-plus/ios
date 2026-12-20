#!/usr/bin/env python3
"""Run the actual pure geometry (the controllers' ControllerGeometry and the scanner's ScannerLayout) on macOS,
without starting CoreSimulator.
Usage: python3 tests/run-geometry-macos.py /path/to/work-directory
"""
import pathlib, subprocess, sys
root=pathlib.Path(__file__).resolve().parents[1]
work=pathlib.Path(sys.argv[1]).resolve();work.mkdir(parents=True,exist_ok=True)
source=(root/'Sources/Surfaces/SurfaceModel.swift').read_text()
# Compile the pure helper verbatim; the rest of SurfaceModel uses UIKit's ScreenFit.
helper=work/'ControllerGeometry.swift'
helper.write_text('import Foundation\n'+source[source.index('enum ControllerGeometry {'):])
binary=work/'geometry-tests'
developer=subprocess.check_output(['xcode-select','-p'],text=True).strip()
frameworks=str(pathlib.Path(developer)/'Platforms/MacOSX.platform/Developer/Library/Frameworks')
subprocess.run(['xcrun','swiftc','-parse-as-library','-I',str(pathlib.Path(developer)/'Platforms/MacOSX.platform/Developer/usr/lib'),'-L',str(pathlib.Path(developer)/'Platforms/MacOSX.platform/Developer/usr/lib'),'-lXCTestSwiftSupport','-Xlinker','-rpath','-Xlinker',str(pathlib.Path(developer)/'Platforms/MacOSX.platform/Developer/usr/lib'),'-F',frameworks,'-Xlinker','-rpath','-Xlinker',frameworks,'-module-cache-path',str(work/'module-cache'),str(helper),str(root/'Sources/ScannerLayout.swift'),str(root/'tests/geometry-macos.swift'),'-o',str(binary)],check=True)
subprocess.run([str(binary)],check=True)
