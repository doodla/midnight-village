/// Files in `primitives/` that are not a component a player sees as one: what
/// they are, so a new file must say.
const notAComponent = <String, String>{
  'primitives/face_up.dart':
      'whether a secret\'s face is up, for what is laid over the screens; draws nothing',
  'primitives/screen_head.dart':
      'where a screen\'s title and clock end, for what is laid over it; draws nothing',
  'primitives/foot_row.dart':
      'where the foot\'s button and its quiet corner stand; draws nothing',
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
  'primitives/board_light.dart':
      'the lantern\'s light of the end board, in a file of its own: its look and '
      'sample are BoardLight\'s, listed with board_pieces.dart, which exports it',
  'primitives/swap_arrows.dart':
      'the mark of a swap, two cut arrows in the ink of the words beside them',
  'primitives/screen_frame_layout.dart':
      'part of screen_frame.dart: how the screen lays its body out',
  'primitives/art_picture.dart': 'draws a picture of the art set',
  'primitives/art_precache.dart': 'decodes art ahead; draws nothing',
  'primitives/broken_part.dart':
      'what stands where a widget broke: the ground and a LostSign',
  'primitives/retained_art.dart': 'reuses a drawing and has no look of its own',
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
  'primitives/button_keys.dart':
      "part of the PrimaryButton row: the keyboard's focus and keys",
  'primitives/title_words.dart':
      "part of the ClockBanner row: its title, and how a new one comes",
  'primitives/sent_tap.dart':
      'what a tap on its way or lost is to its button (ButtonTap), nothing drawn',
  'primitives/vote_stamp.dart':
      "the vote slip's stamp in time, nothing drawn: the slip and its PaperSeal paint it",
  'primitives/deckle.dart': 'the torn-edge shape',
  'primitives/deckle_parts.dart': 'the torn-edge shape, in the parts it paints',
  'primitives/deckled_paper.dart':
      'the paper decoration helper `PaperPiece` uses',
  'primitives/drawn.dart': 'the allow-list of drawings',
  'primitives/small_picture.dart':
      'the look\'s effects drawn once off the page, for the trial of `/speed` alone; no player sees it',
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
  'primitives/paper_surface.dart': 'the pixel cache for mounted torn paper',
  'primitives/scene_switcher.dart': 'a scene change',
  'primitives/until_touched.dart':
      'a mark, nothing drawn: a layer up until one touch puts it away',
  'primitives/screen_frame.dart': 'the screen',
  'primitives/tilted_paper.dart': 'turns paper a hair',
  'primitives/torn_paper.dart':
      'the decoration `deckledPaper` makes: a torn piece drawn once and kept',
};
