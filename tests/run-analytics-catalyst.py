#!/usr/bin/env python3
"""Run the production analytics XCTest cases without installing an app or creating a device.

Uses the installed Mac Catalyst runtime. This supplements, not replaces, the iOS test target.
Apple attribution and milestones are injected test fixtures; URLProtocol intercepts every POST.
--release builds both the analytics sources and the tests with -O (the benchmark numbers).
"""
from pathlib import Path
import os
import platform
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
args = [a for a in sys.argv[1:] if a != '--release']
optimize = ['-O'] if '--release' in sys.argv else []
work = Path(args[0]).resolve()
work.mkdir(parents=True, exist_ok=True)
dev = Path(os.environ.get('DEVELOPER_DIR', '/Applications/Xcode.app/Contents/Developer'))
os.environ['DEVELOPER_DIR'] = str(dev)
sdk = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], text=True).strip()
frameworks = dev / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
libraries = dev / 'Platforms/MacOSX.platform/Developer/usr/lib'
# AppVersion is the only value dependency in Session.swift. Compile its unchanged declaration.
source = (root / 'Sources/Session.swift').read_text()
start = source.index('enum AppVersion {')
depth = 0
for i in range(source.index('{', start), len(source)):
    if source[i] == '{': depth += 1
    if source[i] == '}': depth -= 1
    if depth == 0:
        version = work / 'AppVersion.swift'
        version.write_text('import Foundation\n' + source[start:i + 1] + '\n')
        break
common = ['xcrun', 'swiftc', '-target', platform.machine() + '-apple-ios17.0-macabi',
          '-sdk', sdk, '-F', sdk + '/System/iOSSupport/System/Library/Frameworks',
          '-I', sdk + '/System/iOSSupport/usr/include', '-L', sdk + '/System/iOSSupport/usr/lib',
          '-module-cache-path', str(work / 'cache'), '-swift-version', '5'] + optimize
sources = ['Analytics', 'AnalyticsEvent', 'AnalyticsContext', 'AnalyticsStore', 'PerformanceMetrics', 'Performance']
tests = ['AnalyticsEventTests', 'AnalyticsPrivacyTests', 'AnalyticsQueueTests', 'PerformanceMetricsTests']
subprocess.run(common + ['-emit-library', '-emit-module', '-enable-testing', '-module-name', 'ControllerPlus',
    *[str(root / 'Sources' / (name + '.swift')) for name in sources], str(version),
    '-emit-module-path', str(work / 'ControllerPlus.swiftmodule'), '-o', str(work / 'libControllerPlus.dylib')], check=True)
runner = work / 'main.swift'
# LocalStore.swift selects the official mode in the iOS test bundle. This runner
# has no bundle, so give its existing opt-out and queue tests the same initial mode.
runner.write_text('import XCTest\n@testable import ControllerPlus\nMainActor.assumeIsolated { Analytics.reporting = .firstParty }\nlet suite = XCTestSuite(name: "Analytics without a device")\n'
    + ''.join(f'suite.addTest({name}.defaultTestSuite)\n' for name in tests)
    + 'suite.run()\nexit(suite.testRun?.hasSucceeded == true ? 0 : 1)\n')
subprocess.run(common + ['-I', str(work), '-L', str(work), '-lControllerPlus', '-I', str(libraries),
    '-L', str(libraries), '-lXCTestSwiftSupport', '-F', str(frameworks),
    '-Xlinker', '-rpath', '-Xlinker', str(work), '-Xlinker', '-rpath', '-Xlinker', str(libraries),
    '-Xlinker', '-rpath', '-Xlinker', str(frameworks), *[str(root / 'tests' / (name + '.swift')) for name in tests],
    str(runner), '-o', str(work / 'analytics-tests')], check=True)
subprocess.run([str(work / 'analytics-tests')], check=True, timeout=60)
