# Usage data in personal and official builds

Two build settings fill the Info.plist keys that `Analytics` reads:

| Build setting | Info.plist key | Values |
| --- | --- | --- |
| `CONTROLLER_PLUS_USAGE_REPORTING` | `ControllerPlusUsageReporting` | unset or `off`, `opt-in`, `first-party` |
| `CONTROLLER_PLUS_ANALYTICS_URL` | `ControllerPlusAnalyticsURL` | unset, or a full `https://` address with no query |

- Unset (any self-built copy by default): nothing is recorded, stored or sent. No install ID, no
  event queue, no campaign measurement (AdServices, SKAdNetwork, AdAttributionKit) and no app
  health or crash reports. Usage data reads Off and cannot be turned on.
- `opt-in`: Usage data starts Off. Only the player turning it on starts collection, sent to the
  address you set (yours, or the official one if you choose it).
- `first-party`: the official App Store and TestFlight builds. Usage data starts On, and the
  player's Off (including one chosen in an earlier version) is kept.

In every build, Settings › Crash reports (the app health records) starts Off, upgrades
included, and works only while Usage data is on.

Official builds pass `BuildSupport/FirstParty.xcconfig`:

```
xcodebuild archive -project ControllerPlus.xcodeproj -scheme ControllerPlus \
  -xcconfig BuildSupport/FirstParty.xcconfig ...
```

`scripts/build.py` reads the same two names from the environment. App version numbers in
Info.plist are not affected.

Check a built app with `python3 scripts/verify_privacy.py <app>` (a personal build) or
`python3 scripts/verify_privacy.py <app> first-party` (an official build: the official endpoint
and `first-party` must both be present). Tests: `PlayerConsentTests.testUsageDataFollowsTheBuildOption`
and `testOnlyAFullHttpsAddressIsAnEndpoint`; the existing analytics tests run as `first-party`
(set in `tests/LocalStore.swift`).
