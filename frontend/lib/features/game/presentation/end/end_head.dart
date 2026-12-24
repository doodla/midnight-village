import 'package:flutter/widgets.dart';

import '../../../../design_system/primitives/card_chain.dart';
import '../../../../design_system/primitives/one_light.dart';
import '../../../../design_system/primitives/swap_slip.dart';
import '../../domain/end_board_head.dart';
import '../../domain/end_reveal.dart';
import 'end_reveal.dart';

/// The head of the settled board: what the night did to this phone's own card
/// ([EndHead]), beside the lantern. In the reveal it comes with the dealt
/// cards, once every card has turned: it never tells before them.
class EndHeadView extends StatelessWidget {
  const EndHeadView({super.key, required this.head, required this.origin});

  final EndHead head;
  final Offset origin;

  @override
  Widget build(BuildContext context) {
    final driver = EndRevealScope.maybeOf(context);
    Widget on(Rect rect, Widget piece) => Positioned.fromRect(
      rect: rect.shift(origin),
      child: LitAt(
        rect: rect,
        child: driver == null
            ? piece
            : revealFade(driver, RevealBeat.grow, piece),
      ),
    );
    return Positioned.fill(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (head.chain case (:final fit, :final rect))
            on(
              rect,
              Align(
                alignment: Alignment.centerLeft,
                child: CardChain(fit: fit),
              ),
            ),
          for (final s in head.slips)
            on(s.rect, SwapSlip(words: s.words, width: s.rect.width)),
        ],
      ),
    );
  }
}
