import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../layout/set_words.dart';
import '../layout/space.dart';
import 'hanging_lantern.dart';
import 'paper_lantern.dart';

/// The screen's own lantern. It hangs over [child] (the whole screen) for
/// what is lost with nothing to try (the server out of reach): let down out, with
/// its one curl of smoke, while anything is lost ([LostRegistration]) and no
/// sign shows a lantern of its own (a `LostSign` with its "Try again", a
/// `Waiting`); when nothing is lost any more it relights and is drawn up.
/// While it is down a screen reader hears what is lost, in words, from a
/// node of its own as large as the lantern hung, however far it is let down.
///
/// It lies over the screen and takes no room: nothing else moves. It has one
/// home, the top of the screen in the middle, and one size, [size]; its cord
/// is the phone's own top inset, so the lantern hangs just under it. The
/// header keeps the words in its column ([column]) under its foot ([band]).
class ScreenLantern extends StatefulWidget {
  const ScreenLantern({super.key, required this.child});

  final Widget child;

  /// What every lost sign that shows no lantern of its own says.
  static final lost = ValueNotifier<List<String>>(const []);

  /// How many signs show a lantern of their own.
  static final owned = ValueNotifier<int>(0);

  /// Its width, on every screen.
  static const size = Sizes.hangLanternLeast;

  /// The width kept free of words under it: the lantern and a gap each side.
  static const column = size + Space.xs * 2;

  /// From the screen's top under the phone's inset, how far down words in
  /// its [column] are kept: the lantern, cordless, and a hair.
  static final band = PaperLantern.heightFor(size, 0) + Space.hairline;

  /// From the screen's top under the phone's inset, the least distance to
  /// the top of a line of [words] in [style] under [scaler] that keeps every
  /// letter under the [band]: letters rise above their line, more as the
  /// text grows. Every header that may lie under the lantern starts its
  /// words here or lower, whether or not the lantern is down.
  static double wordsTop(String words, TextStyle style, TextScaler scaler) {
    final set = SetWords.line(
      words,
      style,
      scaler: scaler,
      direction: TextDirection.ltr,
    );
    return band +
        set.ask(#rise, (painter) {
          painter.layout();
          return painter
              .getBoxesForSelection(
                TextSelection(baseOffset: 0, extentOffset: words.length),
              )
              .fold(0.0, (most, box) => math.max(most, -box.top));
        });
  }

  @override
  State<ScreenLantern> createState() => _ScreenLanternState();
}

class _ScreenLanternState extends State<ScreenLantern> {
  var _hung = false;
  var _down = false;
  String? _words;

  @override
  void initState() {
    super.initState();
    ScreenLantern.lost.addListener(_later);
    ScreenLantern.owned.addListener(_later);
    if (ScreenLantern.lost.value.isNotEmpty) _later();
  }

  void _later() {
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => _changed())
      ..ensureVisualUpdate();
  }

  void _changed() {
    if (!mounted) return;
    final down =
        ScreenLantern.lost.value.isNotEmpty && ScreenLantern.owned.value == 0;
    final words = down ? ScreenLantern.lost.value.first : _words;
    if (down == _down && words == _words) return;
    setState(() {
      _down = down;
      _words = words;
      _hung = _hung || down;
    });
  }

  @override
  void dispose() {
    ScreenLantern.lost.removeListener(_later);
    ScreenLantern.owned.removeListener(_later);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).top;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_hung)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Center(
              heightFactor: 1,
              child: _Hung(
                child: SizedBox(
                  width: ScreenLantern.size,
                  height: HangingLantern.heightOn(
                    inset,
                    size: ScreenLantern.size,
                  ),
                  child: Stack(
                    children: [
                      if (_down)
                        Positioned.fill(
                          child: Semantics(
                            container: true,
                            liveRegion: true,
                            label: _words,
                          ),
                        ),
                      IgnorePointer(
                        child: HangingLantern(
                          lit: !_down,
                          down: _down,
                          cord: inset,
                          size: ScreenLantern.size,
                          onUp: () => setState(() => _hung = false),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The screen's own lantern: its cord never runs up past the top of the
/// screen it hangs over.
class _Hung extends LanternEdge {
  const _Hung({required Widget super.child});
}

/// Tells every [ScreenLantern] what a [State] has lost ([lostWords]) and
/// whether it shows a lantern of its own ([ownsLantern]), while it is
/// mounted.
mixin LostRegistration<T extends StatefulWidget> on State<T> {
  String? _lost;
  var _owns = false;

  /// What is lost, in words, with no lantern of its own; else null.
  String? get lostWords => null;

  /// Whether this shows a lantern of its own (the screen hangs no other).
  bool get ownsLantern => false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() => _set(lostWords, owns: ownsLantern);

  void _set(String? lost, {required bool owns}) {
    if (lost != _lost) {
      ScreenLantern.lost.value = [...ScreenLantern.lost.value, ?lost]
        ..remove(_lost);
    }
    if (owns != _owns) ScreenLantern.owned.value += owns ? 1 : -1;
    _lost = lost;
    _owns = owns;
  }

  @override
  void dispose() {
    _set(null, owns: false);
    super.dispose();
  }
}
