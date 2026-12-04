# The end board

Decided; anything open says "open" and who decides. Pictures of every outcome: `just end-pictures`.

## 0. What this is

At the end of a game every phone shows **the end board** (`AppScreen.end`): a notice board in the village square
at dawn, lit by one lantern. A banner says who was hanged and whether you won; every player's card is pinned on it,
the winners bigger and in the light, the hanged with a black ribbon, the votes as name tags under the card they
chose.

The owner's decision (23 Nov 2026): small "What happened" and "Edit deck" scraps, with air between the scraps, the
middle cards and the plaque.

## 1. Rules that hold everywhere

- **Three text sizes:** 24 (Gloock) the banner; 16 (Gloock) names, tags, scraps, slips and the plaque; 12 (Figtree
  Bold) role strips, and HANGED on the stamp, in capitals.
- **Names are 16 Gloock and are never cut.** A card is always as wide as its name needs (section 3).
- **Contrast:** at least 4.5:1, measured on what is really behind the letters.
- **One amber control: Play again,** on the host's phone only. A guest's phone has none.
- **Touch targets:** each is at least 48 pt tall, even where the scrap looks 40 pt (invisible padding).
- **One light: the lantern.** Every shadow falls away from it. Cards further from it are a little darker. While What
  happened plays, the moon is the light and the lantern is out.
- **One death mark: the black ribbon.** HANGED is a stamp seen only during the reveal (beats 3 and 4b), then it lifts off.
- **Vote tags** hang on one length of twine from the pin at the bottom-left of the card they voted for.
- **The dealt card** is a small, older card tucked behind its own card's top-left corner, shown only when the dealt
  role differs from the final one.
- **Hidden information:** everything here is public once the game has ended; only the seal ("you") and the banner's
  second line differ by phone.
- **No added waits:** the reveal uses existing motion tokens. One tap finishes it. Every control works from the
  first frame.

## 2. Anatomy

Positions are in pt on a 360 x 780 phone. Data comes from `GET /onuw/games/<id>/results/` (fields in `code`), plus
`GET .../me/` for who you are and who hosts (section 7).

