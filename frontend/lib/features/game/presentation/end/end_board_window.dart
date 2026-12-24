import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../design_system/layout/space.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/primitives/board_pieces.dart';
import '../../../../design_system/primitives/end_lantern.dart';
import '../../../../design_system/primitives/one_light.dart';
import '../../../../design_system/primitives/paper_scrap.dart';
import '../../../../design_system/primitives/sliced_art.dart';
import '../../domain/end_board.dart';
import '../../domain/end_board_marks.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/end_night_view.dart';
import '../../domain/end_reveal.dart';
import 'end_cards.dart';
import 'end_head.dart';
import 'end_night.dart';
import 'end_night_links.dart';
import 'end_reveal.dart';

// The end board's window (split from end_board_view.dart): the board itself,
// between the fixed eave and the fixed foot.

/// The board's window: the frame, the cards and what hangs on them, the
/// light, the lantern; scrolling when the plan says so, opened where the plan
/// says ([EndBoardPlan.initialScroll]), or on its head when no reveal plays.
class EndBoardWindow extends StatefulWidget {
  const EndBoardWindow({super.key, required this.plan, this.scrollController});

  final EndBoardPlan plan;
  final ScrollController? scrollController;

  @override
  State<EndBoardWindow> createState() => _EndBoardWindowState();
}

class _EndBoardWindowState extends State<EndBoardWindow> {
  ScrollController? _own;
  EndNight? _night;
  int? _shown;
  double? _dayOffset;

  /// Whether this board stood through the reveal, on the hanged: null until
  /// it is built, false again once the reveal is over. One that saw none
  /// opens on its head.
  bool? _revealing;

  /// Whether the board is on its way up to its head.
  bool _rising = false;
  double? _opensAt;

  /// Whether this phone's own mark was on when last read.
  bool? _youMarked;

  /// Where the board was last brought for the night: the step shown and the
  /// scroll it brings, read from the plan as it is now, so a step already
  /// gliding there is not started again. A plan made again (a turned phone,
  /// a new text size) brings the board where that plan says, as if opened
  /// there, whatever moved it since.
  (int, double)? _aimed;

  ScrollController get _controller =>
      widget.scrollController ?? (_own ??= ScrollController());

