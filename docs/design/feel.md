# How the game feels: motion, touch, vibration and sound

The principles every polish pass and every new screen keeps, and the owner's rulings behind them. The owner's bar
(22 November 2026): a game that can win awards, where micro interactions matter; prettier and better to feel, without
costing usability; with vibration. What moves and how is the code (`Motion`, `Pressable`, `Ambient`,
`PhaseChange`; their doc comments) and its pictures (`just look`); where this page and
`docs/specs/frontend/first-time-play.md` differ, the spec wins.

## 1. Principles

1. **Every touch answers in the first frame.** Anything tappable shows a press the frame the finger lands; the
   commit happens on release, on the same frame. A touch that is ignored still answers (it presses and returns);
   its words already say what is missing.
2. **Motion never blocks and never waits.** The arriving screen takes every touch from its first frame, where things
   rest: a touch finishes the motion and is that control's press. Only its foot lets go a press meant for the last
   screen's (`FootGuard`). Every stage length is the table's setting.
3. **Reduce motion gets the same information, instantly.** Slides, lifts, scales, wipes, staggers, flips and
   breathing become a cut to the end state. A colour or outline change still shows.
4. **Night is silent and still.** From the deal to the last night window: no vibration, no sound that only some
   phones make (the theme, the same on every phone, may play: section 6), and nothing that differs by role or only
   on the phone that acted. Same board, same motion on every phone. Secrets show on a tap or a
   hold, for a moment, then cover again.
5. **Usability never pays.** Tap targets, contrast, reading floor (14 px body, 12 px labels), taps to act and whole
   names stay the same or get better. A name is never cut, also in the middle of a motion.
6. **Paper, not glass.** Things lift, sink, drop in and turn like cut paper with a shadow. Short moves, one idea at a
   time, no bounce beyond a small settle, no recolours or filters. Shadows are the stepped paper shadow (never a
   blur); the one soft thing is the faint glow of a card picked on the night board.
7. **Teach a gesture once, by doing it** (the `hold`, `night_choose` and `vote_lock` cues). Then never again.

## 2. Motion tokens

`Motion` in `frontend/lib/design_system/layout/space.dart`; read them, never write a literal. A pass that needs a
new timing adds it to `Motion` first. Every loop goes through `Ambient`, every press through `Pressable`. The moon
at dawn is drawn at 0.85 of its cut (owner, 4 December 2026: the moon felt much bigger than the sun).
`Motion.nightfall` (2200 ms) is the dawn the other way: no sun, the table's own evening, the moon alone.
`Motion.voteOpens` and `Motion.voteEnds` (2000 ms each) are the day going on and the dusk on the same stage.

## 3. Vibration

**The rule.** A vibration fires only for something every player does openly in the day (ready, vote), or for
something that happens on every phone at the same instant. Never at night, and never in a way that could tell a
neighbour who acted or what role someone holds.

- Three strengths only: `tick` (a vote pick moving, taking back Ready), `light` (Ready to vote, giving a vote,
  nobody hanged), `thud` (each HANGED stamp; the one medium). No `heavyImpact`, no long vibrate.
- Nothing vibrates when a card is held, turned or revealed. The owner, 23 November 2026: the vibration
  after a reveal was disliked and went.
- Never: at night (04's Ready included); on 01 to 03; on a banner, error, disabled tap, timer, reconnect or a
  player coming or going; for anything only one phone gets.
- One sample by the player's own hand: this phone's "Vibration" turned on gives one `light`, on 01 to 03 too, never on
  a night screen; turned off, nothing.
- A vibration goes with a visible change on its frame, never alone, and only through `Haptics`
  (`haptics_only_here_test.dart`). With no motor the screen is complete without it. This phone's
  "Vibration" setting rules (the cog's sheet), and the system's own over it.

## 4. The micro-interactions

Each moment lives in the code and its tests; these are the rulings a picture does not show.

- **The deal (02 or 03 to 04 or 06):** the nightfall needs no wait: a touch finishes it and presses; data late
  lands on 04's waiting frame, its moon becoming the village's, and the card stands on that frame the moment it
  lands; a change mid-scene ends it; reduce motion is a cut. The vote opening (08 to 09) and the vote ending (09 to
  10) keep the same rules, each landing on its screen's own waiting frame, where the board stands the same way
  (`TableChanges.boardLands`), never a cut.
- **Your card (04):** the card dips under the finger the frame it lands and turns over after the hold delay; release
  turns it back at once, from wherever it is.
- **Night (06):** every card, any role, dips under a finger alike, and so does Choose.
- **Vote (09):** a pick lifts its row; a vote is stamped at the tap, and the red runs from the seal once the server has it; others giving theirs move the count, and the hourglass leaves their row.
- **Waiting:** nothing shows for the first `signAfter`, so nothing flashes; it delays the sign, never the loading.
  A failure is calm: no shake, no red, no vibration.
- **A disabled tap** presses and returns as any does; its words say what is missing.
- **Tap targets** are 48 px wherever 320 wide holds it, else 44 and named in the pass (22 November 2026).

## 5. How to judge it

A builder shows each moment changed in motion (a recording, or a strip of frames), and again with reduce motion; the
owner sees them before the pass merges. A reviewer checks, yes or no:

1. The touch answers in the first frame, and the commit lands on release.
2. Every duration and curve is a `Motion` token.
3. Nothing waits: a tap finishes the motion; no minimum time was added.
4. With reduce motion the same information shows at once.
5. Night: no vibration, no sound but what every phone plays alike, the same layout and motion for every role.
6. Vibration only where section 3 allows, always with a visible change.
7. Usability held: targets, 14 and 12 px floors, contrast, taps to act, every name whole at 10 players and 320 wide.
8. One look: original Shadow paper art, no recolour or filter; new art shown to the owner.

## 6. Sound

The owner's rule (24 November 2026, when every tap was delayed): **sound never delays a start, a tap or a frame.**

`Sounds` (`frontend/lib/design_system/feel/sounds.dart`) is the one place a screen asks for a sound; a cue starts in
the same call as its tap or is dropped; hidden is silent. The engine's doc comments (`frontend/lib/core/audio/`) hold
the rest.

One tune, the owner's choice by ear, is the whole evening's: at the table as it is; through the night only its low
strings, the same for every window, whoever wakes; at the dawn its light again for a few seconds; then the talk is
silent, until the last seconds of its clock (when it has one): the low strings as a heart, quickening, for its last quarter at most, still at 0
however long the host then waits. The vote is the strings trembling; when HANGED lands they fall, slower and
lower until they are gone (nobody hanged: they fade). One file, let through differently (`Tone`), so a stage fetches nothing. It never
begins, it goes on: its place is the phone's clock, so no game opens with the same bars as the last. Every cue is
still to choose. **One phone plays it**,
softly: the one that opened the table, and any whose player turns it on (02, the settings); off is remembered. It is fetched
and decoded at a quiet moment (`TableSound`; the switch's own tap asks at once), and follows the stage the server names, never the screen drawn: a night
board kept up past the dawn must not be heard.

**The soundboard** (08 only) is the other: any phone whose sound is not turned off plays what its player strikes, from
that phone, at the finger's landing, one sound at a time. Its files are fetched when it is first opened, never before
(sources: `docs/design/sounds/SOURCES.md`). While it stands there, "Sound" in the settings says whether this phone's
horn sounds (`Sounds.heard`). Turned on there, a phone that did not play the tune still does not; the one that opened
the table, turned off before, plays it again.