| Element | Size, type token | Data |
|---|---|---|
| Sky: the square at dawn (sky plate under a purple dusk, gallows on the hill, roofs, two crows) | full width, 0 to the board's top. Dusk `PaperParts.duskTint`, over the sky plate only | — |
| Banner: the result in two lines | three-piece slice, 128 tall for two lines at 24, and as much taller as its words measure past that, so it never clips (`BannerSlice.heightOf`). Top 36 on a phone 780 tall, 10 on one 640 tall, in between by the height (`EndMetrics.bannerTopFor`); the board starts 4 under it. Tilted -1.2°. It may run past the screen's edges. Text 24 Gloock, centred: ink `#14172f` on bone, or `#f6ecd6` on the red banner | line 1 from `eliminated_players` (in death order); line 2 from `winning_teams` and the caller's `outcome` and `team`. Red when the Werewolf team wins, or the Tanner (and not the village too); bone otherwise, whoever you are. Copy: section 4 |
| Roof | three-piece, x 120 to 509 stretches, 30 tall above the board | — |
| Posts | 15 wide, 18 showing, on the cobbles under the board's foot | — |
| Board: frame and felt | x 2 to 358, top 168, bottom 632. Nine-slice frame about 19 pt. Felt `#20234a` (night `#191b3a`) with grain, and three dim torn notices behind the cards | — |
| Lantern: the one light | 88 wide (152 tall), flipped, hung from the board's top-right at x 272, y 162. Light point = the centre of its panes. Warm glow: radial, 180 across, screen blend | lit, except while What happened plays |
| Pool of light | radial amber `255,184,96` at 25%, screen blend, over the living winners' cards, pulled 25% toward the lantern | `outcome == "win"` and `is_eliminated == false` |
| Vignette | radial darkenings: 60% around the lantern, 32% at the edges | — |
| Player card | name header 22 tall (16 Gloock; taller with larger text), portrait 4:3 cut at the face (focus 22% down), 10 of paper under it, the role on a tab 17 tall (12 Figtree Bold), as wide as the role and 5 each side, glued over the portrait's foot. Width = the largest of: portrait + 8; name + 20; role + 18, using the wider of the dealt and final roles (+ 28 when it carries tags, to clear the pin). Portrait: winners 90 wide, losers 64. Paper: winner `#f4e8cb`; loser `#c9c0aa`, portrait desaturated (0.55) and darkened (0.78); werewolf team red (`#9a2c25` won, `#7b231e` lost); night `#cfd2e2`. Tilt ±2°, seeded (section 3) | `display_name`, `final_role`, `team` (red paper when `werewolf`), `outcome`, `seat`. **Doppelganger:** the face shows the copied role (`night_timeline`'s `copy` step, `copied_role`) and the strip reads "Doppelganger"; with no timeline, "Doppelganger" and its own portrait |
| Dealt card | 0.38 x portrait wide (34 to 40), 1.3 tall, tucked at (-30% w, -50% h) behind the top-left corner, turned -13°, sepia, no words | `original_role`, only when it differs from `final_role` |
| Wax seal: "you" | 30 pt, pressed with **your own sigil** (`token`, greyscale, screen-blended). On the card's right edge, 44% down, 14 pt over the edge, so tags, ribbon and dealt card never cover it | the caller's `player_id` |
| A hanged card | raised higher (bigger shadow), turned ±3° | `is_eliminated` |
| Ribbon | 0.38 x portrait (30 to 38), pinned on the top-right corner, turned 14°, bone edge so it reads on red; 92% hangs outside the card, clear of the name | `is_eliminated` (by vote and by the Hunter alike) |
| Pin and twine | a paper disc of 10 at the card's bottom-left (x + 8, bottom - 6); the twine a sagging quadratic curve, its soft shadow away from the light | — |
| Vote tags | bone paper, left end cut to a point, at least 26 tall and as tall as its name at the phone's text size: punched hole, the voter's sigil in an 18 circle, their name in 16. The first 4 under the card's lowest corner, then 4 between tags. More than three hang in columns, as many as fit (two in the card's own slot, up to three when the strand has the row: a card alone on its row, or beside one with no tags that is not the Hunter's pick; then the strand hangs under the lower card). Pushed sideways to stay inside their room; never on a card | each `vote_target_id`, grouped by target, in the voters' seat order. **Under the hanged cards only; when nobody is hanged, under every card.** No vote, no tag |
| No one | a loser card's size, night-blue, a coiled rope for a portrait; in the reveal face down as every card, turning with its row | shown with a `voted_no_one`, its tags |
| The Hunter's pick | bone twine between the two cards (red twine is the Werewolves' alone), with a slip, "Dev's pick" (16), hung between them where it covers no name, role, tag, seal or ribbon, and as little of either card as it can. One per Hunter the vote took who took someone | `elimination_reason == "hunter_chain"`, and the eliminated Hunter (or a Doppelganger who copied the Hunter) whose `vote_target_id` is that player |
| What happened | torn bone scrap as wide as its words, 40 tall, at the foot's left, turned -3°, flat iron pin, 16 Gloock. Where one line leaves the middle cards no room, two lines ("What / happened", 48 tall); where two do not either, the middle cards take a row above it. At night it reads "The result" | shown when `night_timeline` is not null |
| The middle cards | no name; portrait 44 x 33; role tab 12. Width = role + 12 (at least 52). Face up, level, side by side, right-aligned, 3 apart, wrapping to a second row with large text. Never a pile | `center_cards`. At night: `night_timeline.dealt.center`, then each step's `positions_after.center` |
| Edit deck | host: back to the table with the deck open. Scrap as wide as its words plus the busy mark's room, 40 tall, under What happened, turned 2°. Busy (`Pending`): the mark turns in that room and the words stay whole, in full ink | `is_host` |
| Play again | amber paper `#e0a03e`, deckled, on a darker backing `#4a2a12`, in the large button label. From Edit deck's right (12 apart) to the foot's right, 50 tall (taller with larger text). Busy and failed as every `Pending`; busy, the mark turns in its own end padding and the words stay | `is_host` |
| Guest's foot | "Leave": a bone scrap, busy as Edit deck is. "{host} deals next.": plain words beside it, wrapping, not a control. No amber | `is_host == false`; `host_id` gives the name, shown only while the host is at the table |

Not shown: the words "Won", "Died", "Village", "Alone" and "Werewolf team" (light, size, ribbon and red paper carry
them); the count and "No vote: {names}" (the tags carry the votes); the server's `reason` text.

## 3. The layout rule, 3 to 10 players

The layout is pure Dart (`end_board.dart`), computed once from the results: night faces, hidden tags and the reveal
never move a card.

1. **Order.** Living winners in seat order, then living losers in seat order, then the dead in the order they died
   (the vote's, in seat order; then the Hunter's pick); No one last (rule 8). The foot is laid out by measurement:
   two rows as tall as what is in them, with 18 of air above, 12 between and 18 below on a phone 780 tall, 8 each on one 640 tall. The board's
   window is what is left between the banner and the foot.
