import 'package:flutter/widgets.dart';

import 'primary_button_kinds.dart';

/// A screen's tap whose answer only the server gives, read as its button's
/// [ButtonTap]. A lost tap is sent again by itself, on its way and lost by
/// turns: the button does not follow that up and down, it says "Try again"
/// until the tap lands or the player presses it.
mixin SentTap<W extends StatefulWidget> on State<W> {
  /// The tap the player has been told is lost, and the one "Try again" is
  /// sending: each a tap's own, so a new tap never takes over its button.
  Object? _lost;
  Object? _trying;

  /// The form of the tap [id] (any value of its own, new for a new tap), as
  /// it is now on its way ([sending]), [lost], answered and [notStored], or
  /// none of them. Not stored it stays down under its own words, until the
  /// server's state is read.
  @protected
  ButtonTap sentTap(
    Object? id, {
    required bool sending,
    required bool lost,
    required bool notStored,
  }) {
    if (lost) _lost = id;
    if (!lost && !sending) {
      _lost = null;
      return notStored ? ButtonTap.sending : ButtonTap.rest;
    }
    if (id != _lost) return ButtonTap.sending;
    return _trying == id ? ButtonTap.sendingAgain : ButtonTap.lost;
  }

  /// "Try again" pressed: down until [send] has its answer or none came.
  @protected
  Future<void> tryAgain(Future<void> Function() send) async {
    final id = _lost;
    if (id == null || id == _trying) return;
    setState(() => _trying = id);
    await send();
    if (mounted && _trying == id) setState(() => _trying = null);
  }
}
