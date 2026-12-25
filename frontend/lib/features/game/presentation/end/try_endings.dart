import 'package:flutter/widgets.dart';

import '../../domain/end_banner.dart';
import '../../domain/end_board_cards.dart';
import '../../domain/game_outcome.dart';
import 'try_rules.dart';
import 'try_slip.dart';
import 'try_wolves.dart';

/// A trial, off without its switches: two endings laid over the end board's
/// page [child]. `--dart-define=TRY_WOLVES=true`: no Werewolf among the
/// players ([TryWolves]). `--dart-define=TRY_SLIP=tap` or `=<ms>`: the Seer
/// who was right ([TrySlip]). They never show together.
class TryEndings extends StatelessWidget {
  const TryEndings({
    super.key,
    required this.outcome,
    required this.plan,
    required this.child,
  });

  final GameOutcome outcome;

  /// The board as last laid out.
  final EndBoardPlan? Function() plan;
  final Widget child;

  static EndBanner bannerOf(GameOutcome outcome, int viewerId) =>
      TryWolves.on && noWerewolfIn(outcome)
      ? noWerewolfBannerOf(outcome, viewerId)
      : endBannerOf(outcome, viewerId);

  @override
  Widget build(BuildContext context) {
    if (TryWolves.on && noWerewolfIn(outcome)) {
      return TryWolves(
        key: ValueKey(outcome),
        outcome: outcome,
        plan: plan,
        child: child,
      );
    }
    final saw = TrySlip.on ? sawWerewolfIn(outcome) : null;
    if (saw == null) return child;
    return TrySlip(key: ValueKey(outcome), saw: saw, plan: plan, child: child);
  }
}
