#!/usr/bin/env python3
"""Run the production mode reporter's XCTest cases without CoreSimulator.

Usage: python3 tests/run-controller-mode-macos.py tmp/DerivedData/controller-mode
"""
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
work = Path(sys.argv[1]).resolve()
work.mkdir(parents=True, exist_ok=True)
developer = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
frameworks = developer / "Platforms/MacOSX.platform/Developer/Library/Frameworks"
libraries = developer / "Platforms/MacOSX.platform/Developer/usr/lib"
common = ["xcrun", "swiftc", "-swift-version", "5", "-module-cache-path", str(work / "module-cache")]
subprocess.run(common + ["-emit-library", "-emit-module", "-enable-testing", "-module-name", "ControllerPlus",
    str(root / "Sources/ControllerModeReporter.swift"), "-emit-module-path", str(work / "ControllerPlus.swiftmodule"),
    "-o", str(work / "libControllerPlus.dylib")], check=True)
runner = work / "main.swift"
runner.write_text("""import XCTest
let suite = ControllerModeReporterTests.defaultTestSuite
suite.run()
exit(suite.testRun?.hasSucceeded == true ? 0 : 1)
""")
binary = work / "controller-mode-tests"
subprocess.run(common + ["-I", str(work), "-L", str(work), "-lControllerPlus",
    "-I", str(libraries), "-L", str(libraries), "-lXCTestSwiftSupport", "-F", str(frameworks),
    "-Xlinker", "-rpath", "-Xlinker", str(work),
    "-Xlinker", "-rpath", "-Xlinker", str(libraries),
    "-Xlinker", "-rpath", "-Xlinker", str(frameworks),
    str(root / "tests/ControllerModeReporterTests.swift"), str(runner), "-o", str(binary)], check=True)
subprocess.run([str(binary)], check=True)
