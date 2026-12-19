# Controller+ for iOS

Controller+ Universal Gamepad turns the phone into a tactile gamepad or a private game screen. Native UIKit controls support QR pairing, touch, motion, compatible physical gamepads, private roles, drawing and code entry. Game-driven sounds and haptics have separate player settings.

For technical help write to [hello@controller.plus](mailto:hello@controller.plus). The main menu shows the installed version, and Menu > Version shows the full build. Copy there copies only the installed version and build. The address printed below Menu opens a blank email, and Report a problem stays separate.

To pair, open Controller+ on the computer or start a game that shows a Controller+ QR. On the phone, the controller’s screen says SCAN QR CODE and points to the green **SCAN QR** key on the controller; press it to open the camera. **ENTER CODE**, beside it, opens the keypad for the six characters under the QR. In the menu, the MENU key reads **BACK** and closes it, and the two face buttons that work the menu show a green check (accept) and a red back arrow. With a remembered computer, the screen shows the button that reconnects, in its own colour and legend (✕ with shapes). After joining, the game takes the full screen. A game can label each phone’s controller with `playerLabel` while connection details keep reporting the real route and ping.

## Build and run

Use Xcode with the iOS SDK installed. `python3 scripts/build.py` builds an ARM64 simulator app at `build/iphonesimulator/Controller+.app`. Add `--device` for an unsigned device target; installation requires your own valid signing/provisioning. Add `--release` to disable the local Pro preview flag. Store purchase products must be configured separately. Self-built copies record and send no usage data unless you set the build options in [Usage data builds](docs/usage-data-builds.md).

Set `CONTROLLER_PLUS_BUILD_DIR=/path/to/build` to put the app and Swift module cache on another volume. Keep CoreSimulator's device data in its normal location. The Xcode simulator target includes a local Keychain identity, so kept seats work in unsigned simulator builds too.

