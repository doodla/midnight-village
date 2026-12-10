import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import '../skin/skin_type.dart';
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

  /// Done: the green seal alone; yours, its seal turned green.
  done,

  /// Left the table while it waited: the tag torn and gone grey, the name
  /// kept (`PaperParts.gonePaper`).
  gone,
}

/// A tag's measures, one for every tag on a screen (`PendingNames`).
enum TagSize {
  /// The name in the name face (16).
  full(
    least: 32,
    sigil: 24,
    yours: 26,
    seal: 28,
    inset: Space.xs,
    end: Space.md,
    gap: Space.xs,
  ),

  /// The name in the small name face (14, the body floor), the paper, the
  /// sigil, the seal and the gaps between tags closer round it: where a
  /// short phone has no room for every tag at [full].
  small(
    least: 22,
    sigil: 20,
    yours: 22,
    seal: 22,
    inset: Space.hairline,
    end: Space.sm,
    gap: Space.xxs,
  );

  const TagSize({
    required this.least,
    required this.sigil,
    required this.yours,
    required this.seal,
    required this.inset,
    required this.end,
    required this.gap,
  });

  /// The tag's least height (it grows with the text).
  final double least;

  /// The printed sigil, and your own seal in its place.
  final double sigil;
  final double yours;

  /// A done player's seal, across.
  final double seal;

  /// Round the name: over and under it, and between the sigil and it; and
  /// after it, to the paper's torn end.
  final double inset;
  final double end;

  /// Between two tags, across and down.
  final double gap;

  /// The room a tag keeps beside its name: its width is this and the name's.
  double get apron => Space.sm + yours + inset + end;

  TextStyle styleOf(SkinType type) => switch (this) {
    full => type.name,
    small => type.nameSmall,
  };
}

/// A player as a tag of bone paper, set down square: their sigil printed in
/// the paper's ink (the same on every phone and every screen) and their name
/// in the name face ([size]). Your own tag carries your wax seal ([YouSeal])
/// where the sigil is. Where a stage waits on the table, [state] says where
/// this player is: [TagState.pending] lifts the tag; [TagState.done] folds it
/// into a seal of green wax ([TagSize.seal] across) pressed with their
/// sigil, no paper and no name ([SealTurn]). Your own tag stays lifted and
/// never folds: done, only your seal turns green, at once, so what your own
/// tap changes is your seal alone, the same at every seat
/// (`talk_opens_sealed_test.dart`). [TagState.gone] tears it and turns it
/// grey, the name kept. As wide as the name needs; where it is given less room the
/// name is set smaller ([FitLine]), never cut. It is not a button: a tap does
/// nothing. Plain, it is the sigil and the name, no paper.
class NameTag extends StatelessWidget {
  const NameTag({
    super.key,
    required this.name,
    required this.token,
    this.you = false,
    this.state = TagState.plain,
    this.size = TagSize.full,
  });

  final String name;

  /// The player's sigil; none drawn when this app does not know it.
  final TokenId? token;

  /// This phone's own player: the wax seal instead of the sigil.
  final bool you;

  final TagState state;

  final TagSize size;

  /// Whether [state] is the seal alone.
  static bool folded(TagState state) => state == TagState.done;

  /// How wide a tag for [name] is in [state], at [size] (its name in
  /// [style], its face) and [scaler].
  static double widthOf(
    String name,
    TextStyle style,
    TextScaler scaler, {
    TagState state = TagState.plain,
    TagSize size = TagSize.full,
  }) {
    if (folded(state)) return size.seal;
    final painter = TextPainter(
      text: TextSpan(text: name, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return (size.apron + width).ceilToDouble();
  }

  /// How tall a tag is at [size] (its name in [style]) and [scaler].
  static double heightOf(
    TextStyle style,
    TextScaler scaler, {
    TagSize size = TagSize.full,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: ' ', style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final line = painter.height;
    painter.dispose();
    final tall = line + 2 * size.inset;
    return tall > size.least ? tall : size.least;
  }

  @override
  Widget build(BuildContext context) {
    final duration = you
        ? Duration.zero
        : Motion.within(context, Motion.settle);
    final turn = SealTurn(
      sealed: folded(state) && !you,
      token: token,
      size: size.seal,
      child: _tag(context),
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
    final style = size.styleOf(skin.typography).copyWith(color: ink);
    final mark = you && folded(state)
        ? WaxSeal(
            token: token,
            size: size.yours,
            wax: skin.parts.doneWax,
            relief: skin.parts.doneRelief,
          )
        : you
        ? YouSeal(token: token, size: size.yours)
        : SizedBox.square(
            dimension: size.sigil,
            child: token == null
                ? null
                : ColorFiltered(
                    colorFilter: WaxSeal.printed(ink),
                    child: ClipOval(child: ArtPicture(skin.art.token(token!))),
                  ),
          );
    final content = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: heightOf(
          style,
          MediaQuery.textScalerOf(context),
          size: size,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(left: Space.sm, right: size.end),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: size.yours,
              child: Center(child: mark),
            ),
            SizedBox(width: size.inset),
            Flexible(child: FitLine(name, style: style)),
          ],
        ),
      ),
    );
    final gone = state == TagState.gone;
    return paper
        ? PaperPiece(
            part: PaperPart.scrap,
            id: name,
            level: !gone,
            torn: gone,
            fill: gone ? skin.parts.gonePaper : null,
            lifted: you || state == TagState.pending,
            duration: Motion.within(context, Motion.settle),
            child: content,
          )
        : content;
  }
}

/// [child] folding into a seal of green wax pressed with [token] ([size]
/// across) when [sealed], with the skin's settle and a small squash
/// (`PaperParts.sealSquash`); the seal opening back into it when not. A
/// done player's mark wherever they are drawn: their name tag (04, 08), the
/// sigil on their ballot row (09).
class SealTurn extends StatelessWidget {
  const SealTurn({
    super.key,
    required this.sealed,
    required this.token,
    required this.size,
    required this.child,
  });

  final bool sealed;
  final TokenId? token;
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final parts = context.skin.parts;
    return AnimatedSwitcher(
      duration: Motion.within(context, Motion.settle),
      switchInCurve: Motion.curve,
      switchOutCurve: Motion.curve,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, fold) =>
          _Fold(fold: fold, squash: parts.sealSquash, child: child),
      child: sealed
          ? KeyedSubtree(
              key: const ValueKey(true),
              child: WaxSeal(
                token: token,
                size: size,
                wax: parts.doneWax,
                relief: parts.doneRelief,
              ),
            )
          : KeyedSubtree(key: const ValueKey(false), child: child),
    );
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
