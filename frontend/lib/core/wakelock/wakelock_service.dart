import 'dart:async';
import 'dart:ui' show SemanticsActionEvent;

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../logging/app_logger.dart';

/// Keeps the phone's screen awake while a game is on screen.
///
/// A small seam over the `wakelock_plus` plugin so widgets and tests never
/// touch the plugin directly. Both calls succeed silently when the platform
/// refuses (some browsers do): a screen that may dim is not worth an error.
abstract class WakelockService {
  /// Asks the platform to keep the screen on for [table], and again when the
  /// app comes back to the front.
  Future<void> enable(Object table);

  /// [table] is gone: the screen may sleep again once no table wants it on.
  Future<void> disable(Object table);
}

/// The real service, backed by `wakelock_plus` (web, iOS and Android).
///
/// Safari grants the lock only to a page touched in the last few seconds (or
/// granted it once before), so a phone that opens straight into its seat is
/// refused. A lock still wanted is asked for again at each touch until it is
/// held.
class PluginWakelockService implements WakelockService {
  PluginWakelockService({this.toggle = WakelockPlus.toggle});

  /// The plugin's call; a test's own browser stands in for it.
  final Future<void> Function({required bool enable}) toggle;

  /// The tables on screen. Joining by link shows the new one before the old
  /// one goes, so one leaving does not mean the lock is done with.
  final _tables = <Object>{};

  var _again = false;
  var _asking = false;
  var _listening = false;

  bool get _wanted => _tables.isNotEmpty;

  @override
  Future<void> enable(Object table) {
    _tables.add(table);
    return _settle();
  }

  @override
  Future<void> disable(Object table) async {
    if (_tables.remove(table) && !_wanted) await _settle();
  }

  /// Brings the platform to what is wanted, one call at a time: the plugin's
  /// web code loses a lock when two are out at once, and it is never let go.
  Future<void> _settle() async {
    _again = true;
    if (_asking) return;
    _asking = true;
    bool? on;
    while (_again && on != _wanted) {
      _again = false;
      final want = _wanted;
      on = await _turn(on: want) ? want : null;
    }
    _asking = false;
    _wanted && on != true ? _listen() : _stopListening();
  }

  /// Whether the platform did it.
  Future<bool> _turn({required bool on}) async {
    try {
      await toggle(enable: on);
      return true;
    } catch (e) {
      // Unsupported platform, no plugin (tests), or a browser that refuses.
      logger.d('Wakelock ${on ? 'enable' : 'disable'} failed (ignored): $e');
      return false;
    }
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    SemanticsBinding.instance.addSemanticsActionListener(_onSemanticsAction);
  }

  void _stopListening() {
    if (!_listening) return;
    _listening = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    SemanticsBinding.instance.removeSemanticsActionListener(_onSemanticsAction);
  }

  void _onPointer(PointerEvent event) {
    // Once the touch is over: a browser may count it only at its last event,
    // which comes after this one.
    if (event is PointerUpEvent) Timer.run(_askIfWanted);
  }

  /// A screen reader's tap reaches the app as this, with no pointer.
  void _onSemanticsAction(SemanticsActionEvent event) => _askIfWanted();

  void _askIfWanted() {
    if (_wanted && _listening) unawaited(_settle());
  }
}

/// Provides the [WakelockService]. Override in tests with a fake.
final wakelockServiceProvider = Provider<WakelockService>(
  (ref) => PluginWakelockService(),
  name: 'wakelockServiceProvider',
);