For Xcode, first build `Frameworks/LibDataChannel.xcframework` with `scripts/build_datachannel.sh` (Xcode does not run it), then install XcodeGen and run `xcodegen generate`. Open `ControllerPlus.xcodeproj`. For a device or an archive, enable `CODE_SIGNING_ALLOWED`, select your own team and signing, and replace the `controller.plus` bundle identifier with a unique one you own (also the test targets' identifiers if you run them on a device). Keep your team and identifier out of commits. Debug builds expose local previews; the checked-in release plist disables them. `Info.plist` is maintained explicitly; do not enable generated-plist replacement, which would remove scene and permission settings. Resources and the feedback folder must be included in the app bundle.

## Connect

Open the desktop companion or a developer-integrated game's host screen. Scan its QR with the app, or press ENTER CODE and type the six-character code shown under the computer's QR: the app asks controller.plus for that computer's current join link and uses it exactly as a scanned QR. The controller displays its actual route and measured round-trip ping; Options contains connection details. Native local connections use the exact TLS certificate fingerprint from the QR. No global certificate trust is installed. A computer reads or changes this phone's settings only after the player allows it, and screens a game draws carry the app's origin strip; see [Player consent](docs/player-consent.md).

Camera, local-network and motion permissions are requested for their relevant features. Sound uses ambient audio and respects the silent switch. Core Haptics depends on hardware. Effects stop on backgrounding and disconnect. Clear downloaded sounds from Options.

Remote adds a 3DoF motion controller beside Gamepad, Wheel and Flight. Its 3D phone follows rotation 1:1; VIEW cycles through PHONE 3D, TURN SPEED °/s and ACCELERATION g, with signed X/Y/Z values and four seconds of real traces. Choose Hand, Buttons and Stick in Settings. Tap or hold CENTER to recenter heading and aim, even before pairing. MOTION turns tracking on or off and retries stopped readings. Scan QR and Disconnect are in MENU, which preserves the selected page and orientation. Connection details keeps the last 100 steps with times and short support codes. Report a problem prepares an editable email to hello@controller.plus, with an optional controller screenshot and a Copy report fallback. See [Remote and connection help](docs/remote-and-support.md) for units, detection rules and privacy details.

## Purchases and validation

The app ID is `controller.plus`. Pro uses the monthly and annual subscriptions `pro.controller.plus.monthly` and `pro.controller.plus.annual`, and the lifetime nonconsumable `pro.controller.plus`. StoreKit purchase/restoration code is implemented. Source builds contain no store/server keys and cannot grant paid hosted resources. Real purchases, signing and store review remain separate release steps.

The local XCTest verifies pinned TLS pairing, a real button press/release at the companion, measured connection information and a game feedback response. The private test fixture is not part of this source distribution; use a development host for your own integration tests. Physical camera quality, motion accuracy and vibration feel still need real-device validation.

## Languages

Open **Menu** and tap the blue globe above **Website / App**. Search by the language’s own name, its English name or its code, then tap a result. The change takes effect right away. Choose **Auto** to follow the phone again. This setting stays on the phone. On the upright remote, use the globe below the screen. You can also open **Language** from the settings list.

By default, the app follows the phone's language automatically. It supports 56 languages including English, 61 choices in all, counting the Chinese, French, Spanish and Portuguese variants. The tags are listed in `CFBundleLocalizations` in `Info.plist` and in `L10n.tags` in `Sources/Localization.swift`. In Auto, the app takes the first preferred language it has a catalog for, matching regional variants, and otherwise uses English. Any missing or empty translation also shows the English.

English is the source text in code: `tr("Scan QR")` and `tr("Next {0}/{1}", page, pages)`. Each other language has a flat UTF-8 JSON file, `Resources/Localization/cp-<tag>.json`, whose keys are those exact English literals, character for character. Changing an English string changes its key, so update or remove the key in every catalog. Messages with values use numbered placeholders `{0}`, `{1}`. A translation may reorder them but must keep each one, or the app shows the English instead. The check below also expects each placeholder the same number of times as in the English. When asking for a new translation, say where the text appears, what fills each placeholder and how much room it has (a narrow key, a title, a full sentence). The camera, local network and motion permission prompts are in `Resources/<tag>.lproj/InfoPlist.strings`.

Game text, player and device names, identities, diagnostics sent to support, and codes stay exactly as supplied and are never translated.

To test, run `python3 scripts/check_localization.py`. It checks that every declared language other than English has its catalog, that all catalogs have the same keys with nonempty values, no duplicate keys and matching placeholders, and that each localized prompt file has all three prompts. `python3 tests/run-localization-macos.py /tmp/l10n-tests` runs the localization unit tests on a Mac without a simulator. To see a language in the app, set it under the app's Language setting, or pass `-AppleLanguages "(de)"` as a launch argument in the Xcode scheme.

## Source terms and secrets

Personal builds and modifications are permitted under [PolyForm Noncommercial](LICENSE.md). Commercial app use or redistribution requires separate permission. The Controller+ SDK has its own license, which allows commercial game integration; it gives no commercial rights to this app. [CONTRIBUTING.md](CONTRIBUTING.md) holds the proposed contribution terms; no outside contribution is accepted until they are approved. This is source-available software, not an OSI open-source license.

Run `python3 scripts/setup_git.py` after cloning. Read [SECURITY.md](SECURITY.md). Keep keys, receipts, keystores, certificates and production configuration outside Git. Self-builds do not require vendor service credentials.

## Third-party code

`scripts/build_datachannel.sh` builds the data-channel-only static XCFramework from pinned, SHA256-checked sources using Xcode, CMake and Ninja. `python3 scripts/build.py` runs it when the XCFramework is missing. Run `scripts/build_datachannel.sh --smoke-test` to build all slices and test two local peers on an arm64 Mac; `--smoke-only` reuses the built library. Downloads and build products stay in ignored directories.

- libdatachannel v0.24.6: [MPL-2.0](Resources/ThirdParty/libdatachannel-LICENSE.txt).
- libjuice v1.7.4: [MPL-2.0](Resources/ThirdParty/libjuice-LICENSE.txt).
- usrsctp `fec583d54493`: [BSD-3-Clause](Resources/ThirdParty/usrsctp-LICENSE.txt).
- Mbed TLS 3.6.7 LTS: [Apache-2.0](Resources/ThirdParty/mbedtls-LICENSE.txt), selected from its dual licence.
- plog 1.1.10 (`94899e0b926a`): [MIT](Resources/ThirdParty/plog-LICENSE.txt).

Exact source links and notices are bundled in [ThirdParty/NOTICE.txt](Resources/ThirdParty/NOTICE.txt). MPL-2.0 requires recipients to have access to the covered source, including changes to covered files, with its notices preserved. Its file-level obligations do not relicense separate app files. Mbed TLS uses Apache-2.0 here; these dependencies retain their own terms rather than the app's PolyForm licence.

The Remote’s shared ready pose, CENTER lamp and opt-in heading correction are described in [Remote ready pose](docs/remote-centre.md).

## Usage data

Self-built copies record and send nothing, and Usage data cannot be turned on in them
([Usage data builds](docs/usage-data-builds.md)). In the official App Store and TestFlight
builds, usage data is on by default. The app sends feature use and purchase events to
`https://controller.plus/api/events`, linked to a random install ID. These records
are not anonymous. No device advertising identifier or tracking-permission status
is read or sent, and no tracking prompt appears. Apple Ads campaign attribution
uses AdServices; Apple also receives privacy-preserving conversion milestones
through AdAttributionKit or SKAdNetwork. These do not use a device advertising ID.

Turn off **Settings → Usage data** to stop new analytics and attribution, clear
queued events and cancel pending analytics requests. This does not recall data
already received, stop Pro verification or stop store renewal/refund notifications.
Upgrades clean old queued attribution before any event can be sent. The random
install ID remains declared as linked Device ID data in the privacy manifest;
tracking is false and the tracking-domain list is empty.

### App health in usage data

With usage data on, the app also sends small health summaries in the same feed. Each one
carries the build number, how the app was installed (`appstore`, `testflight`, `sideload`,
`debug` or `simulator`), `ios` or `mac`, the OS major version, `phone`, `tablet` or `computer`,
the interface language chosen in the app and, where it applies, the screen by a fixed name
(`home`, `scanner`, `code`, `menu`, `gamepad`, `wheel`, `flight`, `remote`, `game`, `desktop`,
`practice`, `pro`, `guide`, `support`). `first_open` and `app_open` carry the same fields
without a screen. No device model, host, address, URL, controller input or game data is sent.
Every health record also carries a random record ID (`rid`), saved with it in the queue, so a
record sent again after a lost response can be counted once.

- `perf_launch` (once per process): milliseconds from the app delegate's creation to the first
  display refresh after the window is shown. Work before that (loading the binary) is not
  included. A launch that goes to the background first is not reported, and neither is one in
  a run where usage data was off at launch and turned on later.
- `perf_frames`: smoothness while the app is active, measured in 4-second windows every
  20 seconds with a display link capped at 60 Hz, and sent about once a minute, on a screen
  change or on leaving the foreground. `frames`, `late` (over the refresh interval the previous
  refresh asked for), `slow` (over 50 ms), `frozen` (700 ms or more), `missed` (an estimate of
  skipped refreshes, not GPU presents), `maxMs` and `elapsedMs` (sampled time). Summaries under
  60 frames are dropped. `stalls` and `dropped` are not measured on iOS and are left out.
- `perf_visit`: active foreground time, sent on leaving the foreground (`background`), on the
  rare termination notice (`close`) and every 5 minutes of continuous use (`interval`).
- `perf_link`: the existing ping probe's round trips during play (one every 2 to 4 seconds,
  never per input), by route (`local`, `direct`, `relay`, `pro`, `game`). `samples`, `totalMs`,
  `maxMs`, `slow` (150 ms or more) and `reconnects` (connections lost after joining). Sent when
  the route changes, the connection ends, the app leaves the foreground or every 5 minutes.
