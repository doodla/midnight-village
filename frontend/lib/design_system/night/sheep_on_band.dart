import 'package:flutter/gestures.dart' show HitTestTarget, TapGestureRecognizer;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../feel/press_paint.dart';
import '../skin/dress.dart';
import '../skin/skin.dart';
import 'board_layout.dart';
import 'counting_sheep.dart';

/// The night board ([child]) with the sheep on its band's top edge: on the
/// player's own paper, looking at the center's just over the gap. It is
/// drawn before the board, so every name, tag and card lies over it and its
/// feet stand in the papers' tears, in the air every board keeps over the
/// band; that air, the papers and so the sheep are the same on every phone at
/// the table ([BoardLayout]). A tap in doubt is a card's, but for a moment
/// after a jump ([SheepReach]). The empty strip of paper under its feet is
/// shared: a tap there is the sheep's, a hold there opens the player's card.
class SheepOnBand extends StatefulWidget {
  const SheepOnBand({
    super.key,
    required this.layout,
    required this.under,
    required this.child,
  });

  final BoardLayout layout;

  /// What the board leaves free under its band.
  final double under;
  final Widget child;

  /// The room over the band that is the sheep's box too: its touch's.
  static const over = BoardLayout.minTap;

  @override
  State<SheepOnBand> createState() => _SheepOnBandState();
}

class _SheepOnBandState extends State<SheepOnBand> {
  final _reach = SheepReach();

  @override
  void dispose() {
    _reach.held.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!context.dress.isPaper) return widget.child;
    final layout = widget.layout;
    final parts = context.skin.parts;
    final own = layout.bandCell + 2 * BoardLayout.bandPaddingSide;
    final center = own + BoardLayout.placeGap;
    final height = SheepOnBand.over + layout.bandHeight;
    Offset feet(double x) => Offset(x, SheepOnBand.over + parts.deckleDepth);
    return _CardsFirst(
      reach: _reach,
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: widget.under,
          height: height,
          child: Center(
            child: SizedBox(
              width: BoardLayout.bandWidth(layout.bandCell),
              height: height,
              child: _SheepBox(
                reach: _reach,
                // A hold that took the finger gives the sheep's press back.
                child: ValueListenableBuilder(
                  valueListenable: _reach.held,
                  builder: (context, held, sheep) =>
                      PressHandedOver(took: held, child: sheep!),
                  child: CountingSheep(
                    ends: (
                      feet(own / 2),
                      feet(center + CountingSheep.widthFor(parts.sheep) / 2),
                    ),
                    height: parts.sheep,
                    reach: _reach,
                  ),
                ),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// The sheep, then the board over it: a finger is asked the other way round.
/// What takes a touch on the board has it; a piece of paper that takes none (a
/// tag, the centre's paper) leaves it to the sheep. In its
/// [SheepReach.near] the sheep is asked first. On the paper under its feet
/// both are, the sheep first: of two that would take a tap the first has it,
/// and a hold, being longer, takes the finger from both. While a finger rests
/// on the board (it may be holding the player's own card open) the sheep takes
/// none.
class _CardsFirst extends Stack {
  const _CardsFirst({required this.reach, required super.children})
    : super(fit: StackFit.passthrough);

  final SheepReach reach;

  @override
  RenderStack createRenderObject(BuildContext context) => _RenderCardsFirst(
    reach: reach,
    textDirection: Directionality.maybeOf(context),
  );
}

class _RenderCardsFirst extends RenderStack {
  _RenderCardsFirst({required this.reach, super.textDirection})
    : super(fit: StackFit.passthrough) {
    reach.lost = _toBoard;
  }

  final SheepReach reach;

  /// The fingers on the glass, and those of them on the board.
  final _down = <int>{};
  final _onBoard = <int>{};

  /// The last touch asked for was the sheep's.
  var _sheeps = false;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerDownEvent) {
      _down.add(event.pointer);
      if (!_sheeps) _onBoard.add(event.pointer);
    }
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _down.remove(event.pointer);
      _onBoard.remove(event.pointer);
    }
    _tell();
  }

  /// A finger may outlast the night: its lift finds the board gone.
  void _tell() {
    if (attached) reach.held.value = _onBoard.isNotEmpty;
  }

  /// The finger on the sheep is a hold, or wandered off: the board's now.
  void _toBoard() {
    _onBoard.addAll(_down);
    _tell();
  }

  bool _ask(RenderBox child, BoxHitTestResult result, Offset position) =>
      result.addWithPaintOffset(
        offset: (child.parentData! as StackParentData).offset,
        position: position,
        hitTest: (result, at) => child.hitTest(result, position: at),
      );

  /// It takes the touch for itself; one that only listens in, round the whole
  /// board, does not.
  static bool _takes(HitTestTarget target) =>
      target is RenderPointerListener &&
      target.behavior == HitTestBehavior.opaque;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final sheep = firstChild!;
    final board = lastChild!;
    _sheeps = false;
    if (_down.isNotEmpty) return _ask(board, result, position);
    reach.asked = true;
    final near = _ask(sheep, result, position);
    reach.asked = false;
    if (near) {
      if (reach.onPaper) _ask(board, result, position);
      return _sheeps = true;
    }
    final before = result.path.length;
    final onBoard = _ask(board, result, position);
    if (result.path.skip(before).any((entry) => _takes(entry.target))) {
      return true;
    }
    _sheeps = _ask(sheep, result, position);
    return _sheeps || onBoard;
  }
}

/// The sheep's box: only the sheep in it takes a touch, and, while it is in
/// the air, the place it left, whose tap does nothing. Asked before the cards
/// ([SheepReach.asked]) it has no more than its room just after a jump and the
/// paper under it.
class _SheepBox extends SingleChildRenderObjectWidget {
  const _SheepBox({required this.reach, required super.child});

  final SheepReach reach;

  @override
  RenderBox createRenderObject(BuildContext context) => _RenderSheepBox(reach);
}

class _RenderSheepBox extends RenderProxyBox {
  _RenderSheepBox(this.reach);

  final SheepReach reach;

  /// Takes the tap where it left, so that nothing under it does.
  late final _none = TapGestureRecognizer(debugOwner: this)..onTap = () {};

  bool _left(Offset position) => reach.left?.contains(position) ?? false;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    reach.onPaper = position.dy >= SheepOnBand.over;
    final first =
        reach.onPaper ||
        _left(position) ||
        (reach.near?.contains(position) ?? false);
    return (first || !reach.asked) && super.hitTest(result, position: position);
  }

  @override
  bool hitTestSelf(Offset position) => _left(position);

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerDownEvent && _left(event.localPosition)) {
      _none.addPointer(event);
    }
  }

  @override
  void dispose() {
    _none.dispose();
    super.dispose();
  }
}
