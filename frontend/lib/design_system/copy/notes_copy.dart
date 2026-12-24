part of 'copy.dart';

/// The notes the server keeps of an evening (its diary): the line on 01 and
/// 03, and the slip a tap on it opens. It says what is TRUE of the server:
/// what may be written and these words change together.
abstract final class NotesCopy {
  static const line = Words._(
    'We keep notes on your games for 30 days. No names.',
  );

  static const inThem = Words._('In the notes');
  static const kept = Words._(
    'The roles and times you set. How long each part took, except the night. '
    'Who hosted, and who wanted another game. Whose phone was away. '
    'Who took long, or did not vote. You are a letter, not a name. '
    'New letters every evening.',
  );

  static const never = Words._('Never in them');
  static const neverKept = Words._(
    'Names. Who had which card. Night choices. Who voted for whom. '
    'Anything you say.',
  );

  static const why = Words._(
    'An AI reads them to improve the game. Deleted after 30 days.',
  );
}
