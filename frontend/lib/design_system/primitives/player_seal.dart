import 'package:flutter/widgets.dart';

import '../feel/press.dart';
import '../feel/press_paint.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'art_picture.dart';
import 'paper_piece.dart';
import 'seal_turn.dart';
import 'you_seal.dart';

/// A player at a stage the table waits on (04, 08, 09) as a seal, [size]
/// across in every [state], so nothing round it moves when one turns:
/// still to go, a disc of bone paper raised off the ground with their sigil
/// in its ink; done, the disc stamped to green wax in place ([SealTurn]);
/// gone, the disc torn and grey (`PaperParts.gonePaper`). It takes a
/// finger's room ([cell]) round it and settles under one ([Pressable]); a
/// tap on it calls [onTap] (the shelf shows the name, `PendingNames`); it
/// sends nothing. Plain (the server did not say who is pending), the disc
/// lies flat.
class PlayerSeal extends StatelessWidget {
  const PlayerSeal({
    super.key,
    required this.name,
    required this.token,
    this.state = TagState.plain,
    this.onTap,
  });

  final String name;

  /// The player's sigil; none drawn when this app does not know it.
  final TokenId? token;
  final TagState state;
  final VoidCallback? onTap;

  /// The disc and the wax, across.
  static const size = 32.0;

  /// The room a seal takes, both ways: what a finger takes.
  static const cell = Sizes.finger;

  /// The sigil's share of the paper disc's width.
  static const sigilShare = 0.7;

  @override
  Widget build(BuildContext context) => Semantics(
    label: name,
    button: onTap != null,
    onTap: onTap,
    excludeSemantics: true,
    child: Pressable(
      enabled: onTap != null,
      builder: (context, press, child) =>
          PressSettle(press: press, child: child!),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: cell,
          child: Center(
            child: SealTurn(
              sealed: state == TagState.done,
              token: token,
              size: size,
              child: _disc(context),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _disc(BuildContext context) {
    final skin = context.skin;
    final paper = context.dress.isPaper;
    final gone = state == TagState.gone;
    final ink = paper
        ? PaperPiece.inkOf(context, PaperPart.disc)
        : context.ground.text;
    final face = SizedBox.square(
      dimension: size,
      child: Center(
        child: SizedBox.square(
          dimension: size * sigilShare,
          child: token == null
              ? null
              : ColorFiltered(
                  colorFilter: WaxSeal.printed(ink),
                  child: ClipOval(child: ArtPicture(skin.art.token(token!))),
                ),
        ),
      ),
    );
    if (!paper) return face;
    return PaperPiece(
      part: PaperPart.disc,
      id: name,
      torn: gone,
      fill: gone ? skin.parts.gonePaper : null,
      lifted: state == TagState.pending,
      duration: Motion.within(context, Motion.settle),
      child: face,
    );
  }
}
