part of 'copy.dart';

/// 09 Vote.
abstract final class VoteCopy {
  /// The only question in the app.
  static const headline = Words._('Who dies today?');

  /// Who dies, under [headline] in a phone's first votes.
  static const rule = Words._(
    'Most votes dies, if 2 or more. In a tie, all die.',
  );

  /// How nobody dies, on the No one row in the same votes.
  static const noOneRule = Words._('Most votes here: nobody dies.');
  static const pickName = Words._('Pick a name');
  static const voteFor = Template('Vote for {name}');
  static const changeTo = Template('Change to {name}');

  /// A given vote, said by a screen reader on its row.
  static const voted = Words._('Voted');
  static const progress = Template('{d} of {n} voted');

  /// The last row of the board, and its piece on the end board.
  static const noOne = Words._('No one');

  /// No one inside a line ("Vote for no one").
  static const noOneInLine = Words._('no one');
}
