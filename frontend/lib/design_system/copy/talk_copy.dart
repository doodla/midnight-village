part of 'copy.dart';

/// 08 Talk.
abstract final class TalkCopy {
  static const headline = Words._('The village wakes');
  static const myNight = Words._('My night');
  static const readyToVote = Words._('Ready to vote');

  /// Under "Try again", when taking ready back was lost.
  static const notReady = Words._('Not ready');

  /// My night's first page.
  static const dealt = Template('Started as {role}');

  /// Tonight's deck on 08: a role with more than one
  /// card in it ("3 Villagers").
  static const deckCount = Template('{n} {roles}');
}
