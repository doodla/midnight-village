import 'package:flutter/widgets.dart';

import 'primary_button_kinds.dart';

/// A screen's tap whose answer only the server gives, read as its button's
/// [ButtonTap]. A lost tap is sent again by itself, on its way and lost by
/// turns: the button does not follow that up and down, it says "Try again"
/// until the tap lands or the player presses it.
mixin SentTap<W extends StatefulWidget> on State<W> {
  /// The tap the player has been told is lost.
  Object? _lost;
  var _trying = false;

  /// The form of the tap [id] (any value of its own, new for a new tap), as
  /// it is now on its way ([sending]), [lost] or neither.
  @protected
  ButtonTap sentTap(Object? id, {required bool sending, required bool lost}) {
    if (lost) _lost = id;
    if (!lost && !sending) {
      _lost = null;
      return ButtonTap.rest;
    }
    if (id != _lost) return ButtonTap.sending;
    return _trying ? ButtonTap.sendingAgain : ButtonTap.lost;
  }

  /// "Try again" pressed: down until [send] has its answer or none came.
  @protected
  Future<void> tryAgain(Future<void> Function() send) async {
    if (_trying) return;
    setState(() => _trying = true);
    await send();
    if (mounted) setState(() => _trying = false);
  }
}
