import 'package:flutter/widgets.dart';

import '../feel/press.dart';
import '../layout/space.dart';
import '../skin/skin.dart';
import 'fit_line.dart';

/// A screen's title on its paper, at the start of the line. Where the title
/// changes while the screen stands (04, once this phone is ready), the old
/// words fade out and the new ones in, within [Motion.quick] and in one place,
/// and a screen reader hears the new ones, once. A title that is there from
/// the first frame is only drawn. With reduce motion the change is a cut.
class TitleWords extends StatefulWidget {
  const TitleWords(
    this.title, {
    super.key,
    this.over,
    this.heard,
    required this.style,
    required this.maxLines,
  });

  final String title;

  /// A small line on the title, said with it as one: on one line, it grows
  /// with the text size only as far as it fits, and it stands clear of the
  /// paper's pin.
  final String? over;

  /// True: it cannot wait (the night's clock is at 0): it comes and goes at
  /// once, no fade, and a screen reader says it as it comes, unasked. False:
  /// it is not said yet (a card lies over it). Null: a new title is.
  final bool? heard;
  final TextStyle style;
  final int maxLines;

  @override
  State<TitleWords> createState() => _TitleWordsState();
}

class _TitleWordsState extends State<TitleWords>
    with SingleTickerProviderStateMixin {
  late final _change = AnimationController(vsync: this, value: 1);
  late final _going = _change.drive(CurveTween(curve: const Interval(0, 0.5)));
  late final _coming = _change.drive(
    Tween(
      begin: 1.0,
      end: 0.0,
    ).chain(CurveTween(curve: const Interval(0.5, 1))),
  );

  /// The words on their way out.
  String? _old;

  /// It has changed here: the title is news.
  var _told = false;

  @override
  void didUpdateWidget(TitleWords old) {
    super.didUpdateWidget(old);
    if (old.title == widget.title) return;
    _told = true;
    if (widget.heard == true || old.heard == true) {
      _old = null;
      _change.value = 1;
      return;
    }
    _old = old.title;
    _change
      ..duration = Motion.within(context, Motion.quick)
      ..forward(from: 0).whenComplete(() {
        if (mounted) setState(() => _old = null);
      });
  }

  @override
  void dispose() {
    _change.dispose();
    super.dispose();
  }

  Widget _words(String words) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: FitWords(
      words,
      maxLines: widget.maxLines,
      noWidow: true,
      style: widget.style,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final title = Stack(
      children: [
        if (_old case final old?)
          ExcludeSemantics(
            child: PressFade(press: _going, to: 0, child: _words(old)),
          ),
        PressFade(press: _coming, to: 0, child: _words(widget.title)),
      ],
    );
    final over = widget.over;
    return Semantics(
      header: true,
      liveRegion: widget.heard ?? _told,
      label: over == null ? null : '$over. ${widget.title}',
      excludeSemantics: over != null,
      child: over == null
          ? title
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: FitLine(
                    over,
                    alignment: AlignmentDirectional.centerStart,
                    style: context.skin.typography.caption.copyWith(
                      color: widget.style.color,
                    ),
                  ),
                ),
                title,
              ],
            ),
    );
  }
}
