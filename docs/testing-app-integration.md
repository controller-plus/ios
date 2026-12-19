# Test app integration

The permanent integration tests exercise approval, authenticated direct upgrades,
terminal candidate closes and older private game views. They use local fixtures
and disposable credentials. No desktop helper or vendor account is required.

Generate the Xcode project with `xcodegen generate`. Run `ControllerPlusTests`
on an installed iPhone simulator with parallel testing disabled. That target
includes the geometry tests and the 3,000-seed direct-upgrade model. The standalone
geometry check is `python3 tests/run-geometry-macos.py build/geometry`.

Run `python3 tests/mutations/mutate.py ios` for the independent hosted model and
all eleven mutation checks. `MUTATION_WORK` and `MUTATION_EVIDENCE` choose the
scratch and evidence directories. Assertion failures count as catches; build
failures do not.

## Local UI fixtures

Choose one owned simulator and keep its UUID in `INTEGRATION_SIMULATOR`. Keep
parallel simulator testing disabled. Use a temporary directory for certificates;
never add the generated private key to source control.

Create a disposable self-signed server certificate named `review-cert.pem` and
key named `review-key.pem`. Include `127.0.0.1` in its IP subject alternative
names, enable server authentication, and trust that certificate only in the
owned simulator:

```sh
xcrun simctl keychain "$INTEGRATION_SIMULATOR" add-root-cert "$IOS_INTEGRATION_CERT_DIR/review-cert.pem"
```

Set `IOS_INTEGRATION_CERT_DIR` to the certificate directory in the fixture
terminals, then start:

```sh
python3 tests/controller_notice_fixture.py
python3 tests/app_integration_fixture.py
python3 tests/direct_integration_fixture.py
```

The notice fixture uses port 49035. Integration fixtures use 49045–49049, all on
loopback. The direct fixture implements the remembered-computer challenge and
pinned TLS; its desktop state deliberately omits `room.host` and includes the
player's Boolean `approved` field. Its credentials are synthetic test values.
`IOS_INTEGRATION_EVIDENCE` optionally saves its socket event trace.

Build the Debug app and tests with `xcodebuild build-for-testing`. In the built
app's `Info.plist`, set `ControllerPlusTrustedRelayOrigins` to the single test
origin `https://127.0.0.1:49048`, then ad-hoc sign that app again. This override
belongs only in the disposable build. Do not change the source plist or weaken
certificate pinning.

Run `xcodebuild test-without-building` against the same derived-data directory
and simulator, with these environment variables:

```sh
export TEST_RUNNER_IOS_NOTICE_FIXTURE=1
export TEST_RUNNER_IOS_INTEGRATION_FIXTURE=1
```

Select `AppIntegrationFixesUITests`, `DirectIntegrationFixesUITests` and
`LegacyPrivateUITests` in `ControllerPlusUITests`. The controller-look regression
selection also includes `ControllerNoticeUITests`, `ControllerLookUITests`,
`ControllerLookFixesUITests`, `ControllerRound3UITests`,
`ControllerLookPolishUITests` and `SurfaceUITests`.

The tests silence the app and disable analytics through launch arguments.
Approval screenshot attachments redact the matching-code area. Do not put
matching codes, pairing secrets or raw hello frames into diagnostics or reports.
Stop the fixtures and delete the owned simulator and disposable keys when done.

## Relay directory

`RelayDirectoryTests` covers the directory's validation, trust before and after a fetch, the
one-a-minute fetch on demand, the saved copy across restarts, failed fetches and relay moves with
injected fetches and sockets; it needs no network. To check the real network fetch too, start
`python3 tests/relay_directory_fixture.py` (loopback port 49401) and set
`TEST_RUNNER_IOS_RELAY_FIXTURE=http://127.0.0.1:49401`; without it that test is skipped. Tests,
captures and any run with a `--` launch argument never fetch the real directory.

## Remote face and mode events

`RemoteV3Tests` checks live MOTION paint, key travel and type, deck clearance,
reserved brand space, round stick borders, status rows, missing readings and mode event deduplication.
Set `TEST_RUNNER_REMOTE_V3_SCREENSHOTS=1` for its export test. It writes
`Documents/RemoteV3QA` in the app's simulator container: 288 native view PNGs,
24 contact sheets and a manifest. The matrix covers 320×568, 390×844, 430×932
and their landscape counterparts, both hands, all pages, paired/unpaired, and
live/off/blocked/stopped states. Paired status and motion are drawing fixtures.

Start `node tests/remote_mode_fixture.cjs` for the separate transport check on
loopback port 49521. Set `TEST_RUNNER_IOS_REMOTE_MODE_FIXTURE=1` and select
`RemoteModeUITests` alongside `RemoteV2UITests`. The mode test drives MENU,
changes the game's preferred mode, drops the socket and checks the actual event
frames after rejoining. `REMOTE_MODE_EVIDENCE` chooses the fixture's JSON output
file. No external host, browser or credentials are used.
