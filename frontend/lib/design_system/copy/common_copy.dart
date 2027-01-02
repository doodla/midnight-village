part of 'copy.dart';

/// Words shared by several screens.
abstract final class CommonCopy {
  /// The teach-once cue's one word (copy rule 6).
  static const hold = Words._('Hold');

  /// The one line over the whole app while the phone lies on its side.
  static const upright = Words._('Turn your phone');

  /// Back to the start (02 guest, 11 guest).
  static const leave = Words._('Leave');

  /// How many are ready, under 04's card and on 08 (playtest: a bare
  /// "1 of 5" on 04 read as cards, not players).
  static const progress = Template('{d} of {n} ready');

  /// Night and dawn share the title (05, 06).
  static const nightTitle = Words._('The village sleeps');

  /// Beside the name of a player whose phone the table no longer waits for
  /// (08's tag, 09's row). It is most often locked with its player still there,
  /// so it never says they left: that is the end board's ([EndCopy.leftTag]),
  /// for one who did.
  static const away = Words._('Away');

  /// A clock under a minute (05, 06, 08, 09, the deck's lengths): a bare
  /// "14" was not read as seconds (cold read on the real screens). From a
  /// minute it is "4:12", which reads as a clock.
  static const seconds = Template('{n} s');
}
