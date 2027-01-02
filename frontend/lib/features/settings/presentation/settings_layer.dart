import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/router/back_policy.dart';
import '../../../design_system/copy/copy.dart';
import '../../../design_system/feel/haptics.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/face_up.dart';
import '../../../design_system/primitives/foot_row.dart';
import '../../../design_system/primitives/primary_button.dart';
import '../../../design_system/primitives/screen_frame.dart';
import '../../../design_system/primitives/screen_head.dart';
import '../../../design_system/primitives/square_foot.dart';
import '../../../design_system/skin/dress.dart';
import '../../../design_system/skin/ground.dart';
import '../../../design_system/skin/ground_scope.dart';
import '../../../design_system/skin/skin.dart';
import 'settings_opener.dart';
import 'settings_sheet.dart';

/// This phone's settings, one layer over every screen ([child]): the cog at
/// the bottom left, and the sheet it opens over the screen's board.
///
/// It is no route and no screen: the one under it goes on (its clock, its
/// moves, a request on its way, what was picked or typed), may change into
/// another, and none of that closes the sheet; nothing asked "which screen is
/// this" sees it (`BackPolicy.place`, `mayReloadNow`). It shows nothing of the
/// game. While it is open the screen's own foot is away ([FootTaken]) and
/// "Close" stands there; Close, the cog, a touch anywhere beside the sheet,
/// Back and a screen reader's dismiss all close it and do nothing else: the
/// second tap of a double tap ([kDoubleTapTimeout]) falls on nothing, where
/// the first one fell; a hold there and a touch elsewhere count at once.
///
/// The screens have an overlay of their own under all this: what they draw over
/// themselves (a held face, a night result, a card in flight) is under it too.
/// While a face is up the cog is out of sight ([FacesUp]).
class SettingsLayer extends ConsumerStatefulWidget {
  const SettingsLayer({
    super.key,
    this.offered = true,
    this.openDay = false,
    required this.atTable,
    required this.child,
  });

  /// Whether the cog is there (not while the app is still opening); a sheet
  /// already open stays, with its cog.
  final bool offered;

  /// Whether the screen under it is not the night's, so "Vibration" turned on
  /// may give its sample (`Haptics`).
  final bool openDay;

  /// Whether the screen under it is a table's, where "Sound" does something.
  final bool atTable;
  final Widget child;

  @override
  ConsumerState<SettingsLayer> createState() => _SettingsLayerState();
}

