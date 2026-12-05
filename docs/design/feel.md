# How the game feels: motion, touch, vibration and sound

One reference for every polish pass (issue #28) and every new screen. The owner's bar
(22 November 2026): "a game that can win awards. Micro interactions matter", "look prettier and
feel better, without costing usability", "include vibration". A builder builds from the table in
section 4; a reviewer checks against section 5. Do not invent timings or gestures a pass
needs: use the tokens here, or add one here first.

Where this page and `../specs/frontend/first-time-play.md` differ, the spec wins (its sections 7
and 8 first); a difference found later is put to the owner. Status: **exists** is built as written;
**pass N** is to build in pass N of #28; **no pass** is missing and no pass owns it yet.

## 1. Principles

1. **Every touch answers in the first frame.** Anything tappable shows a press the frame the
   finger lands; the commit happens on release, on the same frame. A touch that is ignored still
   answers (it presses and returns); its words already say what is missing.
2. **Motion never blocks and never waits.** The arriving screen takes every touch from its
   first frame, where things rest: a touch finishes the motion and is that control's press.
   Every stage length is the table's setting.
3. **Reduce motion gets the same information, instantly.** Slides, lifts, scales, wipes, staggers,
   flips and breathing become a cut to the end state. A colour or outline change still shows.
4. **Night is silent and still.** From the deal to the last night window: no vibration, no sound
   that only some phones make (the theme, the same on every phone, may play: section 6), and
   nothing that differs by role or only on the phone that acted (design brief section 3.3 and
   7, spec sections 3 and 8). Same board, same motion on every phone. Secrets show only while
   held.
5. **Usability never pays.** Tap targets, contrast, reading floor (14 px body, 12 px labels), taps to act and
   whole names stay the same or get better. A name is never cut, also in the middle of a motion.
6. **Paper, not glass.** Things lift, sink, drop in and turn like cut paper with a shadow. Short
   moves, one idea at a time, no bounce beyond a small settle, no recolours or filters. See
   section 1a for the material: shadows are the two-layer paper shadow (never a blur), the one
   soft thing is the faint bone glow of a card picked on the night board
   (`GroundElevation.glow`, night only).
7. **Teach a gesture once, by doing it** (the `hold`, `night_choose` and `vote_lock` cues). Then
   never again.

## 1a. Material, light and placement (the night polish)

Static (reduce motion is unaffected), and all in the design system, so every screen has it.

**Paper is a material.** Tokens in `frontend/lib/design_system/skin/elevation.dart`, `frontend/lib/design_system/skin/skins/shadow_paper.dart`.

| Token | Value | What it does |
|---|---|---|
| `PaperShadow` | a tight CONTACT shadow (alpha .62, 0.5 px + 0.2 x the drop down) and a soft CAST of 5 stacked copies (spread 2.4 x the drop, fall 1.0 x the drop, alpha .075 each, leaning away from the screen's light) | Every cast shadow. Stepped flat copies: no blur, no saveLayer, nothing per frame. Light from above; a press scales the drop |
| `HardShadow(offset, ink)` | a DROP: how high the paper lies, in the ink it casts (night `#07091A`, day `#2A1D2B`, paper `#3B2E22`) | Becomes the paper shadow. `Elevation.drop` heights: badge 2, card 4, lying 5, raised 6, selected 8 (day) or 10 (night), slab and hero 12 to 14 |
| `HardShadow.edge` | a hard copy in the paper's own colour | The thickness of paper: a stack of sheets (`slab`, `heroSlab`), the plaque's backing |
| `SkinShape.radius` | 5 for every cut of paper (`radiusSmall`, `radiusTiny` are the same) | One corner |
| `PaperGrain` | a 96 px tile of speckle and fibre, drawn once from a fixed seed, tiled at alpha .5 over a paper fill | `cutPaper` puts it on every paper surface, there from the first frame |

**Torn edges and pins.** `DeckleBorder` (`frontend/lib/design_system/primitives/deckle.dart`): depth 2.4 px for cards,
rows, scraps, the field; 3.2 for the plaque; 4.5 and long bites (`torn`) for a banner; seeded from the piece's id;
only the paint is torn. `PaperPin`: a flat matte pin (9 px), its shadow leaning away from the light.

**Parts.** The primary button is a PLAQUE: deckled amber paper on a darker backing
(`HardShadow.edge` 5 px), a pin at each end, a seeded tilt; the only amber control. A secondary
button is a PINNED SCRAP, torn, pinned, tilted, sinking under a finger: bone by day and for
`SecondaryButton.paper`, a darker scrap with a bone rim at night. Player rows are pinned paper
slips; the join code a notice with two pins; the deck strip a fan of small cards. Targets 48 and up.

**Headers on paper: `PaperBanner`.** The question and the timer sit on a ribbon of torn bone
paper, a hair off square (-0.7 degrees), a pin at each end, set in the day's ink (`ground.text`
inside it): the `ClockBanner` of every timed screen. The timer and the question keep their type roles (the timer styles, 24). The talk's
sky window is torn off along a seeded line instead of fading to a straight edge.

**One mark for picked and done.** `PaperMark` (`frontend/lib/design_system/primitives/paper_mark.dart`): a drop of wax in
the ground's `mark` colour (bone on night, ink on day and paper; never amber), its edge uneven, a
ring stamped in it and a brush tick across it, in `onMark`. A picked vote row and a picked night
card wear it on the upper corner (`PaperMarkCorner`, 22 px, hanging 8 px over the edge, no touch);
a button that is done (`done`, "Ready ✓") wears it before its word. Picking is still lift plus the
selection outline; the mark is what says "this one".

**Light and ground per phase: `Mood`** (`frontend/lib/design_system/primitives/mood.dart`), under every
`ScreenFrame` (its `mood:` overrides the ground's: the results take dawn). One picture painted
once: a ground, the village (`LayeredArt`), one light, a heavy vignette, and shadows falling AWAY
from the light (`Mood.leanOf`, read as `PaperLight`):

| Mood | Village | Light | Vignette | Shadows lean |
|---|---|---|---|---|
| night | the night village from the top, lit in the top third (the ground over it 0% to 22%), 74% at 62% of its height, whole at its foot | the moon's cool pool (`rgba(220,226,255,.20)`) round the moon, and a cone of it falling on the table | `rgba(3,4,12,.60)` at the corners, clear in the middle third | left (moon, upper right) |
| lantern (the table, the first screen) | the night village standing at the foot, behind what the table leaves empty | a warm lantern pool (`rgba(255,190,110,.26)`) on the players; the first screen also lights its name field | the night's | straight down |
| dawn (the results) | none | the lantern's pool low on the board | the night's | straight down |
| day | the dawn gallows at the foot, clear in its middle, the day's gold over its top and its foot | a low sun on the left edge, a wide warm pool and a long beam across the screen | warm plum, 26% | right (long, from the left sun) |

A screen with a picture of its own (01's street, 04's backdrop) has no village
behind it. Bare words are not set on the village: they sit on paper (banner, slip, plaque), a
backing of the ground (the deck's stepper values), or the plain ground. Contrast is held on the
ground and its lights (`mood_test.dart`, `scene: false`: 7:1 for the ground's text, 4.5:1 for the
quieter inks and faint) and on the real screens, village included, by the page tests
(`contrast_test.dart`).

**A little life in placement.** `Tilt.seededCard(id)` (at most 2.5 degrees: the deck's role cards) and
`Tilt.seededRow(id)` (at most 1.2: rows, chips, tags, scraps, the plaque), seeded from the item's id; only the paint
turns. None on text fields, the timer or the night board's cards (their scatter tilts).

## 2. Motion tokens

`Motion` in `frontend/lib/design_system/layout/space.dart`; read them, never write a literal.

| Token | Value | Used for today |
|---|---|---|
| `press` | 90 ms | A button going down and coming back; a quiet word dimming; your card turning back to its cover and dipping under a finger (04) |
| `quick` | 160 ms | A pick: card, row or chip lifts (4 to 8 px) and its outline; a row or card dimming; your card turning to its face (04) |
| `settle` | 260 ms | A part of a screen arriving: the shell's crossfade; a count row or night step landing |
| `carry` | 450 ms | 04's card to "You" (`CardFlight`, the carry of `TableChanges.nightFalls`) |
| `reveal` | 400 ms | The end board's held beats |
| `stagger` | 150 ms | Between one row and the next turning (the end board) |
| `beat` | 1200 ms | Nothing today |
| `scene` | 500 ms | A larger arrival on the end board: the night's story opening, the reveal's banner coming down |
| `dawn` | 2200 ms | The dawn on its stage (`SkyStage`); the sky takes the time, the paper stays quick. The sky's stretches are fractions of it in `Motion` (`moonSets`, `dayBreaks`, `sunRises`, the discs on `arc`, easing in and out): the moon sets behind the roofs in clear night (350 to 900 ms), the sky turns to day bottom first (850 to 1200 ms), the sun rises alone over the roofs on its arc (950 to 1650 ms) and rests in the sky where the talk's board stands in front of it (1500 to 1850 ms), never faded; once the board covers it, it is no longer drawn: one disc at a time. The moon is drawn at 0.85 of its cut (owner, 4 December 2026: the moon felt much bigger than the sun). Data late: it lands on the talk's waiting frame |
| `nightfall` | 2200 ms | The nightfall on the same stage, the other way (`SkyStage`, `TableChanges.nightfall`): no sun. It starts as the table's own evening (02's ground, lantern pool and vignette); the table folds top down and its ground fades; the warm light drains down behind the roofs (200 to 1500 ms) as the sky turns to night top first (250 to 1300 ms); the moon rises alone from behind the left roofs on a high arc, slow out of them (250 to 1480 ms), and eases into its rest where 04's card stands in front of it, no longer drawn once covered. On 06 nothing covers it: it goes on to the board's own moon under the header (1750 to 2030 ms). The card stands as one piece from 1500 ms (`climb`, `boardStand`), the other parts bottom up from 1750 ms (`nightParts`), the header from 1900 ms (`nightHeader`), 04's ground last. Data late: it lands on 04's waiting frame |
| `fold`, `foldStagger` | 200 ms, 30 ms | A leaving part tipping flat on its bottom edge (`fall`), top down, face shown |
| `standWithin` | 100 ms | An arriving part standing up from its bottom edge where it sits (`stand`, a small overshoot); parts standing together within 100 ms |
| `reshape`, `wordsTurn` | 100 ms, 40 ms | The foot both screens have is one button: one outline going to the arriving screen's (the talk's or 04's) while the talk's paper fades in over the night's; the night's words gone by 40 ms, the talk's in from 40 ms. Ready takes a touch from 0 ms |
| `groundFade`, `groundIn`, `groundArrives` | 220, 2030, 170 ms | What no part holds fades: the night's from 0 ms, the talk's in from 2030 ms (its board and header upright) to 2200 ms |
| `dawnStand`, `boardStand`, `dawnCards`, `dawnHeader`, `cardStand` | 1500, 350, 1750, 1900, 250 ms | The talk's board stands as one piece from 1500 ms over 350 ms (`climb`), its cards from 1750 ms bottom first, its header from 1900 ms, each over 250 ms (`stand`); all at rest by 2200 ms |
| `signAfter` | 300 ms | A wait's sign comes in after this; a sooner answer shows none. It delays the sign only, never the loading |
| `swing` | 1700 ms | One swing of the waiting lantern (`HangingLantern`) |
| `smoke` | 1300 ms | The curl of smoke as it goes out |
| `breath` | 1200 ms | One breath of `BusyGlow` |
| `curve` | easeOutCubic | Everything above; inside a scene, each part runs its stretch of the 500 ms in this curve |
| `Motion.within(context, d)` | `d`, or zero under reduce motion | The shell, the scene switcher, `CardFlight`; the rest move to it |
| `ambient` | 4 s | One round of something that idles (`Ambient`'s default period) |
| `breathe` | easeInOutSine | `Ambient`'s default curve: a breath, slow at both ends |
| `restLeast`, `restMost` | 8 s, 16 s | How long something that idles rests, still, between bursts: a length in this range taken from its own id, the same on every phone |

Every tappable part presses through `Pressable` (`frontend/lib/design_system/feel/press.dart`), and everything that
loops goes through `Ambient` (`frontend/lib/design_system/feel/ambient.dart`); their doc comments hold the rules, and
`frontend/lib/design_system/README.md`, "Press and Ambient", the rest.

Their own constants (not `Motion`): `PaperFlip` (`frontend/lib/design_system/primitives/paper_flip.dart`, the one card
turn-over: to the face `turn` = `quick`, back `turnBack` = `press`, lift 8 px, grow 3%, shadow 4 px
further, a 2% dip, a 3% settle, edge 3 px, perspective 0.001; `HoldToReveal.flip` is its `turn`);
`HoldToReveal.holdDelay` 120 ms (shorter is a tap, longer a hold) and `revealedAfter` 800 ms (a
reveal counts once seen this long; a count, not a wait); `CueWave` 120 ms each, 90 ms apart, lifts 8 px (night) and
6 px (vote); `HoldCue` breath 1400 ms, scale 1.06, three breaths then still; a replayed cue runs 3 s.
`Motion.land` (`Curves.easeOutBack`, at most 10% overshoot) is the lock stamp and a row dropping in. A tap finishes
any list that staggers. To do (passes 4 and 8): every reduce-motion check goes through `Motion.within`.

## 3. Vibration

Flutter's own `HapticFeedback`; no new package.

**The rule** (it governs all of this section). A vibration fires only for
something every player does openly in the day (ready, vote), or for something that happens on every
phone at the same instant. Never at night, and never in a way that could tell a neighbour who acted
or what role someone holds. Design brief section 7 ("no vibration may reveal who acted") stays
true under it: nothing here fires on a night action or a hold, and a day vibration only goes with
a public act.

Everything is light except the HANGED stamp, the one medium. Nothing stronger exists.

| Name | Is | Fires |
|---|---|---|
| `tick` | `selectionClick`, light | A vote pick on 09, each time the pick moves. Taking back "Ready to vote" on 08 |
| `light` | `lightImpact` | "Ready to vote" tapped (08). "Lock in {name}" tapped (09), on the tap, not on the answer. The end board when nobody is hanged: once, as the banner unrolls in the reveal |
| `thud` | `mediumImpact`, the one medium | The end board's reveal: as each HANGED stamp lands (two deaths, two knocks), on every phone in the game. A touch that settles the reveal fires one if none had come; a phone that opens at the results feels nothing (`docs/specs/frontend/end-board.md`, section 9) |

Where: 08, 09 and the end board, the day. "Ready" means only 08's "Ready to vote"; 04's "Ready" is in the
night and has none. The end board counts as a day screen although its ground is the night's.

No exception at night. The owner, 23 Nov 2026: "The vibration on the card after I press to reveal it, I don't like
it so maybe get rid of it." Nothing vibrates when a card is held, turned or revealed: your
card, "You", "My night"; the card on 04 passes no `PaperFlip.onLanded`.

Never fires: at night; on a card held or revealed; on 01 to 03; on a banner, error, disabled tap,
timer tick, reconnect or a player coming or going; for anything only one phone gets; no
`heavyImpact`, no long `vibrate`.

How it is built: `Haptics` (`frontend/lib/design_system/feel/haptics.dart`) is the one place that asks for a vibration
(`haptics_only_here_test.dart`); it does nothing on the night's ground (call it from under the screen's own); no call
for a card landing may be added. A vibration goes with a visible change on its frame, never alone.

With nothing to vibrate (no motor, feedback off, iPhone's or a desktop browser) it does nothing,
and the screen is complete without it. No app switch: the system's setting rules.

## 4. The micro-interactions

One row per moment ("Today": what the code does where it is not yet the target). Reduce motion:
"cut" is the end state at once; "same" is unchanged.

### Join (01)

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Screen opens | The lit window pulses, the moon drifts a few px; both stop when a field takes focus. Today a still picture | `ambient` | Still | pass 7 |
| Typing a name | Field focused on arrival. Both buttons stay outlined and go from faint to full ink with the first letter | `press` (colour) | Same | exists |
| Press "Start a table" / "Join a table" | The outline fills with a hairline while down, clears on release | `press` | Same | exists |
| "Join a table" opens | The code field and amber "Join" arrive in place, focus moves to the code. Today a cut | `settle` | Cut | pass 7 |
| Join or Start sent | The tapped button's busy mark in the frame of the tap; the other way in and the field dim and take nothing until the next screen is up. A failure is "Not sent." or the server's reason above the buttons, "Try again" where it helps | none | Same | exists |
| Opened from a join link | Name field and amber "Join" on the first frame | none | Same | exists |
| Tap the scan glyph | The glyph fills with a hairline while down. The scanner arrives as the screen (no sheet, no slide), its window on the first frame, the picture when the camera has it; the camera is not touched before this tap | `press` | Same | exists |
| A code is read | The camera stops and the code stands in the window at once, on paper; the corners snap to its edge and turn from cream to ink; the join starts at once. No vibration | `press` | Cut | exists |
| The light (Android) | The glyph shows it is on with the hairline fill and a stronger outline, never amber | `press` | Same | exists |
| The camera cannot be used | The window shows a closed, shuttered paper window (the village's, not a stock icon), one line and the amber "Type the code" under it; no dead end | none | Same | exists |
| Back from the scanner | Back, the glyph or the phone's, ends the camera and lands on 01 as it was left (name and all) | none | Same | exists |

### The table (02, 03)

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Host opens the table | QR and code are on the first frame (art is precached) | none | Same | exists |
| The third player arrives | "Need 3 players" outline becomes the one amber "Start the game" (or "Need {n} more", "Add 1 card", "Remove 2 cards"): fill and outline change, label cuts | `press` | Cut | exists |
| Share | System share sheet; where there is none the link is copied and the screen says so | none | Same | exists |
| Tap a deck chip | The chip lifts 4 px with the selection outline; the strip's counts follow | `quick` | Cut | exists |
| A card added or removed in the editor (03) | The count badge ticks and the card lifts or settles, so "Add 2 cards" reads as cards. The editor is #8; polish waits on it | `quick` | Cut | no pass |
| Guest waits | "{host} deals" large, a quiet underlined "Leave" that dims while pressed | `press` | Same | exists |
| Host taps "Start game" | The busy mark in the frame of the tap, taps ignored until the nightfall starts (`LobbyNotifier.deal` returns once `/me/table/` names the next screen; Leave is a `Pending` until 01 is named) | none | Same | exists |

### The deal

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| The deal commits (02 or 03 to 04 or 06, on every phone together) | The nightfall, 2200 ms: the table's parts fold flat, top down, over the stage; the foot becomes 04's Ready at once; no sun: the table's own evening drains behind the roofs, the sky turns to night top first, the moon rises from behind the left roofs and rests behind the card as it stands from 1500 ms (on 06 it goes on to the board's own moon), then the other parts bottom up, the header last. One disc at a time. Nothing fades through anything. A touch finishes the nightfall and presses. While `/me/` loads, it lands on 04's waiting frame and the card swaps in. No vibration; a change mid-scene ends it | `nightfall`, `fold`, `reshape` | Cut | exists |
| The village at rest (04) | Nothing in the village idles or moves for one player's action (principle 4). Only the nightfall moves it | none | Same | exists |
| The card arrives | A face-down card, 3 by 4, as large as the room under the headline allows; in a first game the ring breathes with "Hold" | breath 1400 ms | Ring still | exists |

### Your card (04)

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Finger lands on the card | The frame after the finger lands, the card is pressed by paint (`Pressable`, `holds: true`): 2% smaller (`PaperFlip.dip`), its shadow tightened to half (`FaceDownCard.heroPressKeep`), down while held; a tap gives it back; as it turns both ease out by its edge, with no jump | `press` down, `quick` on `land` back | The shadow tightens, nothing moves | exists |
| Hold | After 120 ms the card turns over in place (`PaperFlip`): it lifts 8 px and grows 3% through its edge, its shadow falling further, and lands face up a little past flat and settles; the face, built offstage, is never mirrored and shows only past the edge. Release hides it within one frame. In a first game the ring fills over the 0.8 s it takes to count. No vibration | 120 ms, then `quick` | Cut | exists |
| Release | The card turns back at once, never slower than `press`, from wherever it is in the turn | `press` | Cut | exists |
| A reveal counts (0.8 s seen) | "Ready" locked becomes amber; the ring stops for good | `press` | Cut | exists |
| The card arrives (first game) | The `hold` ring breathes three times (1.4 s each), then stands still on the card. A touch stills it at once | 3 × 1400 ms | Ring still, visible | exists |
| A tap on "Ready" before holding | The ring breathes once more; on a phone that has learned it, the ring shows for 3 s; the button does not move | 1400 ms; 3 s | Ring still, visible | exists |
| "Ready" tapped | "Ready ✓", settled (no fill or outline), the pips count up on the tap, not on the answer. No vibration | `press` | Cut | exists |
| Everyone ready, or the backstop | All phones go to the board together (`TableChanges.nightFalls`): the board fades in over 04 while 04's card, face down, flies to "You" and shrinks to its size there; no wipe | `settle`; the card `carry` | Cut, the card in its place | exists |

### Night action (06)

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Board opens | The clock banner over the night village, the cards filling the height with no dead band (3 to 10 players, 320 wide up), Choose waiting as a slot. Nothing moves; the same on every phone | none | Same | exists |
| Board opens (first game only) | The cards lift 8 px in one left-to-right wave, until the first taken Choose | 120 ms each, 90 ms apart | No wave | exists |
| Finger on a card | The card dips 2 px the frame the finger lands, its shadow staying (`Pressable`); every card, any role, dimmed or a sleeper's too. No vibration | `press` down, `quick` on `land` back | The shadow tightens, nothing moves | exists |
| Tap picks a card | The card lifts 8 px with the bone outline, a soft bone glow and a deeper shadow; cards that cannot join dim | `quick` | Cut to the end state: the lift, the outline and the glow still show | exists |
| Tap a picked card; a third tap | The card settles back, the glow out, the shadow and ring as before; a third pick drops the oldest as the new one rises, in one frame | `quick` | Cut | exists |
| Choose button waits | "Choose a card" and "Choose 1 more" sit as a slot (copy rule 10): outline, no fill, a dark lip inside its top edge, words in full ink, 56 tall; not a faded button | none | Same | exists |
| Choose button follows the picks | The slot becomes "See Cleo" or the role's pass ("Skip", amber): the paper rises out of the slot and takes the tap from its first frame; the label cuts. Taking the pick back returns the slot | `quick` | Cut | exists |
| Tap the locked Choose | The wave plays again over the cards | 120 / 90 ms | No wave | exists |
| Choose pressed | "Chosen" at once, before any answer; picks stay lifted; nothing flashes. No vibration | `press` | Cut | exists |
| Hold "You" | The face cuts in above the thumb after 120 ms, out on release | 120 ms | Same | exists |
| A sleeper taps a card | The card bobs 8 px once; nothing is picked or sent | 120 ms | No bob (the press state answers) | exists |
| Seconds | The number steps each second (the server's window) in a fixed slot, the line under it shortening; no tween | 1 s steps | Same | exists |
| Doppelganger's result arrives | Her picks drop and Choose locks again; only her held face changes | `quick` | Cut | exists |

### Waiting

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| 05 "The village sleeps" (only while `/me/` loads) | The clock banner; nothing moves, so no phone looks different | none | Same | exists |
| A sleeper's board | "The village sleeps", cards calm, "Nothing to do" quiet where the button is | none | Same | exists |

### What a wait shows, over time

One body for every place the app waits (`Waiting`), laid in the frame of the screen it waits for:
the opening (the saved account, then `/me/table/`: 01's village and its title), 04's village and "Your card", 08's and 09's clock banner, the end board's ground.
The screen's frame is up in the first frame;
nothing is held back.

| Wait so far | The player sees | Reduce motion |
|---|---|---|
| 0 to 300 ms | The frame only: ground, header, headline; no sign, so nothing flashes | Same |
| 300 ms on | One lantern let down on its cord (`settle`), lit, swinging (`swing`) while the wait lasts; no words | Still, lit |
| A fetch failing (offline, a 5xx) | The lantern goes out, one curl of smoke (`smoke`), then stillness; beside it a pinned "Try again" (fetch now; the opening, 04, 08, 09). Retried by itself; back, it relights | Still, out |
| The answer | 04, the board, 08 and 09: the content takes the frame's place with no fade. The end board's results crossfade in (`settle`); one wait is one key, never faded into itself | Cut |
| Over a screen already shown, the phone loses the server | The screen's lantern (`ScreenLantern`, from the header's foot, over the screen, moving nothing) is let down, out; back, it relights and is drawn up | Still |
| A tap's request in flight | The control presses in and is lit (`BusyGlow`: dark words from inside, light words at their edge) in the frame of the tap, until the next screen is up; the light breathes with no rest (`Ambient.continuous`) | The light still |
| A tap's request that failed | The lantern, out, beside a pinned "Try again" (the same request) where the control was; or the server's reason, no button | Same |

### Talk (08)

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Dawn (night to talk, all phones together) | 2200 ms: the night's parts fold flat, top down, over the dawn's stage; the night's button becomes the talk's Ready at once, then the board, cards and banner stand; the sun rises and rests behind the board as it stands, before the banner stands. My night is sealed (owner, 29 November 2026: "Hide it until I hold"). A touch finishes the dawn and presses. No vibration | `dawn`, `fold`, `reshape` | Cut to the talk | exists |
| The timer | The digits tick each second and the line steps with them, no tween. While `/me/` loads, no number | 1 s | Same | exists |
| My night, hold not yet learned | Never opens by itself: the seal lifts and settles once as the talk opens, for every role alike | `SealedNote.stirTime` | None | exists |
| Hold "My night" | The night shows on the board, from its top, only while held | 120 ms | Same | exists |
| "Ready to vote" tapped | "Ready ✓" at once, pips up; a light vibration on the tap | `press`, `light` | Cut | pass 4 |
| Tapped again to take back | The button returns to outlined; a tick | `press`, `tick` | Cut | pass 4 |
| Everyone ready, or the timer ends | Day to day: a plain crossfade into the vote | `settle` | Cut | exists |

### Vote (09)

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Rows arrive (first game) | The rows nudge 6 px in one wave; learned at the first taken lock | 120 / 90 ms | No wave | exists |
| Finger on a row | The row dips 2 px the frame the finger lands, its shadow staying (`Pressable`); back on release or past the tap's slop (no pick) | `press` down, `quick` on `land` back | The shadow tightens and the paper tints, nothing moves | exists |
| Tap picks a row | The row rises 6 px with the ink outline and a deeper shadow; a tap on another row moves the pick | `quick` | Cut | exists |
| A vote pick has a vibration | A tick each time the pick moves (day only) | `tick` | The vibration still fires | exists |
| First pick | "Pick a name" (outlined) becomes the one amber "Lock in {name}" | `press` | Cut | exists |
| "Lock in {name}" tapped | A scalloped seal with a padlock (blood-red disc, bone padlock) is stamped in the lower right of the pick's token, down from 1.4 times its size, away from the name, and settles tilted; the button reads "Locked" (cut in, never blended from amber); the other rows dim to 40%; your pick stays lifted, outlined, on bone paper (`LockedFill.sealOnly`; the owner may choose `LockedFill.bloodFill`: blood-red paper, bone words and seal). A light vibration on the tap. A screen opening locked has the seal in place, no stamp | `land` over `quick`, `light` | Cut: the end state in one frame | exists |
| A tap on a dimmed row | Nothing moves, nothing sounds | none | Same | exists |
| A tap on a dimmed night card | The pick switches to it. Dimmed means "cannot join this pick", not off; a screen reader hears "Switches your pick". Nothing dims before the first pick | `quick` | Same | exists |
| Others lock | The pips count up, with no names and no vibration | none | Same | exists |
| Vote ends to the end board | A plain crossfade, no wipe; the reveal follows | `settle` | Cut | exists |

### The end board (10)

`docs/specs/frontend/end-board.md`, sections 8 (motion) and 9 (vibration).

### Play again

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Host taps "Play again" | The busy mark on that button only ("Edit deck" and "Leave" dim and take nothing) until 02 is up; then a crossfade | `settle` | Cut | exists |
| Guest waits | "{host} deals next." and a quiet "Leave" word that dims while pressed; no button | `press` | Same | exists |

### Everywhere

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Press, amber button (the plaque) | The frame after the finger lands, the shadow collapses to 20% and the plaque sinks by its drop (`PressSink`, `PressDecoration`); back on release with a small settle | `press` down, `quick` on `land` back | The shadow collapses, nothing moves | exists |
| Press, outlined button | A hairline fill while down (`Pressable`); an outlined main button also dips 2 px (`PressSink.dip`); dressed, the scrap sinks | `press` | Fill only | exists |
| Press, quiet word | Dims to 40% while down (`TextAction`; a glyph, `IconAction`, to 60%) | `press` | Same | exists |
| Press, any other tappable (chips, steppers, the panel, the scan glyph, deck piles, role cards) | The frame the finger lands (`Pressable`): a chip, a stepper's sign, the panel and the scan glyph fill with a hairline (dressed: the paper sinks); a deck pile and a role card settle 2 px and 2% (`PressSettle`); the grid's minus dims to 60% | `press` down, `quick` on `land` back | The fill, the shadow, or a card's ink dimmed to 80%; nothing moves | exists |
| Tap target size | Chips and steppers' signs 44 px (the quiet word and the grid's minus 48); 48 wherever 320 wide holds it, else 44 and named in the pass (22 Nov 2026) | none | Same | pass 8 |
| Release, or slide off | It comes back; sliding off or a scroll starting on it cancels, with no other sign | `press` | Same | exists |
| A disabled tap ("Pick a name", "Need 3 players") | The button presses and returns as any does (a locked or waiting main or secondary button), no shake, no vibration; its words say what is missing | `press` | Colour only | exists |
| Request in flight | A tap that leads to another screen (Start, Join, Deal, Leave, Play again, Edit deck): the button presses in and is lit (`BusyGlow`; the words never move), in the frame of the tap, a second tap sends nothing, and it stays busy until the screen it leads to is up (never live again in the gap after the answer). A tap whose result the phone shows at once (Choose, Ready, a vote, a deck or timer change) shows its done state at once (the outbox and the settings queue). Both send through `playerRequest` | none | Same | exists |
| An error | One quiet line of at most 6 words above the control that asked (no box), calm: no shake, no red, no vibration; where nothing the player did was wrong, no words: the lantern goes out beside "Try again" (the same request); the server's own reason ("That table is playing now.") with no button where it was refused; the screen keeps its picks. The failure belongs to the control: it goes with the screen, never shows up later on another. The words cut in; the lantern is let down and smokes once | `settle`, `smoke` | Cut, no smoke | exists |
| Empty | The ground and the one thing to do, never a message: a nearly empty table keeps the code loudest | none | Same | exists |
| Loading | As in "What a wait shows, over time" above: the frame at once, the one waiting body (`Waiting`) where the content will be; no time added to real content | `signAfter`, `settle` in, `swing` | Still, lit | exists |
| A player arrives | Their row drops in and settles, the art's lantern flickers once; no vibration, no sound. Today it appears | `settle`, `land`, 2 x `quick` | Appears | pass 6 |
| A phone drops, or comes back | The token dims to 40% in the idle ring, or lifts back; no words. Today a cut | `quick` | Cut | pass 6 |
| A player leaves | Their row fades and the rows below close up. Today a cut | `settle` | Cut | no pass |
| Host handover | That phone's layout changes in place (QR and Deal appear), no words. Today a cut | `settle` | Cut | no pass |
| This phone loses its connection | The screen's lantern is let down, out, while the fetches that keep the screen true fail; no words, nothing else moves; back, it relights and is drawn up | `settle`, `smoke` | Hangs still, out | exists |
| The app comes back from the background | Any held face is gone; the screen heals from `/me/` | none | Same | exists |
| A role sheet (03b) | Hold a portrait: the sheet rises over the scrim; "Close" or a tap outside closes it. Flutter's own motion | framework | Framework | exists |
| Any other change of screen | A crossfade; the new screen takes touches at full ink (within half a step, about 240 ms); a touch before finishes the fade and presses nothing | `settle` | Cut | exists |
| Progress pips advance | The pip fills, a small settle. Today a cut | `quick` | Cut | no pass |
| Reduce motion: button press | A cut: the pressed shadow or fill on the frame the finger lands, gone on the lift; nothing moves (`Pressable`, `PressSink`) | the helper | Cut | exists |
| Reduce motion: quiet word and chip | The quiet word's dim and a chip's lift and outline still tween. They should cut | the helper | Cut | pass 8 |
| Reduce motion: vote row | The row's lift, press, dim, paper colour and seal cut to the end state (`Motion.within`) | the helper | Cut | exists |
| Reduce motion: night card lift | A card's dip, lift, glow and dim cut to their end state | the helper | Cut | exists |
| Reduce motion: deck role card dim | The portrait's dim still fades. It should cut | the helper | Cut | no pass |

## 5. How to judge it

**What a builder shows.** Each moment the pass changes, at 390 x 844 (and 360 x 640 near the
foot), in motion: a recording, or a strip of 6 to 10 frames (before the touch, the touch, +1
frame, `press`, `quick`, `settle`, the end), and again with reduce motion. Before and after from
`just screens`; the owner sees them before the pass merges.

**What a reviewer checks.** Yes or no on each:

1. The touch answers in the first frame (press), and the commit lands on release in one frame.
2. Every duration and curve is a token in section 2 (or a new one added to this page and to
   `Motion` in the same change).
3. Nothing waits: a tap finishes the motion and presses what it lands on; no minimum time was
   added.
4. With reduce motion the same information shows at once, with no movement.
5. Night: no vibration, no sound but what every phone plays alike, same layout and motion on every role's phone; faces held above
   the thumb are cut in and out, never faded half-seen.
6. Vibration: only the three names, only where section 3 allows, always with a visible change.
7. Usability held: targets (48 px, 44 only where named in the pass), 14 and 12 px floors, contrast,
   taps to act, and every name whole at 10 players and 320 wide.
8. One look: original Shadow paper art, no recolour or filter; new art shown to the owner.
9. The row for the moment in section 4 is updated in the same change (status, timings).

## 6. Sound

The owner asked for sound on 24 November 2026: "Use 11labs for the audio... I want something
nice, eery and it should be loopable for the main theme... Proper sfx as well." The same day:
"Every tap was delayed... I need a focus on performance". So the rule: **sound never delays a
start, a tap or a frame.**

**Built (nothing is heard yet).** `Sounds` (`frontend/lib/design_system/feel/sounds.dart`) is the one
place a screen asks for a sound (`sounds_only_here_test.dart`): `Sounds.play(Sfx.x)` for a cue, a
`ThemeDriver` (`Sounds.claimTheme()`) for the theme. Neither throws nor waits. The engine,
`SoundEngine` (`frontend/lib/core/audio/`, its doc comments hold the rules below in full), plays
through Web Audio on the web and is silent elsewhere for now.

- **The theme has ONE owner**, the shell; screens never drive it. A second claim throws.
- **What plays is data** (`Sounds.catalogue`); with it empty the app creates nothing.
- **Nothing before the first picture, and nothing decoded before the first touch.** The first touch that is a
  browser activation (on a phone, the finger's lift) unlocks the output.
- **A cue starts in the same call as its tap or is dropped**, never stored to burst out later.
- **The theme** is one loop in stage variants of the same length, so a switch crossfades in phase; at most two
  decoded at once.
- **Hidden is silent;** the output sleeps when nothing can sound; muted and the volume are remembered on the device.

Lengths: `SoundTiming` (`frontend/lib/core/audio/audio_backend.dart`).

The browser proof: `frontend/tool/audio_proof/` (last result in `result.json`). A real phone must still confirm
hiding the page, Chrome suspending on its own, Safari's interrupted state, and the latency.

**Still to choose (the owner, by ear):** which cues exist and where they fire (a soft knock when
the dead card turns over, the seal, the dawn were among the candidates); which stages take which
variant and whether the night has the theme at all; the default volume; where a mute control
sits. Until then nothing calls `Sounds`.
