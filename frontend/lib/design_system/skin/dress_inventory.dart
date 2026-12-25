import 'dress_style.dart';

/// Every shared component of the design system and what it looks like in each
/// dress: the table `dress_inventory_test.dart` holds the code to (every
/// primitive file is here or in [notAComponent]; every entry has a sample on
/// the parts page, `test_screens/paper_parts_test.dart`) and
/// `paper_strokes_test.dart` paints in paper dress, failing on
/// any stroke, outline or border outside a `Drawn`.
///
/// A new component is added here, with its paper look, or the tests fail.
class PartEntry {
  const PartEntry(
    this.name,
    this.file, {
    required this.plain,
    required this.paper,
    this.part,
    this.built,
  });

  /// The component's class (or the family of classes) as screens know it.
  final String name;

  /// Under `lib/design_system/`.
  final String file;

  /// What it looks like on a plain screen (today's look, kept exactly).
  final String plain;

  /// What it looks like on a paper screen, in the one language
  /// (`dress_style.dart`).
  final String paper;

  /// The kind of paper it is made of (`PaperPiece`), where it is one.
  final PaperPart? part;

  /// The widget classes the parts page builds for it (`paper_components_test`
  /// finds them in the tree), where they are not its name's words (a family
  /// `A / B` is each of those words).
  final List<String>? built;
}

