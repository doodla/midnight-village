import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../night/night_pick.dart';
import '../primitives/name_tag.dart' show TagState;
import 'standin_art.dart';
import 'standin_layout.dart';
import 'standin_paint.dart';

/// One friend on the stand-in board, in one place through the talk and the
/// vote: their name is measured once, as they come onto the board, and only
/// the mark on their sign and the paper of their name ever change.
class StandinSign extends StatefulWidget {
  const StandinSign({
    super.key,
    required this.seat,
    required this.layout,
    required this.at,
    required this.side,
    required this.style,
    required this.pictures,
    required this.paper,
    required this.state,
    required this.picked,
    required this.onTap,
  });

  final NightSeat seat;
  final StandinLayout layout;
  final Offset at;
  final double side;
  final TextStyle style;
  final StandinPictures pictures;
  final Color paper;
  final TagState state;
  final bool picked;

  /// Null: not to be voted for now.
  final VoidCallback? onTap;

  @override
  State<StandinSign> createState() => StandinSignState();
}

class StandinSignState extends State<StandinSign> {
  late SlipWords _name = _slip();

  SlipWords _slip() => SlipWords(
    StandinLayout.wordsOf(widget.seat.name),
    widget.style,
    lean: widget.side * 1.1,
  );

  @override
  void didUpdateWidget(StandinSign oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seat.name != widget.seat.name ||
        oldWidget.style != widget.style) {
      _name.dispose();
      _name = _slip();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    final sign = layout.sign;
    final slip = _name.size;
    final at = widget.at;
    final under = at.dy + sign / 2 + slip.height * 0.28;
    // Whole on the screen, however long the name.
    const clear = 4.0;
    final nameX = math.max(
      slip.width / 2 + clear,
      math.min(layout.size.width - slip.width / 2 - clear, at.dx),
    );
    final sealAt = at + Offset(sign * 0.42 * widget.side, -sign * 0.36);
    final box = Rect.fromCenter(center: at, width: sign, height: sign)
        .expandToInclude(
          Rect.fromCenter(
            center: Offset(nameX, under),
            width: slip.width,
            height: slip.height,
          ),
        );
    final paint = CustomPaint(
      size: Size.infinite,
      painter: SignPaint(
        pictures: widget.pictures,
        cell: widget.seat.token?.index,
        across: sign,
        at: at - box.topLeft,
        name: _name,
        nameAt: Offset(nameX, under) - box.topLeft,
        paper: widget.paper,
        seal: switch (widget.state) {
          TagState.pending => StandinArt.hourglass,
          TagState.done => StandinArt.check,
          _ => null,
        },
        sealAt: sealAt - box.topLeft,
        sealAcross: layout.seal,
      ),
    );
    return Positioned.fromRect(
      rect: box,
      child: Semantics(
        container: true,
        label: widget.seat.name,
        button: widget.onTap != null,
        selected: widget.picked,
        onTap: widget.onTap,
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: paint,
        ),
      ),
    );
  }
}
