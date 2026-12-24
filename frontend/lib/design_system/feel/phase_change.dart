import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import 'part_mark.dart';

export 'part_mark.dart' show PartRoll;
export 'parted_screen.dart'
    show PartLook, PartPair, PartedScreen, RenderPartedScreen;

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

  /// The words on the button in a [foot] (`PrimaryButton`): drawn apart from
  /// its paper, so the paper can change shape while its words change.
  static const words = #words;
  static const tag = #tag;
  static const note = #note;

  /// The words on the banner's paper ([header]), the night order and the held
  /// night beside the deck, and a board's cards where they scroll: a part of
  /// its own only while what holds it stands ([ChangePart.standing]).
  static const title = #title;
  static const rail = #rail;
  static const story = #story;
  static const cards = #cards;

  /// What a screen draws that no other part holds (`ScreenFrame` marks it).
  static const body = #body;

  /// A screen's paper and light: faded in its own paint, never a layer.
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
/// screen marks (`ChangePart`), or [Marked]. A part that [reshape]s is seen
/// as one thing with the other screen's one part of its name, over
/// [Motion.reshape]: both are drawn in one outline going from the leaving
/// one's to the arriving one's, the arriving one fading in over the leaving
/// one, which then goes. An arriving part laid out after its start comes in
/// as declared, in its own outline, and the leaving one goes as declared.
class Beat {
  const Beat.leave({
    this.at = Duration.zero,
    required this.length,
    this.parts = const [],
    this.stagger = Duration.zero,
    this.move = PartMove.fade,
    this.curve = Motion.curve,
    this.reshape = false,
  }) : kind = BeatKind.leave;

  const Beat.carry({this.at = Duration.zero, required this.length})
    : kind = BeatKind.carry,
      parts = const [],
      stagger = Duration.zero,
      move = PartMove.stay,
      curve = Motion.curve,
      reshape = false;

  const Beat.land({
    this.at = Duration.zero,
    required this.length,
    this.parts = const [],
    this.stagger = Duration.zero,
    this.move = PartMove.fade,
    this.curve = Motion.curve,
    this.reshape = false,
  }) : kind = BeatKind.land;

  final BeatKind kind;
  final Duration at;
  final Duration length;
  final List<Object> parts;
  final Duration stagger;
  final PartMove move;
  final Curve curve;
  final bool reshape;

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
/// change's one clock, 0 to 1.
typedef ChangeSky =
    Widget Function(BuildContext context, Animation<double> clock);

/// One change of phase, declared once and played by the shell
/// (`SceneSwitcher` and `CardFlight` read it): what [stays], what is
/// carried ([carries]), and the [beats] of what leaves and lands, as offsets
/// on one clock of [lasts] (none: as long as its last beat). A [sky] is
/// drawn between the two screens, or, when parts fold ([folds]), under both.
///
/// - Parts: a change whose beats name parts ([parted]) moves each part a
///   screen marks on its own, in its own outline; the parts of one name in
///   one line move as one. The rest of the screen, its ground, fades by the
///   beat that names [ScreenPart.ground] ([groundRun]); a screen that marks
///   none is all ground, moved by the first beat of its kind that names
///   parts. A part or a ground no beat names stays as it is.
///
/// - Standing: [stands] names the parts both screens have in the same place
///   (the board, the banner): the change moves what is on them and never
///   them, and hands their pieces on (`Stays`) once the leaving screen has
///   gone. A change that can be played so names that form in
///   [standing]; it is played when the arriving screen was made ahead and
///   those parts are where they were, and this one as it is otherwise.
///
/// - The arriving screen's data not yet there: the change lands on that
///   screen's own frame, waiting; refused, it runs back from where it is.
/// - Late: a phone that comes to the change [late] plays only its landing,
///   or past its end lands whole.
/// - Cut short: a touch on the arriving screen, or the next change, settles
///   it at once; the touch is the press of what it lands on.
/// - Reduce motion: a cut.
/// - [backwards]: the declaration played from its end to its start (the
///   leaving screen is the forward change's arriving one).
class PhaseChange {
  const PhaseChange(
    this.name, {
    this.beats = const [Beat.land(length: Motion.settle)],
    this.carries = const [],
    this.stays = const [],
    this.stands = const [],
    this.standing,
    this.sky,
    this.lasts,
    this.backwards = false,
  });

  /// The change every change is unless declared: the arriving screen fades
  /// in over the leaving one, which stays whole.
  static const crossfade = PhaseChange('crossfade');

  /// Its name in the speed report and the no-added-wait measure.
  final String name;
  final List<Beat> beats;
  final List<Carry> carries;

  /// Parts drawn once, by the arriving screen, at rest from the first frame.
  final List<Object> stays;

  /// Parts both screens have, which stand through it.
  final List<Object> stands;

