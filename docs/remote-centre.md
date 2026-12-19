# Remote ready pose

The Remote LCD has a fixed CENTER lamp beside REMOTE. Hold the phone upright,
top up and screen facing you, while facing the game screen. CENTER resets heading
and keeps gravity. The lamp enters at 12 degrees and leaves at 18 degrees. An
upright, still, off-heading phone shows an arrow and CENTER?; other poses leave
faint lettering. The slot stays fixed for either hand and both screen orientations.

The implementation mirrors the SDK's `src/remote-center.mjs`. The test resources
`remote-centre-vectors.json` and `remote-centre-sequences.json` are copied byte for
byte from the SDK. The sequences cover a ready return with drift, held aim, a slow
intentional turn, and ten noisy rallies. These are synthetic fixtures, not phone
recordings. Actual sensor noise, heading drift and grip comfort need physical phones.

A game may send `centre: {prompt: "Top up, screen to you. Face the TV."}` and
`autoCentre: true` in a Remote view. The prompt is at most 48 printable UTF-16 code
units and uses the free notice row while not centred. Connection and feedback
notices take priority. Older views leave automatic correction off.

Correction requires a lit centre lamp, tilt within 10 degrees, acceleration below
0.065 g, gyro below 0.8 degrees/second and heading stable within 0.5 degrees for
600 ms. It changes only the heading reference, at most 20 degrees/second. A stroke
or tilt out of ready arms the next correction. The original gesture detector,
compass policy and hand model remain unchanged.

Run the portable production-helper checks without booting a simulator:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  python3 tests/run-centre-macos.py /path/to/scratch
```

The debug-only `--racket-centre-capture --capture` launch arguments save six
production UIKit Remote renders in the app's Documents directory, at 390×844 and
844×390, with lit, arrow and dark states. They inject the production motion adapter;
no connection or analytics is sent. Compile the ordinary app with Xcode to check
CoreMotion integration. Captures do not verify hardware motion or haptics.
