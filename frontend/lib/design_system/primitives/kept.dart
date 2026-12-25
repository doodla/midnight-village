import 'package:flutter/widgets.dart';

/// What [builder] made, kept until what it says ([says], by `==`) changes, or
/// something inherited it read through its own context does: a rebuild above,
/// for another part of the screen, builds and lays out nothing here.
///
/// [says] holds everything the builder draws from. What it calls later (a
/// tap's callback) it takes from the newest [from], through `now()`, when it
/// is called: one kept from the first build would be an old one.
class Kept<T> extends StatefulWidget {
  const Kept({
    super.key,
    required this.says,
    required this.from,
    required this.builder,
  });

  final Object says;
  final T from;
  final Widget Function(BuildContext context, T Function() now) builder;

  @override
  State<Kept<T>> createState() => _KeptState<T>();
}

class _KeptState<T> extends State<Kept<T>> {
  Widget? _made;

  @override
  void didUpdateWidget(Kept<T> old) {
    super.didUpdateWidget(old);
    if (old.says != widget.says) _made = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _made = null;
  }

  @override
  void reassemble() {
    super.reassemble();
    _made = null;
  }

  @override
  Widget build(BuildContext context) =>
      _made ??= widget.builder(context, () => widget.from);
}
