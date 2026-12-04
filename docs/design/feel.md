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
2. **Motion never blocks and never waits.** Any tap finishes a running motion. No one presses a
   control they have not seen: a screen takes touches where it is drawn whole and at rest (a
   crossfade: at full ink; the dusk: its sheet at rest; the dawn: each part once it has stood;
   a change the server refused, running back: the screen it went back to, whole again). A touch
   anywhere else finishes the motion and presses nothing; the next touch presses at once. Every
   stage length is the table's setting.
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

Static: nothing here moves, so reduced motion is unaffected. All of it is in the design system,
so every screen has it; no screen asks.

**Paper is a material.** Tokens in `frontend/lib/design_system/skin/elevation.dart`, `frontend/lib/design_system/skin/skins/shadow_paper.dart`.

| Token | Value | What it does |
|---|---|---|
| `PaperShadow` | a tight CONTACT shadow (alpha .62, 0.5 px + 0.2 x the drop down) and a soft CAST of 5 stacked copies (spread 2.4 x the drop, fall 1.0 x the drop, alpha .075 each, leaning away from the screen's light) | Every cast shadow of a card, row, chip, button or sheet. The cast is stepped flat copies, not a blur: no blur, no saveLayer, nothing per frame. Light falls from above; a press scales the drop |
| `HardShadow(offset, ink)` | a DROP: how high the paper lies, in the ink it casts (night `#07091A`, day `#2A1D2B`, paper `#3B2E22`) | Becomes the paper shadow. `Elevation.drop` heights: badge 2, card 4, lying 5, raised 6, selected 8 (day) or 10 (night), slab and hero 12 to 14 |
| `HardShadow.edge` | a hard copy in the paper's own colour | The thickness of paper: a stack of sheets (`slab`, `heroSlab`), the plaque's backing |
| `SkinShape.radius` | 5 for every cut of paper (`radiusSmall`, `radiusTiny` are the same) | One corner |
| `PaperGrain` | a 96 px tile of speckle and fibre, drawn once from a fixed seed, tiled at alpha .5 over a paper fill | `cutPaper` puts it on every paper surface (a `BoxDecoration.image`; the image is there on the first frame, so no golden or screen ever shows a bare paper) |

**Torn edges and pins.** `DeckleBorder` (`frontend/lib/design_system/primitives/deckle.dart`): depth 2.4 px for cards,
rows, scraps, the field; 3.2 for the plaque; 4.5 and long bites (`torn`) for a banner; seeded from the piece's id;
only the paint is torn. `PaperPin`: a flat matte pin (9 px), its shadow leaning away from the light.

**Parts.** The primary button is a PLAQUE: deckled amber paper on a darker amber paper backing
(`HardShadow.edge` 5 px) with the paper shadow, a cut line and a pin at each end, a seeded tilt;
still the only amber control. Every secondary button is a PINNED SCRAP, torn at its edge, with a
pin and a seeded tilt, sinking into its shadow under a finger as the plaque does: bone by day and
for `SecondaryButton.paper`, a darker scrap (`ground.panel`) with a bone rim on the night. Player
rows (the table, the vote) are paper slips with a pin through the top edge; the join code is a
pinned notice (two pins). The deck strip is a fan of small cards. Touch targets are as they were
(48 and up).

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

**Light and ground per phase: `Mood`** (`frontend/lib/design_system/primitives/mood.dart`), the layer under every
`ScreenFrame` (the screen's `mood:` overrides what its ground gives: the results take dawn). One
picture painted once (a repaint boundary: nothing per frame): a ground, the game's own village as
the scene art already in the app (`LayeredArt`: a few image layers), one light and a heavy
vignette, and shadows that fall AWAY from the light (`Mood.leanOf`, read as `PaperLight`):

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
| `scene` | 500 ms | The dusk (deal to night), nothing else (`TableChanges`): one screen moves on a paper edge for the first 85% of it, the other stays. 04 comes down, its header picture further than the sheet, the clouds drift in and the moon comes last |
| `dawn`, `dawnHold` | 1000 ms, 0.56 | The dawn (night to talk) on its own stage (`DawnSky`): the moon sinks behind the roofs over 0 to 330 ms, the day's sky shows through over 210 to 500 ms, the sun climbs its arc from 330 ms and settles small in the talk's header. Held for the talk's data at 0.56: moon gone, sky turned, sun mid-arc, nothing standing |
| `fold`, `foldStagger` | 240 ms, 36 ms | A leaving part (the header strip, each card, the tray, the foot) folding flat toward its own bottom edge (`fall`), top down: its face for the first quarter, then its pale paper back in its own outline |
| `standUp`, `standWithin` | 270 ms, 140 ms | An arriving part standing up from its own bottom edge where it will sit (`stand`: its height overshoots a little) as its paper back, its face for the last quarter; the parts standing together within 140 ms |
| `groundFade`, `groundIn` | 220 ms, 780 ms | What no part holds (the felt, the cobbles) fades: the night's from 0 ms, the talk's in from 780 ms, so the sky shows between the parts |
| `footFirst`, `dawnStand` | 30 ms, 580 ms | The talk's button stands first, so it is seen first; its other parts stand from 580 ms, bottom first; each part takes touches once it has stood, Ready from 300 ms |
| `signAfter` | 300 ms | A wait's sign of life comes in after this: an answer that arrives sooner shows none. It delays the sign only, never what is loading (issue 10) |
| `slowAfter` | 5 s | A wait that has lasted this long is named once, plainly: "Still on its way." (issue 10) |
| `waitLoop` | 1500 ms | One round of the sign of life: three paper lanterns lit one after another (issue 10) |
| `curve` | easeOutCubic | Everything above; inside a scene, each part runs its stretch of the 500 ms in this curve |
| `Motion.within(context, d)` | `d`, or zero under reduce motion | The shell, the scene switcher, `CardFlight`; the rest move to it |
| `ambient` | 4 s | One round of something that idles (`Ambient`'s default period) |
| `breathe` | easeInOutSine | `Ambient`'s default curve: a breath, slow at both ends |
| `restLeast`, `restMost` | 8 s, 16 s | How long something that idles rests, still, between bursts: a length in this range taken from its own id, the same on every phone |

Every tappable part is to press through `Pressable` (`frontend/lib/design_system/feel/press.dart`: down on the pointer-down, `press` on `curve`; up over `quick` on `land`).
(the list: `frontend/lib/design_system/README.md`).
Everything that loops goes through `Ambient` (`frontend/lib/design_system/feel/ambient.dart`; its doc comment holds the
rules): an effect is a small layer over a still picture, played in bursts with true rests between (`restLeast` to
`restMost`); only a wait's sign loops without rest (`Ambient.continuous`); teaching is finite (the hold cue breathes
three times, then stands still); a touch anywhere ends every burst at once; nothing runs hidden, covered or under
reduce motion. Both are in `frontend/lib/design_system/README.md`, "Press and Ambient".

Their own constants (not `Motion`): `PaperFlip` (`frontend/lib/design_system/primitives/paper_flip.dart`, the one card
turn-over: turning to the face `PaperFlip.turn` = `quick` 160 ms, back to the cover
`PaperFlip.turnBack` = `press` 90 ms, lift 8 px, grow 3%, the shadow falling 4 px further, a
2% dip under a finger, a settle of 3% of the turn, the paper's edge 3 px, perspective 0.001;
`HoldToReveal.flip` is its `turn`); `HoldToReveal.holdDelay` 120 ms (a touch shorter than this is
a tap, longer is a hold: the face shows after it) and `revealedAfter` 800 ms (a reveal counts once
seen this long; a count, not a wait); `CueWave` 120 ms each, 90 ms apart, lifts 8 px (night) and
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

Never fires: at night (04, 05, 06, the deal's dusk); on any hold or reveal of a card; on 01 to 03; on a
banner, error, disabled tap, timer tick, reconnect or a player arriving or leaving; for anything
that only one phone gets because of its role or what it did at night; no `heavyImpact`, no long
`vibrate`.

How it is built: `Haptics` (`frontend/lib/design_system/feel/haptics.dart`) is the one place that asks for a vibration
(`haptics_only_here_test.dart`); its calls do nothing on the night's ground (make them from under the screen's own
ground); there is no call for a card landing, and none may be added (the owner's line above).
A vibration goes with a visible change on the same frame and is never the only sign.

Where there is nothing to vibrate it does nothing, and the screen is complete without it: a phone
with no motor, or with touch feedback off in the system; the browser on iPhone and on desktop
(the page may not vibrate there). No app switch: the system's own setting rules.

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
| Join or Start sent | The tapped button (Join, or Start a table) shows its busy mark beside the label in the frame of the tap; the other way in and the field are dim and take nothing; the screen it leads to is up before anything is live again. A failure is "Not sent." or the server's reason above the buttons, with "Try again" where it helps | none | Same | exists |
| Opened from a join link | Name field and amber "Join" on the first frame | none | Same | exists |
| Tap the scan glyph | The glyph's outline fills with a hairline while down. The scanner arrives as the screen (no sheet, no slide), the window and its corners on the first frame, the camera's picture when the browser or phone has it ready; the camera is not touched before this tap | `press` | Same | exists |
| A code is read | The camera stops the same frame and the code stands in the window at once, on paper, with no fade through an empty window; the corners snap in from the window's inside to its edge and turn from cream to ink; the join starts at once, nothing waits for the motion. No vibration (01 to 03 have none) | `press` | Cut | exists |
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
| Host taps "Start game" | The busy mark on the button in the frame of the tap, taps ignored until the dusk lands (`LobbyNotifier.deal` returns only when `/me/table/` has named the next screen, so 02's own busy covers the gap; Leave is the same, a `Pending` until 01 is named) | none | Same | exists |

### The deal

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| The deal commits (02 or 03 to 04, on every phone together) | The dusk, 500 ms: the night falls. The card's screen is lowered over the table's from above on a paper lip with a hard shadow that shortens as it lands, over the first 425 ms; the table under it dims to half; the header (the layered village) comes down 30% further than the sheet, and in it, each in its own window of the 500 ms and on the same curve: the clouds drift 16 px (canvas px; 8 on the phone) into place from 150 to 425 ms (the dark ones from the left, the cream from the right, their shadows with them), and last, from 250 to 500 ms, the moon is lowered into its sky from above the top edge, 220 px (110 on the phone), when the sheet is already down to the eye (within 2 px of rest from about 370 ms), its paper shadow and the clouds' shadows sliding over it. Nothing is faded through anything. The Ready button is on screen from 35 ms (7% of the scene). A touch before the sheet is at rest (within half a pixel, about 407 ms) brings it to rest and presses nothing; then 04 takes touches. While `/me/` loads, the card's own frame (village and headline) is what is lowered. No vibration. A change that comes mid-scene swaps in place | `scene` | Cut | exists |
| The village at rest (04) | The layered village is the picture it always was, and nothing in it idles: no drifting cloud, no flicker, nothing that moves for one player's action or draws an eye to a neighbour (principle 4). Only the dusk moves it | none | Same | exists |
| The card arrives | A face-down card as large as the room under the headline allows, 3 by 4: its width is the smaller of the room's width and three quarters of its height; in a first game the ring breathes with "Hold" | breath 1400 ms | Ring still | exists |

### Your card (04)

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Finger lands on the card | The frame after the finger lands the card is pressed (`Pressable`, `holds: true`, by paint alone): it shrinks 2% (`PaperFlip.dip`) and sinks toward its shadow, which tightens to half (`FaceDownCard.heroPressKeep`), and stays down while held; before the 120 ms that make it a hold; a tap gives it back, and as the card turns both ease out by its edge, where the face takes over with no jump | `press` down, `quick` on `land` back | The shadow tightens, nothing moves | exists |
| Hold | After 120 ms the card turns over in place like a piece of cut paper (`PaperFlip`): from its back (the game's back) it lifts 8 px and grows 3% as it goes through its edge, its shadow falls further from it, and it lands face up a few degrees past flat and settles; the face is never mirrored; it is built offstage from the moment the turn is asked for and shown only once past the edge. Release hides the face within one frame. In a first game the ring fills over the 0.8 s it takes to count. No vibration | 120 ms, then `quick` | Cut | exists |
| Release | The card turns back through its edge to its back at once, never slower than `press`; let go mid-turn it goes back from where it is, taken again it goes on from there | `press` | Cut | exists |
| A reveal counts (0.8 s seen) | "Ready" locked becomes amber; the ring stops for good | `press` | Cut | exists |
| The card arrives (first game) | The `hold` ring breathes three times (1.4 s each), then stands still on the card: the same ring and word, nothing drawing. A touch ends a breath under way (the ring is still at once) | 3 × 1400 ms | Ring still, visible | exists |
| A tap on "Ready" before holding | The ring breathes once more, then rests; on a phone that has learned it, "Ready" shows the ring for 3 s; the button does not move | 1400 ms; 3 s | Ring still, visible | exists |
| "Ready" tapped | "Ready ✓", settled (no fill or outline), the pips count up on the tap, not on the answer. No vibration | `press` | Cut | exists |
| Everyone ready, or the backstop | All phones go to the board together (`TableChanges.nightFalls`): the board fades in over 04 while 04's card, face down, flies to "You" and shrinks to its size there; no wipe | `settle`; the card `carry` | Cut, the card in its place | exists |

### Night action (06)

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Board opens | The clock banner (the title and the seconds) over the night village, the cards using the height the phone gives them with no dead band (3 to 10 players, 320 wide and up), the Choose button waiting as a slot. Nothing moves; the same on every phone | none | Same | exists |
| Board opens (first game only) | Each card lifts 8 px in one left-to-right wave; learned at the first taken Choose, never again | 120 ms each, 90 ms apart | No wave | exists |
| Finger on a card | The frame the finger lands the card dips 2 px and its shadow stays where it was (`Pressable`); every card, whatever the role, whether or not a pick could take it (a dimmed card, a sleeper's card too). No vibration | `press` down, `quick` on `land` back | The shadow tightens, nothing moves | exists |
| Tap picks a card | The card lifts 8 px with the selection outline (bone), a soft bone glow and the deeper hard shadow, tweened together; the cards that cannot join dim | `quick` | Cut to the end state: the lift, the outline and the glow still show | exists |
| Tap a picked card; a third tap | The card settles back, the glow out, the shadow and ring as before; a third pick drops the oldest as the new one rises, in one frame | `quick` | Cut | exists |
| Choose button waits | "Choose a card" and "Choose 1 more" sit as a slot on purpose: the spec's outline with no fill (copy rule 10), clearly drawn, a dark lip inside its top edge and its words in full ink, 56 tall; not a faded button | none | Same | exists |
| Choose button follows the picks | The slot becomes "See Cleo" or the role's pass such as "Skip" (amber): the amber paper rises out of the slot, drawn down in it for one frame and eased up, and takes the tap from the first frame; the label cuts. Taking the pick back returns it to the slot | `quick` | Cut | exists |
| Tap the locked Choose | The wave plays again over the cards | 120 / 90 ms | No wave | exists |
| Choose pressed | "Chosen" at once, before any answer; picks stay lifted; nothing flashes. No vibration | `press` | Cut | exists |
| Hold "You" | The face is cut in above the thumb 120 ms after the press and cut out on release | 120 ms | Same | exists |
| A sleeper taps a card | The card bobs 8 px once; nothing is picked or sent; there is no button | 120 ms | No bob (the press state answers) | exists |
| Seconds | The banner's number steps each second (the server's own window) in a slot of fixed width, and the line along its foot shortens with it; no tween, nothing else moves | 1 s steps | Same | exists |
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
| 0 to 300 ms | The frame only: ground, header, headline. No sign: an answer that comes now gives way with nothing having flashed | Same |
| 300 ms to 5 s | Three paper lanterns hung from the header's edge, coming in over `settle`, lit one after another over `waitLoop` | Burning steadily, in view |
| 5 s on | The same, with "Still on its way." under them (its place kept from the first frame), fading in; nothing on the screen moves | Cut in |
| A fetch failing (offline, a 5xx) | "One moment" with "Try again" (the fetch now instead of at its next turn: the opening, 04, 08 and 09 offer it), alone on one line where the lanterns hung; it is made again by itself with backoff | Same |
| The answer | 04, the board, 08 and 09: the content takes the frame's place where it stands, with no fade; a change that brought the frame waits on it (held) and finishes when the answer comes. The end board's results crossfade in (`settle`); one wait is one key, so the wait is never faded into itself | Cut |
| Over a screen already shown, the phone loses the server | "One moment" settles in over the top; the screen and the seat stay | Cut in |
| A tap's request in flight | The tapped control's busy mark in the frame of the tap, busy until the next screen is up; its flame breathes for as long as the request is on its way, with no rest: its job is to show the wait (`Ambient.continuous`) | Same |
| A tap's request that failed | Words and "Try again" above the control, nothing else moves; or the server's reason with no button | Same |

### Talk (08)

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Dawn (night to talk, all phones together) | 1000 ms: the day breaks. The night's button folds flat first, then its banner and each row of cards, top down, over the dawn's stage: the moon sinks behind the roofs, the sky turns to day, the sun climbs. The talk's Ready stands up where it rests first, then its board and banner, bottom first, and the sun settles small behind the banner's top edge, where it stays, still. My night is sealed (owner, 29 November 2026: "Hide it until I hold"). Each part of the talk takes touches once it has stood, Ready first (300 ms), while the rest still stands; a touch on a part still moving finishes the dawn and presses nothing; the next one presses. No vibration | `dawn`, `fold`, `standUp` | One crossfade (`settle`) to the talk with its still sun | exists |
| The timer | The banner's digits tick each second and its line steps with them, a jump with no tween (as on 06 and 09). While `/me/` loads the banner has no number | 1 s | Same | exists |
| My night, hold not yet learned | Never opens by itself: the seal lifts and settles once as the talk opens, for every role alike | `SealedNote.stirTime` | None | exists |
| Hold "My night" | The night shows on the board, from its top, only while held | 120 ms | Same | exists |
| "Ready to vote" tapped | "Ready ✓" at once, pips up; a light vibration on the tap | `press`, `light` | Cut | pass 4 |
| Tapped again to take back | The button returns to outlined; a tick | `press`, `tick` | Cut | pass 4 |
| Everyone ready, or the timer ends | Day to day: a plain crossfade into the vote | `settle` | Cut | exists |

### Vote (09)

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Rows arrive (first game) | The rows nudge 6 px in one wave; learned at the first taken lock | 120 / 90 ms | No wave | exists |
| Finger on a row | The row sinks into its shadow the frame it lands: it dips 2 px and the shadow stays where it was (`Pressable`; a dressed slip the same); it comes back on release or when the finger slides past the tap's slop (no pick) | `press` down, `quick` on `land` back | The shadow tightens and the paper tints, nothing moves | exists |
| Tap picks a row | The row rises 6 px into the room kept above it, with the ink outline and the deeper hard shadow; a tap on another row moves the pick (one settles as the other rises) | `quick` | Cut | exists |
| A vote pick has a vibration | A tick each time the pick moves (day only) | `tick` | The vibration still fires | exists |
| First pick | "Pick a name" (outlined) becomes the one amber "Lock in {name}" | `press` | Cut | exists |
| "Lock in {name}" tapped | A seal with a scalloped cut edge and a padlock is stamped inside the lower right corner of the pick's token (a blood-red disc with a bone padlock on the bone paper): it comes down from 1.4 times its size, growing up and left away from the name, and settles (`land` over `quick`, tilted a little), the button reads "Locked" (cut in, never blended from amber) and the other rows dim to 40%; your pick stays lifted and outlined and keeps its bone paper (`LockedFill.sealOnly`, the spec's "stays as it is"). The owner may instead choose `LockedFill.bloodFill`: the pick's paper cut in dried-blood red on the same frame with its words in bone, the seal a bone disc. A light vibration on the tap, not on the answer. A screen that opens already locked has the seal in place, no stamp | `land` over `quick`, `light` | Cut: the end state in one frame | exists |
| A tap on a dimmed row | Nothing moves, nothing sounds | none | Same | exists |
| A tap on a dimmed night card | The pick switches to it (lift and outline move). Dimmed on the night board means "cannot join this pick", not switched off; a screen reader hears "Switches your pick". Nothing is dimmed until the first pick, so no role shows across the table | `quick` | Same | exists |
| Others lock | The pips count up, with no names and no vibration | none | Same | exists |
| Vote ends to the end board | A plain crossfade, no wipe; the reveal follows | `settle` | Cut | exists |

### The end board (10)

`docs/specs/frontend/end-board.md`, sections 8 (motion) and 9 (vibration).

### Play again

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Host taps "Play again" | The busy mark on that button only ("Edit deck" and "Leave" dim and take nothing), until 02 is up; every phone then crossfades to it, as every change not declared otherwise | `settle` | Cut | exists |
| Guest waits | "{host} deals next." and a quiet "Leave" word that dims while pressed; no button | `press` | Same | exists |

### Everywhere

| Moment | The player sees and feels | Token / timing | Reduce motion | Status |
|---|---|---|---|---|
| Press, amber button (the plaque) | The paper shadow collapses to 20% and the plaque sinks by its drop, the frame after the finger lands (`Pressable`, by paint: `PressSink`, `PressDecoration`); back on release with a small settle | `press` down, `quick` on `land` back | The shadow collapses, nothing moves | exists |
| Press, outlined button | A hairline fill while down, from the frame after the finger lands (`Pressable`); an outlined main button also dips 2 px (`PressSink.dip`); dressed up, the scrap sinks into its shadow | `press` | Fill only | exists |
| Press, quiet word | Dims to 40% while down, from the frame after the finger lands (`TextAction`, a plain `PaperScrap`; a glyph, `IconAction`, to 60%) | `press` | Same | exists |
| Press, any other tappable (chips, steppers, the panel, the scan glyph, deck piles, role cards) | The frame the finger lands (`Pressable`): a chip, a stepper's sign, the panel and the scan glyph fill with a hairline (dressed: their paper sinks); a deck pile and a role card settle 2 px down and 2% smaller (`PressSettle`); the grid's minus dims to 60% | `press` down, `quick` on `land` back | The fill, the shadow, or a card's ink dimmed to 80%; nothing moves | exists |
| Tap target size | Chips and steppers' signs are 44 px (the quiet word and the grid card's minus 48); they become 48 px wherever the layout holds at 320 wide. One that cannot fit stays 44 and is named in the pass (decided 22 Nov 2026) | none | Same | pass 8 |
| Release, or slide off | It comes back; sliding off cancels with no commit and no other sign; a scroll that starts on it cancels too | `press` | Same | exists |
| A disabled tap ("Pick a name", "Need 3 players") | The button presses and returns as any does (a locked or waiting main or secondary button), no shake, no vibration; its words say what is missing | `press` | Colour only | exists |
| Request in flight | A tap that leads to another screen (Start, Join, Deal, Leave, Play again, Edit deck): the button sinks into its shadow and a small lantern burns in its own padding (the words never move), in the frame of the tap, a second tap sends nothing, and it stays busy until the screen it leads to is up (never live again in the gap after the answer). A tap whose result the phone shows at once (Choose, Ready, a vote, a deck or timer change) shows its done state at once (the outbox and the settings queue). Both send through `playerRequest` | none | Same | exists |
| An error | One quiet line of at most 6 words above the control that asked (no box), calm: no shake, no red, no vibration; "Not sent." with "Try again" where nothing the player did was wrong (it sends the same request again), the server's own reason ("That table is playing now.") with no button where it was refused; the screen keeps its picks. The failure belongs to the control: it goes with the screen, never shows up later on another. Today it cuts in | `settle`, 8 px | Cut | no pass |
| Empty | The ground and the one thing to do, never a message: a nearly empty table keeps the code loudest | none | Same | exists |
| Loading | As in "What a wait shows, over time" above: the frame at once, the one waiting body (`Waiting`) where the content will be; no time added to real content | `signAfter`, `settle` in, `waitLoop`, `slowAfter` | The lanterns burn steadily, in view | exists |
| A player arrives | Their row drops in on the paper and settles, the lantern in the art flickers once; no vibration, no sound. Today it appears | `settle`, `land`, 2 x `quick` | Appears | pass 6 |
| A phone drops, or comes back | The token dims to 40% in the idle ring, or lifts back, at once; no words. Today a cut with no animation; animating it over `quick` is to build | `quick` | Cut | pass 6 |
| A player leaves | Their row fades and the rows below close up. Today a cut | `settle` | Cut | no pass |
| Host handover | That phone's layout changes in place (QR and Deal appear), no words. Today a cut | `settle` | Cut | no pass |
| This phone loses its connection | "One moment" over the top of the screen it is on, whenever the fetches that keep that screen true fail (the socket down or not); the seat and the screen stay as they are, nothing else moves; it goes when the phone is back, with no welcome-back. It comes in over `settle` and 8 px | `settle`, 8 px | Cut | exists |
| The app comes back from the background | Any held face is gone; the screen heals from `/me/` | none | Same | exists |
| A role sheet (03b) | Hold a portrait: the sheet rises over the scrim, closes with "Close" or a tap outside. It is Flutter's own sheet motion, not a token | framework | Framework | exists |
| Any other change of screen | A crossfade; the new screen takes touches at full ink (within half a step, about 240 ms); a touch before finishes the fade and presses nothing | `settle` | Cut | exists |
| Progress pips advance | The pip fills, a small settle. Today a cut | `quick` | Cut | no pass |
| Reduce motion: button press | A cut: the pressed shadow or fill on the frame the finger lands, gone on the lift; nothing moves (`Pressable`, `PressSink`) | the helper | Cut | exists |
| Reduce motion: quiet word and chip | The quiet word's dim and a chip's lift and outline still tween. They should cut | the helper | Cut | pass 8 |
| Reduce motion: vote row | The row's lift, press, dim, paper colour and seal cut to the end state (`Motion.within`) | the helper | Cut | exists |
| Reduce motion: night card lift | A card's dip, lift, glow and dim cut to their end state | the helper | Cut | exists |
| Reduce motion: deck role card dim | The portrait's dim still fades. It should cut | the helper | Cut | no pass |

## 5. How to judge it

**What a builder shows.** For each moment the pass changes, at phone size (390 x 844, and 360 x
640 for anything near the foot), in motion: either a short recording of the running web build, or
a strip of 6 to 10 frames laid side by side: the frame before the touch, the touch frame, +1
frame, `press`, `quick`, `settle` and the end. Show the same moment
with reduce motion on. Hand over before and after with the pictures from `just screens`, as the
frontend rules say; the owner sees them before the pass merges.

**What a reviewer checks.** Yes or no on each:

1. The touch answers in the first frame (press), and the commit lands on release in one frame.
2. Every duration and curve is a token in section 2 (or a new one added to this page and to
   `Motion` in the same change).
3. Nothing waits: any tap finishes the motion; no one presses a control they have not seen (a
   screen takes touches where it is drawn whole and at rest, a touch elsewhere presses nothing);
   no minimum time was added.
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

**Built (the mechanism; nothing is heard yet).** `Sounds` (`frontend/lib/design_system/feel/sounds.dart`)
is the one place a screen asks for a sound, as `Haptics` is for a vibration
(`sounds_only_here_test.dart`): `Sounds.play(Sfx.x)` for a cue, and for the stage's piece of the
theme a `ThemeDriver` (`Sounds.claimTheme()`). Neither throws nor waits. The engine is `SoundEngine`
(`frontend/lib/core/audio/`, pure Dart, tested over a fake backend; its doc comments hold the rules below in full);
on the web it plays through Web Audio, elsewhere it is silent for now.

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
