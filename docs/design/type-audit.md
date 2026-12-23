# The type scale (the owner's choice, 23 November 2026)

The owner found the text across the game too large, especially around the names. Their reference
(a generic phone mock at 390): headline 38-40, names 16 in chips with 28 avatars, small labels 12,
body 15, room code 32, button label 14 bold. An audit found 16 distinct sizes (and three set by
hand) and one name drawn at 18, 21, 24 or 26 depending on the screen. Two candidate scales were
rendered (Compact and Tight). The owner chose on 23 November 2026: **the Tight sizes, with the
serif names kept.** The other scale, the old values and the render switch are deleted.

## The scale (one home: the skin's roles in `frontend/lib/design_system/skin/skins/shadow_paper.dart`)

G = Gloock (display serif), F = Figtree (text face). A mock's number is never copied: a role is converted at its cap.

| Role | Family | Size | Used for |
|---|---|---|---|
| heroTitle | G | 36 | "Midnight Village" |
| heroCode | G | 28 | the table code |
| heroVerdict / heroWinner | G | 32 | "Dev dies.", "The village wins" |
| heroRole | G | **46** | the role on your own card (unchanged) |
| display | G | 28 | the dead player's role, "My night" large |
| screenTitle / headline | G | 24 | the screen's question, "Tonight's deck" |
| title / heading | G | 20 | section lines, dialogs, stepper values |
| **name** | G | **16** | every player's name, in every row (the serif kept) |
| nameSmall | G | 14 | a name under a card on the night board |
| buttonLabel (large, regular, small) | F 700 | 15 | primary button words |
| timer | G | **40** | the one clock, on the `ClockBanner` of every timed screen (the talk's size, owner, 23 November 2026; one clock, 28 November 2026); `timerVote` and `timerSmall` are gone |
| bodyLarge / bodyStrong | F 500 / 700 | 15 | a role's text, a count read across the table, a lead word |
| lede, body, action | F | 14 | ordinary text, secondary buttons, chips |
| code / cue | F 700 | 15 / 16 | the typed code, "Hold" |
| caption, tag, badge | F | 12 | small labels |

Distinct sizes besides the timers and your role: 12, 14, 15, 16, 20, 24, 28, 32, 36.

The layout that follows the type (the plain value on its enum, no options): player rows 38 (table),
48 (the vote's fallback), 52 (vote, count); tokens 26 (table), 32, 38 (vote), 34 (count); buttons
48 (50 the big one); the name and code fields 48. Touch targets are never under 48 (the table's rows
are not buttons). The room the smaller type freed is **not** used yet: a design round follows.

## The rules that changed with it

- Reading floor: body and names 14, labels 12: `ReadingFloor.act` and
  `.caption` in `frontend/lib/design_system/layout/space.dart`, `frontend/docs/app-rules.md`, `first-time-play.md` copy rule 7, and the
  gallery's check (`frontend/test_screens/reading_floor.dart`, `just screens strict`). Nothing else was weakened:
  contrast (7:1), full ink for true words, no uppercase micro-labels, one amber fill and every name whole
  stay.
- The night board's title is the role's 24 at any width and text size (never under 0.8 of it, on two
  lines at most), tested in `board_sweep_test.dart`; the old "no smaller than main drew it" table is gone.

## Left on purpose

Each named in `type_guard_test.dart`: the fits (a role made smaller to fit its room: `FitLine`/`FitWords`, the
board's one name size, the table's two-up name size, the hold cue word, the timer's unit "s"). Debug only
(`frontend/lib/features/debug`, not a player's screen) is exempt.

## The guard

- `frontend/test/design_system/skin/skin_contract_test.dart`: every role has a cap (names at most 16, questions 24,
  headings 20, body 15, buttons 15, labels 12, hero lines 36, timers and your role as they were) and a
  mock's bigger number is converted at the cap, never copied.
- `frontend/test/design_system/skin/type_guard_test.dart`: a `fontSize:`, `fontWeight:`, `fontFamily:`,
  `fontStyle:` or `TextStyle(` anywhere in `frontend/lib` outside `frontend/lib/design_system/skin` and `frontend/lib/features/debug`
  fails, except the named fits (and a stale allowance fails too).
- Not built: a gallery ceiling that flags a name drawn larger than 16 in `just screens` (the roles
  and the source scan make a bigger name impossible without failing a test first).

## Left for the design round

Rows, chips and avatars shrank only enough to fit the smaller names; the freed room (the vote and
the table have a tall quiet area under the rows, the night board's three-seat table leaves more air, the
first screen's top) was not redesigned. The owner's bold small-caps labels and buttons are not done (no
uppercase micro-labels).
