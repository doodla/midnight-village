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
| The seat kept on the device | `frontend/lib/features/lobby/presentation/last_seat.dart` (`LastSeat`), `where_am_i_provider.dart` (`SeatSeed`, `seatFromServer`; its waiting read: `readOnReturn`) |
| The lobby's state and the host's changes | `lobbyProvider(code)`; `LobbyNotifier` in `lobby_notifier.dart` (what comes in) and `lobby_taps.dart` (what goes out); the lane's rules in `frontend/lib/features/lobby/domain/settings_lane.dart` |
| Your own name changed at the waiting table | `frontend/lib/features/lobby/presentation/rename_sheet.dart` (`showRenameSheet`; opened by a tap on the player's own row on 02, `AtTableView.onRename`), 01's field `name_field.dart` (`NameField`), sent by `rename_sending.dart` (`RenameSending`); the name kept on the phone, `own_name.dart` (`OwnName`) |
| Leave, Play again and Start until the server has them | `frontend/lib/features/lobby/presentation/table_sendings.dart` (`TableSendings`), also for the end board; when each goes again: `frontend/lib/core/requests/resending.dart` |

## Rules that bite here

- **The settings lane** (every host change, one at a time, in tap order, and the deal behind
  them) keeps the rules in `docs/dev/models/phone/lobby/README.md`, "The rules the host can rely
  on": nothing older is shown, "Not sent." is derived, the screen shows what will be dealt.
- **Who is host follows the lobby**, by `host_changed`, a `lobby_update`, a read or the read after a
  403, whichever screen shows: `_followHost` in `lobby_seat.dart`, never a listener of a screen's own
  (the start's or join's answer opens 02 with its own seat and does not go through it). Another
  player is host: 03 closes at once and 02 names them. Only a phone whose own part changed reads
  `/me/table/`, in place of a read asked before the change.
- **01 can never cost a seat**: `AuthRepository.createGuest` refuses while a saved account is
  kept (unless the player, signed in with it and at no table, asks for another name; that name may
  be tried again as often as it fails). What the server says of a sign-in another has replaced
  meanwhile changes nothing saved (`AuthInterceptor`). Only a
  401 clears the saved account; any other failure to renew is tried again with the same refresh
  token.
- **Never a silent second seat**: a link to another table while seated, or the server's 409
  `already_at_table`, says "You're at another table." with "Go there".
- **The camera is never touched before the tap** on the scan action and stops the moment the
  scanner leaves; a test brings its own scanner (`frontend/test/helpers/fake_code_scanner.dart`).
- **A Start, Play again or Leave with no answer goes again by itself** (`TableSendings`). A copy
  of a Start reads the lobby first and deals only the table the host tapped on (`sameDeal`). A
  Leave stops when this phone sits down anywhere, and after an hour without an answer
  (`HealTiming.doorStopsAfter`): then only a sign that the line is back sends it.
  A table that falls asleep (`TableSleep`) ends every one of them: hours later it is not meant any more.
- **At the door of a table that sleeps** (`LobbyState.asleep`) the page stops asking; coming back to it or a tap
  knocks once more (`late_friend_test.dart`).
- **A Leave and a Play again say what they were tapped at** (`MeantFor`: the table's newest game and
  this stay, read once in `TableSendings._begin` by `meantNow`; left out of the body while this phone has
  not read where it sits). The server's 409 `game_dealt` drops the tap with no words: `late_leave_test.dart`.
  A join's answer names no game, though the player may have finished one there: a Leave that said "none"
  goes once more for the game `/me/table/` names, if that one is over. Is the tap over a minute old by then
  (`HealTiming.repeatFor`; the phone may have slept through that game), on 02 it stays "Not sent." until the
  player taps again, and no copy of it goes any more (`LeaveTooOld`); on a game's own board it is dropped. One refused for its stay
  (`not_in_lobby`) while they still sit there reads the lobby again. Both: `leave_first_tap_test.dart`.
- **A new name goes until the server has it**, for as long as its sheet is open; a refusal closes the
  sheet with no words, but a name the server does not take (400) leaves it open and nudges the field.
- **The player's own name is the table's**: `OwnName` gives the account the name in every lobby the
  phone shows; nothing else calls `AuthNotifier.renamed`, and never `saveUser`: a half-written
  account loses the seat.
- **A tap is asked whether it is still wanted right before every write** (`Door.wanted`): the phone may
  have slept since the copy began.
- **A Leave once told lost ends at the next tap to stay**: any control but Leave and "What happened"
  (`ControlTaps`; a new control needs nothing).
- **No network by the browser's own word** (`noNetworkProvider`): "Not sent." at once. "Online" proves nothing.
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
