import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'art_picture.dart';
import 'fit_line.dart';
import 'paper_piece.dart';
import 'you_seal.dart';

/// Where a player is in a stage the table waits on (04, 08, 09).
enum TagState {
  /// No stage waits, or the server did not say who is done: the tag at rest.
  plain,

  /// Still to go: the tag lifted, the eye goes to it.
  pending,

  /// Done: the green seal alone.
  done,

  /// Left the table while it waited: the seal alone in the plum of "Left the
  /// game" (`PaperParts.goneStamp`).
  gone,
}

/// A player as a tag of bone paper, set down square: their sigil printed in
/// the paper's ink (the same on every phone and every screen) and their name
/// in the name face (16). Your own tag carries your wax seal ([YouSeal])
/// where the sigil is. Where a stage waits on the table, [state] says where
/// this player is: [TagState.pending] lifts the tag; [TagState.done] folds it
/// into a seal of green wax ([seal] across) pressed with their sigil, no
/// paper and no name, so the tags still to go are what the eye finds; it
/// folds with the skin's settle and a small squash. Your own tag stays
/// lifted and never folds (the others are whom you nudge): done, only your
/// seal turns green, at once, so nothing on the row moves for your own tap,
/// the same at every seat. As wide as the name needs; where it is given less room the name is set smaller
/// ([FitLine]), never cut. It is not a button: a tap does nothing. Plain, it
/// is the sigil and the name, no paper.
class NameTag extends StatelessWidget {
  const NameTag({
    super.key,
    required this.name,
    required this.token,
    this.you = false,
    this.state = TagState.plain,
  });

  final String name;

  /// The player's sigil; none drawn when this app does not know it.
  final TokenId? token;

  /// This phone's own player: the wax seal instead of the sigil.
  final bool you;

  final TagState state;

  /// The tag's least height (it grows with the text).
  static const height = 32.0;

  /// The printed sigil, and your own seal in its place.
  static const sigil = 24.0;
  static const yours = 26.0;

  /// A done player's seal, across.
  static const seal = 28.0;

  /// The room a tag keeps beside its name: its width is this and the name's.
  static const apron = Space.sm + yours + Space.xs + Space.md;

  /// Whether [state] is the seal alone (never your own tag).
  static bool folded(TagState state) =>
      state == TagState.done || state == TagState.gone;

  /// How wide a tag for [name] is in [state], at [style] (the name face) and
  /// [scaler].
  static double widthOf(
    String name,
    TextStyle style,
    TextScaler scaler, {
    TagState state = TagState.plain,
  }) {
    if (folded(state)) return seal;
    final painter = TextPainter(
      text: TextSpan(text: name, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return (apron + width).ceilToDouble();
  }

  /// How tall a tag is at [style] and [scaler].
  static double heightOf(TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: ' ', style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final line = painter.height;
    painter.dispose();
    return line + 2 * Space.xs > height ? line + 2 * Space.xs : height;
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final duration = you
        ? Duration.zero
        : Motion.within(context, Motion.settle);
    final folds = folded(state) && !you;
    final turn = AnimatedSwitcher(
      duration: duration,
      switchInCurve: Motion.curve,
      switchOutCurve: Motion.curve,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, fold) =>
          _Fold(fold: fold, squash: skin.parts.sealSquash, child: child),
      child: folds
          ? KeyedSubtree(
              key: ValueKey(state),
              child: WaxSeal(
                token: token,
                size: seal,
                wax: state == TagState.done
                    ? skin.parts.doneWax
                    : skin.parts.goneStamp,
                relief: skin.parts.doneRelief,
              ),
            )
          : KeyedSubtree(
              key: const ValueKey(TagState.plain),
              child: _tag(context),
            ),
    );
    return Semantics(
      label: name,
      excludeSemantics: true,
      child: duration == Duration.zero
          ? turn
          : AnimatedSize(duration: duration, curve: Motion.curve, child: turn),
    );
  }

  Widget _tag(BuildContext context) {
    final skin = context.skin;
    final paper = context.dress.isPaper;
    final ink = paper
        ? PaperPiece.inkOf(context, PaperPart.scrap)
        : context.ground.text;
    final style = skin.typography.name.copyWith(color: ink);
    final mark = you && state == TagState.done
        ? WaxSeal(
            token: token,
            size: yours,
            wax: skin.parts.doneWax,
            relief: skin.parts.doneRelief,
          )
        : you
        ? YouSeal(token: token, size: yours)
        : SizedBox.square(
            dimension: sigil,
            child: token == null
                ? null
                : ColorFiltered(
                    colorFilter: WaxSeal.printed(ink),
                    child: ClipOval(child: ArtPicture(skin.art.token(token!))),
                  ),
          );
    final content = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: heightOf(style, MediaQuery.textScalerOf(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: Space.sm, right: Space.md),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: yours,
              child: Center(child: mark),
            ),
            const SizedBox(width: Space.xs),
            Flexible(child: FitLine(name, style: style)),
          ],
        ),
      ),
    );
    return paper
        ? PaperPiece(
            part: PaperPart.scrap,
            id: name,
            level: true,
            lifted: you || state == TagState.pending,
            duration: Motion.within(context, Motion.settle),
            child: content,
          )
        : content;
  }
}

/// A tag folding into its seal, or the seal coming out of it: squashed to
/// [squash] of its height and faded at the start of [fold], whole at its end.
class _Fold extends AnimatedWidget {
  const _Fold({
    required Animation<double> fold,
    required this.squash,
    required this.child,
  }) : super(listenable: fold);

  final double squash;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = (listenable as Animation<double>).value;
    return Opacity(
      opacity: t.clamp(0.0, 1.0),
      child: Transform.scale(
        scaleX: 1,
        scaleY: squash + (1 - squash) * t,
        child: child,
      ),
    );
  }
}