2. **Rows of two.** If the living end on a single card and somebody died, that card joins the dead in the last row,
   the dead on the left. A single card left on a row is centred.
3. **Slots.** Each row has two equal slots across the board's inside (about 311 pt); the first row stops at the
   lantern (x 276), so its slots are about 125. A card is centred in its slot, at least 6 pt clear each side. A name
   that does not fit its slot takes a row on its own. A first-row name that does not fit beside the lantern swaps
   with the next row's narrower card.
4. **Sizes are fixed.** Winners' portraits 90 pt, losers' 64. With 5 players or fewer, each row grows up to 1.3x as
   far as its own room lets it, then all of them less until the board fits. Cards are never made smaller to fit.
5. **Vertical.** Each card keeps 12 under whatever stands above it (a card, a strand of tags, the lantern); its dealt
   card and ribbon keep 8. A tilted card is measured by its turned corners. Below a row: room for its longest strand
   of tags. Spare height is shared between the rows, at most 40 to a gap; the rest goes above and below.
6. **Tilt.** ±2° and a ±2 pt vertical jitter, seeded from `player_id`, so a card tilts the same on every phone.
   Cosmetic, not game randomness.
7. **Ties.** Every hanged card sits in the dead row(s), each with its own strand of tags.
8. **Nobody hanged.** No dead row and no ribbon; every card carries the one tag of who voted for it. The gallows
   hangs empty. No one then stands in the hanged card's place.
9. **When it does not fit, the board scrolls** (the 10-player rule). The rows never shrink. The board scrolls
   between the fixed sky, banner and roof (a fixed eave it slides under) and the bottom band, whose torn cobble lip
   overlaps the board's foot. Lantern, pool and shadows belong to the board and scroll with it. No scroll bar and no
   hint words.
   - **Six or fewer fit one screen, as far as the hard rule lets them** (the owner's wish: up to six players fit a
     360 x 780 phone with no scrolling; cards never shrink; bigger tables scroll). A board of six or fewer that would
     scroll closes up in steps (`EndFit`, `end_board_metrics.dart`), loosest first: *loose* (rules 1 to 8); *close*
     (a long strand may take the row beside the Hunter's pick, strands of two or more hang side by side, a hanged
     card slides along its slot so its ribbon clears the card above); *closest* (8 under a card, 6 above what a card
     holds up). **The hard rule never bends**: what hangs on a card covers no other card and no name
     (`coversNothing`); a board that still does not fit stands at the tightest clean step and scrolls (tested:
     `end_board_rules.dart`).
   - **Where it opens** (`openingOf`, `end_board_open.dart`). Opened down the board at all, the eave cuts a card, at
     least 14 pt of it showing, as the lip cuts one below. It shows whole the most of, in order: the hanged with all
     that hangs on them and your own card; the hanged with all that hangs on them; the hanged's cards; the vote's dead.
   - From 7 players it scrolls; a 360 x 640 phone, or larger text, sooner.
   - Why: the owner found round three "too busy" and asked for calm; scrolling keeps every card, name and tag as at 6 players.

## 4. Copy

Two lines, at most, at 24, from the payload; every phone builds its own second line.

- **Line 1:** "{a} hanged." / "{a} and {b} hanged." / "{a}, {b} and {c} hanged."; with the Hunter:
  "{a} hanged, {b} too."; "No one hanged."
- **Line 2, you:**
  - When you won: "You and the village win." / "You and the Werewolves win." / "You win alone." (the Tanner).
  - When you lost: "You lose to the village." / "You lose to the Werewolves." / "The Tanner wins. You lose."
  - When nobody won: "Nobody wins."
  - With two winning teams, name the one you are with; if you are with neither, the first in `winning_teams`.
- A line wider than about 320 pt takes a third line: the banner's middle band stretches. Never smaller than 24.
- **Steps of What happened:** in the banner, one line a step (section 8, "The lines").
- **Controls:** "What happened", "The result" (at night), "Edit deck", "Play again", "Leave" and "{host} deals next.";
  the first time only, the cue "Go on".

## 5. Assets

Art: `frontend/assets/skins/shadow_paper/end/` and the skin's portraits, sigils, layers and card backs; the rest is
drawn in code.

## 6. Where the code is

`frontend/lib/features/game/presentation/end/`; pure Dart: `frontend/lib/features/game/domain/end_*.dart`.

## 7. What the payload does not carry

Who "you" are and the host's name: `GET .../me/`. Everything else: the results body.

## 8. Motion

Tokens are from `docs/design/feel.md` section 2 (`Motion`). No literal durations.

### The reveal, in place