  @override
  void didUpdateWidget(EndBoardWindow old) {
    super.didUpdateWidget(old);
    // The plan made again: once laid out, the night's step is brought into
    // view where the new plan has it (the plan's own room is laid out first).
    if (_shown != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _aim(glide: false);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final you = widget.plan.cards.where((c) => c.you).firstOrNull;
    final marked = you != null && EndMarksScope.of(context).marked(you.id);
    if (marked && _youMarked == false) _bringYou();
    _youMarked = marked;
    final revealing = EndRevealScope.maybeOf(context) != null;
    if ((_revealing ?? false) && !revealing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _riseToHead();
      });
    }
    _opensAt ??= !revealing && (widget.plan.head?.moved ?? false)
        ? 0
        : widget.plan.initialScroll;
    _revealing = revealing;
    final night = EndNightScope.read(context);
    if (night == _night) return;
    _night?.removeListener(_stepped);
    _night = night?..addListener(_stepped);
  }

  @override
  void dispose() {
    _night?.removeListener(_stepped);
    _own?.dispose();
    super.dispose();
  }

  /// A step of the night shown: on a board that scrolls, every card it is
  /// about is brought whole into view, under the eave and above the foot's
  /// lip, moving the board as little as it can; the deal brings the board
  /// to the top with "you" in view. Back at the result, the board stands
  /// where it stood by day, exactly (kept in the new plan's bounds when the
  /// plan was made again at night).
  void _stepped() {
    final night = _night;
    final shown = night?.step;
    if (shown == _shown) return;
    final c = _controller;
    final scrolled = widget.plan.scrolls && c.hasClients;
    if (_shown == null && scrolled) _dayOffset = _rising ? 0 : c.offset;
    _shown = shown;
    if (shown == null) {
      _aimed = null;
      final day = _dayOffset;
      _dayOffset = null;
      if (scrolled && day != null) {
        final p = c.position;
        c.jumpTo(day.clamp(p.minScrollExtent, p.maxScrollExtent));
      }
      return;
    }
    _aim(glide: !night!.cut);
  }

  /// Every card has turned: a board that opened down on the hanged glides up
  /// to its head, when that tells how this phone's card moved.
  void _riseToHead() {
    final c = _controller;
    if (!(widget.plan.head?.moved ?? false) || !c.hasClients) return;
    if (c.offset == 0) return;
    if (_shown != null) {
      _dayOffset = 0;
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) return c.jumpTo(0);
    _rising = true;
    unawaited(
      c
          .animateTo(0, duration: Motion.settle, curve: Motion.curve)
          .whenComplete(() => _rising = false),
    );
  }

  /// This phone's mark just set: by day, its own card glides whole into view
  /// ([youInView]), so the stamp it now wears is seen.
  void _bringYou() {
    final c = _controller;
    if (_shown != null || !c.hasClients) return;
    final to = youInView(widget.plan, c.offset);
    if (to == c.offset) return;
    if (MediaQuery.disableAnimationsOf(context)) return c.jumpTo(to);
    unawaited(c.animateTo(to, duration: Motion.settle, curve: Motion.curve));
  }

  /// Brings the board where the plan, as it is now, has the step shown
  /// ([nightViewOf]); nothing when it is there already. A new step glides
  /// there; a plan made again jumps, as the board would stand had the night
  /// been opened at this size.
  void _aim({required bool glide}) {
    final night = _night, shown = _shown;
    final c = _controller;
    if (night == null || shown == null) return;
    if (!widget.plan.scrolls || !c.hasClients) return;
    final position = c.position;
    final plan = widget.plan.atNight;
    final players = nightPlayersOf(plan, night);
    // A step about no player's card (a role that lay in the middle) is told
    // in the foot: the board stays where it stands.
    if (players.isEmpty && !night.opening) return;
    final to = nightStandOf(
      plan,
      night.current,
      players,
      deal: night.opening,
    ).scroll.clamp(position.minScrollExtent, position.maxScrollExtent);
    final aim = (shown, to);
    // Gliding there already; a jump is to where the board is now.
    if (glide && aim == _aimed) return;
    _aimed = aim;
    if (to == position.pixels) return;
    if (glide) {
      unawaited(c.animateTo(to, duration: Motion.settle, curve: Motion.curve));
    } else {
      c.jumpTo(to);
    }
  }

  /// The board stands in from the screen's edge by half the margin.
  static const _side = EndMetrics.boardMargin / 2;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final driver = EndRevealScope.maybeOf(context);
    // What holds still in the reveal is its own layer, painted once; the
    // settled board keeps the same layers, so settling changes no element
    // above a control (a touch that settles the board is still the control's).
    Widget still(Widget piece) => RepaintBoundary(child: piece);
    final frame = Rect.fromLTWH(
      _side,
      EndMetrics.roof,
      plan.boardWidth,
      plan.boardHeight,
    );
    Widget light(List<Rect> pools) => BoardLight(
      size: Size(plan.boardWidth, plan.boardHeight),
      light: plan.light,
      pools: pools,
    );
    // The board's content: the roof's height of air above the frame, for the
    // lantern's hook and the eave.
    const origin = Offset(_side, EndMetrics.roof);
    final content = SizedBox(
      width: plan.screen.width,
      height: plan.boardHeight + EndMetrics.roof,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: _side,
            top: EndMetrics.roof,
            width: plan.boardWidth,
            height: plan.boardHeight,
            child: still(const BoardFrame(child: SizedBox.expand())),
          ),
          // The settled board, hidden as it is while the night plays.
          Positioned.fill(
            child: NightHides(
              child: Stack(
                clipBehavior: Clip.none,
                children: _settled(plan, driver, frame, origin, light),
              ),
            ),
          ),
          Positioned.fill(
            child: NightBoard(plan: plan.atNight, origin: origin),
          ),
        ],
      ),
    );
    final night = EndNightScope.read(context);
    final window = ClipRect(
      child: OneLightScope(
        light: OneLight(plan.light + origin),
        child: plan.scrolls
            ? SingleChildScrollView(
                controller: _controller,
                physics: const ClampingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _OpensAt(_opensAt!),
                    still(content),
                    _NightRoom(plan: plan.atNight),
                  ],
                ),
              )
            : content,
      ),
    );
    if (night == null) return window;
    // At night a tap is the next step (or finishes the one playing), a swipe
    // to the left the next and to the right the one before.
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onTap: night.next,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < 0) night.next();
        if (v > 0) night.back();
      },
      child: window,
    );
  }

  /// The settled board's pieces over its frame: what hangs on the cards, the
  /// cards, the light and the lantern, and the reveal's moments.
  List<Widget> _settled(
    EndBoardPlan plan,
    EndRevealDriver? driver,
    Rect frame,
    Offset origin,
    Widget Function(List<Rect> pools) light,
  ) {
    Widget still(Widget piece) => RepaintBoundary(child: piece);
    return [
      if (plan.head case final head?) EndHeadView(head: head, origin: origin),
      StrandTwines(plan: plan, origin: origin),
      for (final pick in plan.picks)
        HunterTwine(plan: plan, pick: pick, origin: origin),
      for (final c in plan.cards)
        EndCardView(card: c, plan: plan, origin: origin),
      for (final c in plan.cards) EndTagsView(card: c, origin: origin),
      for (final pick in plan.picks) _slip(pick, origin),
      Positioned(
        left: _side,
        top: EndMetrics.roof,
        width: plan.boardWidth,
        height: plan.boardHeight,
        child: driver == null
            ? light([for (final c in plan.pool) c.rect])
            : revealPool(
                driver,
                light(const []),
                light([for (final c in plan.pool) c.rect]),
              ),
      ),
      Positioned(
        left: plan.lantern.left + _side,
        top: plan.lantern.top + EndMetrics.roof,
        child: still(const EndLantern()),
      ),
      if (driver?.reveal case final reveal?) ...[
        Positioned.fromRect(
          rect: frame,
          child: RevealDim(driver: driver!),
        ),
        for (final id in reveal.dead)
          Positioned.fromRect(
            rect: reveal.up[id]!.shift(origin),
            child: RevealHanged(
              driver: driver,
              card: plan.card(id),
              face: EndCardView.faceOf(
                plan.card(id),
                plan,
                up: reveal.up[id],
                litAt: reveal.big[id],
              ),
            ),
          ),
        for (final id in reveal.dead)
          Positioned.fromRect(
            rect: reveal.big[id]!.shift(origin),
            child: RevealStamp(driver: driver, card: plan.card(id)),
          ),
      ],
    ];
  }

  Widget _slip(EndPick pick, Offset origin) {
    final r = pick.slip;
    final slip = LitAt(
      rect: r,
      child: PaperSlip(label: EndCopy.picked.fill({'hunter': pick.hunterName})),
    );
    final driver = EndRevealScope.maybeOf(context);
    return Positioned(
      left: r.left + origin.dx,
      top: r.top + origin.dy,
      width: r.width,
      child: driver == null
          ? slip
          : revealPinned(driver, RevealBeat.pick, pick.pickId, slip),
    );
  }
}

/// Opens the scroll view it stands in at [at] (in the reveal the plan's
/// opening, the hanged in view: the seats never move while it plays), before
/// the board's first layout: whichever controller the view has, the first
/// frame is drawn there. Once; a plan made again later (a turned phone, at
/// night too) opens nothing.
class _OpensAt extends StatefulWidget {
  const _OpensAt(this.at);

  final double at;

  @override
  State<_OpensAt> createState() => _OpensAtState();
}

class _OpensAtState extends State<_OpensAt> {
  var _opened = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    Scrollable.maybeOf(
      context,
    )?.position.restoreOffset(widget.at, initialRestore: true);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// At night, room under a board that scrolls: its lowest card can stand
/// whole above the foot's lip. Nothing by day.
class _NightRoom extends StatelessWidget {
  const _NightRoom({required this.plan});

  final EndBoardPlan plan;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: EndNightScope.maybeOf(context)?.on ?? false ? nightRoomOf(plan) : 0,
  );
}
