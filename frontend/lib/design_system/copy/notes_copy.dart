part of 'copy.dart';

/// The notes the server keeps of an evening (its diary): the line on 01 and
/// 03, and the slip a tap on it opens. It says what is TRUE of the server:
/// what may be written and these words change together.
abstract final class NotesCopy {
  static const line = Words._(
    'We save how games go for 30 days. Without your name.',
  );

  static const inThem = Words._('We save for 30 days');
  static const kept = Words._(
    'The roles and times you set. How long each part took. Not the night, '
    'not the vote. Who hosted, and who wanted another game. Whose phone was '
    'away. Who took long. You are a letter, not a name. '
    'New letters every evening. Which screens and buttons you used. '
    'How fast the app was. Where it broke. '
    'What got lost on the way. Kind of phone and browser.',
  );

  static const never = Words._('Never saved with it');
  static const neverKept = Words._(
    'Names. Who had which card. Night choices. Who voted for whom. '
    'Anything you say.',
  );

  static const why = Words._(
    'An AI reads this to improve the game. Deleted after 30 days.',
  );
}
