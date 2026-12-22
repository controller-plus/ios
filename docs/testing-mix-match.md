# Mix and match checks

`ControllerLook` owns the four settings values and validates a complete change before
it reaches the painter. `LookStore` owns the committed look and six named slots in
UserDefaults. An unentitled preview changes only the live look and expires after
four seconds. Whole finishes still use their original palette.

![Crystal finish with two sticks, shoulder buttons and a D-pad](images/crystal.webp)

Use the same layout when comparing finishes. Check stick positions, button labels and shoulder keys separately.

The new choice rows are `look-body`, `look-buttons`, `look-screen`, and
`look-effect`. Custom bodies use `#rrggbb`; custom buttons use four such values,
comma-separated in north, east, south, west order. Only the two colour rows
advertise `custom: color` or `custom: colors4`. `finish.looks` reports the phone's
saved slots. `look-surprise` and `look-save` are ordinary advertised actions.
Unknown rows are ignored. The existing negotiated settings channel still gates
all reports and incoming changes.

Run the ControllerPlus scheme on one disposable simulator with parallel testing
disabled. `MixMatchTests` checks classification, atomic changes, colour grammar,
LCD contrast, persistence, six-slot replacement, previews and report metadata.
Its pixel matrix paints each of the 48 bodies with two button sets, its own and
the set half the list away, on all four painters, so every body and every button
set appears twice (`TEST_RUNNER_FULL_MATRIX=1` paints all 48 × 48). It checks rendered
letters and face, D-pad and stick separation; Core Animation colour rounding has a five-level
RGB tolerance when locating an ink or button pixel. The contrast calculation
uses the located pixels.

`LooksTests.testChangingOnlyMixEffectNeverChangesControls` compares each effect
against None on five layouts, including both Remote hands. The older effect
matrix also remains part of the suite. `MixMatchUITests` drives the numbered LCD
rows, own-colour menus, saving and recall, the free preview and Pro page.

The settings payload and the tracked events are written to `Documents/MixMatchEvidence`
in the disposable app container, and the native PNGs too when
`TEST_RUNNER_TEST_PICTURES=1` is set. UI screenshots are XCTest attachments. Capture
runs disable external analytics and button audio. No store purchase is performed.

The tall-Remote regression checks the raised deck against the painted shell.
The deck is clipped to that shell while its controls keep their positions and
clearance. Tracking checks inspect queued events with network delivery disabled;
saved names must never appear in those events.
