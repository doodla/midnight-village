import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'you_seal.dart';

/// Where a player is in a stage the table waits on (04, 08, 09).
enum TagState {
  /// No stage waits, or the server did not say who is done: the tag at rest.
  plain,

  /// Still to go: the tag lifted, the eye goes to it.
  pending,

  /// Done: the green seal alone, yours too.
  done,

  /// Left the table while it waited: the tag torn and gone grey, the name
  /// kept (`PaperParts.gonePaper`).
  gone,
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
/// Whole, it is drawn as it is, with no layer of its own; its [child] is
/// kept across, so nothing in it starts over.
class _Fold extends StatefulWidget {
  const _Fold({required this.fold, required this.squash, required this.child});

  final Animation<double> fold;
  final double squash;
  final Widget child;

  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> {
  final _kept = GlobalKey();

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.fold,
    builder: (context, _) {
      final t = widget.fold.value;
      final child = KeyedSubtree(key: _kept, child: widget.child);
      if (t >= 1) return child;
      return Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(
          scaleX: 1,
          scaleY: widget.squash + (1 - widget.squash) * t,
          child: child,
        ),
      );
    },
  );
}
