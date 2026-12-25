import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../../design_system/board/board_sign.dart' show BoardPaper;
import '../../../../design_system/board/end_pieces.dart';
import '../../domain/end_bold_banner.dart';
import '../../domain/end_bold_numbers.dart';
import '../../domain/end_bold_words.dart';
import 'bold_end_measure.dart';

/// Who died and who won, on the banner over the board.
class BoldEndBanner extends StatelessWidget {
  const BoldEndBanner({
    super.key,
    required this.plan,
    required this.type,
    required this.paper,
    required this.red,
  });

  final BoldBannerPlan plan;
  final BoldEndType type;
  final ui.Image? paper;
  final bool red;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        child: BannerPaper(
          paper,
          scale: plan.scale,
          slice: BoldEnd.bannerSlice,
        ),
      ),
      Positioned.fromRect(
        rect: plan.words.shift(-plan.box.topLeft),
        child: Center(
          child: BoldLines(
            plan.text.lines,
            style: type.style(
              BoldFace.name,
              plan.text.size,
              height: BoldEnd.bannerLine,
              color: red ? BoardEndPaper.onRedBanner : BoardPaper.ink,
            ),
          ),
        ),
      ),
    ],
  );
}