const inventory = <PartEntry>[
  // ---- Actions
  PartEntry(
    'PrimaryButton',
    'primitives/primary_button.dart',
    part: PaperPart.primary,
    plain:
        'amber fill, hard offset shadow, ink edge by day; waiting, locked and quiet are a 2 px outline',
    paper:
        'ready: one amber piece on a darker backing, only its label in it (a second smaller line under it where it has one: 08\'s count); waiting and locked (the night board\'s "Choose" slot too): the quietest piece there is, dark indigo paper barely lifted off the ground with its label saying why (one locked form, 4.5:1); quiet: a bone scrap; on (a toggle pressed, 08\'s "2 of 5 ready"): bone paper laid lower where the amber was, its words ink; done: words and the paper mark, no paper',
  ),
  PartEntry(
    'SecondaryButton',
    'primitives/secondary_button.dart',
    part: PaperPart.scrap,
    plain: '2 px outline on the ground, no fill ("paper": a raised paper tile)',
    paper: 'a bone scrap, lower lift than the amber; dimmed when waiting',
  ),
  PartEntry(
    'TextAction',
    'primitives/text_action.dart',
    plain: 'small button type, underlined, no fill',
    paper:
        'plain serif words in full ink, no underline, no paper; dims when pressed',
  ),
  PartEntry(
    'SoundSwitch',
    'primitives/sound_switch.dart',
    part: PaperPart.scrap,
    plain: 'the loudspeaker in the ground\'s ink, no paper',
    paper:
        'a small torn scrap with a loudspeaker cut in it: on = bone paper, navy speaker, two arcs; off = navy paper, bone speaker, no arcs, a strip of paper laid slantwise across it',
  ),
  PartEntry(
    'SoundHorn',
    'primitives/sound_board.dart',
    plain: 'the painted horn on its nail',
    paper: 'the painted horn on its nail (EndPiece.horn)',
  ),
  PartEntry(
    'SoundKey',
    'primitives/sound_board.dart',
    plain: 'the shape alone, in bone',
    paper:
        'an uneven shape cut from bone paper on the torn navy strip; navy on a scrap of bone paper while its sound is on',
  ),
  PartEntry(
    'IconAction',
    'primitives/icon_action.dart',
    plain: 'Material icon button (the table\'s Share)',
    paper:
        'a bare ink glyph, no paper under it (it lies on a notice already); a press dims it, focus lifts it',
  ),
  PartEntry(
    'GlyphButton',
    'primitives/viewfinder.dart',
    part: PaperPart.scrap,
    plain: 'outlined square with a glyph; on = lift and fill',
    paper:
        'a bone scrap square with the glyph; on = lifted with the paper mark',
  ),
  PartEntry(
    'ValueStepper',
    'primitives/value_stepper.dart',
    part: PaperPart.disc,
    plain: 'two outlined round buttons round the value',
    paper:
        'two cut paper discs (minus, plus), sunk into the panel at the end of the range; the value in a well (paper sunk into the panel, the ground\'s own colour)',
  ),
  PartEntry(
    'HoldRing',
    'teach/hold_cue.dart',
    built: ['HoldCue'],
    plain: 'a ring that fills while the finger stays down, the word "Hold"',
    paper:
        'a navy paper disc with the word on it; the hold\'s progress an amber paper arc round it, filling clockwise over the same time (filled shapes only, no stroke)',
  ),
  PartEntry(
    'HoldToReveal',
    'primitives/hold_to_reveal.dart',
    built: ['FaceDownCard'],
    plain: 'a focus outline on the cover',
    paper: 'focus lifts the cover (a deeper shadow), no outline',
  ),
  // ---- Chips, tags, badges
  PartEntry(
    'PresetChip',
    'primitives/chips.dart',
    part: PaperPart.chip,
    plain: 'outlined box; the selected one lifts and takes a thicker ring',
    paper:
        "a cut-paper tag: picked = bone paper lifted high with a wax seal over its corner (its own form, `PaperPart.chipPicked`, never a button's); not picked = a flat, dim scrap of navy paper",
  ),
  PartEntry(
    'TagChip',
    'primitives/tag_chip.dart',
    part: PaperPart.tag,
    plain: 'flat fill in ink (danger for the Werewolf team)',
    paper:
        'a cut-paper tag; a team\'s tag (`TagChip.team`) is paper of the team\'s own colour on every surface: the Werewolf team red, the Village blue, the Tanner and the Doppelganger a neutral dark grey (`PaperParts.neutralTag`)',
  ),
  PartEntry(
    'YouTag',
    'primitives/you_tag.dart',
    part: PaperPart.tag,
    plain: '"You" outlined in the row\'s ink; "Practice" bare words',
    paper:
        '"You" on a cut-paper tag in the ink of what it lies on (navy on a bone row, bone on the night), set in the tag face wherever it is',
  ),
  PartEntry(
    'CountBadge',
    'primitives/count_badge.dart',
    part: PaperPart.wax,
    plain: 'a filled round badge with the number',
    paper:
        'a drop of wax with the number in it (a `PaperPiece`, part wax), never a ring',
  ),
  PartEntry(
    'SeatDot / SlotMark',
    'primitives/dots.dart',
    part: PaperPart.disc,
    plain: 'filled disc or slip; empty ones outlined',
    paper:
        'filled paper disc or slip; empty ones a darker paper disc, no outline',
  ),
  PartEntry(
    'ScrapLabel',
    'primitives/scrap_label.dart',
    part: PaperPart.scrap,
    plain: 'words in ink ("Edit")',
    paper: 'a small bone scrap with the words',
  ),
  // ---- Rows, slips, cards
  PartEntry(
    'PlayerRow',
    'primitives/player_row.dart',
    plain: 'paper row with a ring when picked or your own',
    paper:
        'a pinned torn slip, set down a hair off square; picked = lift and the paper mark; your own = the "You" tag',
  ),
  PartEntry(
    'PlayerToken',
    'primitives/player_token.dart',
    plain: 'round token art',
    paper:
        'a cut disc of paper with its shadow, the emblem laid in it (its printed rim left outside); never a ring',
  ),
  PartEntry(
    'RoleCard',
    'primitives/role_card.dart',
    plain: 'portrait with a ring (lit or hairline) and a count badge',
    paper:
        'a mini card cut from paper. IN the deck: full colour, lifted paper, the paper mark on its corner, the name on a bone tag, a count a wax badge on its lower corner. OUT: lowered paper with no shadow, its colour mostly gone and faded, no mark, the name on the quiet navy tag',
  ),
  PartEntry(
    'Fanned',
    'primitives/fanned.dart',
    plain: 'cards in a row',
    paper: 'cards fanned a hair, paint only',
  ),
  PartEntry(
    'FaceDownCard',
    'primitives/face_down_card.dart',
    plain: 'card back in a ring, hard shadow; picked = ring, lift, glow',
    paper:
        'two cut layers, a darker indigo one (never red) with the navy one laid on it a rim smaller, both deckled with their shadows (the card back\'s own printed rim and margin left outside, `CardBack.frameInset`); picked = lift, deeper shadow, the paper mark; no glow, no ring; the one hero card on a deckled bone card like the face',
  ),
  PartEntry(
    'PaperCard',
    'primitives/paper_card.dart',
    plain: 'cut paper card, hard shadow',
    paper:
        'deckled paper with the paper shadow; pinned = a pin through each top corner (a notice)',
  ),
  PartEntry(
    'HeldFace',
    'faces/held_face.dart',
    plain:
        'the role card (`RoleStepsCard`), or a result: a portrait with a hairline frame, a rule above the text',
    paper:
        'the role card on paper, no frame and no rule: the player\'s own card and the act pictured beside it, the same as on the sheet (`RoleStepsCard`); the art of each role whole, in a window of its own shape',
  ),
  PartEntry(
    'RoleSheetBody',
    'primitives/role_sheet_body.dart',
    plain: 'the role card (`RoleStepsCard`) on the sheet\'s paper',
    paper: 'the same, without the held card\'s torn edge',
  ),
  PartEntry(
    'PeekBox',
    'primitives/panels.dart',
    plain: 'a strip of night laid on the day with a card in it',
    paper:
        'a panel of night paper (deckled, with its shadow); its card two cut layers like every card back',
  ),
  PartEntry(
    'OutlinePanel',
    'primitives/panels.dart',
    part: PaperPart.panel,
    plain: '2 px hairline outline round a summary',
    paper:
        'a panel of paper set into the ground (a tone that stands off it by 1.25:1), deckled, with its shadow, no outline',
  ),
  // ---- Notices, fields, sheets
  PartEntry(
    'Notice',
    'primitives/notice.dart',
    plain: 'one line of words and a quiet action ("Not sent." "Try again")',
    paper: 'the same line, its action plain serif words',
  ),
  PartEntry(
    'QrPicture',
    'primitives/qr_picture.dart',
    plain: 'the code in the ground\'s ink',
    paper:
        'the same, on the pinned notice (a drawing, allowed: `Drawn.qrCode`)',
  ),
  PartEntry(
    'SkinField',
    'primitives/skin_field.dart',
    part: PaperPart.scrap,
    plain: 'name: raised paper tile; code: 2 px outline',
    paper: 'name: a bone scrap; code: a panel of paper',
  ),
  PartEntry(
    'SheetScaffold',
    'primitives/sheet_scaffold.dart',
    plain: 'paper sheet with a lit strip along its top',
    paper:
        'a torn sheet of paper (navy under a field), no lit strip; its Close is plain serif words (`SheetClose`)',
  ),
  PartEntry(
    'Rule / SideRule',
    'primitives/rule.dart',
    plain: 'a hairline, or a line down a block\'s side',
    paper: 'no line: the room it takes',
  ),
  // ---- Banners, timer, marks
  PartEntry(
    'PaperBanner',
    'primitives/paper_banner.dart',
    plain: 'its words on the ground',
    paper: 'torn bone paper with two pins',
  ),
  PartEntry(
    'CutTitle',
    'primitives/cut_title.dart',
    plain: 'the hero title on one line',
    paper:
        'each letter cut from bone paper with the grain, a darker cut side and the title\'s own shadow, turned by a fixed hand; two lines, one block',
  ),
  PartEntry(
    'TextBacking',
    'primitives/text_backing.dart',
    plain: 'nothing',
    paper:
        'a name plate: a cut-paper tag behind the words (paint only), the words in the tag\'s ink',
  ),
  PartEntry(
    'ClockBanner',
    'primitives/clock_banner.dart',
    plain:
        'a strip of night: the screen\'s title, the time left in a slot of fixed width',
    paper:
        'the same on a torn paper banner, pinned, over the screen\'s own scene, a candle at its right end; every timed screen\'s one clock',
  ),
  PartEntry(
    'ClockCandle',
    'primitives/clock_candle.dart',
    plain: 'not drawn',
    paper: 'wax and flame, burnt down to the time left',
  ),
  PartEntry(
    'PaperMark',
    'primitives/paper_mark.dart',
    plain: 'not drawn (a pick is a ring)',
    paper:
        'a drop of wax with a tick cut from paper laid on it (filled, with a shadow; no ring): the one mark for picked and done',
  ),
  PartEntry(
    'WaitingMark',
    'primitives/paper_mark.dart',
    plain: 'the same as in paper',
    paper:
        'the one sign for still to go: a drop of navy wax with an hourglass cut from bone paper on it (filled, with a shadow; no ring), on a tag\'s or a plaque\'s corner or at the end of a vote\'s slip',
  ),
  PartEntry(
    'PaperSeal',
    'primitives/paper_seal.dart',
    plain: 'a scalloped bone seal with a red impression',
    paper:
        'a scalloped disc of red wax with its impression (a ring and a dot) pressed in bone, no padlock, no stroke',
  ),
  PartEntry(
    'CoiledRope',
    'primitives/coiled_rope.dart',
    plain: 'the same rope (it stands for no one, as a sigil does)',
    paper:
        'a rope coiled flat and never used, cut from paper: hemp a little warmer than bone, its twists cut darker, its free end frayed, one shadow away from the light; filled shapes only',
  ),
  PartEntry(
    'PaperPin',
    'primitives/paper_pin.dart',
    plain: 'takes no room',
    paper: 'a flat pin: only where something is pinned (a notice, a slip)',
  ),
  PartEntry(
    'NightRail',
    'primitives/night_rail.dart',
    part: PaperPart.disc,
    plain: 'not drawn (08 is paper only)',
    paper:
        '08\'s night order down the board\'s right edge: a paper moon, one cut-round face per role that wakes (the Werewolf team\'s on red paper), a straw paper sun, one thin thread through them; held, the own face lifted with a filled ring and the "You" tag under it',
  ),
  // ---- Waiting
  PartEntry(
    'BusyGlow',
    'primitives/busy_glow.dart',
    plain:
        'the control sinks and is lit from inside, a warm light under its words',
    paper: 'the same, on the control\'s own paper',
  ),
  PartEntry(
    'HangingLantern',
    'primitives/hanging_lantern.dart',
    built: ['PaperLantern'],
    plain:
        'a paper lantern on its cord from behind the edge above; lit, '
        'it swings gently; out, one curl of smoke, then still',
    paper: 'the same',
  ),
  PartEntry(
    'Waiting',
    'primitives/waiting_sign.dart',
    built: ['HangingLantern'],
    plain: 'one paper lantern let down on its cord, lit and swinging gently',
    paper: 'the same; failing, it goes out beside a pinned "Try again" scrap',
  ),
  PartEntry(
    'LostSign',
    'primitives/notice.dart',
    built: ['HangingLantern', 'PaperScrap'],
    plain:
        'the screen\'s lantern goes out; a "Try again" scrap where a retry is',
    paper: 'the same',
  ),
  PartEntry(
    'PaperLantern',
    'primitives/paper_lantern.dart',
    plain: 'a cut-paper lantern with a warm glow',
    paper: 'cut from paper: a cord strip, filled ribs, no outline',
  ),
  // ---- Scanner
  PartEntry(
    'Viewfinder / ShutteredWindow',
    'primitives/viewfinder.dart',
    plain: 'a paper window with four corners; a closed one is outlined',
    paper:
        'the same window in a torn frame; a closed one is a recess of paper (the corners are a drawing, allowed: `Drawn.scanner`)',
  ),
  // ---- The end board
  PartEntry(
    'PaperScrap / PaperSlip',
    'primitives/paper_scrap.dart',
    part: PaperPart.scrap,
    plain: 'its words in the ground\'s ink, with the same 48 touch target',
    paper:
        'a scrap of bone paper pinned to the board (a scrap: the paper 40 tall, the touch target 48, a flat pin through its top left), its words in the name face; a scrap that `sends` a request keeps the busy mark\'s room at its paper\'s end, and busy the mark turns there while its words stay put in full ink (the `Pending` form of `PrimaryButton` and `SecondaryButton`; a busy scrap that does not send asserts); a slip is the same paper and says something, no tap',
  ),
  PartEntry(
    'VoteTag',
    'primitives/vote_tag.dart',
    plain: 'the voter\'s sigil and their name, no paper',
    paper:
        'a name tag of bone paper (the scrap\'s), its left end cut to a point, at least 26 tall, with a punched hole, the voter\'s sigil in a small disc and their name in the name face, set smaller rather than cut',
  ),
  PartEntry(
    'Twine',
    'primitives/twine.dart',
    plain:
        'the same thread (filled, never a stroke): solid for a move, gapped for a look, a head at its far end where it says a way',
    paper:
        'paper thread in bone, a sagging curve between two cards\' corners with a paper shadow away from the light; solid for a move, gapped for a look; with a head, a filled paper triangle at its far end, the way it went (`TwineEnd`: a head or a dot at either end, `tail` and `tip`; the links of the end board are thicker, `PaperParts.linkWidth`); red only for the Werewolf team',
  ),
  PartEntry(
    'StoryCardFace',
    'primitives/story_card.dart',
    plain: 'its tab\'s words and the role, no paper',
    paper:
        'a card of a night\'s picture story (08, My night held): a tab with whose it is in the name face, never cut, the role\'s portrait with its name on a strip at its foot (bone paper, the Werewolf team\'s red), or face down the game\'s card back on the back\'s dark rim; its shadow away from the light',
  ),
  PartEntry(
    'YouSeal',
    'primitives/you_seal.dart',
    plain: 'the player\'s own sigil alone',
    paper:
        'a blank seal of black wax pressed with the player\'s own sigil in grey, a disc of shadow away from the light',
  ),
  PartEntry(
    'InkStamp / DeathRibbon',
    'primitives/death_mark.dart',
    plain: 'the ribbon\'s picture alone; the stamp the same (no paper in it)',
    paper:
        'the black mourning ribbon pinned on a card\'s top right corner, a bone edge so it reads on red, a shadow away from the light; the stamp a narrow plate of dark ink in a double bone rule, its word in bone, bone lines bursting out round it, laid across a card\'s lower edge clear of the face and the role',
  ),
  PartEntry(
    'BoardCardBack',
    'primitives/board_card_back.dart',
    plain: 'the same card face down (the end board is paper only)',
    paper:
        'a board card face down before the reveal turns it: night paper with a bone edge, the name, the game\'s card back in a bone frame, every back of a board one portrait size',
  ),
  PartEntry(
    'FurledScroll',
    'primitives/furled_scroll.dart',
    plain: 'nothing (the end board is paper only)',
    paper:
        'the banner rolled up before it unrolls: a bone roll with its curl at each end, tied twice, a soft shadow under it',
  ),
  PartEntry(
    'BannerSlice / BoardFrame / BoardRoof',
    'primitives/sliced_art.dart',
    plain: 'the banner\'s words alone; no frame (the child as it is), no roof',
    paper:
        'a swallowtail banner of cut paper (bone, or red when the Werewolf team or the Tanner won) that stretches with its words, ends never distorted; a nine-slice frame of planks about 19 thick round felt with grain; a three-slice roof',
  ),
  PartEntry(
    'BoardCard / DealtCard / BoardLight / BoardFoot',
    'primitives/board_pieces.dart',
    plain: 'a card is its words alone; the rest draw nothing',
    paper:
        'a player\'s card pinned on the board: bone paper for a winner, dull for a loser (portrait darkened and drained), the Werewolf team\'s red, No one\'s night blue with the coiled rope for a portrait and no strip, a name header, a 4:3 portrait with the role on a strip across its foot, a little darker the further it is from the lantern, its shadow away from it and bigger when raised; the small older sepia card tucked behind its corner; the lantern\'s warm pool on the living winners (screen blend) with the two darkenings; the cobbles with a torn lip and a shadow thrown up onto the board',
  ),
  PartEntry(
    'NameTag',
    'primitives/name_tag.dart',
    part: PaperPart.scrap,
    plain:
        'the player\'s sigil, their name and, while they are still to go, the hourglass; no paper',
    paper:
        'a player\'s name on a tag of bone paper set square, their sigil before it (yours: "You" on a navy plate); still to go, raised with the hourglass over its corner, past the last letter; done, flat and dimmed, the sigil printed in ink; left, torn and dark with "Left" after the name; as wide in every state; not a button',
  ),
  PartEntry(
    'DeckPile',
    'primitives/deck_pile.dart',
    plain: 'the role\'s words alone ("3 Villagers")',
    paper:
        'one role of the deck in play: a board card (bone, the Werewolf team\'s red) with the role on the strip at its foot, the other copies fanned behind it; a tap or a hold opens the role',
  ),
  PartEntry(
    'SealedNote',
    'primitives/sealed_note.dart',
    part: PaperPart.scrap,
    plain: 'its words ("My night")',
    paper:
        'a folded note of bone paper, the flap a fold of the same paper (filled, no line), sealed with the player\'s own wax; held, it sinks into its shadow; until learned its seal lifts and settles once (the hold taught by doing it); low, where height is short, the flap folds in from its side and the words stand beside the seal',
  ),
  PartEntry(
    'SquareFoot',
    'primitives/square_foot.dart',
    plain: 'the screen\'s one button, with a failed send\'s line above it',
    paper:
        'the cobbles under a day board (08, 09) and on them the screen\'s one plaque, no wider than the square\'s, a failed send\'s quiet line above it',
  ),
  PartEntry(
    'VoteSlip',
    'primitives/vote_slip.dart',
    part: PaperPart.scrap,
    plain:
        'the vote\'s `PlayerRow` (picked: lift and outline; given: red with a seal)',
    paper:
        'a player on the vote\'s board (09): a slip of bone paper laid on the felt, one soft shadow, no pin, the sigil a cut disc and the name in the name face (set smaller, never cut); pressed it sinks, picked it lifts with the navy-wax mark on its corner, given it is cut in dried-blood red with the wax seal on its sigil (the owner\'s red row; the one red that is not a team\'s), the others stay as they are; its player still to vote, it ends in the hourglass, one who left in "Left"; `VoteSlip.noOne`, the last row, is night-blue paper with the night\'s words and the coiled rope for a sigil',
  ),
  PartEntry(
    'EndLantern',
    'primitives/end_lantern.dart',
    plain: 'the lantern\'s picture alone, no glow',
    paper:
        'the paper lantern, lit with a warm glow laid on with the screen blend; unlit, the same lantern with no glow',
  ),
  PartEntry(
    'FriendHouse',
    'village/friend_house.dart',
    plain: 'the same house: pictures of the art set',
    paper:
        'a crooked cut-paper front with one window: lit glass with the friend\'s sign, an ember, or dark; lighting up throws two flat steps of warm light on its wall',
  ),
];

