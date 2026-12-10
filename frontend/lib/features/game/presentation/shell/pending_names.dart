import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/skin/end_art.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/game_me.dart';

/// Who the look (04), the talk (08) or the vote (09) still waits on, the same
/// on every phone (`/me/`'s `progress.pending`, kept current by the
/// `progress` event), drawn on the players' own name tags ([NameTag.state]):
/// a player still to go is their tag, lifted, name and all; a player who is
/// done is a green seal alone, so the names left are what the eye finds. It
/// says nothing of what anyone chose. The table in seat order, the same on
/// every phone (on 04, [ordered] yours first, `TagsByButton`), as many to a
/// line as fit, centred, on as many lines as the names need. A practice
/// player is done at once (the server plays them). A player who left while
/// the table waited is a plum seal ([goneOf]).
///
/// Every tag on a screen is one [size]: full, or small where the screen
/// would not hold every name drawn at full ([sizeIn]).
///
/// The tags are the count: while they say it ([shows]) no count is drawn.
/// When the server did not say who is pending, the count says it and the
/// tags are not drawn ([always]: drawn plain). The row keeps ([keepsRoom])
/// the room every tag named would take at this width and text size, from the
/// first frame of the stage, so nothing above it moves as tags fold into
/// seals and the lines wrap again; the tags sit at the foot of that room,
/// against the button.
class PendingNames extends StatelessWidget {
  const PendingNames(
    this.me, {
    super.key,
    this.gone = const {},
    this.always = false,
    this.keepsRoom = true,
    this.size = TagSize.full,
  });

  final GameMe me;

  /// The players who left while the table waited ([goneOf]).
  final Set<int> gone;

  /// Drawn, plain, even when the server did not say who is pending (08's
  /// square, where the tags are the table).
  final bool always;

  /// Keeps the room every tag named would take. Off where what stands over
  /// the tags is a list from its top (09's rows): as tags fold, the list
  /// shows more of itself and nothing in it moves.
  final bool keepsRoom;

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

  /// The tags' order: the table in seat order; with [yoursFirst], this
  /// phone's own first (04, where yours is what Ready just sealed).
  static List<NightSeat> ordered(GameMe me, {bool yoursFirst = false}) => [
    if (yoursFirst) ...me.seats.where((s) => s.id == me.playerId),
    ...me.seats.where((s) => !yoursFirst || s.id != me.playerId),
  ];

  /// The room every tag named takes in [width] at [size], its names in
  /// [style], at [scaler].
  static double roomFor(
    GameMe me,
    double width,
    TextStyle style,
    TextScaler scaler, {
    TagSize size = TagSize.full,
  }) {
    return linesOf(
      [
        for (final seat in me.seats)
          NameTag.widthOf(seat.name, style, scaler, size: size),
      ],
      width,
      NameTag.heightOf(style, scaler, size: size),
      size.gap,
    );
  }

  /// The height tags of [widths], each [height] tall, take wrapped across
  /// [width] with [gap] between them and between their lines.
  static double linesOf(
    List<double> widths,
    double width,
    double height,
    double gap,
  ) {
    if (widths.isEmpty) return 0;
    var lines = 1;
    var line = 0.0;
    for (final wide in widths) {
      final tag = math.min(wide, width);
      if (line > 0 && line + gap + tag > width) {
        lines += 1;
        line = 0;
      }
      line += (line > 0 ? gap : 0) + tag;
    }
    return lines * height + (lines - 1) * gap;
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

  /// The least the board of 08 or 09 takes on this phone: the board, and
  /// under it the tags every name drawn at [size] would take; on a phone too
  /// short for both the band and board scroll together, the cobbles under
  /// them still.
  /// [beside] is the board's least with 08's night order ([rail] wide) at
  /// its least: the less of the order beside the deck with the tags across
  /// the whole width under both, or the order beside the deck and the tags,
  /// which wrap in the room it leaves.
  static double leastBody(
    BuildContext context,
    GameMe me, {
    required TagSize size,
    bool always = false,
    double beside = 0,
    double rail = 0,
  }) {
    final parts = context.skin.parts;
    final across =
        MediaQuery.sizeOf(context).width -
        SliceArt.frame.ends.horizontal -
        2 * Space.sm;
    final board = MediaQuery.textScalerOf(
      context,
    ).scale(parts.squareLeastBesideTags);
    double tags(double width) =>
        roomAcross(context, me, width, size: size, always: always);
    if (rail == 0) return math.max(board + tags(across), beside);
    return math.min(
      math.max(board, beside) + Space.sm + tags(across),
      math.max(board + tags(across - rail), beside),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!shows(me) && !always) return const SizedBox.shrink();
    final tags = Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: size.gap,
      runSpacing: size.gap,
      children: [
        for (final seat in me.seats)
          NameTag(
            key: ValueKey(seat.id),
            name: seat.name,
            token: seat.token,
            you: seat.id == me.playerId,
            state: stateOf(me, seat.id, gone: gone),
            size: size,
          ),
      ],
    );
    if (!keepsRoom) return tags;
    return LayoutBuilder(
      builder: (context, room) => SizedBox(
        height: roomFor(
          me,
          room.maxWidth,
          size.styleOf(context.skin.typography),
          MediaQuery.textScalerOf(context),
          size: size,
        ),
        child: Align(alignment: Alignment.bottomCenter, child: tags),
      ),
    );
  }
}