- `perf_exit`: Apple's MetricKit reports, delivered by iOS on its own schedule (usually once a
  day, possibly after an update). Crashes (`crash`, with the signal number), hangs (`hang`, with
  the duration), CPU and disk-write exceptions (`cpu` with CPU time, `disk`) and foreground
  memory-limit terminations (`memory`, from the daily exit counts). Each record carries the
  affected build and version from the report and a count. Call stacks, exception text and the
  reports themselves are never kept or sent.
  Coverage is incomplete. iOS decides what to deliver, and nothing arrives from someone who
  never opens the app again.

Health measurement starts only when usage data is on, the build has an analytics address and
the run is not a test or capture run (any `--` launch argument). Such runs also record, save
and send no usage, campaign or health events, so they leave nothing queued for a later launch.
Turning usage data off stops sampling, unsubscribes from MetricKit and drops everything
measured. After it is turned back on, OS reports covering earlier time are not sent. Recording
an event only appends to memory. The queue is saved a few seconds later on a background queue
(at once when leaving the foreground, after app health adds its last summaries). Each queued
event keeps the app version that recorded it, and a batch holds events of one version from one
app process, so events sent after an update still count for the version they came from.
Batches of at most 50 events and 32,768 bytes are encoded off the main thread, and failed
sends wait 15 seconds, doubling to 5 minutes. The privacy manifest declares crash,
performance and other diagnostic data as linked to the install ID and not used for tracking.

Run `python3 scripts/verify_privacy.py /path/to/controller-plus.app` on a release
product to check its linked frameworks, symbols, Info.plist and privacy manifests.
`python3 tests/run-analytics-catalyst.py /path/to/test-output` runs the production
analytics and health tests with the Mac's installed Catalyst runtime, without an app
install or simulator. Add `--release` to build them with `-O`, which also prints the cost of
recording an event and of counting a frame or a ping. It supplements the complete iOS
unit-test target.
