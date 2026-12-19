#!/usr/bin/env python3
"""Assert the built iPhone app has no advertising identifier access or tracking destination."""
import hashlib
import plistlib
import subprocess
import sys
from pathlib import Path

app = Path(sys.argv[1]).resolve()
info = plistlib.loads((app / 'Info.plist').read_bytes())
for key in ('NSUserTrackingUsageDescription', 'ControllerPlusTrackingURL'):
    assert key not in info, f'Forbidden Info.plist key: {key}'
# Usage data build options (docs/usage-data-builds.md). A personal build carries neither; an
# official build must name the official endpoint with the first-party mode, nothing else.
reporting = info.get('ControllerPlusUsageReporting', '')
endpoint = info.get('ControllerPlusAnalyticsURL', '')
expect = sys.argv[2] if len(sys.argv) > 2 else ('first-party' if reporting == 'first-party' else 'personal')
if expect == 'first-party':
    assert reporting == 'first-party', f'Official build needs ControllerPlusUsageReporting first-party, got {reporting!r}'
    assert endpoint == 'https://controller.plus/api/events', f'Official build endpoint: {endpoint!r}'
    print('PASS first-party usage data: official endpoint, Usage data on until the player turns it off')
else:
    assert reporting in ('', 'off', 'opt-in') or reporting.startswith('$('), f'Personal build reporting: {reporting!r}'
    if reporting != 'opt-in':
        assert endpoint == '' or endpoint.startswith('$('), f'A build without usage reporting names an endpoint: {endpoint!r}'
    print(f'PASS personal usage data: reporting {reporting or "off"}, endpoint {endpoint or "none"}')
for manifest in app.rglob('*.xcprivacy'):
    privacy = plistlib.loads(manifest.read_bytes())
    assert privacy.get('NSPrivacyTracking') is False, f'Tracking declaration: {manifest}'
    assert not privacy.get('NSPrivacyTrackingDomains'), f'Tracking domains: {manifest}'
    assert all(not item.get('NSPrivacyCollectedDataTypeTracking', False)
               for item in privacy.get('NSPrivacyCollectedDataTypes', [])), manifest
    print(f'PASS {manifest.relative_to(app)}: tracking false, no tracking domains or tracked data')
assert (app / 'PrivacyInfo.xcprivacy').is_file()
privacy = plistlib.loads((app / 'PrivacyInfo.xcprivacy').read_bytes())
assert any(item['NSPrivacyCollectedDataType'] == 'NSPrivacyCollectedDataTypeDeviceID'
           and item['NSPrivacyCollectedDataTypeLinked']
           for item in privacy['NSPrivacyCollectedDataTypes']), 'Keep the random install ID disclosed'
declared = {item['NSPrivacyCollectedDataType']: item for item in privacy['NSPrivacyCollectedDataTypes']}
for kind in ('CrashData', 'PerformanceData', 'OtherDiagnosticData'):
    item = declared.get('NSPrivacyCollectedDataType' + kind)
    assert item and item['NSPrivacyCollectedDataTypeLinked'], f'Disclose linked {kind} (app health in usage data)'
forbidden = ['AdSupport', 'AppTrackingTransparency', 'ASIdentifierManager', 'ATTrackingManager',
             'advertisingIdentifier', 'requestTrackingAuthorization', 'NSUserTrackingUsageDescription',
             'ControllerPlusTrackingURL', 't.controller.plus', 'attStatus']
magic = {b'\xcf\xfa\xed\xfe', b'\xce\xfa\xed\xfe', b'\xca\xfe\xba\xbe', b'\xbe\xba\xfe\xca'}
count = 0
for path in app.rglob('*'):
    if not path.is_file(): continue
    with path.open('rb') as f: header = f.read(4)
    if header not in magic: continue
    count += 1
    linked = subprocess.check_output(['otool', '-L', str(path)], text=True)
    strings = subprocess.check_output(['strings', '-a', str(path)], text=True)
    for token in forbidden:
        assert token not in strings and token not in linked, f'{token} in {path}'
    assert 'adid' not in strings.splitlines(), f'Advertising identifier payload key in {path}'
    print(f'PASS {path.relative_to(app)}: no prohibited symbols, frameworks, payload keys or domain')
    print(linked)
assert count > 0
binary = app / info['CFBundleExecutable']
print('Info.plist: no tracking usage description or tracking URL')
print('Version:', info['CFBundleShortVersionString'], info['CFBundleVersion'])
print('Binary SHA256:', hashlib.sha256(binary.read_bytes()).hexdigest())
print('PASS iPhone built-product privacy assertions')
