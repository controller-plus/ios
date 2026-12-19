#!/usr/bin/env python3
"""Check build your own controller against the developer kit on macOS, without starting CoreSimulator.
Usage: python3 tests/run-parts-macos.py /path/to/work-directory
"""
import pathlib, subprocess, sys
root=pathlib.Path(__file__).resolve().parents[1]
work=pathlib.Path(sys.argv[1]).resolve();work.mkdir(parents=True,exist_ok=True)
binary=work/'parts-tests'
developer=subprocess.check_output(['xcode-select','-p'],text=True).strip()
lib=pathlib.Path(developer)/'Platforms/MacOSX.platform/Developer/usr/lib'
frameworks=str(pathlib.Path(developer)/'Platforms/MacOSX.platform/Developer/Library/Frameworks')
subprocess.run(['xcrun','swiftc','-O','-parse-as-library','-I',str(lib),'-L',str(lib),'-lXCTestSwiftSupport','-Xlinker','-rpath','-Xlinker',str(lib),'-F',frameworks,'-Xlinker','-rpath','-Xlinker',frameworks,'-module-cache-path',str(work/'module-cache'),str(root/'Sources/GamepadParts.swift'),str(root/'tests/parts-macos.swift'),'-o',str(binary)],check=True)
subprocess.run([str(binary)],check=True)
