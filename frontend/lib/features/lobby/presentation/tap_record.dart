import '../../../core/api/api_exception.dart';
import '../../../core/requests/resending.dart';
import '../domain/meant_for.dart';
import '../domain/table_sending.dart';
import '../domain/where_am_i.dart';

/// How one sending of a table tap ended.
class TapReply {
  const TapReply.of(this.value) : error = null;
  const TapReply.failed(Object this.error) : value = null;

  final Object? value;
  final Object? error;

  bool get answered => switch (error) {
    null => true,
    final error => serverAnswered(error),
  };
}

/// One table tap while it is sent (`TableSendings`): what it was for, and what
/// is known of its copies.
class TapRecord extends Resending<TapReply, TapReply> {
  TapRecord(
    this.tap,
    this.code, {
    required MeantFor meant,
    required this.before,
    required this.tapped,
    required this.doubted,
    required bool toldBefore,
    required bool Function() noNetwork,
    required this.forgotten,
    required super.timing,
    required super.post,
    required super.onAnswer,
    required super.onLost,
    required super.onStuck,
    required void Function() onEnd,
  }) : _meant = meant,
       _onEnd = onEnd,
       _toldBefore = toldBefore,
       _noNetwork = noNetwork;

  final TableTap tap;
  final String code;

  /// What every copy says it is for: taken in the tap, and changed by
  /// [learns] alone.
  MeantFor get meant => _meant;
  MeantFor _meant;

  /// The tap said "in no game", which this phone only thought: the table's
  /// newest is [gameId], and it is over. Every copy from here is for that one.
  void learns(String gameId) {
    if (_meant.inNoGame) _meant = _meant.forGame(gameId);
  }

  /// Where the phone sat at the tap.
  final MyTable? before;

  final DateTime tapped;

  /// An earlier tap for the same ended with no answer.
  final bool doubted;
  final bool _toldBefore;
  final bool Function() _noNetwork;

  /// Tapped so long ago that nobody waits for it: only a sign that the line
  /// is back sends it now.
  final bool Function() forgotten;
  final void Function() _onEnd;

  /// It was lost on a screen that shows it.
  bool seenLost = false;

  /// The player has seen this tap lost, now or before they tried it again.
  bool get toldLost => seenLost || _toldBefore;

  int waiting = 0;

  /// The sending after which where this phone sits was last asked.
  int askedOf = 0;

  /// Something else took its place.
  bool dropped = false;
  bool isOver = false;
  bool isAnswered = false;
  Object lastError = NetworkException.unanswered;
  List<void Function()> _held = const [];

  void holds(List<void Function()> held) => _held = held;

  void drop() {
    dropped = true;
    settled(const TapReply.of(null));
  }

  void settled(TapReply reply) {
    isAnswered = !dropped;
    settle(reply);
  }

  @override
  bool isAnswer(TapReply reply) => reply.answered;

  @override
  bool wasReached(TapReply reply) => reply.error is! NetworkException;

  @override
  bool goesAgain(TapReply reply) =>
      reply.error is NetworkException && !forgotten();

  @override
  bool get offline => _noNetwork();

  @override
  TapReply get broken => TapReply.failed(lastError);

  @override
  TapReply outcomeOf(TapReply reply) => reply;

  @override
  TapReply get lostOutcome => TapReply.failed(lastError);

  @override
  void ended() {
    if (isOver) return;
    isOver = true;
    for (final release in _held) {
      release();
    }
    _onEnd();
  }
}
