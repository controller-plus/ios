#!/usr/bin/env python3
"""Run the localization XCTest cases on macOS, without CoreSimulator or a device.

Compiles the production Sources/Localization.swift and the pure wrapping geometry from
Sources/Surfaces/SurfaceModel.swift verbatim. Usage: python3 tests/run-localization-macos.py <work-dir>
"""
from pathlib import Path
import subprocess, sys
root = Path(__file__).resolve().parents[1]
work = Path(sys.argv[1]).resolve(); work.mkdir(parents=True, exist_ok=True)
developer = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
frameworks = developer / "Platforms/MacOSX.platform/Developer/Library/Frameworks"
libraries = developer / "Platforms/MacOSX.platform/Developer/usr/lib"
model = (root / "Sources/Surfaces/SurfaceModel.swift").read_text()
geometry = work / "ControllerGeometry.swift"
geometry.write_text("import Foundation\nimport CoreGraphics\n" + model[model.index("enum ControllerGeometry {"):])
common = ["xcrun", "swiftc", "-swift-version", "5", "-module-cache-path", str(work / "module-cache")]
subprocess.run(common + ["-emit-library", "-emit-module", "-enable-testing", "-module-name", "ControllerPlus",
    str(root / "Sources/Localization.swift"), str(geometry), "-emit-module-path", str(work / "ControllerPlus.swiftmodule"),
    "-o", str(work / "libControllerPlus.dylib")], check=True)
runner = work / "main.swift"
runner.write_text("import XCTest\nlet suite = LocalizationTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun?.hasSucceeded == true ? 0 : 1)\n")
subprocess.run(common + ["-I", str(work), "-L", str(work), "-lControllerPlus", "-I", str(libraries), "-L", str(libraries),
    "-lXCTestSwiftSupport", "-F", str(frameworks), "-Xlinker", "-rpath", "-Xlinker", str(work),
    "-Xlinker", "-rpath", "-Xlinker", str(libraries), "-Xlinker", "-rpath", "-Xlinker", str(frameworks),
    str(root / "tests/LocalizationTests.swift"), str(runner), "-o", str(work / "localization-tests")], check=True)
subprocess.run([str(work / "localization-tests")], check=True, timeout=60)
