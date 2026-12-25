import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../storage/tab_storage.dart';

/// Lets a screen reader's typing reach the app, in a browser.
///
/// Flutter chooses once, when the first text field opens, whether it hears
/// the plain field or the reader's, and 01 opens the name by itself before
/// anyone can have switched the reader on: in Safari what is typed with it is
/// then lost. So the tab remembers the reader, and the page starts once more
/// with it on before any field opens. Without a reader nothing changes.
///
/// Once per tab, whatever happens: a start that finds the reader remembered
/// never asks for another, and nothing starts where the tab cannot remember.
class ReaderStart {
  ReaderStart({
    required this.openTab,
    required this.reload,
    required this.busy,
    required this.kept,
  });

  /// The tab's storage, opened anew (so it tells what a new start would find).
  final TabStorage Function() openTab;
  final Future<void> Function() reload;

  /// A game is on, or something the player asked for is on its way.
  final bool Function() busy;

  /// Whether what is typed in this field outlives a new start.
  final bool Function(BuildContext field) kept;

  static const key = 'mv.reader.v1';

  /// The last field that opened before the reader was on.
  BuildContext? _deaf;
  var _due = false;
  var _listening = false;
  SemanticsHandle? _on;

  /// Before any field opens.
  void begin() {
    final binding = SemanticsBinding.instance;
    if (openTab().read(key) != null) {
      _on = binding.ensureSemantics();
      return;
    }
    if (binding.semanticsEnabled) return;
    _listening = true;
    FocusManager.instance.addListener(_focusMoved);
    binding.addSemanticsEnabledListener(_readerOn);
  }

  void dispose() {
    _on?.dispose();
    _on = null;
    _stop();
  }

  /// What the player asked for has its answer: a start it held may go.
  void settled() => Timer.run(() {
    if (_due && _keptField) _again();
  });

  bool get _keptField {
    final field = _deaf;
    return field != null && field.mounted && kept(field);
  }

  void _focusMoved() {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.findAncestorWidgetOfExactType<EditableText>() == null) return;
    if (_due) {
      // One that opens now has nothing typed in it yet; one that was left
      // half typed and is gone back to may.
      final opens = focused != _deaf;
      _deaf = focused;
      if (opens || _keptField) _again();
    } else if (!SemanticsBinding.instance.semanticsEnabled) {
      _deaf = focused;
    }
  }

  void _readerOn() {
    if (!SemanticsBinding.instance.semanticsEnabled || _due) return;
    openTab().write(key, 'on');
    if (_deaf == null || openTab().read(key) == null) return _stop();
    _due = true;
    if (_keptField) _again();
  }

  void _again() {
    if (!_listening || busy()) return;
    _stop();
    reload().ignore();
  }

  void _stop() {
    if (!_listening) return;
    _listening = false;
    _due = false;
    FocusManager.instance.removeListener(_focusMoved);
    SemanticsBinding.instance.removeSemanticsEnabledListener(_readerOn);
  }
}
