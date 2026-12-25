import 'package:flutter/widgets.dart';

/// [widget]'s class by name, as `'${widget.runtimeType}'` says it. Making the
/// name is slow and the rules ask it of every widget round every word, but
/// there are few classes: each one's is made once.
String widgetName(Widget widget) {
  final type = widget.runtimeType;
  return _names[type] ??= '$type';
}

final _names = <Type, String>{};
