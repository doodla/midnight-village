import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';

/// The two scene changes of the game, the moments every phone at a table
/// shares. A scene is made of nothing but the two screens and a paper edge.
enum SceneKind {
  /// The deal to the night: the night comes down. The card's screen, a sheet
  /// of paper, is lowered over the table's from above on a lip and its
  /// shadow while the table dims; its own header picture comes down further
  /// than the sheet, so the moon arrives last.
  dusk,

  /// The night to the talk: the day breaks. The night sheet sinks away down
  /// the screen on its lip; the talk, whole and live underneath, has its own
  /// header rise from below into its window, the sun with it, while the text
  /// under it does not move.
  dawn,
}

/// How a part of a screen comes in or goes out in its beat.
enum PartMove {
  /// It does not move: it is there, or gone, for the whole beat.
  stay,

  /// It fades in, or out.
  fade,

  /// It folds up into place about its bottom edge, or folds down flat away
  /// from it (a plain perspective turn).
  fold,
}

enum BeatKind { leave, carry, land }

/// One step of a change: the leaving screen's [parts] going ([BeatKind.leave]),
/// the carried cards flying ([BeatKind.carry]), or the arriving screen's
/// [parts] coming in ([BeatKind.land]). It starts [at] into the change and
/// lasts [length]; each part after the first starts [stagger] after the one
/// before. No parts: the whole screen.
class Beat {
  const Beat.leave({
    this.at = Duration.zero,
    required this.length,
    this.parts = const [],
    this.stagger = Duration.zero,
    this.move = PartMove.fade,
  }) : kind = BeatKind.leave;

  const Beat.carry({this.at = Duration.zero, required this.length})
    : kind = BeatKind.carry,
      parts = const [],
      stagger = Duration.zero,
      move = PartMove.stay;

  const Beat.land({
    this.at = Duration.zero,
    required this.length,
    this.parts = const [],
    this.stagger = Duration.zero,
    this.move = PartMove.fade,
  }) : kind = BeatKind.land;

  final BeatKind kind;
  final Duration at;
  final Duration length;
  final List<Object> parts;
  final Duration stagger;
  final PartMove move;

  bool moves(Object? part) =>
      parts.isEmpty ? part == null : part != null && parts.contains(part);

  Duration startOf(Object? part) =>
      at + stagger * math.max(0, part == null ? 0 : parts.indexOf(part));

  Duration get end => at + length + stagger * math.max(0, parts.length - 1);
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
/// on one clock. A [scene] is the dusk's or the dawn's sheet, for the whole
/// change.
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
    holdAt: holdAt,
    reduced: reduced,
    backwards: !backwards,
  );

  Duration get length => beats.fold(
    scene == null ? Duration.zero : Motion.scene,
    (longest, beat) => beat.end > longest ? beat.end : longest,
  );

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
/// whether the screen is the forward change's leaving one, and whether it
/// is the one shown now (takes touches).
class ChangeScope extends InheritedWidget {
  const ChangeScope({
    super.key,
    required this.change,
    required this.clock,
    required this.leaving,
    required this.live,
    required super.child,
  });

  final PhaseChange? change;
  final Animation<double> clock;
  final bool leaving;
  final bool live;

  static ChangeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChangeScope>();

  @override
  bool updateShouldNotify(ChangeScope old) =>
      change != old.change ||
      clock != old.clock ||
      leaving != old.leaving ||
      live != old.live;
}

/// A named part of a screen ([name]: the header, the board, the foot), moved
/// by the beat of a change that names it: it comes in or goes out on its own
/// stretch of the change's clock, where it will rest; its screen takes
/// touches once every part is at full ink. At rest, or named by no beat:
/// [child] as it is.
/// Always the same widgets around [child], moving or not, so a touch that
/// settles the change still reaches what it went down on.
class ChangePart extends StatelessWidget {
  const ChangePart({super.key, required this.name, required this.child});

  final Object name;
  final Widget child;

  /// How far a folded part leans back: how deep the perspective is.
  static const _depth = 0.0015;

  @override
  Widget build(BuildContext context) {
    final scope = ChangeScope.maybeOf(context);
    final change = scope?.change;
    final kind = scope?.leaving ?? false ? BeatKind.leave : BeatKind.land;
    final beat = change?.beat(kind, name);
    final stays = change?.stays.contains(name) ?? false;
    return AnimatedBuilder(
      animation: beat == null || scope == null
          ? kAlwaysCompleteAnimation
          : scope.clock,
      child: child,
      builder: (context, child) {
        var shown = 1.0;
        var live = true;
        var move = PartMove.stay;
        if (scope != null && change != null && stays && scope.leaving) {
          shown = 0;
        } else if (scope != null && change != null && beat != null) {
          final t = change.span(beat, name).transform(scope.clock.value);
          shown = scope.leaving ? 1 - t : t;
          live =
              scope.live &&
              (scope.leaving
                  ? scope.clock.value < change.endOf(beat, name)
                  : scope.clock.value >= change.startOf(beat, name));
          move = beat.move;
        }
        final turn = move == PartMove.fold
            ? (1 - shown) * (scope!.leaving ? -1 : 1) * math.pi / 2
            : 0.0;
        return Visibility.maintain(
          visible: move != PartMove.stay || shown > 0,
          child: Transform(
            alignment: Alignment.bottomCenter,
            transformHitTests: false,
            transform: turn == 0
                ? Matrix4.identity()
                : (Matrix4.identity()
                    ..setEntry(3, 2, _depth)
                    ..rotateX(turn)),
            child: Opacity(
              opacity: move == PartMove.fade ? shown : 1,
              child: IgnorePointer(ignoring: !live, child: child),
            ),
          ),
        );
      },
    );
  }
}
