import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../feel/phase_change.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import 'notice.dart';
import 'screen_frame.dart';

/// What a player sees where a widget broke, in place of Flutter's grey box: a
/// way back, "Try again" ([startOver]: the app opens where the server says the
/// player is). A screen that broke is the night's ground with the lantern out;
/// a wide part of one (its body, its main button) has the sign in its place,
/// once however many of its rows broke. A small part is left out, and the rest
/// of the screen goes on. Nothing is tried by itself, so an error that comes
/// back makes no loop.
class BrokenPart extends StatefulWidget {
  const BrokenPart({super.key, required this.startOver});

  final VoidCallback startOver;

  @override
  State<BrokenPart> createState() => _BrokenPartState();
}

class _BrokenPartState extends State<BrokenPart> {
  /// The share of the phone's page, both ways, from which a part is the screen,
  /// and from which it has the sign: 08's and 09's button is half a page wide.
  static const _screen = 0.6;
  static const _wide = 0.4;

  /// The part that has the sign, by the [ChangePart] it stands in.
  static final _signs = Expando<_BrokenPartState>();
  Element? _place;

  /// Whether no other part of the same [ChangePart] has the sign.
  bool _takesSign() {
    Element? place;
    context.visitAncestorElements((element) {
      if (element.widget is ChangePart) place = element;
      return place == null;
    });
    if (place case final at?) {
      if ((_signs[at] ?? this) != this) return false;
      _signs[at] = this;
      _place = at;
    }
    return true;
  }

  @override
  void deactivate() {
    if (_place case final at?) _signs[at] = null;
    _place = null;
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) {
    // The sign itself broke.
    if (context.findAncestorWidgetOfExactType<BrokenPart>() != null) {
      return const SizedBox.shrink();
    }
    final view = View.of(context);
    final screen = view.physicalSize / view.devicePixelRatio;
    final page = Size(
      math.min(screen.width, ScreenFrame.maxWidth),
      screen.height,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.biggest;
        // A scrolling body and a foot give no end to the height.
        bool has(double share) =>
            room.width.isFinite &&
            room.width >= page.width * share &&
            room.height >= page.height * share;
        if (!has(_wide) || !_takesSign()) return const SizedBox.shrink();
        return DressScope(
          dress: Dress.paper,
          child: GroundScope(
            ground: GroundKind.night,
            fill:
                has(_screen) &&
                room.height.isFinite &&
                !FrameMark.under(context),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: LostSign(
                  spoken: SpokenCopy.broke,
                  onRetry: widget.startOver,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Draws a [BrokenPart] where a build throws; a debug build keeps Flutter's
/// red page, with the error's words.
void drawBrokenParts(VoidCallback startOver) {
  if (kDebugMode) return;
  ErrorWidget.builder = (_) => BrokenPart(startOver: startOver);
}
