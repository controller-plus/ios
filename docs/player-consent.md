# Player consent and game-drawn screens

## Game requests versus player settings

A game changes the controller only for itself, through its `view` frames: the shape (gamepad,
wheel, flight, Remote), a layout when the player's Layout is "Follow the game", button letters
when Button letters is "Follow the game", Remote hand, buttons and stick until the player picks
their own, and drawn screens. These last while that game's view is shown and are never saved.

The player's own choices stay on the phone and win: button sound, button vibration, game rumble,
game sounds, motion and tilt settings, smoothing, looks, effects, saved layouts and the Usage
data choice. A normal game cannot read or change any of them.

## The computer's settings panel

The desktop companion can show and change the saved settings (the `settings` frames in
CONNECTION.md). The phone answers only with authority, kept in `ControllerSettingsChannel`:

- `trusted(id)`: the connection is authenticated as a remembered computer (its pinned
  certificate, pairing key or relay pairing proof was checked, `ControllerSession.settingsPeer`)
  and the player approved that computer on this phone (`RememberedComputer.settingsConsent`).
  Computers remembered before this rule (no stored value) keep the approval they had.
- `local(id)`: the player tapped Allow in this app's own alert for the computer connected now.
  Allow is also saved for that computer; Forget on the computer card removes it.
- `none`: everything else. A game, a room link, or a host whose welcome offers `settings: 1`,
  sends a `computer` block, or names itself gets no report and every `settings` change is ignored.

A new pairing starts without approval, and the phone asks once per launch (Not now keeps all
choices as they are). Authority belongs to one connection and one computer: disconnecting,
reconnecting, a direct upgrade or a different computer resets it, and it returns only from the
saved approval of that same computer. An Allow for a computer that is no longer connected grants
nothing.

## Game-drawn screens

Every screen a game draws (a `surface`, including keyboards and private views) gets a strip from
the app above it, outside the game's drawing and inside the safe area
(`SurfaceOriginStrip`). It shows:

- the real origin: the connection's host and a non-default port, never the path, query or
  fragment (tokens and room secrets stay hidden);
- on a relay, the service's domain first, then the game's own name in quotes, so the name reads
  as the game's claim and not as where it comes from;
- on a typing screen, "Text goes to" before the origin;
- a DISCONNECT key that the game cannot hide or cover (44 point target, VoiceOver label
  "Disconnect").

The strip is left out only for screens from an authenticated remembered computer and local
previews without a connection. Account, permission and payment prompts are only ever shown by
this app's own screens (Pro, Settings, system permission alerts); nothing a game sends opens one.

Tests: `PlayerConsentTests` in `tests/ConnectionTruthTests.swift`, and the settings negotiation
test in `tests/ControllerSettingsTests.swift`.
