import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/models/role.dart';
import '../../../../design_system/primitives/fit_line.dart';
import '../../../../design_system/primitives/paper_piece.dart';
import '../../../../design_system/primitives/player_token.dart';
import '../../../../design_system/skin/dress_style.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board_cards.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/outcome_view.dart';
import 'end_night.dart';
import 'end_reveal.dart';
import 'try_rules.dart';
import 'try_slip_place.dart';

/// A trial: a slip comes out of the seer's card and lies on the settled
/// board: "Cleo saw / Esme's Werewolf." It takes no touch and stays where it
/// is while the board scrolls; where that leaves it over a name, it moves
/// off once the board is still. What happened takes it away and brings it
/// back. With reduced motion it lies there.
class TrySlip extends StatefulWidget {
  const TrySlip({
    super.key,
    required this.saw,
    required this.plan,
    required this.child,
  });

  /// `--dart-define=TRY_SLIP=tap`: at the first touch on the board; `=<ms>`:
  /// that long after the board is still, or at a touch before. The one place
  /// that says when.
  static String when = const String.fromEnvironment('TRY_SLIP');
  static bool get on => when == 'tap' || after != null;
  static int? get after => int.tryParse(when);

  static const slipKey = ValueKey('try-slip');

  final TrySaw saw;
  final EndBoardPlan? Function() plan;
  final Widget child;

  @override
  State<TrySlip> createState() => _TrySlipState();
}

class _TrySlipState extends State<TrySlip> with SingleTickerProviderStateMixin {
  static const _flight = Duration(milliseconds: 560);

  late final _clock = AnimationController(vsync: this);
  final _slip = GlobalKey();
  Timer? _wait;
  EndBoardPlan? _laid;
  var _listening = false;
  var _shown = false;
  var _still = false;
  var _night = false;
  var _scrolling = false;
  var _scroll = 0.0;
  int? _finger;
  var _asked = false;

