import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'part_mark.dart';

export 'part_mark.dart' show PartRoll;
export 'parted_screen.dart' show PartLook, PartedScreen, RenderPartedScreen;

/// The scene change of the game the whole table shares as one sheet of
/// paper. A scene is made of nothing but the two screens and a paper edge.
enum SceneKind {
  /// The deal to the night: the night comes down. The card's screen, a sheet
  /// of paper, is lowered over the table's from above on a lip and its
  /// shadow while the table dims; its own header picture comes down further
  /// than the sheet, so the moon arrives last.
  dusk,
}

/// How a part of a screen comes in or goes out in its beat.
enum PartMove {
  /// It does not move: it is there, or gone, for the whole beat.
  stay,

  /// It fades in, or out.
  fade,

  /// It stands up where it will sit, from flat on its bottom edge, or tips
  /// flat there: its height grows from nothing, or goes to nothing, toward
  /// its own bottom edge. The ground never folds; it fades.
  fold,
}

enum BeatKind { leave, carry, land }

/// The names of the parts most screens mark (`ChangePart`): the clock banner
/// across the top, the board, the button on the cobbles, a name tag, a note
/// on the board. [ground] is no part: everything a screen does not mark,
/// for a beat to fade.
abstract final class ScreenPart {
  static const header = #header;
  static const board = #board;
  static const foot = #foot;
  static const tag = #tag;
  static const note = #note;
  static const ground = #ground;

  /// The [index]th row of cards on a board.
  static Object row(int index) => ('row', index);
}

/// In a beat's parts: every part the screen marks that no other beat of its
/// kind names, in their place on the screen, top down ([upward]: bottom
/// up). [within]: their starts spread over it, however many there are;
/// none, each [Beat.stagger] after the one before.
class Marked {
  const Marked({this.upward = false, this.within});

  final bool upward;
  final Duration? within;
}

/// One step of a change: the leaving screen's [parts] going ([BeatKind.leave]),
/// the carried cards flying ([BeatKind.carry]), or the arriving screen's
/// [parts] coming in ([BeatKind.land]). It starts [at] into the change and
/// lasts [length] on [curve]; each part after the first starts [stagger]
/// after the one before. No parts: the whole screen. A part is a name a
/// screen marks (`ChangePart`), or [Marked].
class Beat {
  const Beat.leave({
    this.at = Duration.zero,
    required this.length,
    this.parts = const [],
    this.stagger = Duration.zero,
    this.move = PartMove.fade,
    this.curve = Motion.curve,
  }) : kind = BeatKind.leave;

  const Beat.carry({this.at = Duration.zero, required this.length})
    : kind = BeatKind.carry,
      parts = const [],
      stagger = Duration.zero,
      move = PartMove.stay,
      curve = Motion.curve;

  const Beat.land({
    this.at = Duration.zero,
    required this.length,
    this.parts = const [],
    this.stagger = Duration.zero,
    this.move = PartMove.fade,
    this.curve = Motion.curve,
  }) : kind = BeatKind.land;

  final BeatKind kind;
  final Duration at;
  final Duration length;
  final List<Object> parts;
  final Duration stagger;
  final PartMove move;
  final Curve curve;

  bool moves(Object? part) =>
      parts.isEmpty ? part == null : part != null && parts.contains(part);

  Duration startOf(Object? part) =>
      at + stagger * math.max(0, part == null ? 0 : parts.indexOf(part));

  Duration get end => at + length + stagger * math.max(0, parts.length - 1);

  Marked? get marked {
    for (final part in parts) {
      if (part is Marked) return part;
    }
    return null;
  }
}

/// One part of a screen in a change ([PhaseChange.runs]): it moves by [beat]
/// from [start] to [end] of the change's clock.
class PartRun {
  const PartRun(this.beat, this.start, this.end);

  final Beat beat;
  final double start;
  final double end;

  /// The same stretch starting no earlier than [floor].
  PartRun from(double floor) =>
      floor <= start ? this : PartRun(beat, floor, floor + end - start);

  /// How far through its own stretch it is at [clock], 0 to 1.
  double at(double clock) {
    if (end <= start) return clock >= end ? 1 : 0;
    return ((clock - start) / (end - start)).clamp(0, 1).toDouble();
  }
}

/// A card carried from the leaving screen's place tagged [from] to the
/// arriving screen's tagged [to] (`CardFlightFrom`, `CardFlightTo`). Several
/// carries to one place: the cards gather there; several from one: it is
/// dealt to each.
class Carry {
  const Carry(this.from, this.to);

  final Object from;
  final Object to;
}

