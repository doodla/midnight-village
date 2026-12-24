# The end board

The rules and the owner's decisions for the last screen. What it looks like: `just end-pictures` (every outcome)
and `just look`; sizes and positions are the code (`frontend/lib/features/game/domain/end_*.dart`,
`frontend/lib/features/game/presentation/end/`); the words are `EndCopy` and `StoryCopy` (`just copy-page`); the
payload is `contract_samples/` (`GET .../results/`, plus `/me/` for who you are and who hosts).

## 0. What this is

A notice board in the village square at dawn, lit by one lantern. A banner says who was hanged and whether you won;
every player's card is pinned on it, the winners bigger and in the light, the hanged with a black ribbon, the votes as
name tags under the card they chose. The owner (23 November 2026): small scraps, with air between the scraps, the
middle cards and the plaque. Its foot: one line on what the night did to your own card (3a), then "Leave" and "Play
again" on every phone, no "Edit deck" (the deck is edited at the table, 02). The host's Play again takes the table
back at once; a guest's marks them as wanting another game, and every phone sees the marks and who has left.

## 1. Rules that hold everywhere

- **Four text sizes:** 24 the banner; 16 names, tags, scraps, slips and the plaque; 14 who starts the next
  game; 12 role strips and the stamps (HANGED, Go again, Left the game).
- **Names are 16 Gloock and are never cut.** A card is always as wide as its name needs.
- **Contrast:** at least 4.5:1, measured on what is really behind the letters.
- **One amber control: Play again,** on every phone, the same button and label. A guest's, once tapped, settles to
  the Go again stamp their card wears (as big as the button); tapped again, it is amber again.
- **The host's Play again never waits on marks:** it works from the first frame, whoever is marked or gone.
- **Touch targets:** at least 48 tall, even where the scrap looks smaller.
- **One light: the lantern.** Every shadow falls away from it. Cards further from it are a little darker. While What
  happened plays, the moon is the light.
- **One death mark: the black ribbon.** HANGED is a stamp seen only during the reveal, then it lifts off.
- **The dealt card** shows only when the dealt role differs from the final one, on your own card as on every other.
- **Hidden information:** everything here is public once the game has ended; only the seal ("you"), the banner's
  second line and your card's line (3a) differ by phone.
- **No added waits:** the reveal uses the motion tokens; one tap finishes it; every control works from the first frame.

## 2. What each mark means

- The banner is red when the Werewolf team wins, or the Tanner without the village; bone otherwise, whoever you are
  (never red because this player lost).
- A Doppelganger's card shows the role she copied, its strip "Doppelganger".
- Vote tags hang **under the hanged cards only; when nobody is hanged, under every card**. A vote for no one hangs
  under the No one card. Tags whose names are short share a line (`TagPack`), at every table size; a long one has
  its own. The twine runs down the left of them, and level across to each tag beside. Red twine is the Werewolves'
  alone; the Hunter's pick is bone twine with a slip.
- A guest sees who starts the next game (14, on a paper slip above Play again) only while the host is at the table,
  and not while What happened says the host started a new game.
- **The mark:** a guest's Play again sets or clears their mark, shown on the tap; on every phone their card wears a
  stamp, `EndCopy.againTag`, in green ink (`PaperParts.againStamp`). The owner (8 December 2026) found a paper tag
  read as a vote tag; a stamp, in the HANGED stamp's language (a solid ink plate, one bone rule, the word in bone),
  does not. It sits just under the name, centred, square to the card, over the card's sides where the card is
  narrower than its word (each card keeps that room beside it), never on the name, the role's strip, the dealt
  card, the seal or the ribbon; on your own card it steps left of the seal. Tapped again, it goes. The marker's own
  card glides whole into view, just clear of the roof and the foot.
- **Gone:** a player who leaves the table keeps their card in colour, and it becomes its own board object: a stamp,
  `EndCopy.leftTag`, in plum ink (`PaperParts.goneStamp`), in the mark's place (a gone player's mark is not shown),
  and the card hangs a little more crooked, where that covers nothing.
- **The Hunter's slip** hangs at its twine: its middle within `EndMetrics.slipReach` of the two cards it joins,
  inside the board, covering nothing; a fit step that cannot place it so is not taken.
- **Busy:** a Leave on its way shows on Leave alone (pressed in, its word breathing); Play again stays as it was.
- Marks and the gone follow the results body (`again`, `left`) and the socket's `again_mark` and `player_left`, on
  every phone and after the app reopens. They never move a card: the plan is the result's alone.
- Not shown: "Won", "Died", "Village", "Alone", "Werewolf team" (light, size, ribbon and red paper carry them), the
  vote count (the tags carry it), the server's `reason` text.