  /// This change with what both screens have left standing.
  final PhaseChange? standing;
  final ChangeSky? sky;
  final Duration? lasts;
  final bool backwards;

  /// The same change played the other way: from the arriving screen back to
  /// the leaving one.
  PhaseChange get reversed => PhaseChange(
    name,
    beats: beats,
    carries: [for (final carry in carries) Carry(carry.to, carry.from)],
    stays: stays,
    stands: stands,
    standing: standing?.reversed,
    sky: sky,
    lasts: lasts,
    backwards: !backwards,
  );

  Duration get length =>
      lasts ??
      beats.fold(
        Duration.zero,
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
        if (!named.contains(name) &&
            !stays.contains(name) &&
            !stands.contains(name))
          i,
    ];
    final catchAll = mine.where((beat) => beat.marked != null).firstOrNull;
    final order = catchAll?.marked?.upward ?? false
        ? rest.reversed.toList()
        : rest;
    return [
      for (final (i, name) in names.indexed)
        if (stands.contains(name))
          null
        else if (stays.contains(name))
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

  /// Where the landing starts: a late phone plays from here. No land beat:
  /// the whole change is its landing.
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

/// What a screen reads of its [ChangeScope]: told again only when that
/// changes.
enum ChangeAspect { roll, ground }

/// Told to a screen in a change (`SceneSwitcher`): the change, its clock,
/// whether the screen is the forward change's leaving one, and the [roll]
/// its parts are marked on.
class ChangeScope extends InheritedModel<ChangeAspect> {
  const ChangeScope({
    super.key,
    required this.change,
    required this.clock,
    required this.leaving,
    this.roll,
    required super.child,
  });

  final PhaseChange? change;
  final Animation<double> clock;
  final bool leaving;
  final PartRoll? roll;

  static ChangeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChangeScope>();

  /// The roll alone: a change starting or ending builds nothing again.
  static PartRoll? rollOf(BuildContext context) =>
      InheritedModel.inheritFrom<ChangeScope>(
        context,
        aspect: ChangeAspect.roll,
      )?.roll;

  /// [ground] alone: a change that leaves it as it is builds nothing again.
  static Animation<double>? groundOf(BuildContext context) =>
      InheritedModel.inheritFrom<ChangeScope>(
        context,
        aspect: ChangeAspect.ground,
      )?.ground;

  PartRun? get _groundRun {
    final change = this.change;
    if (change == null || !change.parted) return null;
    return change.groundRun(leaving: leaving);
  }

  /// How much of the screen's ground ([ScreenPart.ground]) is drawn now;
  /// null: all of it.
  Animation<double>? get ground {
    final run = _groundRun;
    return run == null ? null : clock.drive(_GroundInk(run, leaving));
  }

  @override
  bool updateShouldNotify(ChangeScope old) =>
      change != old.change ||
      clock != old.clock ||
      leaving != old.leaving ||
      roll != old.roll;

  @override
  bool updateShouldNotifyDependent(
    ChangeScope old,
    Set<ChangeAspect> dependencies,
  ) =>
      dependencies.contains(ChangeAspect.roll) && roll != old.roll ||
      dependencies.contains(ChangeAspect.ground) &&
          (_groundRun != null || old._groundRun != null) &&
          (change != old.change ||
              clock != old.clock ||
              leaving != old.leaving);
}

class _GroundInk extends Animatable<double> {
  const _GroundInk(this.run, this.leaving);

  final PartRun run;
  final bool leaving;

  @override
  double transform(double t) {
    final e = run.beat.curve.transform(run.at(t));
    return leaving ? 1 - e : e;
  }
}

/// A named part of a screen ([name]: the header, the board, a card of a
/// row, a tag, the foot), marked where it stands: a change whose beats name
/// parts moves it by the beat that names it (`PartedScreen`), its face kept
/// as drawn and turned on its hinge. A part inside another (a card on the
/// board) moves on its own, and its face is drawn without it. [child] is
/// drawn on a layer of its own, in a change or not, the same either way.
class ChangePart extends StatelessWidget {
  const ChangePart({super.key, required this.name, required this.child})
    : standing = false;

  /// A part only in a change that leaves what holds it standing
  /// ([PhaseChange.stands]); in any other it goes with its holder.
  const ChangePart.standing({
    super.key,
    required this.name,
    required this.child,
  }) : standing = true;

  final Object name;
  final bool standing;
  final Widget child;

  /// The name of the innermost part [context] is in, or null.
  static Object? within(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_Within>()?.name;

  @override
  Widget build(BuildContext context) => PartMark(
    name: name,
    standing: standing,
    roll: ChangeScope.rollOf(context),
    child: RepaintBoundary(
      child: _Within(name: name, child: child),
    ),
  );
}

class _Within extends InheritedWidget {
  const _Within({required this.name, required super.child});

  final Object name;

  @override
  bool updateShouldNotify(_Within old) => name != old.name;
}