/// Files in `primitives/` that are not a component a player sees as one: what
/// they are, so a new file must say.
const notAComponent = <String, String>{
  'primitives/pending.dart':
      'what a tapped control is doing (busy, done, its own words): the control '
      'draws it with BusyGlow, it draws nothing of its own',
  'primitives/hold_press.dart':
      'what a held cover tells the cue and the face over it (held, how far it '
      'has slid): HoldToReveal draws, it draws nothing of its own',
  'primitives/countdown.dart':
      'what a clock counts and its tick (Countdown and the tick that reads it): the clock '
      'primitives draw it, it draws nothing of its own',
  'primitives/card_link.dart':
      'geometry, nothing drawn: where a link between two cards is tied and how it bends; Twine paints it',
  'primitives/sound_shapes.dart':
      'the eight cut shapes and their spoken names, nothing drawn: SoundKey paints them',
  'primitives/swap_arrows.dart':
      'the mark of a swap, two cut arrows in the ink of the words beside them',
  'primitives/screen_frame_layout.dart':
      'part of screen_frame.dart: how the screen lays its body out',
  'primitives/art_picture.dart': 'draws a picture of the art set',
  'primitives/art_precache.dart': 'decodes art ahead; draws nothing',
  'primitives/asked_again.dart':
      'asks again for a picture that did not load; its caller draws it',
  'primitives/card_back_paper.dart':
      'part of the FaceDownCard row: the card back and a role face on layered paper',
  'primitives/cut_paper.dart': 'the plain decoration helpers',
  'primitives/sky_stage.dart':
      'the sky of the dawn and the nightfall: pictures of the art set under a scene change',
  'primitives/primary_button_kinds.dart':
      "PrimaryButton's sizes and phases, nothing drawn: PrimaryButton paints them",
  'primitives/primary_button_words.dart':
      "part of the PrimaryButton row: its label and the line under it",
  'primitives/sent_tap.dart':
      'what a tap on its way or lost is to its button (ButtonTap), nothing drawn',
  'primitives/vote_stamp.dart':
      "the vote slip's stamp in time, nothing drawn: the slip and its PaperSeal paint it",
  'primitives/deckle.dart': 'the torn-edge shape',
  'primitives/deckle_parts.dart': 'the torn-edge shape, in the parts it paints',
  'primitives/deckled_paper.dart':
      'the paper decoration helper `PaperPiece` uses',
  'primitives/drawn.dart': 'the allow-list of drawings',
  'primitives/fit_line.dart': 'text fitting; draws only words',
  'primitives/finger_hold.dart':
      'a hold timed from the finger; a gesture, draws nothing',
  'primitives/kit_pieces.dart':
      'which widgets are pieces of the kit; draws nothing',
  'primitives/lantern_pool.dart': 'the lantern\'s light on the ground',
  'primitives/screen_lantern.dart':
      'where the screen\'s own lantern hangs, over the screen; what it lets down is HangingLantern',
  'primitives/layered_art.dart': 'the layered village art',
  'primitives/balanced_text.dart':
      'a paragraph that never ends on one word alone; draws only words',
  'primitives/mood.dart': 'the dressed screen\'s light behind everything',
  'primitives/nudge.dart': 'a short shake; draws nothing',
  'primitives/one_light.dart':
      'the end board\'s one light as a point: the lean and the dimming of every piece on it; draws nothing',
  'primitives/paper_flip.dart': 'the card turning; motion only',
  'primitives/paper_grain.dart': 'the paper\'s grain tile',
  'primitives/paper_light.dart': 'the screen\'s one light',
  'primitives/paper_piece.dart': 'the body of every paper component',
  'primitives/scene_switcher.dart': 'a scene change',
  'primitives/until_touched.dart':
      'a mark, nothing drawn: a layer up until one touch puts it away',
  'primitives/screen_frame.dart': 'the screen',
  'primitives/tilted_paper.dart': 'turns paper a hair',
  'primitives/torn_paper.dart':
      'the decoration `deckledPaper` makes: a torn piece drawn once and kept',
};
