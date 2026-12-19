# iOS playtest checks

Game screens use one landscape layout. In a portrait window the controller turns
clockwise, including its LCD, touch coordinates and accessibility frames. Remote
keeps its portrait layout. Palette and action keys reserve at least 44 screen
points before a game's preferred tray sizes are applied. Dense keyboards keep
their letters and repack only when their usual rows cannot fit full-size keys.

Remote's primary key uses 124 design units and its secondary uses 80. The primary
sits below the secondary, toward the holding hand. Axis letters follow their tips
continuously; letters, tip dots and leaders fade between projected lengths of
8 and 22 points. CENTER and transmitted motion values are unchanged.

Game rumble and game sounds start on. A one-time preference migration enables
both, then preserves later choices. Views may declare `feedback: ["rumble",
"sound"]`. Disabled channels produce a short LCD notice once per game; older
games get the same notice when their first applicable cue arrives. Button sounds
and button haptics remain separate preferences.

Use an installed simulator and keep parallel simulator testing disabled:

```sh
xcodegen generate
xcodebuild test -project ControllerPlus.xcodeproj -scheme ControllerPlus \
  -destination "platform=iOS Simulator,id=$PLAYTEST_SIMULATOR" \
  -derivedDataPath "$PWD/tmp/DerivedData" -parallel-testing-enabled NO \
  -only-testing:ControllerPlusTests \
  -only-testing:ControllerPlusUITests/SurfacePlaytestUITests
```

`RemotePlaytestTests` checks noisy motion, packing, feedback preferences and LCD
notices. `SurfacePlaytestTests` checks landscape geometry, visible key sizes,
keyboards and rotated accessibility at 390×844, 844×390, 320×568 and 932×430.
`SurfacePlaytestUITests` draws, votes, guesses and uses a keypad through the app.
The test scheme passes `--capture`, silencing audio and disabling analytics.

For feedback transport, start the dependency-free loopback fixture:

```sh
node tests/remote_mode_fixture.cjs
```

Run `RemotePlaytestUITests` with `TEST_RUNNER_IOS_REMOTE_MODE_FIXTURE=1`. It checks
the off notice, its expiry, and native results for rumble and sound cues over a
real local WebSocket on port 49521. Simulator results verify delivery and settings;
rumble strength still needs an iPhone with haptic hardware.

Set `TEST_RUNNER_IOS_PLAYTEST_CAPTURE_DIR` to an absolute directory to export
native surface PNGs and geometry from the unit tests. Set
`TEST_RUNNER_REMOTE_V4_SCREENSHOTS=1` to export the Remote matrix to the app's
Documents/RemoteV4QA directory. Retrieve those files before deleting the simulator.
