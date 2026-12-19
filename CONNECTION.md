# Connection ownership

| State | Event | Result |
| --- | --- | --- |
| Stopped, suspended or retrying | Open | Leave the old incarnation first. Clear controls, pacer work, snapshots, epoch, journal, format and transports. Keep remembered computer and permitted seat cache. |
| Connecting | Welcome | Install that socket's features and format, then permit input. |
| Ready | Direct probe | Own one bounded candidate; keep input on the retained route. |
| Probing | Failure, timeout or stale callback | Resolve only the matching attempt. Preserve the live journal. Replay deferred connection loss through the normal exit. |
| Probing | Matching authenticated welcome | Flush the old route in its negotiated format, transfer or fence its numbered suffix, retain its resources, then replay current controls on direct input. |
| Draining | Receipt | Trim only the acknowledged contiguous prefix. A receipt alone does not end the boundary. |
| Draining | Peer failure or fence retry | Transfer the remaining suffix and marker on the retained socket. Keep resources until handoff acknowledgement. |
| Draining | Handoff acknowledgement | Close the retained peer and socket; clear boundary and journal exactly once. |
| Ready, probing or draining | Input send fails | Enter ordinary socket fallback without recursively flushing the pacer. Transfer pending transitions and send this snapshot on the working socket, including a repeat. Suppress a socket copy only after this packet succeeded. |
| Any live state | Receive or watchdog loss | Call `retryConnection`, which runs `leaveConnection(.retrying)` before scheduling one generation-checked retry. Deferred watchdog loss also checks its captured generation. |
| Any live state | Terminal close, suspend or stop | Optional final neutral while live, then run the same exit. Cancel all owned work before closing transports. Departed generations cannot act. |

Binary packets and negotiated JSON fallback share `inputEpoch` and `inputSeq`.
JSON `seq` remains its separate, nonwrapping compatibility counter. A JSON copy
uses the pacer's emitted snapshot. Button revisions remain independent of
analog sequences and apply once across both routes.

Accepted repeats must reach a working route before the receiver's freshness
window expires. Queued candidates own no input until promotion. The desktop
enforces authoritative activity and refreshes native output as documented in
[the desktop state machine](../macos/tests/direct-upgrade-state-machine.md).

The normal unit suite runs 3,000 seeded model runs through the real session,
pacer, planner and journal. Recording transports introduce send failures and a
reference receiver delays, drops and duplicates packets. Every step checks
packet identity, the unacknowledged journal and lifecycle ownership. Cleanup
checks clocks, journals and every created transport. `UPGRADE_SEED` replays a
single run and failures print a short trace. The pacer's injected clock and
scheduler preserve the production timing policy without real-time waits.

## Pairing and the first frame

A verified TLS connection supplies the public-key pin even when an older
computer does not put one in its welcome. Certificate-only saved entries can
recover through their saved pairing challenge on a trusted relay; a certificate
renewal alone is not evidence that the computer has a new key. Connection failure
never deletes the saved pairing. The metadata list has no eviction limit, and
updating one computer never removes another entry sharing its address.

Hello advertises `pairingUpdates: 1`. A `paired` frame on that pinned connection
saves credentials without closing the socket. A legacy `1012 / Let in` close is
an intentional approval step, not a dropped connection. A saved credential never
interprets an old welcome's matching code as a new approval request.

The application and its controllers use the same orientation policy. UIKit gets
it before laying out the first window; a presented panel must not change that
policy in `viewDidAppear`.

A scan reuses the saved credential when either its certificate fingerprint or
its public-key pin matches. A newly added QR key field does not exclude an
older certificate-only entry.

An issued credential immediately replaces the QR ticket in the live session;
automatic reconnects therefore survive a computer restart and QR rotation. The
old guest seat cache is removed. Forget also stops an offline retry and clears
its in-memory credential.

Older computers receive ordered key/text/deck events at a bounded cadence.
Pointer movement, input packets and games are not paced by that compatibility
queue. Reconnect, controller changes and direct promotion discard stale queued
actions. A new computer can advertise `eventRate` to bypass legacy pacing.

## Relays

The app trusts `https://controller.plus`, any origin a build lists in
`ControllerPlusTrustedRelayOrigins`, and every relay in the directory at
`https://controller.plus/api/relays` (`RelayDirectory`). Nothing else adds a relay: a QR code,
computer, game or relay may name one, but it is used only once the directory lists it. Entries
must be `https://` origins with no path, query, fragment or user name; at most 64 count, and a
directory with any `v` other than 1 is ignored.

The latest directory is saved in `UserDefaults` and fetched again at launch, or on returning to
the app, once it is older than its `maxAgeSeconds` (six hours by default). A QR code, join link,
remembered computer, computer welcome or redirect that names a relay not trusted yet causes one
fetch at once, at most one a minute. Fetches time out after 5 s, follow no redirects and use no
cache; a failed fetch keeps the saved copy. A relay listed after the scan still opens the relay
route while the direct attempt is under way.

The Pro proof follows the same trust rule: it goes once a connection, over TLS, on a relay route,
to a trusted relay only. The relay's answers to it (`purchase_unavailable`, `invalid_entitlement`,
`premium_unavailable`) never stop play; they are kept in Connection details and not shown on the
controller.

A relay may answer the hello, or a remembered computer lookup, with
`{"type":"relay-moved","origin":"https://<relay>"}`. The phone follows it once per connection
attempt, only to a trusted relay (after one fresh fetch if needed), and saves the new relay for
that computer. Otherwise it fails as before: an unknown room ends with S3, a computer that cannot
be found shows N5 and retries. A pinned computer link never follows a move, because its hello
carries the pairing key; a move after the welcome is ignored.
