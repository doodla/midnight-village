import 'package:flutter/widgets.dart';

/// Keeps one drawing per mounted picture. A new size still lays out the
/// drawing, and inherited changes (skin, light, pixel ratio) invalidate it.
/// Use only for artwork whose inputs include everything needed to draw it.
abstract class RetainedArt extends StatefulWidget {
  const RetainedArt({super.key});

  bool sameDrawing(covariant RetainedArt previous);
  Widget draw(BuildContext context);

  @override
  State<RetainedArt> createState() => _RetainedArtState();
}

class _RetainedArtState extends State<RetainedArt>
    with RetainedDrawing<RetainedArt> {
  @override
  bool sameDrawing(RetainedArt previous) => widget.sameDrawing(previous);

  @override
  Widget draw(BuildContext context) => widget.draw(context);
}

/// For a component that also needs its own state, such as a pressable card.
/// Reuse applies to parent updates only. Local changes, inherited values and
/// hot reload always get a fresh drawing. Compare every visual and semantic
/// input in [sameDrawing]. Callbacks retained in a child must read [widget]
/// at invocation or count as inputs themselves.
mixin RetainedDrawing<T extends StatefulWidget> on State<T> {
  bool sameDrawing(T previous);
  Widget draw(BuildContext context);

  Widget? _drawing;

  @override
  void setState(VoidCallback fn) {
    _drawing = null;
    super.setState(fn);
  }

  @override
  void reassemble() {
    super.reassemble();
    _drawing = null;
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!sameDrawing(oldWidget)) _drawing = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _drawing = null;
  }

  @override
  Widget build(BuildContext context) => _drawing ??= draw(context);
}