/// The sky between the leaving and the arriving screen: drawn on the
/// change's one clock, 0 to 1, which holds where the change holds.
typedef ChangeSky =
    Widget Function(BuildContext context, Animation<double> clock);

/// One change of phase, declared once and played by the shell
/// (`SceneSwitcher` and `CardFlight` read it): what [stays], what is
/// carried ([carries]), and the [beats] of what leaves and lands, as offsets
/// on one clock of [lasts] (none: as long as its last beat). A [scene] is
/// the dusk's sheet, for the whole change. A [sky] is drawn between the two
/// screens, or, when parts fold ([folds]), under both.
///
/// - Parts: a change whose beats name parts ([parted]) moves each part a
///   screen marks on its own, in its own outline; the parts of one name in
///   one line move as one. The rest of the screen, its ground, fades by the
///   beat that names [ScreenPart.ground] ([groundRun]); a screen that marks
///   none is all ground, moved by the first beat of its kind that names
///   parts. A part or a ground no beat names stays as it is.
///
/// - Hold: the arriving screen's data not yet there, the change goes to
///   [holdAt] of its length on that screen's own frame, and finishes when
///   the data comes; refused, it runs back from where it is.
/// - Late: a phone that comes to the change [late] plays only its landing,
///   or past its end lands whole.
/// - Cut short: a touch on the arriving screen, or the next change, settles
///   it at once.
/// - Reduce motion: one crossfade of [reduced] to the settled screen (none,
///   a cut).
/// - [backwards]: the declaration played from its end to its start (the
///   leaving screen is the forward change's arriving one).
class PhaseChange {
  const PhaseChange(
    this.name, {
    this.scene,
    this.beats = const [Beat.land(length: Motion.settle)],
    this.carries = const [],
    this.stays = const [],
    this.sky,
    this.lasts,
    this.holdAt = 1,
    this.reduced = Duration.zero,
    this.backwards = false,
  });

  /// The change every change is unless declared: the arriving screen fades
  /// in over the leaving one, which stays whole.
  static const crossfade = PhaseChange('crossfade');

  /// Its name in the speed report and the no-added-wait measure.
  final String name;
  final SceneKind? scene;
  final List<Beat> beats;
  final List<Carry> carries;

  /// Parts drawn once, by the arriving screen, at rest from the first frame.
  final List<Object> stays;
  final ChangeSky? sky;
  final Duration? lasts;
  final double holdAt;
  final Duration reduced;
  final bool backwards;

  /// The same change played the other way: from the arriving screen back to
  /// the leaving one.
  PhaseChange get reversed => PhaseChange(
    name,
    scene: scene,
    beats: beats,
    carries: [for (final carry in carries) Carry(carry.to, carry.from)],
    stays: stays,
    sky: sky,
    lasts: lasts,
    holdAt: holdAt,
    reduced: reduced,
    backwards: !backwards,
  );

  Duration get length =>
      lasts ??
      beats.fold(
        scene == null ? Duration.zero : Motion.scene,
        (longest, beat) => beat.end > longest ? beat.end : longest,
      );

  /// Its screens' parts move each on its own stretch.
  bool get parted =>
      beats.any((beat) => beat.kind != BeatKind.carry && beat.parts.isNotEmpty);

  /// The sky is drawn under both screens: parts fold away to show it.
  bool get folds => beats.any((beat) => beat.move == PartMove.fold);

  /// How each part of a screen moves, its parts named [names] in their place
  /// top down (`[null]`: a screen that marks none, all ground): a stretch, or
  /// null for one that stays as it is. A part the change [stays] on leaves
  /// at once from the leaving screen and stays on the arriving one.
  List<PartRun?> runs(List<Object?> names, {required bool leaving}) {
    final kind = leaving ? BeatKind.leave : BeatKind.land;
    final mine = [
      for (final beat in beats)
        if (beat.kind == kind) beat,
    ];
    final whole = length.inMicroseconds;
    PartRun run(Beat beat, Duration start) => whole == 0
        ? PartRun(beat, 0, 0)
        : PartRun(
            beat,
            start.inMicroseconds / whole,
            (start + beat.length).inMicroseconds / whole,
          );
    if (names.length == 1 && names.single == null) {
      final beat =
          mine.where((beat) => beat.parts.isNotEmpty).firstOrNull ??
          mine.firstOrNull;
      return [if (beat == null) null else run(beat, beat.at)];
    }
    final named = {
      for (final beat in mine)
        for (final part in beat.parts)
          if (part is! Marked) part,
    };
    final rest = [
      for (final (i, name) in names.indexed)
        if (!named.contains(name) && !stays.contains(name)) i,
    ];
    final catchAll = mine.where((beat) => beat.marked != null).firstOrNull;
    final order = catchAll?.marked?.upward ?? false
        ? rest.reversed.toList()
        : rest;
    return [
      for (final (i, name) in names.indexed)
        if (stays.contains(name))
          leaving
              ? PartRun(const Beat.leave(length: Duration.zero), 0, 0)
              : null
        else if (mine.where((beat) => beat.parts.contains(name)).firstOrNull
            case final beat?)
          run(beat, beat.startOf(name))
        else if (catchAll != null)
          run(
            catchAll,
            catchAll.at +
                (catchAll.marked!.within == null
                        ? catchAll.stagger
                        : catchAll.marked!.within! ~/
                              math.max(1, rest.length)) *
                    order.indexOf(i),
          )
        else
          null,
    ];
  }

