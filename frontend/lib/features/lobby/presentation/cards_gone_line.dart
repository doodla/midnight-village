import 'package:flutter/widgets.dart';

import '../../../design_system/layout/space.dart';

/// Which cards are not in this time, over the deck. The paper makes room for
/// it once the card that goes has left: that one flies up over where it stands.
class CardsGoneLine extends StatelessWidget {
  const CardsGoneLine(this.words, {super.key, required this.style});

  final String? words;
  final TextStyle style;

  /// The share of [Motion.scene] after which no card that goes is seen.
  static const from = 0.6;

  @override
  Widget build(BuildContext context) {
    final words = this.words;
    final line = words == null
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: const EdgeInsets.only(bottom: Space.smPlus),
            child: Text(words, style: style),
          );
    if (MediaQuery.disableAnimationsOf(context)) return line;
    return AnimatedSize(
      duration: words == null ? Motion.settle : Motion.scene,
      curve: words == null
          ? Motion.curve
          : const Interval(from, 1, curve: Motion.curve),
      alignment: Alignment.topLeft,
      child: line,
    );
  }
}
