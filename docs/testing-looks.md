# Finish checks

The finish palettes and shelves come from the shared SDK table in
`design/finish-catalogue.mjs`. After updating that snapshot, run
`node scripts/generate_finish_catalog.mjs`. Use `--check` to verify that the
Swift data still matches. The chooser uses the generated shelf order.

![Three reference finishes in the same layout, Classic, Mint and Atomic](images/finishes.png)

Run the ControllerPlus scheme on a disposable iPhone simulator, with parallel
simulator testing disabled. `LooksTests` renders the real layers at fixed
animation phases and compares the same held controls with only the body effect
layers hidden. Control lighting and LCD backlighting remain enabled. It covers
every effect finish, pad shape, trigger position, wheel, flight, both Remote
hands, and every pixel style. The finishes take turns across the shapes: each
shape, idle and held, meets a spread of finishes and each finish meets at least
one shape. `TEST_RUNNER_FULL_MATRIX=1` paints every finish on every shape, as a
release check after a painter change. With `TEST_RUNNER_TEST_PICTURES=1`,
captures go to `Documents/LooksEvidence` in the test app. `LooksUITests` opens
the real numbered chooser, selects Sand, checks
that it survives relaunch, and restores Classic.

For the existing optional network checks, start their local fixtures. These
UI test origins can be set independently with `TEST_RUNNER_` environment values:
`CONTROLLER_PLUS_PAIRING_ORIGIN`, `CONTROLLER_PLUS_SETTINGS_ORIGIN`, and
`CONTROLLER_PLUS_TEST_ORIGIN`. The fixtures must use synthetic state and a
recording backend. The test scheme's `--capture` argument mutes button audio.
