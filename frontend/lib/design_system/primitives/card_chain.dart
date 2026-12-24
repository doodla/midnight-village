import 'package:flutter/widgets.dart';

import '../models/role.dart';
import '../models/swap_words.dart';
import '../skin/skin.dart';
import 'board_pieces.dart';
import 'swap_slip.dart';

/// The cards a player held, first to last, small, an arrow between each and
/// the next: what they were dealt and what they ended with.
class CardChain extends StatelessWidget {
  const CardChain({super.key, required this.fit});

  final ChainFit fit;

  @override
  Widget build(BuildContext context) {
    final ink = context.ground.text;
    final last = fit.shown.length - 1;
    return ExcludeSemantics(
      child: SizedBox(
        height: fit.height,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, role) in fit.shown.indexed) ...[
              if (i > 0)
                CustomPaint(
                  size: Size(ChainFit.link, fit.height),
                  painter: SwapArrows(ink, across: true),
                ),
              BoardCard(
                role: role,
                strip: fit.bare && i > 0 && i < last ? '' : role.displayName,
                paper: BoardPaper.winner,
                size: Size(fit.widths[i], fit.height),
                portraitWidth: ChainFit.portrait,
                stripHeight: fit.strip,
                rect: Offset.zero & Size(fit.widths[i], fit.height),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
