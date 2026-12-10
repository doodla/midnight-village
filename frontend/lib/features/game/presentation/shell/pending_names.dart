import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../design_system/skin/skin.dart';

import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../domain/game_me.dart';

/// Who the look (04), the talk (08) or the vote (09) still waits on, the same
/// on every phone (`/me/`'s `progress.pending`, kept current by the
/// `progress` event), drawn on the players' own name tags ([NameTag.sealed]):
/// a player who is done has their tag sealed with green wax, one still to go
/// stands raised. It says nothing of what anyone chose. On 08 the square's own
/// tags carry it ([sealedOf]); on 04 and 09 this is a row of every player's
/// tag, in seat order, as many to a line as fit, centred.
///
/// The tags are the count: while they say it ([shows]) the button does not.
/// Until someone other than this phone's player is done, or when the server
/// did not say who is pending, the tags are drawn plain and the count on the
/// button says it. A practice player is never named as pending, so their tag
/// is always plain. The row is every player's tag whatever their state, a
/// tag the same size sealed, raised or plain, so it keeps one room all
/// through the stage and nothing above or beside it moves; [instead] stands
/// in that room while [insteadShows] (04's button and pips), the room as
/// tall as the taller of the two. The row is at most [maxLines] lines of
/// named tags, so the card or the vote rows keep their room: where the
/// table's names need more at this width and text size, every tag is its
/// mark alone ([NameTag.named]), decided by the seats and never by who is
/// done, set closer where that keeps them to one line.
class PendingNames extends StatelessWidget {
  const PendingNames(
    this.me, {
    super.key,
    this.instead,
    this.insteadShows = false,
    this.maxLines = 2,
  });

  final GameMe me;
  final Widget? instead;
  final bool insteadShows;
  final int maxLines;

  /// Whether the tags say who is done: the server said who is pending, and
  /// someone other than this phone's player is done (everyone, once the
  /// stage is over).
  static bool shows(GameMe me) => switch (me.progress?.pending) {
    final pending? =>
      me.progress!.done > (pending.contains(me.playerId) ? 0 : 1),
    null => false,
  };

  /// The tag of the player in [seat]: sealed (true), still to go (false), or
  /// plain (null) while the tags do not say it or for a practice player.
  static bool? sealedOf(GameMe me, int seat) {
    if (!shows(me) || me.practiceIds.contains(seat)) return null;
    return !me.progress!.pending!.contains(seat);
  }

  /// Whether every seat's named tag fits in [maxLines] lines of [width].
  static bool namesFit(
    GameMe me,
    double width,
    TextStyle style,
    TextScaler scaler,
    int maxLines,
  ) {
    var lines = 1;
    var line = 0.0;
    for (final seat in me.seats) {
      final tag = math.min(NameTag.widthOf(seat.name, style, scaler), width);
      if (line > 0 && line + Space.xs + tag > width) {
        lines += 1;
        line = 0;
      }
      line += (line > 0 ? Space.xs : 0) + tag;
    }
    return lines <= maxLines;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final named = namesFit(
        me,
        room.maxWidth,
        context.skin.typography.name,
        MediaQuery.textScalerOf(context),
        maxLines,
      );
      final seats = me.seats.length;
      final tags = Wrap(
        alignment: WrapAlignment.center,
        spacing: named || seats < 2
            ? Space.xs
            : ((room.maxWidth - seats * NameTag.bare) / (seats - 1)).clamp(
                0,
                Space.xs,
              ),
        runSpacing: Space.xs,
        children: [
          for (final seat in me.seats)
            NameTag(
              name: seat.name,
              token: seat.token,
              you: seat.id == me.playerId,
              sealed: sealedOf(me, seat.id),
              named: named,
            ),
        ],
      );
      final instead = this.instead;
      if (instead == null) return tags;
      return Stack(
        alignment: Alignment.center,
        children: [_shown(!insteadShows, tags), _shown(insteadShows, instead)],
      );
    },
  );

  static Widget _shown(bool visible, Widget child) => Visibility(
    visible: visible,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: child,
  );
}