## 3. The layout rule, 3 to 10 players

Computed once from the results: night faces, hidden tags and the reveal never move a card.

1. **Order.** Living winners, living losers (each in seat order), then the dead in the order they died; No one last.
2. **Rows of two;** a single card is centred; a lone living card joins the dead row.
3. **A name that does not fit its slot takes a row on its own.**
4. **Sizes are fixed.** Cards are never made smaller to fit; small tables may grow cards up to 1.3x.
5. **Nothing hangs over a card or a name** (the hard rule, `coversNothing`).
6. **Tilt** is seeded from `player_id`, so a card tilts the same on every phone. Cosmetic, not game randomness.
7. **Ties.** Every hanged card sits in the dead row(s), each with its own strand of tags.
8. **Nobody hanged.** No dead row and no ribbon; every card carries its tags; the gallows hangs empty.
9. **When it does not fit, the board scrolls.** Rows never shrink; no scroll bar and no hint words. Six or fewer fit
   a 360 x 780 phone, as far as the hard rule lets them (the owner's wish), closing up in steps (`EndFit`). Why: the
   owner found round three too busy and asked for calm; scrolling keeps every card, name and tag as at 6 players.
   It opens showing the hanged, what hangs on them and your own card. Opened at its top, the bottom edge cuts a card
   (more below, without words), unless the air that adds would push the hanged down the board: opened down the board,
   that air would only stand open between two rows. Where the hanged, their votes and your card do not all fit, the
   votes, then the hanged cards, win over your card and over an uncut card at the edge. Where the votes themselves do
   not fit under a whole hanged card, the board opens a little further down: the foot cuts the first vote tag on each
   hanged player, at least a third of it in view (`EndMetrics.tagShows`), clear of the foot's lip and shadow. A clean
   edge there would look like the end of the board. The line over the foot (3a) takes its height from the window:
   with it, a few boards of five and six scroll a little. The hanged card is whole there for the host and for a
   guest: on a phone low for its text size (`EndMetrics.lowPhone`: 640 tall at text 1.6), where "What happened"
   stands under the middle cards, the slip saying who starts the next game stands beside it, not under it.
10. **The same places on every phone:** the line over the foot (3a) is as tall on all of them, but for one set smaller to fit, which is as much shorter.

## 3a. Your own card's line

One line just over the foot, on every phone about its own player (`ownLineOf`, `EndOwnLine`). The hanged, who
voted for them and who won come first; this comes second. **Always one line,** at every size and text size.

**Light words straight on the stone; only the small cards and faces are paper.** It has no paper of its own: on this
foot a strip of paper is a button.

- **Your card never moved:** `EndCopy.cardStayed` and that card. You get it too when you swapped two others.
- **One swap:** the other side first, then a pair of arrows, then you: the face you were dealt, `EndCopy.youNow` as one
  phrase, and the card you got right after it. The other side is:
  - a third player did it: their face, their name with `EndCopy.swapped` under it, then who you changed places with;
  - the other player did it: their face, and their name with `EndCopy.swapped` under it;
  - you did it: the other player's name alone, or for a card from the center `EndCopy.middleCard`.
- **Two swaps or more:** folded: "You", the card you began with, `EndCopy.now`, the card you ended with, and how many
  (`EndCopy.swapCount`). Began and ended alike: the same, never "stayed". What happened, right under it, has the
  steps; a tap on the line plays it. It is no button to look at, nor to a screen reader.
- **"Now" is said of you, never of another player:** after one swap only "You" stands beside it and every name is
  before the arrows; folded, it is at least twice as far from the card before it as from the one after.
- **You are "you",** here and to a screen reader, never your own name.
- **Only from the timeline** (`myCardOf`), never by comparing the first role with the last. No timeline, no line.
- **A Doppelganger who copied a mover** is the doer of her swap, under her own face.
- **Names are whole.** Where one swap is too wide, in this order: a name breaks on two lines or stands in the tags'
  face, the doer's face goes, then your own dealt one, the whole line is set smaller (never under its size at text
  1.0), and `EndCopy.swapped` goes. Where even that is too wide it folds, as one swap: at 360 only a very long single
  word beside another name does. "You now" never gives way.
- **It never moves the board:** its room is there from the first frame, and it comes in as the reveal ends.
- **While What happened plays it is away:** the banner tells the steps, and the threads to the middle cards cross its
  place. A board that scrolls shows down into its room, so a step's cards have the most room there is; the board, the
  middle cards and the buttons stay where they are.
