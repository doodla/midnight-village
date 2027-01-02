import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/perf/on_glass.dart';
import '../../design_system/copy/copy.dart';
import '../../design_system/night/night_board.dart';
import '../../design_system/primitives/face_down_card.dart';
import '../../design_system/primitives/primary_button.dart';
import '../../design_system/primitives/scrap_label.dart';
import '../../design_system/primitives/vote_slip.dart';
import '../game/presentation/end/end_board_view.dart';
import '../game/presentation/end/end_night_foot.dart';
import '../game/presentation/shell/talk_screen.dart';
import '../game/presentation/shell/vote_screen.dart';
import '../game/presentation/shell/your_card_screen.dart';
import '../lobby/presentation/at_table_screen.dart';
import '../lobby/presentation/deck_screen.dart';
import 'hand.dart';
import 'recorded_table.dart';

/// What is measured, in the order it is played: the [firstFour], then the rest
/// in a game of its own, so that nothing comes before the four but the four.
enum Moment {
  deal(SpeedCopy.deal),
  card(SpeedCopy.card),
  nightfall(SpeedCopy.nightfall),
  dawn(SpeedCopy.dawn),
  scroll(SpeedCopy.scroll),
  drag(SpeedCopy.drag),
  choice(SpeedCopy.choice),
  vote(SpeedCopy.vote),
  change(SpeedCopy.change),
  reveal(SpeedCopy.reveal),
  board(SpeedCopy.board);

  const Moment(this.words);

  static const firstFour = {deal, card, nightfall, dawn};

  final Words words;
}

/// Why a run ended before its last moment.
class SpeedHalt implements Exception {
  const SpeedHalt(this.words, {this.where = '', this.moment});

  final Words words;

  /// For whoever mends it: told with the result, never on the page.
  final String where;

  /// The moment it got stuck in or after, for the page.
  final Moment? moment;

  @override
  String toString() => '$words $where ${moment?.name ?? ''}';
}

/// Plays the recorded game once on the real app: the finger, the rest of the
/// table, and a rest between two moments so that none is in the next.
class SpeedScript {
  SpeedScript({
    required this.table,
    required this.hand,
    required this.now,
    required this.halted,
  });

  final RecordedTable table;
  final Hand hand;
  final double Function() now;

  /// Why to stop now, or null.
  final SpeedHalt? Function() halted;

  final _spans = <({Moment moment, double from, double to})>[];
  ({Moment moment, double from})? _playing;

  /// The moments whose screen had not come to rest when they were ended.
  final restless = <Moment>{};

  /// The moment being played, or else the last one that was.
  Moment? get reached => _playing?.moment ?? _spans.lastOrNull?.moment;

  /// The moment a picture begun [at] belongs to.
  Moment? at(double at) {
    final playing = _playing;
    if (playing != null && at >= playing.from) return playing.moment;
    return _spans
        .where((span) => at >= span.from && at <= span.to)
        .firstOrNull
        ?.moment;
  }

  /// At the table, everybody in, its pictures up.
  Future<void> opening() async {
    await _see<AtTableView>();
    await _rest();
  }

  Future<void> firstFour() async {
    await _moment(Moment.deal, () async {
      await _press(TableCopy.start);
      await _see<YourCardScreen>();
    });
    await _moment(
      Moment.card,
      () async =>
          hand.press(await _see<FaceDownCard>(), const Duration(seconds: 1)),
    );
    await _press(CardCopy.ready);
    await _rest();
    await _moment(Moment.nightfall, () async {
      table.advance('night');
      await _see<NightBoard>();
    });
    await _moment(Moment.dawn, () async {
      table.advance('talk');
      await _see<TalkScreen>();
    });
  }

