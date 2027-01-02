# The lobby's send queue: a TLA+ model

The host's phone in the lobby: the settings lane (settings and practice in one queue, one
request out at a time in tap order), the lobby reads, the socket, "Not sent." with its "Try
again", and the deal, against an abstract server that answers the whole lobby, broadcasts
`lobby_update`, has a second writer (a presence change, a join, `practice.make_room`, a new
table at the same code) and can move the host role away. `PhoneLobby.tla`'s header names the
code it was read from; the lane is `frontend/lib/features/lobby/domain/settings_lane.dart`,
unit tested one rule per test in `frontend/test/features/lobby/domain/settings_lane_test.dart`,
and each finding's trace replays in
`frontend/test/features/lobby/presentation/settings_lane_order_test.dart`.

## The rules the host can rely on

- **R0, nothing older is shown** (`NoFlickerBack`). A lobby body (an answer, a read, a
  `lobby_update`) whose `rev` is lower than the newest shown is not shown; equal is shown (at
  an equal number who is present may differ, and a read that crosses a write can carry newer
  members with the older number). A body with no `rev` (a server from before it) is shown as
  it comes and leaves the newest number alone. `host_changed` carries `rev` and counts as
  shown at it; one lower than the newest shown is ignored, so a late handover never puts an
  older host back (`HostNeverBack`). The newest is kept per table (its code with its
  `created_at`): a new table at a code used before starts again.
- **R1, "Not sent." is derived** (`LostFlagged`, `NoHiddenResend`). It is
  `SettingsLane.notSent`, never a stored flag: it shows exactly while a lost change would
  still be sent by "Try again" (it has a key no newer change asked for), or the deal did not
  go. A newer tap on another key cannot take it away; a newer tap on the same key leaves the
  lost change nothing to send, so the line goes with it and that lost value is never sent
  again.
- **R2, the screen shows what will go, and that is what is dealt** (`DealAsShown`,
  `RetryCoversAll`). The screen is the server's lobby with every change still to go over it,
  the newest ask winning on each key: the pending changes, the lost changes "Try again" or
  Deal would still send (with "Not sent."), and a refused value until the next server lobby.
  So what the host sees at the tap of Deal (or of its "Try again") is what is dealt: a deal
  sends the lost changes again first and goes behind them. One deal at a time: a deal or
  "Try again" while one waits joins it. Whenever the deal does not go (a change before it lost
  or refused, a refused value on screen, a setting tapped while it waits) the lane says so,
  "Not sent.": never a silent end. A change tapped while the deal is out goes after its
  answer.
- **R3, "Try again" always does something** (`TryAgainActs`). With a refused value still on
  screen it reads the lobby (a read is what takes it off); the deal stays back, and the next
  "Try again" deals what the read shows. The set-up page (03) says "Not sent." only for its
  lost changes and its "Try again" only resends them (`RetryChanges`): it never deals. A held
  deal is the table's (02) line and button. And a failed lobby read heals by itself: it is
  made again with `frontend/lib/core/healing`'s backoff until one lands (`HealRead`).
- **R4, a guest's phone says nothing** (`GuestQuiet`: `(phost # 0 \/ guest) => ~NotSent`).
  When the host role moves away (a 403, or a lobby or `host_changed` that names another
  host), the lane forgets what it would send again, the changes waiting and any held deal,
  first, before any read, and keeps nothing more. Only the host taps. If the role comes back,
  the phone starts clean from the server: lost changes are not kept.

**`Unseen`**: with the second writer in, the deal can only promise the screen for the keys the
phone could know: make_room's `prac` after the lobby on screen or while the host's own practice
change is on its way, and every key of a new table not heard of yet are left out. Every other
key is dealt as shown.

Bounds: 2 taps in `lobby` (3 in `lobby3`, 1 in `try` and `converge`), 1 second-writer event, 1
deal tap, 2 faults. Left out: the notifier going away, a deal that reached the server though its
answer was lost (`TableSendings` sends it again), the host role coming back, the deck rules, how practice asks fold,
and a join that raises `seats` at a table full by its number: the model still calls `seats` a key only the host writes
(`HostOnly`), so no rule here speaks for that join.

## Files

