import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../faces/reading_time.dart';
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

  /// It is open with no finger on it: it takes the next one itself.
  final lies = ValueNotifier(false);

  /// Reduced motion: it is there in one step.
  var still = false;

  /// A result of this turn may still come: the board stays for it.
  var coming = false;

  var _tapped = false;
  var _told = false;
  Timer? _reading;

  /// The card a tap opened was read while a finger rested on the board: it
  /// goes as that one lifts.
  var _resting = false;
  var _read = false;

  /// Runs while a touch is still meant for the card that went by itself.
  Timer? _late;

  /// The finger that is down put away what was told.
  var _putAway = false;
  var _keep = BoardKeep.nothing;
  var _gone = false;

  bool get wanted => held.value || _tapped || _told;

  /// A finger that lifts now was not meant for the board: it put away what was
  /// told, or came for a card that has just gone by itself.
  bool get stray => _told || _putAway || (_late?.isActive ?? false);

  void turn() {
    _tellKeep();
    lies.value = wanted && !held.value;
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
        : coming
        ? BoardKeep.coming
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
    _tapped = _told = _read = false;
  }

  /// Something is told on it: it stays open until the next touch.
  void tell() => _told = true;

  /// What was told belongs to a turn that is over.
  void tellNoMore() => _told = false;

  /// A tap on it: open for as long as it [reads], null until it is put away,
  /// or away again.
  void tap(Duration? reads) {
    if (stray) return;
    final open = wanted;
    _putBack();
    _tapped = !open;
    turn();
    if (open || reads == null) return;
    _reading = Timer(HandCard.way + reads, () {
      if (_resting) {
        _read = true;
        return;
      }
      _tapped = false;
      _late = Timer(lateTouch, () {});
      turn();
    });
  }

  /// A finger anywhere puts a card that opened by itself away; the board keeps
  /// until it lifts, so the dawn does not come under it.
  void touched() {
    _resting = true;
    _putAway = _told;
    if (!_told) return;
    _putBack();
    turn();
  }

  void lifted() {
    _resting = false;
    if (_read) {
      leave();
      _late = Timer(lateTouch, () {});
    }
    if (!_putAway) return;
    // The tap this finger makes is decided first.
    scheduleMicrotask(() {
      _putAway = false;
      if (!_gone) _tellKeep();
    });
  }

  /// The app left for another, the phone put away, or the card touched: it goes.
  void leave() {
    _putBack();
    turn();
  }

  /// There is no card any more.
  void reset() {
    _putBack();
    way.value = 0;
    held.value = faced.value = lies.value = false;
    _tellKeep();
  }

  void dispose() {
    _gone = true;
    _reading?.cancel();
    _late?.cancel();
    way.dispose();
    faced.dispose();
    held.dispose();
    lies.dispose();
  }
}