  /// Where it goes from and to (its middle); out of the card, or along.
  Offset? _from, _to;
  var _fromCard = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    _still = media.disableAnimations || media.accessibleNavigation;
    _night = EndNightScope.maybeOf(context)?.on ?? false;
    if (EndRevealScope.maybeOf(context) != null) return;
    if (_shown) return _afterLayout(_settleAgain);
    _listen(true);
    _wait?.cancel();
    if (_night) return;
    if (_still) {
      _afterLayout(_show);
    } else if (TrySlip.after case final ms?) {
      _wait = Timer(Duration(milliseconds: ms), _show);
    }
  }

  void _afterLayout(VoidCallback then) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) then();
      });

  void _listen(bool on) {
    if (on == _listening) return;
    _listening = on;
    final router = GestureBinding.instance.pointerRouter;
    on ? router.addGlobalRoute(_touched) : router.removeGlobalRoute(_touched);
  }

  /// A finger put down on the board and lifted: not one on the foot's
  /// buttons, and a board it set moving stands still first.
  void _touched(PointerEvent event) {
    if (event is PointerDownEvent) {
      final plan = widget.plan();
      final page = context.findRenderObject() as RenderBox?;
      if (_night || plan == null || page == null) return;
      final y = page.globalToLocal(event.position).dy;
      if (y >= plan.boardTop - EndMetrics.roof &&
          y < plan.boardTop + plan.viewHeight) {
        _finger = event.pointer;
      }
    } else if (event is PointerUpEvent && event.pointer == _finger) {
      _finger = null;
      _scrolling ? _asked = true : _show();
    }
  }

  bool _scrolled(Notification n) {
    if (n is ScrollMetricsNotification) _scroll = n.metrics.pixels;
    if (n is ScrollNotification) {
      _scroll = n.metrics.pixels;
      if (n is ScrollStartNotification) _scrolling = true;
      if (n is ScrollEndNotification) {
        _scrolling = false;
        if (_asked) _afterLayout(_show);
        if (_shown) _afterLayout(_settleAgain);
      }
    }
    return false;
  }

  /// Laid out unseen for one frame, then out of the card.
  void _show() {
    if (!mounted || _shown || _night) return;
    _listen(false);
    _wait?.cancel();
    setState(() => _shown = true);
    _afterLayout(_place);
  }

  Size? get _size =>
      (_slip.currentContext?.findRenderObject() as RenderBox?)?.size;

  void _place() {
    final plan = widget.plan(), size = _size;
    if (plan == null || size == null) return;
    final seer = widget.saw.seer.seat.id;
    _laid = plan;
    _go(
      cardInPage(plan, _scroll, seer),
      slipPlace(plan, _scroll, size, seer),
      fromCard: true,
    );
  }

  /// The board moved or was laid out again under it.
  void _settleAgain() {
    final plan = widget.plan(), size = _size, at = _to;
    if (_night || plan == null || size == null) return;
    if (at == null) return _place();
    final lies = Rect.fromCenter(
      center: at,
      width: size.width,
      height: size.height,
    );
    if (identical(plan, _laid) && !coversKept(lies, plan, _scroll)) return;
    _laid = plan;
    final to = slipPlace(plan, _scroll, size, widget.saw.seer.seat.id);
    if (to != at) _go(at, to, fromCard: false);
  }

  void _go(Offset from, Offset to, {required bool fromCard}) {
    setState(() {
      _from = from;
      _to = to;
      _fromCard = fromCard;
    });
    _clock.duration = fromCard ? _flight : Motion.settle;
    if (_still) {
      _clock.value = 1;
    } else {
      unawaited(_clock.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _listen(false);
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: NotificationListener<Notification>(
          onNotification: _scrolled,
          child: widget.child,
        ),
      ),
      if (_shown && !_night)
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _clock,
              builder: (context, slip) => _flying(slip!),
              child: Align(
                alignment: Alignment.topLeft,
                child: RepaintBoundary(
                  key: _slip,
                  child: _Slip(key: TrySlip.slipKey, saw: widget.saw),
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _flying(Widget slip) {
    final from = _from, to = _to, size = _size;
    if (from == null || to == null || size == null) {
      return Opacity(opacity: 0.01, child: slip);
    }
    final q = (1 - math.cos(math.pi * _clock.value)) / 2;
    final out = _fromCard ? q : 1.0;
    final at =
        Offset.lerp(from, to, q)! -
        Offset(0, _fromCard ? math.sin(math.pi * q) * 22 : 0);
    final half = size.center(Offset.zero);
    final scale = 0.3 + 0.7 * out;
    return Transform(
      transform: Matrix4.identity()
        ..translateByDouble(at.dx, at.dy, 0, 1)
        ..rotateZ((-9 + 7 * out) * math.pi / 180)
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-half.dx, -half.dy, 0, 1),
      child: slip,
    );
  }
}

/// The seer's sign and two lines; with a long name, both signs.
class _Slip extends StatelessWidget {
  const _Slip({super.key, required this.saw});

  static const _longest = 12;

  final TrySaw saw;

  @override
  Widget build(BuildContext context) {
    final seer = saw.seer.seat, seen = saw.seen.seat;
    final style = context.skin.typography.name.copyWith(
      color: PaperPiece.inkOf(context, PaperPart.scrap),
    );
    final said = EndCopy.sawWerewolf.fill({
      'seer': seer.name,
      'seen': seen.name,
    });
    Widget sign(EndSeat who) =>
        PlayerToken(who.seat.token, size: TokenSize.lobby);
    final long = math.max(seer.name.length, seen.name.length) > _longest;
    return Semantics(
      label: said.replaceAll('\n', ' '),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth:
              MediaQuery.sizeOf(context).width - 2 * EndMetrics.boardMargin,
        ),
        child: PaperPiece(
          part: PaperPart.scrap,
          id: TrySlip.slipKey,
          level: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.sm,
              vertical: Space.xs,
            ),
            child: long
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: Space.xs,
                        children: [
                          sign(saw.seer),
                          Text(EndCopy.saw, style: style),
                          sign(saw.seen),
                        ],
                      ),
                      Text(RoleId.werewolf.displayName, style: style),
                    ],
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: Space.xs,
                    children: [
                      sign(saw.seer),
                      Flexible(
                        child: FitWords(
                          said,
                          style: style,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
