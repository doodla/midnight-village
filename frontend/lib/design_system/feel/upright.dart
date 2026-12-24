import 'package:flutter/widgets.dart';

import 'lost_fingers.dart';
import 'upright_sign.dart';

/// Whether a view of [size] is a phone held sideways: wider than any upright
/// phone, no wider than a phone is long, and too low for the game. A keyboard
/// makes an upright phone's view low, never wide.
bool heldSideways(Size size) =>
    size.width >= 480 && size.width <= 1000 && size.height < 430;

/// Covers the whole app with [UprightSign] while the phone is held sideways.
///
/// The app under it goes on (its sockets, clocks and requests), and is laid
/// out as it was when last upright, so the turn moves nothing in it. It is not
/// drawn, touched or read out. A finger down as the phone turns is let go
/// ([LostFingers.letGoAll]), and a field typed in has the cursor again after.
class Upright extends StatefulWidget {
  const Upright({required this.child, super.key});

  final Widget child;

  @override
  State<Upright> createState() => _UprightState();
}

class _UprightState extends State<Upright> {
  var _sideways = false;

  /// The view as it last was upright; null when the app opened sideways.
  MediaQueryData? _upright;

  /// What had the focus as the phone turned.
  FocusNode? _focused;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    final was = _sideways;
    _sideways = heldSideways(media.size);
    if (!_sideways) _upright = media;
    if (_sideways && !was) {
      LostFingers.letGoAll(context);
      _focused = FocusManager.instance.primaryFocus;
    } else if (was && !_sideways) {
      final focused = _focused;
      _focused = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _giveBack(focused));
    }
  }

  void _giveBack(FocusNode? focused) {
    final at = focused?.context;
    if (!mounted || _sideways || at == null || !at.mounted) return;
    if (ModalRoute.isCurrentOf(at) ?? true) focused!.requestFocus();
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
        Offstage(
          offstage: _sideways,
          child: ExcludeFocus(
            excluding: _sideways,
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: size?.width,
              maxWidth: size?.width,
              minHeight: size?.height,
              maxHeight: size?.height,
              child: MediaQuery(data: under, child: widget.child),
            ),
          ),
        ),
        if (_sideways) const UprightSign(),
      ],
    );
  }
}