It plays once, when the results arrive while this phone is in the game (the phase change to `results`). A phone that
opens or restarts in the results phase shows the settled board at once. Nothing is kept on the device. The timeline
is `revealOf` (`frontend/lib/features/game/domain/end_reveal.dart`).

| Beat | What moves | Tokens |
|---|---|---|
| 0 | The board shows every card face down in the seat it keeps, every back the board's least portrait size (no back says who won or who hangs), bone-edged. The board stands where the settled board opens; nothing scrolls or moves seat. The banner lies furled on the roof (`FurledScroll`). The foot is live | — |
| 1 | The held beat: nothing moves | `reveal` 400 ms (the owner's no-added-waits rule) |
| 2 | The first death lifts out of its seat to the middle of the window, a set share of the board wide (`RevealMetrics.bigWidthShare`), turned 3° and in the lantern's warm light, turning face up on the way (never drawn smaller than it is). The board dims, still seen | lift `settle`; turn `quick` landing at the lift's end; dim `quick` |
| 3 | The face is seen whole, then HANGED slams onto the card's lower edge, under the role's tab (`InkStamp`). **A knock** (section 9). The banner is taken up off the roof and unrolls down, once | seen `quick`; stamp `press` (`Motion.land`); banner `scene` |
| 4 | It holds, then drops back to its seat; the stamp lifts off and the ribbon is pinned on | hold `reveal`; drop `settle`; ribbon `press` |
| 4b | **Each further death** (the Hunter's pick, a tie's other) gets its own beat once the one before is back: a shorter lift, stamp and knock, held less. The Hunter's pick lands smaller (`pickShare`) and turned the other way; its twine and slip come on as it lands back | lift `settle`; seen `press`; stamp `press`; hold `settle`; drop `settle` |
| 5 | As the last death drops, every other card turns where it sits, row by row (a winner's grows to its size as it turns); the middle cards with the last row. Then the dealt cards and seals come out, the pool comes on and the tags drop in on their twine | turns `PaperFlip` (`quick`), rows `stagger` 150 ms apart (closed up past five rows); then `settle`; tags `Motion.land` |

- **Nobody hanged:** after the hold the winners rise together where they lie, turning face up as the pool comes on
  (`rise` `settle`), are held a moment (`quick`), then settle as the banner unrolls (the light knock) and the others
  turn row by row.
- **Skip:** one touch anywhere jumps to the settled board, and the control under it still takes the touch. A tap on
  What happened finishes the reveal and starts the night.
- **Reduce motion** (`Motion.within`), or a screen reader on: the settled board at once, faded in.
- **At 7+ players:** the reveal plays where the board opens, the big card mid-window.
- **Not built:** the crows lifting; the gallows' disc for the first hanged player's sigil.

### What happened, on the board

The steps are `endStoryOf` (`end_story.dart`), tested on every recorded sample; `EndNight` steps through them. Calm,
one thing at a time.

- **The step's line is in the banner.** It keeps the room its tallest words need (the result's or any line of this
  night's, up to three lines, never under 24): the board never moves when the words change. Bone at night.
- **One step at a time.** Only the step shown has a thread; no number chips; earlier steps leave only the faces.
- **The deal is the first step:** every card turns to the face it was dealt ("The cards as dealt."); each tap then
  plays one step. A night where nobody acted is the deal alone, then the result.
- **Every card the step is about is whole on screen before it plays** (name included), on every board, phone and text
  size (`nightViewOf`, held by `end_night_sweep_test.dart`; the deal brings the board to its top with "you" in view).
  Where they cannot all be in the window, the one who acted is, and each other card is lifted to the window's nearest
  edge, in front, for that step. At night the board may scroll further, so its lowest card stands above the lip.
- **A middle card is lifted onto the board for its step** (owner, 24 Nov 2026: a thread down to the foot "sweeps a long
  way"): beside the card of the one who acted, clear of every card, seal and the lantern where the window has room,
  else in front of cards the step is not about (`nightMiddleAt`); its place in the foot stands empty. Never a bare
  "Left", "Right" or "Middle". Lifting never covers a name, card, seal or tag (`nightLiftedOf`): side by side where
  they fit; else two fanned, each showing its strip and at least two thirds of its face; else none is lifted: they
  stay in the foot, raised, and the thread runs from the one who acted down over the lip to each, crossing no card or
  name (`end_night_foot.dart`), the board standing with the one who acted as the lowest card in view where the
  window allows (`nightStandOf`). The step's banner line is the same in every form.
- **Links** (owner, 24 Nov 2026: "The links are not at all polished there are breaks."): one part, `CardLink`, tied ON
  each card's edge where the two face each other, never under a seal, bending only as needed to clear every other
  card, seal and the lantern, inside the board's window. A take and a swap are solid with a head at both ends; a look
  (a copy too) is gapped with a dot at the card seen; a team is gapped with a dot at each end. A link too short for its two heads bows out. Where no clean link
  exists, the far card is lifted beside the near one (`nightStepOf`). It draws in on the step's clock. Held by the
  sweep (`end_night_sweep_test.dart`, `frontend/test/helpers/end_links.dart`).
- **The way back reads "The result";** after the last step one more tap is the result. **No auto-advance**: a step
  plays on a tap (or a swipe left; a swipe right goes back), its motion short (`settle` + `quick`; the deal `scene`),
  and a tap while it plays finishes it.
- **The first time only, "Go on"** on a small bone scrap over the foot's lip, gone at the first tap and never shown
  again on that device (the learned cue `Cue.endStep`).
- **The way back is exact:** the settled board comes back as it stood.
- **Team twines are gapped,** red for the Werewolves and the Minion, bone for the Masons.
- **Card widths count the night.** Each card is as wide as every role it shows in the night, so nothing moves when
  faces change; this can move a card to the next row beside the lantern (rule 3). Each middle card likewise.
- **The moon** is up at the left, behind the roofs; the felt takes its cool wash; the lantern goes dark.

**The lines** (`StoryCopy.line`, every form tested in `story_copy_test.dart`): each leads with the role and ends with
what came of it.

- "The cards as dealt."
- "Werewolves Cleo and Esme meet." (three or more: "Cleo, Esme and Fin"); "Werewolf Cleo is alone."
- "Lone Werewolf Cleo peeks at a middle card."
- "Minion Dev sees the Werewolves." / "Minion Dev sees no Werewolves."
- "Masons Esme and Fin meet." / "Mason Esme is alone."
- "Seer Ana sees Cleo: Werewolf." / "Seer Ana peeks at two middle cards."
- "Robber Ben takes Dev's card." / "Troublemaker Dev swaps Ana and Ben." / "Drunk Ida swaps with a middle card."
- "Insomniac Hana wakes: still Insomniac." / "Insomniac Hana wakes: now the Seer."
- "Doppelganger Ana copies Ben: now a Seer." (an Insomniac: "now an Insomniac"), then the copied act as "Doppelganger
  Ana ..." in the same forms.

| Moment | What moves | Tokens |
|---|---|---|
| Tap "What happened" | Night falls; the moon becomes the light; every card turns to its dealt face, on night paper. Tags, ribbons and dealt cards fade out; the seal stays | sky `scene`; turns `PaperFlip` |
| Each step | The step's cards come whole into view; the link is tied; moved cards turn; the banner says the step | scroll `settle`; twine and turns `settle` + `quick` |
| "The result" | A cut back to the day: the final faces, tags, ribbon and pool; the night's veil lifts off it; the banner says the result. Not a scene: nothing slides | veil `scene`; the rest a cut |

- **Reduce motion:** every change is a cut; the steps still go one a tap.
- **Screen reader:** the banner is a live region read at each step, and a button that plays the next step.
- **No timeline (null):** no scrap.

## 9. Haptics

- **No vibration when cards turn,** by the owner's word: not on the reveal and not in What happened.
- **The knock belongs to the stamp.** `Haptics.thud` fires as each HANGED lands, on every phone: two deaths, two
  knocks a beat apart; three, three.
- **Nobody hanged:** `Haptics.light` once, as the banner unrolls.
- **A skipped or reduce-motion reveal** fires one vibration as the board settles, if none had come yet; the knocks not yet come are not played.
- **Never:** What happened and its steps, a scroll, Edit deck or Leave. **Play again:** as every main button.

## 10. Accessibility

Screen-reader order:
1. **The banner first,** as one sentence: "Cleo hanged. You and the village win."
2. The board, row by row, in the visual order. Each card is one node, 8 words or fewer:
   - "Ana, you. Villager, was Seer. Won."
   - "Cleo. Werewolf. Hanged. Votes: Ana, Dev, Maximilian."
   - "Cleo, Dev's pick. Werewolf. Died."
   - "No one. Votes: Ana, Ben."
3. The middle: "Middle cards: Insomniac, Villager, Drunk."
4. "What happened", button.
5. "Edit deck", button.
6. "Play again", button (host); or "Ana deals next." and "Leave", button (guest).

Tags, twine, ribbon, seal, crows and the lantern are excluded from semantics. Text scales with the system up to the
point where a name would no longer fit a slot; past it, rows of one card.
