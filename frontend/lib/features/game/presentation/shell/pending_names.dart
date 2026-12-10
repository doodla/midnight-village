import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/game_me.dart';

/// Who the look (04) or the talk (08) still waits on, the same on every
/// phone (`/me/`'s `progress.pending`, kept current by the `progress` event),
/// drawn on the players' own name tags ([NameTag.state]): a player still to go
/// is their tag, lifted, name and all; a player who is done, you too, is a
/// green seal alone ([NameTag]). It says
/// nothing of what anyone chose. The table in seat order, the same on every
/// phone, as many to a line as fit, centred, on as many lines as the names
/// need, on the shelf right over the screen's one button ([TagShelf]). A
/// practice player is done at once (the server plays them). A player who
/// left while the table waited is their tag torn and grey ([goneOf]).
///
/// Every tag on a screen is one [size]: full, or small where the screen
/// would not hold every name drawn at full ([sizeIn]).
///
/// The tags are the count: while they say it ([shows]) no count is drawn.
/// When the server did not say who is pending, the count says it and the
/// tags are not drawn ([always]: drawn plain). They keep the room every tag
/// named takes at this width and text size, from the first frame of the
/// stage, the last line at its foot against the button, so nothing on the
/// screen moves as tags fold into seals: the tags after a fold slide to
/// their new places, along the line and up from the next, each tag keeping
/// its own width while it turns. Yours folds in its place, which keeps your
/// tag's room, so the rows fall the same on every phone at the table,
/// whoever is holding it. A new width,
/// text size or tag size lays the tags out afresh, in their places at once.
class PendingNames extends StatelessWidget {
  const PendingNames(
    this.me, {
    super.key,
    this.gone = const {},
    this.always = false,
    this.size = TagSize.full,
  });

  final GameMe me;

  /// The players who left while the table waited ([goneOf]).
  final Set<int> gone;

  /// Drawn, plain, even when the server did not say who is pending (08's
  /// square, where the tags are the table).
  final bool always;

  final TagSize size;

  /// Whether the tags say who is done: the server said who is pending.
  static bool shows(GameMe me) => me.progress?.pending != null;

  /// Where the player in [seat] is: plain while the tags do not say it.
  static TagState stateOf(GameMe me, int seat, {Set<int> gone = const {}}) {
    final pending = me.progress?.pending;
    if (pending == null) return TagState.plain;
    if (pending.contains(seat)) return TagState.pending;
    return gone.contains(seat) ? TagState.gone : TagState.done;
  }

  /// The players who left while the table waited: the server counts a phone
  /// gone past its grace out of `needed` and off `pending`, without saying
  /// whose; this phone saw who dropped (`player_presence`). A player off
  /// `pending` whose phone dropped is gone when no more of them dropped than
  /// the count says left; otherwise (a phone asleep after its tap) none is.
  static Set<int> goneOf(GameMe me, Map<int, bool> presence) {
    final progress = me.progress;
    final pending = progress?.pending;
    if (progress == null || pending == null) return const {};
    final left = me.seats.length - progress.needed;
    if (left <= 0) return const {};
    final away = {
      for (final seat in me.seats)
        if (presence[seat.id] == false &&
            seat.id != me.playerId &&
            !pending.contains(seat.id) &&
            !me.practiceIds.contains(seat.id))
          seat.id,
    };
    return away.length <= left ? away : const {};
  }

  /// The room every tag named takes in [width] at [size], its names in
  /// [style], at [scaler].
  static double roomFor(
    GameMe me,
    double width,
    TextStyle style,
    TextScaler scaler, {
    TagSize size = TagSize.full,
  }) {
    final lines = linesOf(
      [
        for (final seat in me.seats)
          math.min(
            NameTag.widthOf(seat.name, style, scaler, size: size),
            width,
          ),
      ],
      width,
      size.gap,
    );
    if (lines.isEmpty) return 0;
    final tall = NameTag.heightOf(style, scaler, size: size);
    return lines.length * tall + (lines.length - 1) * size.down;
  }

  /// [widths] wrapped across [width] with [gap] between them: the indexes on
  /// each line.
  static List<List<int>> linesOf(
    List<double> widths,
    double width,
    double gap,
  ) {
    final lines = <List<int>>[];
    var line = 0.0;
    for (final (i, wide) in widths.indexed) {
      if (lines.isEmpty || line + gap + wide > width) {
        lines.add([i]);
        line = wide;
      } else {
        lines.last.add(i);
        line += gap + wide;
      }
    }
    return lines;
  }

  /// The tags' one size on a screen whose body is [body] tall, where
  /// [leastAt] is the least the body takes with every name drawn at a size:
  /// full where that fits, small where it does not (a short phone, a large
  /// text). It counts every name, so it holds for the whole stage.
  static TagSize sizeIn(double body, double Function(TagSize) leastAt) =>
      leastAt(TagSize.full) <= body ? TagSize.full : TagSize.small;

  /// The height the tags every name drawn at [size] would take across
  /// [width] on this phone; none where they are not drawn.
  static double roomAcross(
    BuildContext context,
    GameMe me,
    double width, {
    required TagSize size,
    bool always = false,
  }) {
    if (!shows(me) && !always) return 0;
    return roomFor(
      me,
      width,
      size.styleOf(context.skin.typography),
      MediaQuery.textScalerOf(context),
      size: size,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!shows(me) && !always) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, room) {
        final width = room.maxWidth;
        final style = size.styleOf(context.skin.typography);
        final scaler = MediaQuery.textScalerOf(context);
        final tall = NameTag.heightOf(style, scaler, size: size);
        final seats = me.seats;
        final states = [
          for (final seat in seats) stateOf(me, seat.id, gone: gone),
        ];
        final widths = [
          for (final (i, seat) in seats.indexed)
            math.min(
              NameTag.widthOf(
                seat.name,
                style,
                scaler,
                state: seat.id == me.playerId ? TagState.plain : states[i],
                size: size,
              ),
              width,
            ),
        ];
        final lines = linesOf(widths, width, size.gap);
        final whole = roomFor(me, width, style, scaler, size: size);
        final drawn = lines.length * (tall + size.down) - size.down;
        final duration = Motion.within(context, Motion.settle);
        final tags = <Widget>[];
        for (final (row, line) in lines.indexed) {
          final across =
              line.fold(0.0, (sum, i) => sum + widths[i]) +
              (line.length - 1) * size.gap;
          var left = (width - across) / 2;
          for (final i in line) {
            final seat = seats[i];
            final tag = NameTag(
              name: seat.name,
              token: seat.token,
              you: seat.id == me.playerId,
              state: states[i],
              size: size,
            );
            tags.add(
              AnimatedPositioned(
                key: ValueKey(seat.id),
                duration: duration,
                curve: Motion.curve,
                left: left,
                top: whole - drawn + row * (tall + size.down),
                width: widths[i],
                height: tall,
                child: OverflowBox(minWidth: 0, maxWidth: width, child: tag),
              ),
            );
            left += widths[i] + size.gap;
          }
        }
        return SizedBox(
          width: width,
          height: whole,
          child: Stack(
            key: ValueKey((width, scaler, size)),
            clipBehavior: Clip.none,
            children: tags,
          ),
        );
      },
    );
  }
}
