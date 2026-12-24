part of 'copy.dart';

/// Words shared by several screens.
abstract final class CommonCopy {
  /// The teach-once cue's one word (copy rule 6).
  static const hold = Words._('Hold');

  /// A gate button after the player is ready (04, 08), where the server sent
  /// no count to say there ([progress]).
  static const readyDone = Words._('Ready ✓');

  /// The one line over the whole app while the phone lies on its side.
  static const upright = Words._('Turn your phone');

  /// Back to the start (02 guest, 11 guest).
  static const leave = Words._('Leave');

  /// How many are ready, under 04's card and on 08 (playtest: a bare
  /// "1 of 5" on 04 read as cards, not players).
  static const progress = Template('{d} of {n} ready');

  /// Night and dawn share the title (05, 06).
  static const nightTitle = Words._('The village sleeps');

  /// Beside the name of a player who left while the table waited (08's tag,
  /// 09's row): the end board stamps it "Left the game" ([EndCopy.leftTag]);
  /// beside the name one word is enough. Written once, with the night
  /// board's side of the table.
  static const left = NightCopy.left;

  /// A clock under a minute (05, 06, 08, 09, the deck's lengths): a bare
  /// "14" was not read as seconds (cold read on the real screens). From a
  /// minute it is "4:12", which reads as a clock.
  static const seconds = Template('{n} s');
}