  Future<void> theRest() async {
    // The word, not its panel: on a small phone the panel's middle is a card,
    // which opens its own sheet.
    await _tap<ScrapLabel>((label) => label.text == TableCopy.editDeck);
    await _see<DeckScreen>();
    await _rest();
    final deck = await _see<DeckScreen>();
    await _moment(Moment.scroll, () async {
      for (final way in const [-_far, _far]) {
        await hand.stroke(
          (part) => deck + Offset(0, way * (part * part - 0.5)),
          const Duration(milliseconds: 250),
        );
        await _still();
      }
    });
    await _moment(
      Moment.drag,
      () => hand.stroke(
        (part) =>
            deck + Offset(0, _far * ((part * 2 % 1 - 0.5).abs() * 2 - 0.5)),
        const Duration(seconds: 3),
      ),
    );
    await _press(DeckCopy.done);
    await _see<AtTableView>();
    await _rest();

    table.advance('night');
    await _see<NightBoard>();
    await _rest();
    await _moment(Moment.choice, () async {
      await _tapEach<FaceDownCard>(Moment.choice, (card) => card.ownerName);
      await _press();
    });
    // The card the answer opened, put away by a touch.
    await hand.tap(await _see<NightBoard>());
    await _rest();

    table.advance('vote');
    await _see<VoteScreen>();
    await _rest();
    for (final moment in const [Moment.vote, Moment.change]) {
      await _moment(moment, () async {
        await _tapEach<VoteSlip>(moment, (slip) => slip.name);
        await _press();
      });
    }
    await _moment(Moment.reveal, () async {
      table.advance('results');
      await _see<EndBoardView>();
    }, within: const Duration(seconds: 20));
    await _moment(Moment.board, () async {
      await _tap<NightScrap>();
      for (var i = 0; i < 3; i++) {
        await _still();
        final board = await _see<EndBoardView>();
        await hand.stroke(
          (part) => board - Offset(_far * (part - 0.5), 0),
          const Duration(milliseconds: 200),
        );
      }
    });
  }

  /// How far a finger goes over the glass.
  static const _far = 240.0;

  /// A tap on each of the recorded names of [moment], a beat between them.
  Future<void> _tapEach<T extends Widget>(
    Moment moment,
    String? Function(T) nameOf,
  ) async {
    for (final name in table.recording.taps[moment.name] as List) {
      await _tap<T>((one) => nameOf(one) == name);
      await _wait(const Duration(milliseconds: 400));
    }
  }

  Future<void> _moment(
    Moment moment,
    Future<void> Function() does, {
    Duration within = _stillWithin,
  }) async {
    _playing = (moment: moment, from: now());
    await does();
    if (!await _still(within)) restless.add(moment);
    _spans.add((moment: moment, from: _playing!.from, to: now()));
    _playing = null;
    await _rest();
  }

  /// The main button: the one that says [label], or whatever it says.
  Future<void> _press([Words? label]) async => hand.tap(
    await _see<PrimaryButton>(
      (button) =>
          button.onPressed != null && (label == null || button.label == label),
    ),
  );

  /// A tap on the middle of a [T], scrolled to where it is out of view.
  Future<void> _tap<T extends Widget>([bool Function(T)? where]) async {
    await _see<T>(where);
    final box = boxOf<T>(where)!;
    final middle = box.size.center(Offset.zero);
    box.showOnScreen(
      rect: Rect.fromCenter(center: middle, width: _thumb, height: _thumb),
    );
    final binding = SchedulerBinding.instance;
    if (binding.hasScheduledFrame) await binding.endOfFrame;
    await hand.tap(await _see<T>(where));
  }

  static const _thumb = 24.0;

  static const _look = Duration(milliseconds: 50);

  Future<void> _wait(Duration length) async {
    await Future<void>.delayed(length);
    if (halted() case final halt?) throw halt;
  }

  Future<Offset> _see<T extends Widget>([bool Function(T)? where]) async {
    for (var waited = Duration.zero; waited < _seenWithin; waited += _look) {
      if (middleOf<T>(where) case final at?) return at;
      await _wait(_look);
    }
    throw StateError('at ${table.step}: no $T');
  }

  static const _seenWithin = Duration(seconds: 15);

  /// Waits until nothing asks for a picture and none is being decoded; false
  /// where a screen goes on moving past [within].
  Future<bool> _still([Duration within = _stillWithin]) async {
    var quiet = Duration.zero;
    for (var waited = Duration.zero; waited < within; waited += _look) {
      await _wait(_look);
      final moving =
          SchedulerBinding.instance.hasScheduledFrame ||
          PaintingBinding.instance.imageCache.pendingImageCount > 0;
      quiet = moving ? Duration.zero : quiet + _look;
      if (quiet >= _quietFor) return true;
    }
    return false;
  }

  static const _quietFor = Duration(milliseconds: 300);
  static const _stillWithin = Duration(seconds: 6);

  /// The moment's last pictures told of, and past the half second in which a
  /// new screen takes no press.
  Future<void> _rest() async {
    await _still();
    await onGlass();
    await _wait(const Duration(milliseconds: 600));
  }
}
