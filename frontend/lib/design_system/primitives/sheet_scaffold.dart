import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../feel/foot_guard.dart';
import '../feel/leaving.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/game_scopes.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import '../skin/system_bars.dart';
import 'paper_grain.dart';
import 'primary_button.dart';
import 'text_action.dart';
import 'screen_frame.dart';

/// Opens [builder]'s [SheetScaffold] from the bottom over the scrim, on the
/// ground of the screen it is opened from (a sheet opened on a day screen is
/// lit as day). It closes by its own button, a tap on the scrim, or Back;
/// never by a drag. A phone's back gesture (an edge swipe, gesture
/// navigation) reaches the page as a touch until the system claims it and
/// cancels it: a sheet that could be dragged was swept shut by that touch,
/// and the Back after it then did the screen's Back too (03 went to 02; 02
/// asked to leave again). A sheet is dressed as the screen it is opened from
/// is ([DressScope]), and lit as it is: so it is opened from a context UNDER
/// the screen's `ScreenFrame` (a widget its body holds, or a `Builder` in it;
/// asserted, [FrameMark]): a State's own `context` is above the frame and
/// misses the dress, ground and light it declares (the deck page's card sheet
/// once came up plain on a paper page). None opens from a screen that is going
/// ([LeavingScope]): it would lie over the next.
Future<T?> showSkinSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  assert(FrameMark.under(context));
  if (LeavingScope.now(context)) return Future.value();
  final scopes = GameScopes.capture(context);
  final close = _closesOver(context);
  return showModalBottomSheet<T>(
    context: context,
    builder: (sheetContext) => scopes.wrap(Builder(builder: builder)),
    isScrollControlled: true,
    // One back gesture, one thing: its touch never moves the sheet.
    enableDrag: false,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: context.skin.scrim,
    elevation: 0,
    clipBehavior: Clip.none,
    constraints: const BoxConstraints(maxWidth: ScreenFrame.maxWidth),
  ).whenComplete(close);
}

/// Opens [builder]'s content as a dialog over the scrim, on the ground of the
/// screen it is opened from: a panel of that ground (the skin's dialog theme),
/// so buttons in it keep the contrast they have on the screen behind.
Future<T?> showSkinDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  assert(FrameMark.under(context));
  final scopes = GameScopes.capture(context);
  final close = _closesOver(context);
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: context.skin.scrim,
    builder: (dialogContext) => scopes.wrap(Builder(builder: builder)),
  ).whenComplete(close);
}

/// To be called as a sheet over [context]'s screen begins to close, however
/// it does: the second tap of a double tap on its button is not a press of
/// the screen's own under it ([FootGuard]). The screen never hears a finger
/// on a sheet, so the double tap counts from the close.
VoidCallback _closesOver(BuildContext context) {
  final guard = FootGuardScope.of(context);
  return () => guard
    ?..lifted()
    ..arrive(byHand: true);
}

/// A sheet's "Close": the quiet outlined button on a plain screen (as it was),
/// plain serif words on a paper one (a [TextAction]: no piece laid on the sheet's
/// own paper).
class SheetClose extends StatelessWidget {
  const SheetClose({super.key, required this.label, required this.onPressed});

  final Words label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => context.dress.isPaper
      ? TextAction(label: label, onPressed: onPressed)
      : PrimaryButton.quiet(
          label: label,
          onPressed: onPressed,
          size: ButtonSize.compact,
        );
}

/// A sheet of paper slid up from the bottom, its top edge lit by the
/// selection colour of the ground it covers: the body, then [actions] in a
/// row (the mocks use `ButtonSize.compact` buttons here). Its content is on
/// paper, or on the night's panel ([navy]).
class SheetScaffold extends StatelessWidget {
  const SheetScaffold({
    super.key,
    required Widget this.child,
    this.actions = const [],
    this.navy = false,
  }) : builder = null;

  /// A sheet whose body is laid out for the height it has over [actions].
  const SheetScaffold.sized({
    super.key,
    required Widget Function(double room) this.builder,
    this.actions = const [],
  }) : child = null,
       navy = false;

  final Widget? child;
  final Widget Function(double room)? builder;

  /// The set-up panel's navy paper instead of bone: for a sheet with a field
  /// to write in, itself bone, which would not show on bone.
  final bool navy;

  /// Buttons along the bottom; each takes its own width unless wrapped in
  /// [Expanded].
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final top = BorderRadius.vertical(
      top: Radius.circular(skin.shape.sheetRadius),
    );
    final media = MediaQuery.of(context);
    // The navigation bar's icons are over the paper here.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBarsOver(skin.ground(_ground)),
      child: _sheet(context, top, media),
    );
  }

  GroundKind get _ground => navy ? GroundKind.night : GroundKind.paper;

  Widget _sheet(BuildContext context, BorderRadius top, MediaQueryData media) {
    final dressed = context.dress.isPaper;
    // Dressed up the sheet has no lit edge (a strip of the selection's colour
    // along its top was a line): the torn paper is its edge.
    final sheet = Container(
      padding: dressed ? EdgeInsets.zero : const EdgeInsets.only(top: Space.xs),
      decoration: dressed
          ? null
          : BoxDecoration(color: context.ground.selection, borderRadius: top),
      child: Container(
        decoration: BoxDecoration(
          color: navy ? context.skin.night.panel : context.ground.paper,
          image: dressed ? PaperGrain.image : null,
          borderRadius: top,
        ),
        padding: EdgeInsets.fromLTRB(
          Space.gutter,
          Space.lgPlus,
          Space.gutter,
          Space.screenBottom +
              media.viewPadding.bottom +
              media.viewInsets.bottom,
        ),
        child: GroundScope(
          ground: _ground,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // A sheet taller than the screen (large text, a small phone)
              // scrolls its body; the actions stay in reach.
              Flexible(
                child: builder == null
                    ? SingleChildScrollView(child: child)
                    : LayoutBuilder(
                        builder: (context, box) =>
                            FadingScroll(child: builder!(box.maxHeight)),
                      ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: Space.lg),
                Row(spacing: Space.smPlus, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
    // Dressed up the top edge is torn, not cut: a sheet of paper pulled from
    // a pad.
    return dressed ? ClipPath(clipper: const TornTop(), child: sheet) : sheet;
  }
}

/// The torn top edge of a sheet: a seeded line that wanders a few pixels, so
/// every sheet is torn the same way on every phone. Cut once per size; a
/// sheet is one piece of paper, never one per list item.
class TornTop extends CustomClipper<Path> {
  const TornTop();

  /// The tear: its step along the edge and how far it wanders.
  static const step = 9.0;
  static const wander = 3.0;

  @override
  Path getClip(Size size) {
    final random = math.Random(5);
    final path = Path()..moveTo(0, wander);
    for (var x = step; x < size.width + step; x += step) {
      path.lineTo(math.min(x, size.width), random.nextDouble() * wander);
    }
    return path
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(TornTop old) => false;
}
