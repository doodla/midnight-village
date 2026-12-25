import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'rope_painter.dart';
import 'rope_rehearsal.dart';
import 'rope_ribbon.dart';
import 'vote_rope.dart';

/// The layer the vote's rope is drawn on. It asks for frames only until the
/// rope hangs still, and for half a second when it first comes up
/// ([RopeRehearsal]): bring it up before a throw is wanted. The cards under it
/// are never drawn again for it.
class VoteRopeView extends StatefulWidget {
  const VoteRopeView({super.key, required this.rope, required this.ribbon});

  final VoteRope rope;
  final RopeRibbon ribbon;

  @override
  State<VoteRopeView> createState() => _VoteRopeViewState();
}

class _VoteRopeViewState extends State<VoteRopeView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late VoteRopePainter _painter = VoteRopePainter(widget.rope, widget.ribbon);
  Duration _last = Duration.zero;
  RopeRehearsal? _rehearsal;

  @override
  void initState() {
    super.initState();
    if (!RopeRehearsal.done && !widget.rope.still) {
      _rehearsal = RopeRehearsal(widget.ribbon);
    }
    widget.rope.addListener(_listen);
    _listen();
  }

  @override
  void didUpdateWidget(VoteRopeView old) {
    super.didUpdateWidget(old);
    if (old.rope == widget.rope && old.ribbon == widget.ribbon) return;
    old.rope.removeListener(_listen);
    _painter.dispose();
    _painter = VoteRopePainter(widget.rope, widget.ribbon);
    _dropRehearsal();
    widget.rope.addListener(_listen);
    _listen();
  }

  void _listen() {
    final thrown = widget.rope.moving && !widget.rope.still;
    // a real throw comes first, and needs no rehearsal any more
    if (thrown || RopeRehearsal.done) _dropRehearsal();
    final moving = thrown || _rehearsal != null;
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
    if (_rehearsal case final rehearsal?) {
      rehearsal.next();
      _listen();
    } else {
      widget.rope.tick(dt);
    }
  }

  void _dropRehearsal() {
    _rehearsal?.dispose();
    _rehearsal = null;
  }

  @override
  void dispose() {
    widget.rope.removeListener(_listen);
    _dropRehearsal();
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
