import 'dart:ui';

/// A kit piece under 48 to touch for now: [size] is the smallest it takes a
/// finger at today, each side up to 48 (48: that side holds), anywhere the
/// sweep draws it, and [state] is where it is that small.
class NotYet {
  const NotYet(this.state, this.size, this.why);

  final String state;
  final Size size;
  final String why;
}

/// The kit's pieces the sweep's reach rule (`reachProblems`,
/// test/helpers/reach.dart) lets under 48 to touch for now, by the piece (the
/// nearest round the part a finger takes), each at the size it has today: a
/// to-do that only shrinks (screen_registry_test.dart). The rule fails a
/// piece that takes a finger at less than its size, and reach_not_yet_test
/// fails an entry that is not its piece's size today (one that reached 48
/// comes off). Their labels are held, and so is every other target on their
/// screens. The owner, 22 November 2026 (docs/design/feel.md, "Tap target
/// size", pass 8): chips are 44 and become 48 wherever the layout holds at
/// 320 wide; one that cannot stays 44 and is named.
const reachNotYet = {
  'PresetChip': NotYet(
    '03-deck',
    Size(48, 44),
    '03\'s presets ("Simple", "Classic", "Chaos") and 02\'s with the seats '
        'lowered are 44 tall (PresetChip.height)',
  ),
  'ValueStepper': NotYet(
    '03-deck',
    Size(44, 44),
    '03\'s steppers\' minus and plus, and 02\'s seats, are 44 round '
        '(ValueStepper.glyph, Sizes.touch)',
  ),
  '_DeckStrip': NotYet(
    '02-table-9-long',
    Size(21, 25),
    '02\'s deck strip fans the deck as thumbnails that fit the page, each '
        'card tilted over the next one\'s edge; 48 cards would take the '
        'strip to more lines (the strip, not the kit\'s Fanned: a fan '
        'anywhere else is held to 48)',
  ),
  'DeckPile': NotYet(
    '08-talk-9',
    Size(44, 30),
    '08\'s deck: with many roles a pile is its name strip alone, 30 high; '
        '48 would take the deck to more rows over the cobbles',
  ),
  'LabelledStepper': NotYet(
    '03-deck',
    Size(48, 23),
    '03\'s hold on "Players" (practice players) answers on the words alone; '
        '48 high would make the row taller than its stepper\'s 44',
  ),
};

/// The kit's pieces a finger takes and a screen reader does not, by the piece
/// (as [reachNotYet]) and only on the piece's own detector (a part inside it
/// is held to the rule), each with why and where a screen reader has it
/// instead.
const reachUnspoken = {
  'EndBoardWindow':
      'at night a tap anywhere on the end board is the next step (a swipe the '
      'one before or after); a screen reader has it on the banner, which says '
      'the step and taps on (end_board_sky.dart, _NightBanner)',
};

/// What the reach rule's finder (`tapTakers`, test/helpers/settled_parts.dart)
/// leaves out on purpose, by the widget round it, with its size and where.
const reachLeftOut = {
  'TextFieldTapRegion':
      '01-join\'s text field selection handle, 31x31: Flutter\'s own, it '
      'moves the caret and presses nothing',
};