- **What it may cost:** in no recorded game does it hide a hanged card; ten players, two hanged and text 1.6 can. On the
  shortest phones and with large text it can push votes under the edge, the first tag cut (section 3, rule 9); the
  games are listed in `end_own_line_sweep_test.dart`.

## 4. Copy

Two lines at most at 24, never smaller; every phone builds its own second line. With two winning teams, name the
one you are with; with neither, the first in `winning_teams`. The first time only, the cue "Go on".

## 8. Motion

Section numbers jump from 4 to 8 on purpose: code comments cite section 8.

Tokens are from `docs/design/feel.md` section 2 (`Motion`). No literal durations.

### The reveal, in place

- It plays once, when the results arrive while this phone is in the game. A phone that opens or restarts in the
  results shows the settled board at once. Nothing is kept on the device. The timeline is `revealOf`.
- The board shows every card face down in the seat it keeps; no back says who won or who hangs. The banner lies
  furled on the roof (`FurledScroll`).
- The held beat is `reveal` (the owner's no-added-waits rule). Each death lifts and turns face up; HANGED slams on
  with a knock. The banner is taken up off the roof and unrolls down, once. It holds, then drops back to its seat; the
  stamp lifts off and the ribbon is pinned on. Each further death gets its own beat.
- As the last death drops, every other card turns where it sits, row by row. Then the dealt cards and seals come out,
  the pool comes on and the tags drop in on their twine. Last, your own card's line comes in over the foot (section
  3a).
- From the vote the board stands up in the dusk (`TableChanges.voteEnds`) face down, the banner furled; the reveal
  starts as the dusk ends. A touch in the dusk ends both.
- Results late: the board's own picture with the lantern hung below it, no empty board. When they come the board
  stands up there from that frame (`TableChanges.boardLands`), the reveal after.
- **Skip:** one touch anywhere settles it, and the control under it still takes the touch.
- **Reduce motion,** or a screen reader: the settled board at once.

### What happened, on the board

- Calm, one thing at a time: **no auto-advance**; a tap (or a swipe) plays one step; the first step is the deal.
  The step's line is in the banner, which keeps the room its tallest line needs, so the board never moves.
- **A mover that moved nothing has its step:** a Robber, Troublemaker or Drunk, or a Doppelganger who copied one, says
  `StoryCopy.passes`; those whose cards lay in the middle one after another share one step, `StoryCopy.inMiddle`,
  their cards raised out of the foot's row. No player's card is lit and the board stands still. The results do not
  tell a choice to pass from no choice sent, so both read the same.
- **Every card the step is about is whole on screen before it plays** (`nightViewOf`).
- **A middle card a player touches is lifted onto the board for its step** (owner, 24 November 2026: a thread down to
  the foot swept a long way); never a bare "Left", "Right" or "Middle"; lifting never covers a name, card, seal or
  tag.
- **Links** (owner, 24 November 2026: the links were unpolished and had breaks): one part,
  `CardLink`, tied on each card's edge, clear of every other card; a take and a swap solid, a look gapped, a team
  gapped (red for the Werewolves and the Minion, bone for the Masons).
- **Card widths count the night,** so nothing moves when faces change.
- **The way back is exact:** the settled board comes back as it stood.

### The host plays again while a guest's What happened plays

- **The guest stays in it.** The board does not move; the banner shows `StoryCopy.newGame` (the host's name, two
  lines at most at 24) in place of the step's line, until the next step or a step back.
- **The phone goes to the table (02) when the story ends:** the tap after its last step, or the way back to the
  result. No timer, no countdown.
- **A deal that comes first wins:** the phone goes into the new game, never through 02.
- The host's own Play again goes to 02 at once, story open or not.

## 9. Haptics

- **No vibration when cards turn,** by the owner's word: not on the reveal and not in What happened.
- **The knock belongs to the stamp.** `Haptics.thud` fires as each HANGED lands, on every phone: two deaths, two
  knocks a beat apart; three, three.
- **Nobody hanged:** `Haptics.light` once, as the banner unrolls.
- **A skipped or reduce-motion reveal** fires one vibration as the board settles, if none had come yet; the knocks not
  yet come are not played.
- **Never:** What happened and its steps, a scroll, Leave, or a guest's mark. **The host's Play again:** as every main
  button.

## 10. Accessibility

The banner first, as one sentence; then your own card's line as one plain sentence, though it lies under the board
(`EndRead`); then the board row by row in visual order, each card one node of 8 words or
fewer; then the middle cards and the controls. A card also says when its player wants to play again or has left the
table; a guest's Play again is a toggle, on while they are marked. Tags, twine, ribbon, seal, stamps, crows and the
lantern are out of semantics. Text scales until a name would no longer fit a slot; past it, rows of one card.
