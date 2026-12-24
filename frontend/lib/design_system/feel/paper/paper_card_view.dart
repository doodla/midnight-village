import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'paper_hand.dart';
import 'paper_painter.dart';
import 'paper_picture.dart';

/// The layer the card in the hand is drawn on, over the board. It asks for
/// frames only while something moves; the board under it is never drawn again.
class PaperCardView extends StatefulWidget {
  const PaperCardView({super.key, required this.hand, required this.picture});

  final PaperHand hand;
  final PaperPicture picture;

  @override
  State<PaperCardView> createState() => _PaperCardViewState();
}

class _PaperCardViewState extends State<PaperCardView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late PaperPainter _painter = PaperPainter(widget.hand, widget.picture);
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    widget.hand
      ..warm()
      ..addListener(_listen);
    _listen();
  }

  @override
  void didUpdateWidget(PaperCardView old) {
    super.didUpdateWidget(old);
    if (old.hand == widget.hand && old.picture == widget.picture) return;
    _painter.dispose();
    _painter = PaperPainter(widget.hand, widget.picture);
    if (old.hand == widget.hand) return;
    old.hand.removeListener(_listen);
    widget.hand
      ..warm()
      ..addListener(_listen);
    _listen();
  }

  void _listen() {
    final moving = widget.hand.moving;
    if (moving && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!moving && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _tick(Duration now) {
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    widget.hand.tick(dt);
  }

  @override
  void dispose() {
    widget.hand.removeListener(_listen);
    _ticker.dispose();
    _painter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(painter: _painter, size: Size.infinite),
    ),
  );
}
