import 'package:flutter/widgets.dart';

import '../../../../design_system/board/board_host.dart';
import '../../../../design_system/board/board_pictures.dart';
import '../../../../design_system/board/board_sign.dart' show BoardPaper;
import '../../../../design_system/board/end_pieces.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/press.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_bold_foot.dart';
import '../../domain/end_bold_numbers.dart';
import '../../domain/end_bold_words.dart';
import 'bold_end_measure.dart';
import 'end_foot.dart' show EndAct;

/// The end's foot on the cobbles: the cog, "Leave", "What happened" and the
/// amber "Play again" with who starts under it. A guest who is in has the green
/// stamp in its place, which takes the mark back.
class BoldEndFoot extends StatelessWidget {
  const BoldEndFoot({
    super.key,
    required this.plan,
    required this.type,
    required this.busy,
    required this.marked,
    required this.onLeave,
    required this.onPlayAgain,
    this.startsShown = true,
    this.onWhatHappened,
    this.onSettings,
  });

  final BoldFootPlan plan;
  final BoldEndType type;
  final EndAct? busy;
  final bool marked;
  final VoidCallback onLeave;
  final VoidCallback onPlayAgain;

  /// Who starts is not said once the next game is there; its room stays.
  final bool startsShown;

  /// Null where the results tell no night.
  final VoidCallback? onWhatHappened;

  /// Null: there are no settings to open, and no cog.
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final art = context.skin.art;
    final board = BoardHost.of(context);
    Widget paper(Size size) {
      final shape = PieceShape.nearest(const [
        ...PieceShape.signs,
        ...PieceShape.titles,
      ], size);
      final name = PieceShape.titles.contains(shape) ? 'title' : 'sign';
      return TintedPiece(board[shape.art(art, name)], shape: shape);
    }

    Widget words(BoldText text, {Color color = BoardPaper.ink}) => BoldLines(
      text.lines,
      style: type.style(
        BoldFace.strong,
        text.size,
        height: BoldEnd.footLine,
        color: color,
      ),
    );

    Widget part(
      Rect at, {
      required String says,
      required VoidCallback onTap,
      required Widget on,
      required Widget under,
      bool busy = false,
      bool? toggled,
    }) {
      final touch = BoldFootPlan.touch(at);
      return Positioned.fromRect(
        rect: touch,
        child: _FootPart(
          says: says,
          onTap: onTap,
          busy: busy,
          toggled: toggled,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fromRect(
                rect: at.shift(-touch.topLeft),
                child: Stack(
                  clipBehavior: Clip.none,
                  fit: StackFit.expand,
                  children: [
                    under,
                    Center(child: on),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (onSettings case final open?)
          part(
            plan.cog,
            says: EndCopy.settings,
            onTap: open,
            under: paper(plan.cog.size),
            on: const Cog(color: BoardPaper.ink),
          ),
        part(
          plan.leave,
          says: EndCopy.leave,
          onTap: onLeave,
          busy: busy == EndAct.leave,
          under: paper(plan.leave.size),
          on: words(plan.leaveText),
        ),
        if (onWhatHappened case final tell?)
          part(
            plan.what,
            says: EndCopy.whatHappened,
            onTap: tell,
            under: paper(plan.what.size),
            on: words(plan.whatText),
          ),
        part(
          plan.again,
          says: EndCopy.playAgain,
          onTap: onPlayAgain,
          busy: busy == EndAct.playAgain,
          toggled: marked ? true : null,
          under: marked ? const _InPaper() : const _AmberPaper(),
          on: Padding(
            padding: const EdgeInsets.only(bottom: BoldEnd.againEdge),
            child: marked
                ? words(
                    BoldText(const [EndCopy.inTag], plan.againText.size),
                    color: BoardEndPaper.onDark,
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      words(plan.againText),
                      if (plan.starts.lines.isNotEmpty && startsShown)
                        BoldLines(
                          plan.starts.lines,
                          style: type.style(
                            BoldFace.foot,
                            plan.starts.size,
                            height: BoldEnd.footLine,
                            color: BoardPaper.ink,
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

/// One paper of the foot that is pressed.
class _FootPart extends StatelessWidget {
  const _FootPart({
    required this.says,
    required this.onTap,
    required this.busy,
    required this.toggled,
    required this.child,
  });

  final String says;
  final VoidCallback onTap;
  final bool busy;
  final bool? toggled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tap = busy ? null : onTap;
    return Semantics(
      button: true,
      toggled: toggled,
      label: says,
      value: busy ? SpokenCopy.working : null,
      excludeSemantics: true,
      onTap: tap,
      child: Pressable(
        held: busy,
        builder: (context, press, child) => PressSink(
          press: press,
          by: PressSink.dip,
          child: PressFade(press: press, to: context.skin.dimmed, child: child),
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tap,
          child: child,
        ),
      ),
    );
  }
}

/// The amber paper over its own dark edge.
class _AmberPaper extends StatelessWidget {
  const _AmberPaper();

  @override
  Widget build(BuildContext context) {
    final shape = PieceShape.signs.first;
    final own = BoardHost.of(context)[shape.art(context.skin.art, 'own')];
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: BoldEnd.againEdge,
          child: TintedPiece(own, shape: shape, tint: BoardEndPaper.edgeTint),
        ),
        Positioned.fill(
          bottom: BoldEnd.againEdge,
          child: TintedPiece(own, shape: shape),
        ),
      ],
    );
  }
}

/// The green stamp of a guest who is in.
class _InPaper extends StatelessWidget {
  const _InPaper();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: BoldEnd.againEdge),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.skin.parts.againStamp,
        border: Border.all(color: BoardEndPaper.line, width: BoldEnd.arrowLine),
        borderRadius: const BorderRadius.all(
          Radius.circular(BoldEnd.rimCorner),
        ),
      ),
    ),
  );
}
