part of 'copy.dart';

/// What a screen reader says (8 words at most; not in the budgets).
abstract final class SpokenCopy {
  /// A face before it is shown.
  static const hidden = Template('{target}, hidden. Activate to show.');

  /// A button whose action is on its way, or a screen waiting for its
  /// answer.
  static const working = Words._('Working');

  /// The vote's button before a name is picked.
  static const pickFirst = Words._('Pick a name first');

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
