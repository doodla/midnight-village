part of 'copy.dart';

/// What a screen reader says (8 words at most; not in the budgets).
abstract final class SpokenCopy {
  /// A face before it is shown.
  static const hidden = Template('{target}, hidden. Activate to show.');

  /// A button whose action is on its way, or a screen waiting for its
  /// answer.
  static const working = Words._('Working');

  /// A screen that broke, beside its "Try again".
  static const broke = Words._('Something broke');

  /// Ready, pressed down (04, 08), before the count it carries.
  static const isPressed = Words._('Pressed');
  static const pressedWith = Template('Pressed, {count}');
  static Words pressed(String? count) =>
      count == null ? isPressed : pressedWith.fill({'count': count});

  /// A button that says "Try again": what it tries, in its own words ("Try
  /// again, vote for Cleo").
  static const tryAgain = Template('Try again, {action}');
  static Words again(Words label) => tryAgain.fill({
    'action': label.replaceRange(0, 1, label[0].toLowerCase()),
  });

  /// After the name of a player the table still waits on (04, 08, 09): the
  /// hourglass, said.
  static const stillToGo = Words._('Still to go');

  /// After the name of a player whose phone is silent (08, 09): the phone face
  /// down, said. Most often it is locked with its player still there, so it
  /// never says they left: that is the end board's ([EndCopy.leftTag]).
  static const away = Words._('Away');

  /// The hourglass in the button's place on 06, while the Doppelganger looks.
  static const wait = Words._('Wait');

  /// After the name on the row your vote is given to (09).
  static const yourVote = Words._('Your vote');

  /// The player's own name at the table (02): what a tap on it does.
  static const changeName = Words._('Edit your name');

  /// The vote's button before a name is picked.
  static const pickFirst = Words._('Pick a name first');

  /// The sound switch, read out with on or off (02), and its row in the
  /// settings.
  static const sound = Words._('Sound');

  /// The horn that opens the soundboard (08), and its pictures.
  static const sounds = Words._('Sounds');
  static const gasp = Words._('Gasp');
  static const boo = Words._('Boo');
  static const crickets = Words._('Crickets');
  static const drum = Words._('Drum roll');
  static const cat = Words._('Cat');
  static const clock = Words._('Clock tower');
  static const door = Words._('Creaking door');
  static const howl = Words._('Howl');

  /// 03's steppers' glyphs and the grid card's minus.
  static const lower = Words._('Lower');
  static const higher = Words._('Higher');
  static const takeOut = Template('Take one {role} out');

  /// 08's night order, the pictures said as one line ("Night order: Seer,
  /// Robber, Troublemaker"); held, the player's own is "{role}, you".
  static const nightOrder = Template('Night order: {roles}');
  static const nightOrderYou = Template('{role}, you');

  /// A team drawn as cards on a held face (`NightCopy.werewolves`, the
  /// names on them): "Werewolves: You, Ida."
  static const team = Template('{team}: {names}.');
}
