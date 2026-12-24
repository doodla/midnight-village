import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'opening_pace.dart';
import 'skin/art_set.dart';

/// The app's first screen, for the web page's launch mark, which lies over
/// the app until that screen is drawn (`web/flutter_bootstrap.js`).
abstract final class FirstScreen {
  static _Opening? _now;

  /// Completes once the first screen is drawn, by the engine's report: 01 or
  /// the opening wait with [picture] in it (or without, when it is lost), or
  /// a screen that can be used without it ([shown]). An engine that reports
  /// nothing is waited for no longer than [framesForReport] frames. The first
  /// touch or key on a screen completes it at once, whatever is still to
  /// come, so nothing that never arrives keeps a screen covered.
  static Future<void> opening(
    ArtImage picture, {
    required AssetBundle bundle,
    required double Function() devicePixelRatio,
  }) async {
    final now = _now = _Opening();
    GestureBinding.instance.pointerRouter.addGlobalRoute(now.pointed);
    HardwareKeyboard.instance.addHandler(now.keyed);
    try {
      await Future.any([
        pictureDrawn(
          picture,
          read: bundle
              .load(picture.path)
              .then((_) => true, onError: (Object _) => false),
          devicePixelRatio: devicePixelRatio,
          bundle: bundle,
          stop: () => now.touched.isCompleted || now.usable.isCompleted,
        ).then((_) => now.usable.isCompleted ? now.touched.future : null),
        now.usable.future.then(
          (_) => frameDrawn(stop: () => now.touched.isCompleted),
        ),
        now.touched.future,
      ]);
    } finally {
      _now = null;
      GestureBinding.instance.pointerRouter.removeGlobalRoute(now.pointed);
      HardwareKeyboard.instance.removeHandler(now.keyed);
    }
  }

  /// A screen is being shown. [usable]: with more to do than wait for the
  /// opening's picture (a table's screen, "Try again"). Nothing once the
  /// first screen is drawn, and off the web.
  static void shown({required bool usable}) {
    final now = _now;
    if (now == null) return;
    now.seen = true;
    if (usable && !now.usable.isCompleted) now.usable.complete();
  }
}

class _Opening {
  final usable = Completer<void>();
  final touched = Completer<void>();
  bool seen = false;

  void pointed(PointerEvent event) {
    if (event is PointerDownEvent) _touch();
  }

  bool keyed(KeyEvent event) {
    _touch();
    return false;
  }

  void _touch() {
    if (seen && !touched.isCompleted) touched.complete();
  }
}
