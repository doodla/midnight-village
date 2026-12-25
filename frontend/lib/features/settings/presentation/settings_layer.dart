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
/// While a face is up the cog is out of sight ([FacesUp]). Under the page none
/// is up ([PageOver]): the phone is held out to somebody else as it closes.
class SettingsLayer extends ConsumerStatefulWidget {
  const SettingsLayer({
    super.key,
    this.offered = true,
    this.openDay = false,
    required this.atTable,
    this.codePage,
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

  /// The page "Show the code" opens, which calls what it is given to close;
  /// null, or none given: no such row. Asked for only while the sheet is open.
  final Widget? Function(WidgetRef ref, VoidCallback onClose)? codePage;
  final Widget child;

  @override
  ConsumerState<SettingsLayer> createState() => _SettingsLayerState();
}

class _SettingsLayerState extends ConsumerState<SettingsLayer>
    with TickerProviderStateMixin {
  final _cog = GlobalKey();
  late final _rise = AnimationController(vsync: this)
    ..addStatusListener((_) => setState(() {}));
  var _open = false;

  /// The page over the sheet, as it was when its row was tapped, until it is
  /// out of sight. It has the whole phone; the settings close with it.
  Widget? _page;
  late final _pageIn = AnimationController(vsync: this)
    ..addStatusListener(
      (status) => setState(() {
        if (status.isDismissed) _page = null;
      }),
    );

  /// The page is all there: the sheet and the cog under it are not built.
  bool get _pageAlone => _open && _page != null && _pageIn.isCompleted;

  /// Runs while a tap may still be the second of the two that closed it.
  Timer? _closing;

  /// Where the finger now on this layer landed, and where one closed it.
  Offset? _touch;
  Offset? _closedAt;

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
    if (_page == null) {
      _rise.reverse();
    } else {
      // What comes back under the page is the game, not the sheet.
      _rise.value = 0;
      _pageIn.duration = Motion.within(context, Motion.quick);
      unawaited(_pageIn.reverse());
    }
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

  void _showPage(Widget page) {
    if (!_open || _page != null) return;
    setState(() => _page = page);
    _pageIn.duration = Motion.within(context, Motion.quick);
    unawaited(_pageIn.forward());
  }

  @override
  void didUpdateWidget(SettingsLayer old) {
    super.didUpdateWidget(old);
    if (_page != null && widget.codePage == null) _close();
  }

  /// A screen reader goes on from the cog, where it was.
  void _readCogNext() => _cog.currentContext
      ?.findRenderObject()
      ?.sendSemanticsEvent(const FocusSemanticEvent());

  @override
  void dispose() {
    _closing?.cancel();
    _rise.dispose();
    _pageIn.dispose();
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
            child: PageOver(
              over: _page != null,
              whole: _pageAlone,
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
    final sheetFoot = foot + ButtonSize.large.primaryHeight + Space.mdPlus;
    final sheetTop =
        math.max(_headsEnd, MediaQuery.viewPaddingOf(context).top) + Space.sm;
    final cogInSight = _open || !_faces.any;
    final page = _page;
    final alone = _pageAlone;
    final code = _open && !alone ? widget.codePage?.call(ref, _close) : null;
    final layer = Stack(
      fit: StackFit.expand,
      children: [
        if (!_rise.isDismissed && !alone)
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
                        bottom: foot + ButtonSize.large.primaryHeight,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: FadeTransition(
                            opacity: _rise,
                            child: const BoardDim(),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: sheetFoot,
                        left: side + Space.lg,
                        right: side + Space.lg,
                        child: _rising(
                          SettingsSheet(
                            rows: settingRows(
                              context,
                              ref,
                              atTable: widget.atTable,
                              onShowCode: code == null
                                  ? null
                                  : () => _showPage(code),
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
        if ((widget.offered || _open) && !alone)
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
                onTap: cogInSight ? _toggle : null,
              ),
            ),
          ),
        if (page != null) _whole(page),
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
      onPointerDown: (event) => _touch = event.localPosition,
      // After the tap this touch was.
      onPointerUp: (_) => scheduleMicrotask(() => _touch = null),
      onPointerCancel: (_) => _touch = null,
      child: layer,
    );
  }

  /// All of the phone: nothing under it is seen, heard or touched, and no touch
  /// goes through it on its way out.
  Widget _whole(Widget page) => BlockSemantics(
    // One page to its last frame, whatever goes or comes under it.
    key: const ValueKey(#page),
    blocking: _open,
    child: ExcludeSemantics(
      excluding: !_open,
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: SettingsCopy.showCode,
        onDismiss: _close,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () {},
          child: FadeTransition(opacity: _pageIn, child: page),
        ),
      ),
    ),
  );

  /// The sheet comes up from the board's lower beam, and a touch on its bare
  /// paper is not one beside it.
  Widget _rising(Widget sheet) => FadeTransition(
    opacity: _rise,
    child: SlideTransition(
      position: _rise
          .drive(CurveTween(curve: Motion.curve))
          .drive(Tween(begin: Motion.under, end: Offset.zero)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () {},
        child: sheet,
      ),
    ),
  );
}

/// The screen's board under the sheet, dimmed by the kit's scrim: in full from
/// [under] below the title and the clock, which stay as they are, with an edge
/// just soft enough that no line is cut across the picture; softer above the
/// foot. On a screen with no title all of it is dimmed.
class BoardDim extends StatelessWidget {
  const BoardDim({super.key});

  /// From nothing to all of it, under the title.
  static const under = Space.sm;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scrim = context.skin.scrim;
      final none = scrim.withValues(alpha: 0);
      double share(double edge) =>
          math.min(0.5, edge / math.max(1, box.maxHeight));
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [none, scrim, scrim, none],
            stops: [0, share(under), 1 - share(Space.xxl), 1],
          ),
        ),
      );
    },
  );
}
