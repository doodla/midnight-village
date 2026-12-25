part of 'end_bold_votes.dart';

/// One text whole and on two lines, measured at [_at].
class _Said {
  factory _Said(String text, MeasureText measure) {
    final letters = text.characters.toList();
    final gap = _gapIn(letters);
    final two = letters.length > BoldMetrics.shortName
        ? _cut(letters, gap)
        : null;
    return _Said._(
      [text],
      two,
      letters.length,
      measure(text, _at),
      two == null
          ? 0
          : math.max(measure(two.first, _at), measure(two.last, _at)),
      hasGap: gap != null,
    );
  }
  _Said._(
    this.whole,
    this.two,
    this.letters,
    this._wide,
    this._wideTwo, {
    required this.hasGap,
  });

  static const _at = 100.0;

  final List<String> whole;

  /// Null: too short to win room by it.
  final List<String>? two;
  final int letters;
  final bool hasGap;
  final double _wide, _wideTwo;

  double wide(double size) => _wide * size / _at;
  double wideTwo(double size) => _wideTwo * size / _at;
}

/// The texts of the bold board, each measured once: a text's width goes with
/// its size, and drawn small it is never wider than that (by a thousandth of a
/// pixel in the web build).
class BoldNames {
  BoldNames(this._measure);

  final MeasureText _measure;
  final _known = <String, _Said>{};

  /// How many times a row was laid, and one way to lay a row was held against a
  /// way to lay the row above it: nearly all the work there is.
  int laid = 0, looked = 0;

  _Said _of(String text) => _known[text] ??= _Said(text, _measure);

  /// Everything that needs no vote, role or death, for any time before they
  /// come: measures all that names, bows and arrows can say.
  void measureAhead(Iterable<String> names, {required String noOne}) {
    names.forEach(_of);
    _of(noOne);
    for (var hung = 2; hung <= 12; hung++) {
      _of('$hung');
    }
  }
}

/// Places a made-up table, so that the phone has the code ready when the votes
/// come: the first time costs it several times as much.
void rehearseBoldVotes() {
  const word = Size(106, 16.4);
  const names = ['Christopherson', 'Maximiliana', 'Featherstone', 'You'];
  placeBoldVotes(
    const BoldBoard(
      width: 320,
      card: Size(63, 82.9),
      nameSize: 16.9,
      seats: [
        Offset(45.5, 167.4),
        Offset(45.5, 349.9),
        Offset(276.5, 167.4),
        Offset(160, 421.6),
      ],
      middleWords: [
        Rect.fromLTRB(30.7, 343.5, 184.7, 359.9),
        Rect.fromLTRB(101, 311.3, 219, 327.7),
        Rect.fromLTRB(159.3, 343.5, 265.3, 359.9),
      ],
      noOne: '',
    ),
    [
      for (final (i, name) in names.indexed)
        BoldSeat(
          name: name,
          roleWord: word,
          hangings: 2,
          vote: BoldVote.seat((i + 1) % names.length),
        ),
    ],
    hanged: const {1},
    names: BoldNames((text, size) => text.length * size / 2),
  );
}
