# The end board

The rules and the owner's decisions for the last screen. What it looks like: `just end-pictures` (every outcome)
and `just look`; sizes and positions are the code (`frontend/lib/features/game/domain/end_*.dart`,
`frontend/lib/features/game/presentation/end/`); the words are `EndCopy` and `StoryCopy` (`just copy-page`); the
payload is `contract_samples/` (`GET .../results/`, plus `/me/` for who you are and who hosts).

## 0. What this is

A notice board in the village square at dawn, lit by one lantern. A banner says who was hanged and whether you won;
every player's card is pinned on it, the winners bigger and in the light, the hanged with a black ribbon, the votes
as name tags under the card they chose. At its head, what the night did to your own card. The owner (23 November 2026): small scraps, with air between the scraps, the
middle cards and the plaque. Its foot: "Leave" and "Play again" on every phone, no "Edit deck" (the deck is
edited at the table, 02). The host's Play again takes the table back at once; a guest's marks them as wanting another
game, and every phone sees the marks and who has left.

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
- **The dealt card** shows only when the dealt role differs from the final one, and never on your own card: the head
  shows yours (3a).
- **Hidden information:** everything here is public once the game has ended; only the seal ("you"), the banner's
  second line and the head (3a) differ by phone.
- **No added waits:** the reveal uses the motion tokens; one tap finishes it; every control works from the first frame.

## 2. What each mark means

- The banner is red when the Werewolf team wins, or the Tanner without the village; bone otherwise, whoever you are
  (never red because this player lost).
- A Doppelganger's card shows the role she copied, its strip "Doppelganger".
- Vote tags hang **under the hanged cards only; when nobody is hanged, under every card**. A vote for no one hangs
  under the No one card. Red twine is the Werewolves' alone; the Hunter's pick is bone twine with a slip.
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
   (more below, without words), unless the air that adds would push the hanged down the board: opened down the
   board, that air would only stand open between two rows. A head that tells how your card moved pushes the board
   down: such a board may scroll at five or six, and is made long enough to open on the hanged. A board whose head
   is the quiet slip fits as before.
10. **The same places on every phone.** Phones whose heads are as tall hang every card alike. A taller head keeps the
   rows and their order; it pushes them down, and may leave small tables less room to grow the cards.

## 3a. The head: what the night did to your card

Beside the lantern and over the cards, on every phone about its own player (`endHeadOf`, `EndHeadView`).

- **Your card moved:** the cards you held, first to last, as small held cards with arrows (`CardChain`). Under them one
  paper slip for each night step that moved your card, in order (`SwapSlip`): the face of the role that did it,
  who did it, and the two places that changed, one over the other, with a pair of arrows between.
- **One order of names, everywhere:** who did it, then the two places as the step's line in What happened names them.
  A doer who is one of the two is not printed twice. A middle card is `EndCopy.middleCard`.
- **Your card never moved:** one quiet slip, `EndCopy.cardStayed`, on the frame's top beam. You get it too when you
  swapped two others. A card that went and came back moved: it gets its rows.
- **Only from the timeline** (`myCardOf`), never by comparing the first role with the last. No timeline, no head.
- **A Doppelganger who copied a mover** is the doer of her swap, under her own face.
- **Names are whole:** a slip grows taller, the name on two lines, before a name shrinks. Four cards held with long
  names name the first and last and show the others' faces; where even that does not fit (text 1.6), the first and
  last only. Every move keeps its slip.
- **Your own small dealt card is not hung on your card:** the chain shows it. Everyone else keeps theirs.
- **In the reveal** it comes in with the dealt cards, once every card has turned. In What happened it is away.
- **The board goes up to it by itself:** it opens on the hanged (section 3, rule 9), and once the reveal is over a
  board whose own card moved glides to its top (`Motion.settle`), where the head is. A phone that opens in the
  results, and reduce motion, is there at once; a finger on the board stops the glide. A card that never moved:
  the board stays where it opened.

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
  the pool comes on and the tags drop in on their twine. If the night moved your card, the board then goes up to the
  head (section 3a).
- From the vote the board stands up in the dusk (`TableChanges.voteEnds`) face down, the banner furled; the reveal
  starts as the dusk ends. A touch in the dusk ends both.
- Results late: the board's own picture with the lantern hung below it, no empty board. When they come the board
  stands up there from that frame (`TableChanges.boardLands`), the reveal after.
- **Skip:** one touch anywhere settles it, and the control under it still takes the touch.
- **Reduce motion,** or a screen reader: the settled board at once.

### What happened, on the board

- Calm, one thing at a time: **no auto-advance**; a tap (or a swipe) plays one step; the first step is the deal.
  The step's line is in the banner, which keeps the room its tallest line needs, so the board never moves.
- **A mover that moved nothing has its step:** a Robber, Troublemaker or Drunk, or a Doppelganger who copied one,
  says `StoryCopy.passes`; one whose card lay in the middle says `StoryCopy.inMiddle`, its middle card lit in the
  foot, no player's card lit and the board standing still. The results do not tell a choice to pass from no choice
  sent, so both read the same.
- **Every card the step is about is whole on screen before it plays** (`nightViewOf`).
- **A middle card a player touches is lifted onto the board for its step** (owner, 24 November 2026: a thread down to the foot
  swept a long way); never a bare "Left", "Right" or "Middle"; lifting never covers a name, card, seal or tag.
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
- **A skipped or reduce-motion reveal** fires one vibration as the board settles, if none had come yet; the knocks not yet come are not played.
- **Never:** What happened and its steps, a scroll, Leave, or a guest's mark. **The host's Play again:** as every main
  button.

## 10. Accessibility

The banner first, as one sentence; then the head, each slip one plain sentence that ends with the card it left you;
then the board row by row in visual order, each card one node of 8 words or
fewer; then the middle cards and the controls. A card also says when its player wants to play again or has left the
table; a guest's Play again is a toggle, on while they are marked. Tags, twine, ribbon, seal, stamps, crows and the
lantern are out of semantics. Text scales until a name would no longer fit a slot; past it, rows of one card.