| File | What it is |
|---|---|
| `PhoneLobby.tla` | The model; its header names the code it was read from. |
| `lobby.cfg` | Every invariant (R0, R1, R2, R4 and `NeverOlder`), 2 taps, 2 faults: every trace here needs at most 2. |
| `lobby3.cfg` | The same invariants with 3 taps and 1 fault. |
| `late.cfg` | `NeverOlder` with `LATE` and `FIX_ASKED` (the server's half of #16); true by construction, not a proof. |
| `try.cfg` | R3, `TryAgainActs` (liveness), 1 tap, 2 faults. |
| `heal.cfg` | `Converges` with 1 fault. |
| `converge.cfg` | `Converges` with 2 faults, 1 tap. |
| `known_*.cfg` | One KNOWN gap each: the run must still break its rule. |
| `runlobby.sh` | Runs them all and fails when any ends otherwise (a gap closed, or a new break). |

`TLA2TOOLS=/path/to/tla2tools.jar ./runlobby.sh` (TLC is not in the repository).

## Rules

| Rule | Says | Run | Result |
|---|---|---|---|
| `NeverOlder` | The server never writes a key's older ask over a newer one (lane order; "Try again" never undoes a newer change) | `lobby` | holds (3,743,503 distinct states, 4 min) |
| `NoFlickerBack`, `HostNeverBack` | (R0) No lobby shown takes a host value back, nothing laid over the lobby is older than it, and no older host comes back | `lobby` | holds (3,743,503 distinct states, 4 min) |
| `LostFlagged` | (R1) A lost change that "Try again" would still send is said so on the screen | `lobby` | holds (3,743,503 distinct states, 4 min) |
| `NoHiddenResend` | (R1) "Try again" never sends a lost value after "Not sent." stopped showing for it | `lobby` | holds (3,743,503 distinct states, 4 min) |
| `RetryCoversAll`, `DealAsShown` | (R2) "Try again" leaves nothing behind; what is dealt is what the screen showed at the tap, but a key another writer changed where the phone could not show it (`Unseen`: see below) | `lobby` | holds (3,743,503 distinct states, 4 min) |
| `GuestQuiet` | (R4) A phone that knows it is not the host (a 403, or the lobby or `host_changed` shown names another) shows no "Not sent." | `lobby` | holds (3,743,503 distinct states, 4 min) |
| `TryAgainActs` | (R3) After "Try again" (02's or 03's) a request goes out or "Not sent." goes | `try` | holds (224,760 distinct states, 1 min) |
| `Converges` | The screen ends where the server is or says "Not sent." | `heal` (1 fault) | holds (2,489,118 distinct states, 6 min) |
| `NeverOlder` | With `LATE` and `FIX_ASKED`: true by construction (the server drops a change older than the one it stored); the real check comes when the phone sends `asked` (#16 step 2). Not counted as a proof | `late` | holds (3,977,668 distinct states, 6 min) |
| `NeverOlder` | With `LATE` alone: a lost request may reach the server after a newer one | `known_late` | KNOWN gap (#16) |
| `Converges` | With 2 faults (a refusal and a failed read; a socket drop, a new table and a failed read): a failed read heals | `converge` (1 tap) | holds (224,760 distinct states, 0 min) |

## What it found

Review of `de8b710`, each seen breaking the model first, then fixed in model and code: a deal
that never went with nothing said (`DealAsShown`); "Try again" that did nothing (`TryAgainActs`);
another player's update taken for the host's own, a setting flicking back (`NoFlickerBack`, now
the `rev` compare); "Not sent." on a guest's phone (`GuestQuiet`); a late `host_changed` putting an
older host back (`HostNeverBack`); a new table at the same code never shown (`Converges`).

## How the gaps closed (the first four, `7821a42`)

(a) a read crossing an answer showed the old value: the `rev` compare. (b) a new tap hid "Not
sent." while the lost change still waited, and (b2) "Try again" then sent a value the host saw
undone: "Not sent." is derived. (c) a lost deal after a lost change: a deal sends the lost
changes first. Still open: `known_late`, a request with no answer reaching the server after a
newer one (#16); `late.cfg` holds the server's half (`FIX_ASKED`), and the real check comes when
the phone sends `asked`.
