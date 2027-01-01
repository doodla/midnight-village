import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../core/router/back_policy.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/faces/held_face.dart';
import '../../../../design_system/feel/foot_guard.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/face_down_card.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../lobby/domain/lobby_state.dart';
import 'card_frame.dart';
import 'table_changes.dart';

/// The deal as it will look from [table], with the app's own pieces, for
/// `EffectsAhead` to draw off the page: the night falling, the table's parts
/// folding, 04 standing up. The card is face down and nothing is dealt, so it
/// is the same whatever anyone will be.
class DealAhead extends StatefulWidget {
  const DealAhead({
    super.key,
    required this.clock,
    required this.table,
    required this.player,
  });

  final Animation<double> clock;
  final Widget table;

  /// One of the table, for the name tags under 04's button.
  final LobbyPlayer player;

  /// The moments that between them draw every effect of the deal: the table's
  /// parts half folded and nearly flat, the card as it starts to stand, and 04
  /// (`just deal-effects` tells which are missing). With reduce motion the
  /// deal is a cut: only 04 as it stands.
  static List<double> moments(BuildContext context) =>
      _cut(context) ? const [1] : const [.06, .08, .7, 1];

  static bool _cut(BuildContext context) =>
      Motion.within(context, Motion.nightfall) == Duration.zero;

  @override
  State<DealAhead> createState() => _DealAheadState();
}

class _DealAheadState extends State<DealAhead> {
  final _foot = FootGuard();
  final _pair = PartPair();

  @override
  void dispose() {
    _foot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final change = DealAhead._cut(context)
        ? null
        : TableChanges.nightfallOnWait;
    return BackMute(
      muted: true,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (change?.sky case final sky?) sky(context, widget.clock),
          if (change != null) _screen(change, widget.table, leaving: true),
          _screen(change, _YourCard(widget.player), leaving: false),
        ],
      ),
    );
  }

  Widget _screen(PhaseChange? change, Widget child, {required bool leaving}) =>
      RepaintBoundary(
        child: PartedScreen(
          change: change,
          clock: widget.clock,
          leaving: leaving,
          pair: _pair,
          child: FootGuardScope(guard: _foot, child: child),
        ),
      );
}

/// 04 as it comes: nothing known of it but its frame, its card face down, its
/// button and a name still to look.
class _YourCard extends StatelessWidget {
  const _YourCard(this.player);

  final LobbyPlayer player;

  @override
  Widget build(BuildContext context) => CardFrame(
    dress: Dress.paper,
    countdown: null,
    board: (context, room) => FaceDownCard(
      size: FaceDownSize.hero,
      cardWidth: math.min(room.maxWidth, HeldFace.maxWidth),
      cardHeight: room.maxHeight,
    ),
    actions: [
      PrimaryButton.locked(
        label: CardCopy.readyLocked,
        roomForDetail: true,
        onLockedTap: () {},
        size: ButtonSize.large,
      ),
      Center(
        child: NameTag(
          name: player.displayName,
          token: player.token,
          size: ReadingFloor.act,
          state: TagState.pending,
        ),
      ),
    ],
  );
}
