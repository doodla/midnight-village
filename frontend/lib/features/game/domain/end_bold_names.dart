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

  final _work = _Work();

  /// How many times a row was laid, and one way to lay a row was held against a
  /// way to lay the row above it: nearly all the work there is.
  int get laid => _work.laid;
  int get looked => _work.looked;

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

/// How many made-up tables [rehearseBoldVotes] has.
const boldRehearsals = 16;

/// Places the made-up table [step] of [boldRehearsals], so that the phone has
/// the code ready when the votes come: cold, it is several times slower. One to
/// a frame: the tables grow as the code gets faster.
void rehearseBoldVotes(int step) {
  const names = [
    'Christopherson', 'Maximiliana', 'Featherstone', 'Bartholomeusen', //
    'Anna Magdalena', 'Montgomery', 'Wilhelmina-Joy', 'Alexandrina',
    'Jean-Sebastian', 'You',
  ];
  final friends = math.min(names.length, 4 + step ~/ 2), left = friends ~/ 2;
  placeBoldVotes(
    BoldBoard(
      width: 320,
      card: const Size(47.5, 47.5),
      nameSize: step.isEven ? 16.9 : 14,
      seats: [
        for (var i = 0; i < friends - 1; i++)
          Offset(
            i < left ? 37.75 : 284.25,
            441.75 - 73 * (left - 1 - i % left),
          ),
        const Offset(160, 441.75),
      ],
      middleWords: const [
        Rect.fromLTRB(70.9, 361.6, 153.6, 378),
        Rect.fromLTRB(127.6, 351.4, 192.4, 367.8),
        Rect.fromLTRB(177.1, 361.6, 238.4, 378),
      ],
      noOne: '',
    ),
    [
      for (var i = 0; i < friends; i++)
        BoldSeat(
          name: names[names.length - friends + i],
          roleWord: const Size(62, 16.4),
          hangings: (i + step) % 3,
          vote: BoldVote.seat((i + 1 + step) % friends),
        ),
    ],
    hanged: const {1},
    names: BoldNames((text, size) => text.length * size * .55),
  );
}
