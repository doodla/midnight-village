import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/game_me.dart';
import 'pending_names.dart';

/// 04's foot while the tags say who is still to look: the tags
/// ([PendingNames]: yours first, lifted while to go, a seal once done) and
/// "Ready" on one footing, the last tags beside the button and the rest on
/// lines over them, so the roster takes the room the count's pips took and
/// the card keeps its size. The split is made with every tag named, for
/// every label the button says ([labels]), so nothing moves as tags fold
/// and the button changes its word.
class TagsByButton extends StatelessWidget {
  const TagsByButton(
    this.me, {
    super.key,
    required this.button,
    required this.labels,
    this.gone = const {},
    this.size = TagSize.full,
  });

  final GameMe me;
  final Widget button;
  final List<Words> labels;
  final Set<int> gone;
  final TagSize size;

  /// Between the card and the foot, as between a card and its pinned
  /// button.
  static const underCard = Space.md + Space.xs;

  /// Between the lines of tags and the button's line.
  static const overButton = Space.sm;

  /// The least the body of 04 takes with every name drawn at [size]: the
  /// card at the least its held face reads at, and the foot.
  static double leastLook(
    BuildContext context,
    GameMe me, {
    required TagSize size,
    required List<Words> labels,
  }) {
    final width =
        math.min(MediaQuery.sizeOf(context).width, ScreenFrame.maxWidth) -
        2 * Space.gutter;
    return context.skin.parts.lookLeastCard +
        underCard +
        _plan(context, me, width, size, labels).height;
  }

  static _Plan _plan(
    BuildContext context,
    GameMe me,
    double width,
    TagSize size,
    List<Words> labels,
  ) {
    final style = size.styleOf(context.skin.typography);
    final scaler = MediaQuery.textScalerOf(context);
    final button = PrimaryButton.leastFor(
      context,
      labels,
      size: ButtonSize.large,
    );
    final tag = NameTag.heightOf(style, scaler, size: size);
    final widths = [
      for (final seat in PendingNames.ordered(me, yoursFirst: true))
        math.min(NameTag.widthOf(seat.name, style, scaler, size: size), width),
    ];
    var beside = 0;
    var besideWidth = 0.0;
    while (beside < widths.length) {
      final next =
          besideWidth +
          (beside > 0 ? size.gap : 0) +
          widths[widths.length - 1 - beside];
      if (next + Space.sm + button.width > width) break;
      besideWidth = next;
      beside += 1;
    }
    final above = PendingNames.linesOf(
      widths.sublist(0, widths.length - beside),
      width,
      tag,
      size.gap,
    );
    final line = math.max(button.height, tag);
    return (
      beside: beside,
      besideWidth: besideWidth,
      above: above,
      line: line,
      height: above == 0 ? line : above + overButton + line,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final plan = _plan(context, me, room.maxWidth, size, labels);
      final seats = PendingNames.ordered(me, yoursFirst: true);
      final split = seats.length - plan.beside;
      Widget tags(Iterable<NightSeat> of, WrapAlignment alignment) => Wrap(
        alignment: alignment,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: size.gap,
        runSpacing: size.gap,
        children: [
          for (final seat in of)
            NameTag(
              key: ValueKey(seat.id),
              name: seat.name,
              token: seat.token,
              you: seat.id == me.playerId,
              state: PendingNames.stateOf(me, seat.id, gone: gone),
              size: size,
            ),
        ],
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: plan.above == 0 ? 0 : overButton,
        children: [
          if (plan.above > 0)
            SizedBox(
              height: plan.above,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: tags(seats.take(split), WrapAlignment.center),
              ),
            ),
          SizedBox(
            height: plan.line,
            child: Row(
              spacing: plan.beside == 0 ? 0 : Space.sm,
              children: [
                if (plan.beside > 0)
                  SizedBox(
                    width: plan.besideWidth,
                    child: tags(seats.skip(split), WrapAlignment.end),
                  ),
                Expanded(child: button),
              ],
            ),
          ),
        ],
      );
    },
  );
}

typedef _Plan = ({
  int beside,
  double besideWidth,
  double above,
  double line,
  double height,
});
