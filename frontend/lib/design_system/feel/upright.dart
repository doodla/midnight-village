import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'lost_fingers.dart';
import 'upright_sign.dart';

/// Whether a view of [size] is a phone held sideways: on a phone's system,
/// wider than any upright phone, no wider than a phone is long, and lower than
/// any tablet. A keyboard makes an upright phone's view low, never wide; a small
/// tablet's is as wide, so [Upright] gives a closing keyboard time to go. A
/// computer's window can be as low, and cannot be turned.
bool heldSideways(Size size) =>
    switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    } &&
    size.width >= 480 &&
    size.width <= 1000 &&
    size.height < 450;

/// Covers the whole app with [UprightSign] while the phone is held sideways.
///
/// The app under it goes on (its sockets, clocks and requests), and is laid
/// out as it was when last upright, so the turn moves nothing in it. It is not
/// drawn, touched or read out, and Back does nothing to it. A finger down as
/// the phone turns is let go ([LostFingers.letGoAll]).
///
/// A field typed in keeps its words but not the cursor: while a field is
/// edited, Flutter on a phone's browser takes a change of size for the
/// keyboard, so a cursor given back in the middle of the turn could leave the
/// page at a size it only passed through.
class Upright extends StatefulWidget {
  const Upright({required this.child, super.key});

  final Widget child;

  @override
  State<Upright> createState() => _UprightState();
}

class _UprightState extends State<Upright> with WidgetsBindingObserver {
  var _sideways = false;

  /// The view as it last was upright; null when the app opened sideways.
  MediaQueryData? _upright;

  /// How wide the view is while a keyboard is open in it; null with none.
  double? _typedWidth;

  /// Runs from a keyboard no longer being reported until it has surely slid
  /// away: a browser reports the first before the second. A low view waits for
  /// it, so a turn in that second is covered late, never not. A changed width
  /// is a turn, and starts no wait.
  Timer? _keyboardLeaving;

  /// Whether the app under the cover takes Back itself, as it last said.
  bool? _takesBack;

  /// Before the router's own observer, which is under this: the first to
  /// answer Back keeps it.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _keyboardLeaving?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    final had = _typedWidth;
    _typedWidth = media.viewInsets.bottom > 0 ? media.size.width : null;
    if (_typedWidth != null) {
      _keyboardLeaving?.cancel();
    } else if (had == media.size.width) {
      _keyboardLeaving = Timer(
        const Duration(seconds: 1),
        () => setState(_judge),
      );
    }
    _judge();
  }

  void _judge() {
    final media = MediaQuery.of(context);
    final was = _sideways;
    final low = heldSideways(media.size);
    _sideways = low && (was || !(_keyboardLeaving?.isActive ?? false));
    if (!low) _upright = media;
    if (_sideways == was) return;
    if (_sideways) LostFingers.letGoAll(context);
    if (_sideways || _takesBack != null) _tellBack(_sideways || _takesBack!);
  }

  /// The phone's Back and the browser's (`oneHistoryEntry`) both come here.
  @override
  Future<bool> didPopRoute() async => _sideways;

  /// Android leaves the app without asking it, unless told that it [takes]
  /// Back.
  void _tellBack(bool takes) =>
      NavigationNotification(canHandlePop: takes).dispatch(context);

  bool _heard(NavigationNotification said) {
    _takesBack = said.canHandlePop;
    return _sideways;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final under = !_sideways
        ? media
        : media.copyWith(
            size: _upright?.size ?? media.size.flipped,
            padding: _upright?.padding ?? EdgeInsets.zero,
            viewPadding: _upright?.viewPadding ?? EdgeInsets.zero,
            viewInsets: _upright?.viewInsets ?? EdgeInsets.zero,
          );
    final size = _sideways ? under.size : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Keep the game offstage and unfocused as before. The scanner
        // can also see that it is covered and release the camera.
        Visibility(
          visible: !_sideways,
          maintainState: true,
          maintainAnimation: true,
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: size?.width,
            maxWidth: size?.width,
            minHeight: size?.height,
            maxHeight: size?.height,
            child: MediaQuery(
              data: under,
              child: NotificationListener<NavigationNotification>(
                onNotification: _heard,
                child: widget.child,
              ),
            ),
          ),
        ),
        if (_sideways) const UprightSign(),
      ],
    );
  }
}
