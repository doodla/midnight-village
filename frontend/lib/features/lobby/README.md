# Before the game: 01 Join, 02 Table, 03 Deck (`frontend/lib/features/lobby`)

The screens' rules are in `docs/specs/frontend/first-time-play.md` (sections 7 and 8 win);
the app's rules are in `frontend/docs/app-rules.md`. How each part works is in its doc comments.
The game's screens and the one Back policy: `frontend/lib/features/game/README.md`.

## Where things are

| Part | File |
|---|---|
| 01 Join and its two ways in | `frontend/lib/features/lobby/presentation/join_screen.dart`, `join_view.dart`, `join_ways.dart`; the flow outside any widget, `join_flow.dart` (`JoinFlow`) |
| 01b the scanner | `frontend/lib/features/lobby/presentation/scan` (`CodeScanner`, `ScanSession`); codes read by `frontend/lib/features/lobby/domain/table_link.dart` (`tableCodeFrom`) |
| 02 Table | `frontend/lib/features/lobby/presentation/at_table_screen.dart` |
| 03 Tonight's game | `frontend/lib/features/lobby/presentation/deck_screen.dart` |
| The saved account | `frontend/lib/features/auth/` (`AuthNotifier`, `AuthRepository.tryRestoreSession`) |
| The seat kept on the device | `frontend/lib/features/lobby/presentation/last_seat.dart` (`LastSeat`), `where_am_i_provider.dart` (`SeatSeed`, `seatFromServer`) |
| The lobby's state and the host's changes | `lobbyProvider(code)`; `LobbyNotifier` in `lobby_notifier.dart` (what comes in) and `lobby_taps.dart` (what goes out); the lane's rules in `frontend/lib/features/lobby/domain/settings_lane.dart` |
| Leave, Play again and Start until the server has them | `frontend/lib/features/lobby/presentation/table_sendings.dart` (`TableSendings`), also for the end board; when each goes again: `frontend/lib/core/requests/resending.dart` |

## Rules that bite here

- **The settings lane** (every host change, one at a time, in tap order, and the deal behind
  them) keeps the rules in `docs/dev/models/phone/lobby/README.md`, "The rules the host can rely
  on": nothing older is shown, "Not sent." is derived, the screen shows what will be dealt.
- **01 can never cost a seat**: `AuthRepository.createGuest` refuses while a saved account is
  kept (unless the player, at no table, asks for another name). Only a 401 clears the saved
  account; any other failure to renew is tried again with the same refresh token.
- **Never a silent second seat**: a link to another table while seated, or the server's 409
  `already_at_table`, says "You're at another table." with "Go there".
- **The camera is never touched before the tap** on the scan action and stops the moment the
  scanner leaves; a test brings its own scanner (`frontend/test/helpers/fake_code_scanner.dart`).
- **A Start, Play again or Leave with no answer goes again by itself** (`TableSendings`). A copy
  of a Start reads the lobby first and deals only the table the host tapped on: same players,
  host and settings (`sameDeal`), else "Not sent." over the table as it is now. A Leave goes
  until it is answered, and stops when this phone sits down anywhere. Known hole: a copy still
  on its way when the player comes back to the same table takes them out again.
- **Whether a tap may still be sent is asked right before every write leaves** (`Door.wanted`),
  not when the copy began: a phone can sleep during the read in between.
- **A Leave the player was once told is lost ends at their next tap to stay**: any control but
  Leave and "What happened" (`ControlTaps` hears every one, so a new control needs nothing;
  `table_taps_stay_test.dart`, `end_board_stay_test.dart`). A copy already out cannot be called
  back: if it lands, the phone goes where the server says.
- **No network, by the browser's own word** (`noNetworkProvider`): "Not sent." at once, and the
  tap still goes by itself when the line is back. "Online" proves nothing and changes nothing.
- **Exactly one amber plaque on 01** at any moment (`JoinView.plaqueOf`, `join_plaque_test.dart`).
- **Practice players are hidden** (the owner: a hidden switch, not visible to
  everyone): a hold on the word "Players" on 03 switches them on; nothing on screen offers it.
  A hold switches them off only at 0. To tell the owner: "On the set-up page, press and hold the
  word Players."
- What the app asks on opening and on Start or Join is pinned by
  `frontend/test/features/app_open_test.dart` and
  `frontend/test/features/lobby/presentation/answers_used_test.dart`.

Models: `docs/dev/models/phone/lobby/` (the lane) and `docs/dev/models/phone/seat/` (where the
phone sits). The whole way from 01 to the end and back against a real server:
`frontend/test_e2e/ui_journey_test.dart`; a practice game: `frontend/test_e2e/ui_practice_test.dart`.
