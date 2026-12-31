# iPhone and iPad reference

[Overview](../README.md) · [Build from source](build.md) · [Support and security](../SECURITY.md)

- [Joining from the phone camera](#joining-from-the-phone-camera)
- [Connect](#connect)
- [Purchases and validation](#purchases-and-validation)
- [Languages](#languages)
- [Third-party code](#third-party-code)
- [Usage data](#usage-data)

## Keyboard layouts

The drawn keyboard includes 90 letter layouts. It follows the language selected on the phone unless the game or the computer requests a specific layout. The globe cycles through that layout, the phone's and English, skipping duplicates. On the same screen an updated layout keeps the text so far. New screens still begin with an empty field.

The phone includes the layouts locally. Long-press a key for its alternatives. Indic vowels include dependent signs. Chinese provides Pinyin letters without a candidate list. Changing the phone layout never changes a computer's system keyboard.

## Joining from the phone camera

The game QR opens https://controller.plus/g and the desktop QR uses https://controller.plus/j. The invitation stays after the hash. Open in Controller+ on the website uses https://www.controller.plus/open/g or https://www.controller.plus/open/j. The app maps these two handoffs back to the original host before pairing. The browser controller stays at https://controller.plus/join.

System delivery requires a signed app with the Associated Domains capability. Our distribution build uses both hosts in `BuildSupport/ControllerPlus.entitlements`. For a personal build, sign with your own team and set up the domains you control or leave CODE_SIGN_ENTITLEMENTS empty for the app target. Personal builds can always use Scan QR or Enter Code in the app.

## Connect

![How to choose between a game QR and the desktop app QR](images/two-paths.png)

Open the desktop companion or a developer-integrated game's host screen. Scan its QR with the app, or press ENTER CODE and type the six-character code shown under the computer's QR: the app asks controller.plus for that computer's current join link and uses it exactly as a scanned QR. The controller displays its actual route and measured round-trip ping; Options contains connection details. Native local connections use the exact TLS certificate fingerprint from the QR. No global certificate trust is installed. A computer reads or changes this phone's settings only after the player allows it, and screens a game draws carry the app's origin strip; see [Player consent](player-consent.md).

Camera, local-network and motion permissions are requested for their relevant features. Sound uses ambient audio and respects the silent switch. Core Haptics depends on hardware. Effects stop on backgrounding and disconnect.

Remote adds a 3DoF motion controller beside Gamepad, Wheel and Flight. Its 3D phone follows rotation 1:1; VIEW cycles through PHONE 3D, TURN SPEED °/s and ACCELERATION g, with signed X/Y/Z values and four seconds of real traces. Choose Hand, Buttons and Stick in Settings. Tap or hold CENTER to recenter heading and aim, even before pairing. MOTION turns tracking on or off and retries stopped readings. Scan QR and Disconnect are in MENU, which preserves the selected page and orientation. Connection details keeps the last 100 steps with times and short support codes. Report a problem prepares an editable email to hello@controller.plus, with an optional controller screenshot and a Copy report fallback. See [Remote and connection help](remote-and-support.md) for units, detection rules and privacy details.

## Recognize the controls

| Two sticks | Flight |
| --- | --- |
| ![The dual-stick layout includes a D-pad and two analog sticks](images/dual-stick.webp) | ![The regular flight stick: a throttle and a D-pad on the left, the horizon in the middle, X, Y and A and a large FIRE button on the right](images/flight-regular.webp) |

Open **Menu > Controls > Layout** on your phone to choose a layout. The same screen changes for games with custom controls.

![A gamepad whose four round keys say DASH, FIRE, SWAP and JUMP](images/key-words.webp)

A game can put big buttons of its own on the wheel and the flight stick, one or two on each side, such as **DRIFT** beside the brake and **BOOST** beside the gas. The D-pad, the four buttons, L, R and SELECT are away then, the display is wider and START is a round key with a thin red line. You don't have to aim: anywhere beside the pedal presses the big button there. A button that uses up a charge has a thin red line around it that shows how much is left, and a small mark where it starts to work. When the game is gone, START says DISCONNECT. Making a game? [Ask for these buttons with `cockpit`](https://controller.plus/docs/input-api#big-buttons-beside-the-pedals).

When a game opens a menu, the phone shows the same list. The arrows move, the check key picks, the back key goes back, and a tap picks a row. MENU is still the phone's own menu. Making a game? [Send your menu with your view](https://controller.plus/docs/input-api#a-menu-on-the-phone).

A game can print its own words on the round keys of the gamepad, wheel and flight stick, so you see what each key does. Your choice under **Button letters** applies again when the game ends. Making a game? [Name the keys with `faceLabels`](https://controller.plus/docs/input-api#gamepad-wheel-flight-and-remote).

A game with several players can give you a name and a color. The name, such as `P1 TEAL`, appears on the controller's screen, and the edge around the gamepad, wheel, flight stick or Remote glows in the color. Both end when you leave the game. Making a game? [Send the name and the color with your view](https://controller.plus/docs/private-views).

![Two controllers with the same camo pattern: Pixel Camo in green and brown, and the same finish painted teal and orange with a matte body](images/own-colors.webp)

**Menu > Look > Colours** paints the body, buttons, D-pad and accent in your own colors, on any finish. Hold left or right to move along a bar. **Reset** brings the original color back. **Surface**, the next row, makes the body glossy or matte. The controller behind the menu changes as you go. Your own colors and Matte stay when you have Pro.

## Practice

Press the orange **PRACTICE** key before you join a game. Each kind of controller has four small pixel games:

| Gamepad | Wheel | Flight | Remote |
| --- | --- | --- | --- |
| Gem Rush | Coast Run | Sky Rings | Stack Up |
| Tiny Punch | Hill Hopper | Water Bomber | Marble Run |
| Boom Buddy | Lawn King | Ace Patrol | Home Run |
| Star Swarm | Tiny Drift | Moon Lander | Gone Fishing |

Tap the left or right edge of the display to choose a game and the middle to play. The games show the signs and colors of your own buttons. **BACK** goes back to the games, and from there to the controller. Your best score in each game stays on the phone.

![Tiny Punch on the gamepad, with a cross, circle, square and triangle on the round keys](images/tiny-punch.webp)

The games are plain C in `Sources/Pocket`, the same files as in the SDK. A game draws 192 x 128 pixels (160 x 144 on the Remote), 60 times a second.

## Purchases and validation

The app ID is `controller.plus`. Pro uses the monthly and annual subscriptions `pro.controller.plus.monthly` and `pro.controller.plus.annual`, and the lifetime nonconsumable `pro.controller.plus`. StoreKit purchase/restoration code is implemented. Source builds contain no store/server keys and cannot grant paid hosted resources. Real purchases, signing and store review remain separate release steps.

The app loads the last verified plan before drawing the first controller. A subscription is valid locally until its verified end date, including any grace period confirmed by StoreKit. A lifetime purchase has no time limit. The app checks ownership at launch, when it comes back to the foreground and when StoreKit reports a transaction. A confirmed refund or expiry turns Pro off without deleting the saved look, effects or sound. Restoring Pro brings those settings back.

On the first launch after updating from an older version, an existing Pro finish can stay on screen until the store responds. A saved finish cannot unlock new paid choices. The local plan cache contains no purchase proof. Premium relay access still requires a purchase verified by the server.

The local XCTest verifies pinned TLS pairing, a real button press/release at the companion, measured connection information and a game feedback response. The private test fixture is not part of this source distribution; use a development host for your own integration tests. Physical camera quality, motion accuracy and vibration feel still need real-device validation.

## Languages

Open **Menu** and tap the blue globe above **Website / App**. Search by the language’s own name, its English name or its code, then tap a result. The change takes effect right away. Choose **Auto** to follow the phone again. This setting stays on the phone. On the upright remote, use the globe below the screen. You can also open **Language** from the settings list.

By default, the app follows the phone's language automatically. It supports 56 languages including English, 61 choices in all, counting the Chinese, French, Spanish and Portuguese variants. The tags are listed in `CFBundleLocalizations` in `Info.plist` and in `L10n.tags` in `Sources/Localization.swift`. In Auto, the app takes the first preferred language it has a catalog for, matching regional variants, and otherwise uses English. Any missing or empty translation also shows the English.

English is the source text in code: `tr("Scan QR")` and `tr("Next {0}/{1}", page, pages)`. Each other language has a flat UTF-8 JSON file, `Resources/Localization/cp-<tag>.json`, whose keys are those exact English literals, character for character. Changing an English string changes its key, so update or remove the key in every catalog. Messages with values use numbered placeholders `{0}`, `{1}`. A translation may reorder them but must keep each one, or the app shows the English instead. The check below also expects each placeholder the same number of times as in the English. When asking for a new translation, say where the text appears, what fills each placeholder and how much room it has (a narrow key, a title, a full sentence). The camera, local network and motion permission prompts are in `Resources/<tag>.lproj/InfoPlist.strings`.

Game text, player and device names, identities, diagnostics sent to support, and codes stay exactly as supplied and are never translated.

To test, run `python3 scripts/check_localization.py`. It checks that every declared language other than English has its catalog, that all catalogs have the same keys with nonempty values, no duplicate keys and matching placeholders, and that each localized prompt file has all three prompts. `python3 tests/run-localization-macos.py /tmp/l10n-tests` runs the localization unit tests on a Mac without a simulator. To see a language in the app, set it under the app's Language setting, or pass `-AppleLanguages "(de)"` as a launch argument in the Xcode scheme.

## Third-party code

`scripts/build_datachannel.sh` builds the data-channel-only static XCFramework from pinned, SHA256-checked sources using Xcode, CMake and Ninja. `python3 scripts/build.py` runs it when the XCFramework is missing. Run `scripts/build_datachannel.sh --smoke-test` to build all slices and test two local peers on an arm64 Mac; `--smoke-only` reuses the built library. Downloads and build products stay in ignored directories.

- libdatachannel v0.24.6: [MPL-2.0](../Resources/ThirdParty/libdatachannel-LICENSE.txt).
- libjuice v1.7.4: [MPL-2.0](../Resources/ThirdParty/libjuice-LICENSE.txt).
- usrsctp `fec583d54493`: [BSD-3-Clause](../Resources/ThirdParty/usrsctp-LICENSE.txt).
- Mbed TLS 3.6.7 LTS: [Apache-2.0](../Resources/ThirdParty/mbedtls-LICENSE.txt), selected from its dual licence.
- plog 1.1.10 (`94899e0b926a`): [MIT](../Resources/ThirdParty/plog-LICENSE.txt).

Exact source links and notices are bundled in [ThirdParty/NOTICE.txt](../Resources/ThirdParty/NOTICE.txt). MPL-2.0 requires recipients to have access to the covered source, including changes to covered files, with its notices preserved. Its file-level obligations do not relicense separate app files. Mbed TLS uses Apache-2.0 here; these dependencies retain their own terms rather than the app's PolyForm licence.

The Remote’s shared ready pose, CENTER lamp and opt-in heading correction are described in [Remote ready pose](remote-centre.md).

## Usage data

Self-built copies record and send nothing, and Usage data cannot be turned on in them
([Usage data builds](usage-data-builds.md)). In the official App Store and TestFlight
builds, usage data is on by default. The app sends feature use and purchase events to
`https://controller.plus/api/events`, linked to a random install ID. These records
are not anonymous. No device advertising identifier or tracking-permission status
is read or sent, and no tracking prompt appears. Apple Ads campaign attribution
uses AdServices; Apple also receives privacy-preserving conversion milestones
through AdAttributionKit or SKAdNetwork. These do not use a device advertising ID.

Turn off **Menu > Help and more > Usage data** to stop new analytics and attribution, clear
queued events and cancel pending analytics requests. This does not recall data
already received, stop Pro verification or stop store renewal/refund notifications.
Upgrades clean old queued attribution before any event can be sent. The random
install ID remains declared as linked Device ID data in the privacy manifest;
tracking is false and the tracking-domain list is empty.

### Visits and games

These events say where people stop on their way to a game (`Sources/VisitLog.swift`). Screens, modes
and reasons come from fixed lists. A game's name, an address, a typed code and anything a person
wrote are never part of them.

| Event | When | Fields |
| --- | --- | --- |
| `visit_end` | the app leaves the front | `s` seconds in front, `last` screen, `path` (up to 12 screen names), `joins`, `first` (the first visit after installing) |
| `join` | a game or computer answers a new connection | `by` (`qr`, `code`, `link`, `again` for a saved computer), `ms` from the scan or tap (or from the answer, when the phone asked for a name) to the controller, `route` (`local`, `direct`, `relay`), `kind` (`desktop` or `game`) |
| `join_fail` | somebody gives up before a game or computer answered | `by`, `kind`, `s` seconds, `code`: the status code on the screen, `name` when they stopped at the name question, `none` while it was still connecting |
| `play_end` | the connection is over | `mode`, `kind`, `s` seconds connected, `why` (`left`, `lost`, `closed`, or `app` when the app was put away), `back` (times it reconnected), `input` (whether anything was pressed in this game at all), `code` when a status code was on the screen |
| `join_code` | a typed code was looked up | `result` (`ok`, `miss`, `limited`), and of a code that was not found its `len` and `shape` (`digits`, `letters`, `mixed`) |

The screen in front is read every 0.4 seconds and only a change is kept, in memory. A visit ends
when the app goes to the background, and the app asks iOS to let that last request finish, because
somebody who does not open the app again would otherwise never send it. When the app is closed from
the front it saves its events at once and sends one last batch, for two seconds at most.

### App health in usage data

With **Menu > Help and more > Crash reports** on, the app also sends small health summaries in the usage
data feed. Crash reports is off until the player turns it on, on new installs and upgrades
alike, and it needs Usage data: turning Usage data off turns it off too, and it stays off when
Usage data comes back on. Each one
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
  a run where Crash reports was off at launch and turned on later.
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

Health measurement starts only when Usage data and Crash reports are both on, the build has an
analytics address and
the run is not a test or capture run (any `--` launch argument). Such runs also record, save
and send no usage, campaign or health events, so they leave nothing queued for a later launch.
Turning Crash reports or Usage data off stops sampling, unsubscribes from MetricKit, drops
everything measured and deletes the health records still queued. After Crash reports is turned
on, OS reports covering earlier time are not sent. Health records queued by an earlier release
are deleted at launch unless Crash reports is on. Recording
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