  /// How the ground of a screen that marks parts fades: the stretch of the
  /// beat of its kind that names [ScreenPart.ground], or null (it stays).
  PartRun? groundRun({required bool leaving}) {
    final kind = leaving ? BeatKind.leave : BeatKind.land;
    for (final beat in beats) {
      if (beat.kind != kind || !beat.parts.contains(ScreenPart.ground)) {
        continue;
      }
      final whole = length.inMicroseconds;
      if (whole == 0) return PartRun(beat, 0, 0);
      final start = beat.startOf(ScreenPart.ground);
      return PartRun(
        beat,
        start.inMicroseconds / whole,
        (start + beat.length).inMicroseconds / whole,
      );
    }
    return null;
  }

  /// Where the landing starts: a late phone plays from here. No land beat
  /// (a scene): the whole change is its landing.
  Duration get landsAt {
    Duration? first;
    for (final beat in beats) {
      if (beat.kind != BeatKind.land) continue;
      if (first == null || beat.at < first) first = beat.at;
    }
    return first ?? Duration.zero;
  }

  Beat? beat(BeatKind kind, [Object? part]) {
    for (final beat in beats) {
      if (beat.kind == kind && beat.moves(part)) return beat;
    }
    return null;
  }

  /// [beat]'s stretch of the change's clock for [part], on [Motion.curve].
  Curve span(Beat beat, [Object? part]) {
    final whole = length.inMicroseconds;
    if (whole == 0) return const Threshold(0);
    final start = beat.startOf(part).inMicroseconds / whole;
    final end = (beat.startOf(part) + beat.length).inMicroseconds / whole;
    return Interval(start, math.min(1, end), curve: Motion.curve);
  }

  double startOf(Beat beat, [Object? part]) {
    final whole = length.inMicroseconds;
    return whole == 0 ? 0 : beat.startOf(part).inMicroseconds / whole;
  }

  double endOf(Beat beat, [Object? part]) {
    final whole = length.inMicroseconds;
    if (whole == 0) return 0;
    return (beat.startOf(part) + beat.length).inMicroseconds / whole;
  }
}

/// Told to a screen in a change (`SceneSwitcher`): the change, its clock,
/// whether the screen is the forward change's leaving one, whether it is
/// the one shown now (takes touches), and the [roll] its parts are marked on.
class ChangeScope extends InheritedWidget {
  const ChangeScope({
    super.key,
    required this.change,
    required this.clock,
    required this.leaving,
    required this.live,
    this.roll,
    required super.child,
  });

  final PhaseChange? change;
  final Animation<double> clock;
  final bool leaving;
  final bool live;
  final PartRoll? roll;

  static ChangeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChangeScope>();

  @override
  bool updateShouldNotify(ChangeScope old) =>
      change != old.change ||
      clock != old.clock ||
      leaving != old.leaving ||
      live != old.live ||
      roll != old.roll;
}

/// A named part of a screen ([name]: the header, a card of a row, a tag,
/// the foot), a real thing with its own [outline] (none: the skin's
/// rounded corner), marked where it stands: a change whose beats name parts
/// moves it on its own by the beat that names it (`PartedScreen`), as its
/// face kept as it is drawn and its plain paper back in its outline; it
/// takes touches once it is at full ink and at rest. [child] is drawn on a
/// layer of its own, in a change or not, and is the same either way.
class ChangePart extends StatelessWidget {
  const ChangePart({
    super.key,
    required this.name,
    this.outline,
    required this.child,
  });

  final Object name;
  final ShapeBorder? outline;
  final Widget child;

  @override
  Widget build(BuildContext context) => PartMark(
    name: name,
    outline: outline,
    roll: ChangeScope.maybeOf(context)?.roll,
    child: RepaintBoundary(child: child),
  );
}
