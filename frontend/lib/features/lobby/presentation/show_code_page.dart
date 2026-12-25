import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/clock_banner.dart';
import '../../../design_system/primitives/fit_line.dart';
import '../../../design_system/primitives/foot_row.dart';
import '../../../design_system/primitives/paper_card.dart';
import '../../../design_system/primitives/paper_scrap.dart';
import '../../../design_system/primitives/primary_button.dart';
import '../../../design_system/primitives/qr_picture.dart';
import '../../../design_system/primitives/screen_frame.dart';
import '../../../design_system/primitives/square_foot.dart';
import '../../../design_system/skin/dress.dart';
import '../../../design_system/skin/ground.dart';
import '../../../design_system/skin/skin.dart';

/// "Show the code": the table's [code] and the picture of its [link], held up
/// for a friend across the table, and Close, where the settings' own stands.
/// Of the game it has the [clock] of the stage under it, where that screen has
/// its own, and [movingOn]: a slip that says the table has gone on, and closes
/// the page too. Nothing on it is this player's own: it is held out to somebody
/// else. With no [link] (no web address known) it is the code alone, as on 02.
/// It only draws what it is given.
class ShowCodePage extends StatelessWidget {
  const ShowCodePage({
    super.key,
    required this.code,
    required this.link,
    required this.movingOn,
    this.clock,
    required this.onClose,
  });

  final String code;
  final Uri? link;
  final bool movingOn;

  /// Null where the screen under it has none.
  final ClockBanner? clock;
  final VoidCallback onClose;

  /// The picture's share of the phone's width, up to [Sizes.qrAcross].
  static const share = 2 / 3;

  /// The slip's room over Close, kept free of the card before it comes, with
  /// a little air over it.
  static const _slipRoom = Sizes.finger + Space.sm + Space.xs;

  @override
  Widget build(BuildContext context) {
    final foot = MediaQuery.viewPaddingOf(context).bottom + SquareFoot.edge;
    final closeTop = foot + ButtonSize.large.primaryHeight;
    return ScreenFrame(
      ground: GroundKind.night,
      dress: Dress.paper,
      fitsHeight: true,
      bleed: true,
      topSlot: clock,
      body: Stack(
        children: [
          Positioned.fill(
            child: CustomSingleChildLayout(
              delegate: _InTheMiddle(
                // With no clock the frame starts its body this far under the
                // safe top.
                from: clock == null ? -Space.screenTop : Space.sm,
                foot: closeTop,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _Card(code: code, link: link),
              ),
            ),
          ),
          if (movingOn)
            Positioned(
              key: const ValueKey(#slip),
              left: Space.sm,
              right: Space.sm,
              bottom: closeTop + Space.sm,
              child: Center(
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: PaperScrap(
                    label: SettingsCopy.movingOn,
                    id: #moving,
                    onTap: onClose,
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: foot,
            child: Center(
              child: SizedBox(
                width: FootRow.widthOf(context),
                child: PrimaryButton(
                  label: RoleSheetCopy.close,
                  size: ButtonSize.large,
                  onPressed: onClose,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.code, required this.link});

  final String code;
  final Uri? link;

  @override
  Widget build(BuildContext context) {
    final side = math.min(
      MediaQuery.sizeOf(context).width * ShowCodePage.share,
      Sizes.qrAcross,
    );
    return PaperCard(
      pinned: true,
      id: #join,
      lift: PaperLift.slab,
      padding: const EdgeInsets.fromLTRB(
        Space.xl,
        Space.lg,
        Space.xl,
        Space.xl,
      ),
      child: Builder(
        builder: (context) => SizedBox(
          width: side,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: Space.sm,
            children: [
              if (link case final link?)
                Semantics(
                  container: true,
                  child: QrPicture(
                    data: link.toString(),
                    side: side,
                    semanticLabel: TableCopy.scan,
                  ),
                ),
              Semantics(
                container: true,
                child: FitLine(
                  code,
                  style: context.skin.typography.heroCodeLarge.copyWith(
                    color: context.ground.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// In the middle of what is over the button (which ends [foot] from the
/// phone's bottom) and under [from], and never on the slip's room.
class _InTheMiddle extends SingleChildLayoutDelegate {
  const _InTheMiddle({required this.from, required this.foot});

  final double from;
  final double foot;

  double get _top => math.max(0, from);

  double _room(Size size) =>
      math.max(0, size.height - foot - ShowCodePage._slipRoom - _top);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: constraints.maxWidth,
        maxHeight: _room(constraints.biggest),
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final middle = (size.height - foot + from) / 2;
    return Offset(
      (size.width - child.width) / 2,
      (middle - child.height / 2).clamp(
        _top,
        _top + math.max(0, _room(size) - child.height),
      ),
    );
  }

  @override
  bool shouldRelayout(_InTheMiddle old) => old.from != from || old.foot != foot;
}
