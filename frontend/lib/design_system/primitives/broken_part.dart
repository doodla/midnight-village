import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/router/back_policy.dart';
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

  /// The broken parts that would have the sign, by the [ChangePart] they stand
  /// in: the first has it.
  static final _waiting = Expando<List<_BrokenPartState>>();
  List<_BrokenPartState>? _here;

  /// Whether this part has the sign: not one that no finger reaches (an
  /// ornament over the screen), nor one after another in the same [ChangePart].
  bool _takesSign() {
    if (_here case final here?) return here.first == this;
    Element? place;
    var reached = true;
    context.visitAncestorElements((element) {
      switch (element.widget) {
        case IgnorePointer(ignoring: true):
          reached = false;
        case ChangePart():
          place = element;
        case BackMute(): // the whole screen: it is ignored only as it changes
          break;
        default:
          return true;
      }
      return false;
    });
    if (!reached) return false;
    if (place case final at?) {
      final here = _here = (_waiting[at] ??= [])..add(this);
      return here.first == this;
    }
    return true;
  }

  @override
  void deactivate() {
    if (_here case final here?) {
      final had = here.first == this;
      here.remove(this);
      if (had && here.isNotEmpty) {
        // The next one has it from the next frame.
        final next = here.first;
        WidgetsBinding.instance
          ..addPostFrameCallback((_) {
            if (next.mounted) next._again();
          })
          ..ensureVisualUpdate();
      }
    }
    _here = null;
    super.deactivate();
  }

  void _again() => setState(() {});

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
