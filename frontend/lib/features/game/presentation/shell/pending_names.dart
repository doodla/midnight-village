import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/player_seal.dart';
import '../../../../design_system/primitives/seal_turn.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/game_me.dart';

/// Who the look (04), the talk (08) or the vote (09) still waits on, the
/// same on every phone (`/me/`'s `progress.pending`, kept current by the
/// `progress` event): every player a seal ([PlayerSeal], one size in every
/// state), in seat order, on the shelf right over the screen's one button
/// (`TagShelf`, `SquareFoot`). A player still to go is a raised paper disc
/// with their sigil; a player who is done, you too, is stamped to green
/// wax in place; a player who left while the table waited is the disc torn
/// and grey ([goneOf]). It says nothing of what anyone chose. A practice
/// player is done at once (the server plays them).
///
/// A tap on a seal shows that player's name over it ([NameTag], "left"
/// after it for a player who left) for [Motion.glance], or until the next
/// tap; one at a time. It sends nothing.
///
/// As many seals to a line as fit, the lines as even as they can be,
/// centred. The seals are the count: while they say it ([shows]) no count is
/// drawn. When the server did not say who is pending, the count says it and
/// the seals are not drawn ([always]: drawn plain). Their room is set by the
/// number of players and the width alone ([roomFor]), so it is the same from
/// the first frame of the stage to the last and nothing on the screen moves
/// as seals turn.
class PendingNames extends StatefulWidget {
  const PendingNames(
    this.me, {
    super.key,
    this.gone = const {},
    this.always = false,
  });

  final GameMe me;

  /// The players who left while the table waited ([goneOf]).
  final Set<int> gone;

  /// Drawn, plain, even when the server did not say who is pending (08's
  /// square, where the seals are the table).
  final bool always;

  /// Whether the seals say who is done: the server said who is pending.
  static bool shows(GameMe me) => me.progress?.pending != null;

  /// Where the player in [seat] is: plain while the seals do not say it.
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

  /// The lines [count] seals take across [width]: how many on each, as
  /// even as they can be.
  static List<int> linesOf(int count, double width) {
    if (count == 0) return const [];
    final most = math.max(1, (width / PlayerSeal.cell).floor());
    final lines = (count / most).ceil();
    return [
      for (var i = 0; i < lines; i++)
        (count * (i + 1) / lines).ceil() - (count * i / lines).ceil(),
    ];
  }

  /// The room [count] seals take across [width].
  static double roomFor(int count, double width) =>
      linesOf(count, width).length * PlayerSeal.cell;

  @override
  State<PendingNames> createState() => _PendingNamesState();
}

class _PendingNamesState extends State<PendingNames> {
  final _pop = OverlayPortalController();
  final _link = LayerLink();
  int? _shown;
  Timer? _timer;

  void _tap(int seat) {
    _timer?.cancel();
    _timer = Timer(Motion.glance, _hide);
    setState(() => _shown = seat);
    _pop.show();
  }

  void _hide() {
    _timer?.cancel();
    _timer = null;
    if (_shown == null || !mounted) return;
    _pop.hide();
    setState(() => _shown = null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    if (!PendingNames.shows(me) && !widget.always) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (context, room) {
        final width = room.maxWidth;
        final seats = me.seats;
        final lines = PendingNames.linesOf(seats.length, width);
        final places = <int, Offset>{};
        final seals = <Widget>[];
        var i = 0;
        for (final (row, count) in lines.indexed) {
          final left = (width - count * PlayerSeal.cell) / 2;
          for (var k = 0; k < count; k++, i++) {
            final seat = seats[i];
            final at = Offset(
              left + k * PlayerSeal.cell,
              row * PlayerSeal.cell,
            );
            places[seat.id] = at;
            seals.add(
              Positioned(
                key: ValueKey(seat.id),
                left: at.dx,
                top: at.dy,
                child: PlayerSeal(
                  name: seat.name,
                  token: seat.token,
                  state: PendingNames.stateOf(me, seat.id, gone: widget.gone),
                  onTap: () => _tap(seat.id),
                ),
              ),
            );
          }
        }
        return TapRegion(
          onTapOutside: (_) => _hide(),
          child: OverlayPortal(
            controller: _pop,
            overlayChildBuilder: (context) => _popUp(context, width, places),
            child: CompositedTransformTarget(
              link: _link,
              child: SizedBox(
                width: width,
                height: lines.length * PlayerSeal.cell,
                child: Stack(clipBehavior: Clip.none, children: seals),
              ),
            ),
          ),
        );
      },
    );
  }

  /// The name of the seal last tapped, over it, inside the shelf's [width].
  Widget _popUp(BuildContext context, double width, Map<int, Offset> places) {
    final seat = widget.me.seats.where((s) => s.id == _shown).firstOrNull;
    final at = places[_shown];
    if (seat == null || at == null) return const SizedBox.shrink();
    final gone =
        PendingNames.stateOf(widget.me, seat.id, gone: widget.gone) ==
        TagState.gone;
    final type = context.skin.typography;
    final scaler = MediaQuery.textScalerOf(context);
    final wide = math.min(
      NameTag.widthOf(
        seat.name,
        type.name,
        scaler,
        gone: gone,
        note: type.caption,
      ),
      width,
    );
    final tall = NameTag.heightOf(type.name, scaler);
    final centre = at.dx + PlayerSeal.cell / 2;
    final over = at.dy + (PlayerSeal.cell - PlayerSeal.size) / 2 - Space.xs;
    return Align(
      alignment: Alignment.topLeft,
      child: CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        offset: Offset(
          (centre - wide / 2).clamp(0.0, width - wide),
          over - tall,
        ),
        child: IgnorePointer(
          child: SizedBox(
            width: wide,
            height: tall,
            child: NameTag(name: seat.name, token: seat.token, gone: gone),
          ),
        ),
      ),
    );
  }
}
