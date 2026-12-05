part of 'copy.dart';

/// 09 Vote.
abstract final class VoteCopy {
  /// The only question in the app.
  static const headline = Words._('Who dies today?');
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
