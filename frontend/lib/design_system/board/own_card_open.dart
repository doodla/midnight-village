import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../night/night_board.dart' show BoardKeep;
import 'board_card.dart';

/// Why the viewer's own card is open, and its way into the hand and back: a
/// finger or a key holds it, a tap opened it to be read, or something has just
/// been told on it.
class OwnCardOpen {
  OwnCardOpen({required TickerProvider vsync, required this.onKeep})
    : way = AnimationController(vsync: vsync, duration: HandCard.way) {
    way.addStatusListener((status) {
      if (status.isDismissed && !wanted) faced.value = false;
    });
  }

  /// Told after the frame in which it changed.
  final ValueChanged<BoardKeep> onKeep;

  /// 0 where the card hangs, 1 in the hand.
  final AnimationController way;

  /// Its face is there: open, or on its way.
  final faced = ValueNotifier(false);

  /// A finger or a key is on it.
  final held = ValueNotifier(false);

  /// Reduced motion: it is there in one step.
  var still = false;

  var _tapped = false;
  var _told = false;
  Timer? _reading;

  /// The finger that is down put away what was told.
  var _putAway = false;
  var _keep = BoardKeep.nothing;
  var _gone = false;

  bool get wanted => held.value || _tapped || _told;

  void turn() {
    _tellKeep();
    final to = wanted ? 1.0 : 0.0;
    if (wanted) faced.value = true;
    if (still) {
      way.value = to;
    } else if (wanted) {
      unawaited(way.forward());
    } else {
      unawaited(way.reverse());
    }
  }

  void _tellKeep() {
    final keep = _told
        ? BoardKeep.open
        : _putAway
        ? BoardKeep.lifting
        : BoardKeep.nothing;
    if (keep == _keep) return;
    _keep = keep;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_gone && _keep == keep) onKeep(keep);
    });
  }

  void hold(bool on) {
    held.value = on;
    if (on) _putBack();
    turn();
  }

  void _putBack() {
    _reading?.cancel();
    _tapped = _told = false;
  }

  /// Something is told on it: it stays open until the next touch.
  void tell() => _told = true;

  /// What was told belongs to a turn that is over.
  void tellNoMore() => _told = false;

  /// A tap on it: open for as long as it [reads], or away again.
  void tap(Duration reads) {
    if (_putAway) return;
    final open = wanted;
    _putBack();
    _tapped = !open;
    turn();
    if (open) return;
    _reading = Timer(HandCard.way + reads, () {
      _tapped = false;
      turn();
    });
  }

  /// A finger anywhere puts a card that opened by itself away; the board keeps
  /// until it lifts, so the dawn does not come under it.
  void touched() {
    _putAway = _told;
    if (!_told) return;
    _putBack();
    turn();
  }

  void lifted() {
    if (!_putAway) return;
    // The tap this finger makes is decided first.
    scheduleMicrotask(() {
      _putAway = false;
      if (!_gone) _tellKeep();
    });
  }

  /// The app left for another, or the phone put away: so is the card.
  void leave() {
    _putBack();
    turn();
  }

  /// There is no card any more.
  void reset() {
    _putBack();
    way.value = 0;
    held.value = faced.value = false;
    _tellKeep();
  }

  void dispose() {
    _gone = true;
    _reading?.cancel();
    way.dispose();
    faced.dispose();
    held.dispose();
  }
}