class _SettingsLayerState extends ConsumerState<SettingsLayer>
    with SingleTickerProviderStateMixin {
  final _cog = GlobalKey();
  late final _rise = AnimationController(vsync: this)
    ..addStatusListener((_) => setState(() {}));
  var _open = false;

  /// Runs while a tap may still be the second of the two that closed it.
  Timer? _closing;

  /// Where the finger now on this layer landed, and where one closed it.
  Offset? _touch;
  Offset? _closedAt;

  /// Whether no sheet of a screen's lies over this; runs while a tap may still
  /// be the second of the two that closed one, and whether the last touch was.
  var _onTop = true;
  Timer? _uncovered;
  var _second = false;

  late final _faces = FacesUpNow(() {
    if (mounted) setState(() {});
  });

  /// The titles and clocks on the screens under this, where they end, and
  /// whether a face lies over them.
  final _heads = HeadsNow();
  var _headsEnd = 0.0;
  var _covered = false;
  var _following = false;

  void _toggle() {
    _rise.duration = Motion.within(context, Motion.settle);
    setState(() => _open = !_open);
    if (_open) {
      _closing?.cancel();
      _headsEnd = _heads.end;
      _covered = _heads.covered;
      if (!_following) _followHeads();
      _rise.forward();
      return;
    }
    _rise.reverse();
    _closedAt = _touch;
    _closing = Timer(kDoubleTapTimeout, () => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => _readCogNext());
  }

  /// While the sheet is open the screen under it may change, its title with
  /// it: looked at after each frame there is, asking for none.
  void _followHeads([Duration? _]) {
    _following = mounted && _open;
    if (!_following) return;
    final end = _heads.end;
    final covered = _heads.covered;
    if ((end - _headsEnd).abs() > 1 || covered != _covered) {
      setState(() {
        _headsEnd = end;
        _covered = covered;
      });
    }
    WidgetsBinding.instance.addPostFrameCallback(_followHeads);
  }

  void _close() {
    if (_open) _toggle();
  }

  void _press() {
    // A screen reader's press is no touch.
    if (_touch == null || !_second) _toggle();
  }

  /// One sheet at a time: a screen's own, come over this one, closes it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    if (onTop == _onTop) return;
    _onTop = onTop;
    _uncovered?.cancel();
    if (onTop) {
      _uncovered = Timer(kDoubleTapTimeout, () {});
    } else if (_open) {
      _open = false;
      _rise.reverse();
    }
  }

  /// A screen reader goes on from the cog, where it was.
  void _readCogNext() => _cog.currentContext
      ?.findRenderObject()
      ?.sendSemanticsEvent(const FocusSemanticEvent());

  @override
  void dispose() {
    _closing?.cancel();
    _uncovered?.cancel();
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BackHandler(
    open: _open,
    onBack: _close,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ScreenHeads(
          heads: _heads,
          child: FacesUp(
            faces: _faces,
            child: FootTaken(
              taken: _open,
              child: BackMute(
                muted: _open,
                child: ExcludeFocus(
                  excluding: _open,
                  // Two boundaries: a face or a card moving in the overlay
                  // paints neither the screen under it nor this layer again.
                  child: RepaintBoundary(
                    child: Overlay.wrap(
                      child: RepaintBoundary(child: widget.child),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        DressScope(
          dress: Dress.paper,
          child: GroundScope(
            ground: GroundKind.night,
            fill: false,
            child: OpenDay(
              open: widget.openDay,
              child: Builder(builder: _over),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _over(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    final foot = safe + SquareFoot.edge;
    final side = math.max(0, screen.width - ScreenFrame.maxWidth) / 2;
    final button = (screen.width - FootRow.widthOf(context)) / 2;
    final beam = foot + ButtonSize.large.primaryHeight;
    final sheetFoot = beam + _overBeam;
    final sheetTop =
        math.max(_headsEnd, MediaQuery.viewPaddingOf(context).top) + Space.sm;
    final cogInSight = _open || !_faces.any;
    final layer = Stack(
      fit: StackFit.expand,
      children: [
        if (!_rise.isDismissed)
          IgnorePointer(
            ignoring: !_open,
            child: ExcludeSemantics(
              excluding: !_open,
              child: BlockSemantics(
                blocking: _open,
                child: Semantics(
                  scopesRoute: true,
                  namesRoute: true,
                  explicitChildNodes: true,
                  label: SettingsCopy.spoken,
                  onDismiss: _close,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTap: _close,
                      ),
                      Positioned(
                        top: _headsEnd > 0 && !_covered
                            ? _headsEnd
                            : -BoardDim.under,
                        bottom: beam,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: RepaintBoundary(child: BoardDim(ink: _rise)),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        bottom: beam,
                        left: side,
                        right: side,
                        child: _rising(
                          SettingsSheet(
                            rows: settingRows(
                              context,
                              ref,
                              atTable: widget.atTable,
                            ),
                            room: screen.height - sheetFoot - sheetTop,
                          ),
                        ),
                      ),
                      if (_open)
                        Positioned(
                          bottom: foot,
                          left: button,
                          right: button,
                          child: PrimaryButton(
                            label: RoleSheetCopy.close,
                            size: ButtonSize.large,
                            onPressed: _close,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (widget.offered || _open)
          Positioned(
            left: side + FootRow.edge,
            bottom: foot,
            child: Visibility(
              visible: cogInSight,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: SettingsOpener(
                key: _cog,
                open: _open,
                onTap: cogInSight ? _press : null,
              ),
            ),
          ),
        if (_closedAt case final at? when _closing?.isActive ?? false)
          Positioned.fromRect(
            rect: Rect.fromCircle(center: at, radius: Sizes.finger),
            child: GestureDetector(
              // Nothing in the foot is held; on the board a hold goes through.
              behavior: at.dy > screen.height - sheetFoot
                  ? HitTestBehavior.opaque
                  : HitTestBehavior.translucent,
              excludeFromSemantics: true,
              onTap: () {},
            ),
          ),
      ],
    );
    return Listener(
      onPointerDown: (event) {
        _touch = event.localPosition;
        _second = _uncovered?.isActive ?? false;
      },
      // After the tap this touch was.
      onPointerUp: (_) => scheduleMicrotask(() => _touch = null),
      onPointerCancel: (_) => _touch = null,
      child: layer,
    );
  }

  /// From the board's lower beam to the sheet.
  static const _overBeam = Space.mdPlus;

  /// The sheet comes up whole from behind the board's lower beam, and a touch
  /// on its bare paper is not one beside it. It is cut at the beam and moved,
  /// never faded: a fade would take a phone a surface of the sheet's size on
  /// every frame.
  Widget _rising(Widget sheet) => RepaintBoundary(
    child: ClipRect(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: SlideTransition(
          position: _rise
              .drive(CurveTween(curve: Motion.curve))
              .drive(Tween(begin: Motion.under, end: Offset.zero)),
          child: RepaintBoundary(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                0,
                Space.lg,
                _overBeam,
              ),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: () {},
                child: sheet,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The screen's board under the sheet, dimmed by the kit's scrim: in full from
/// [under] below the title and the clock, which stay as they are, with an edge
/// just soft enough that no line is cut across the picture; softer above the
/// foot. On a screen with no title all of it is dimmed. It comes and goes by
/// its own colour, [ink] of it, with no layer of opacity.
class BoardDim extends StatelessWidget {
  const BoardDim({super.key, required this.ink});

  final Animation<double> ink;

  /// From nothing to all of it, under the title.
  static const under = Space.sm;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _DimPaint(context.skin.scrim, ink));
}

class _DimPaint extends CustomPainter {
  _DimPaint(this.scrim, this.ink) : super(repaint: ink);

  final Color scrim;
  final Animation<double> ink;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = scrim.withValues(alpha: scrim.a * ink.value);
    final none = scrim.withValues(alpha: 0);
    double share(double edge) => math.min(0.5, edge / math.max(1, size.height));
    final box = Offset.zero & size;
    canvas.drawRect(
      box,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [none, dark, dark, none],
          stops: [0, share(BoardDim.under), 1 - share(Space.xxl), 1],
        ).createShader(box),
    );
  }

  @override
  bool shouldRepaint(_DimPaint old) => old.scrim != scrim || old.ink != ink;
}
