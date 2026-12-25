import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/perf/perf.dart';
import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../primitives/hanging_lantern.dart';
import '../primitives/hold_press.dart';
import '../primitives/paper_mark.dart';
import '../primitives/screen_lantern.dart';
import '../skin/skin.dart';
import 'board_places.dart';
import 'board_sign.dart';
import 'board_type.dart';

/// What the lamp of the board says, to a screen reader and with a scrap where a
/// tap can help: it waits for something, or that is [lost]: it did not come, or
/// this phone is offline. The lamp itself is the board's and burns as the hour
/// says: the scrap is all there is to see of a loss.
class LampWords extends StatefulWidget {
  const LampWords({
    super.key,
    required this.places,
    required this.lost,
    this.waits = false,
    this.taken = const [],
    this.onRetry,
  });

  final BoardPlaces places;
  final bool lost;

  /// The screen has nothing to show until it comes.
  final bool waits;

  /// What hangs on the board already: the scrap covers none of it.
  final Iterable<Rect> taken;

  /// Asks for what is lost now; null: it is only asked for by itself.
  final VoidCallback? onRetry;

  @override
  State<LampWords> createState() => _LampWordsState();
}

class _LampWordsState extends State<LampWords>
    with LostRegistration, WaitCounted {
  @override
  bool get ownsLantern => true;

  @override
  bool get waits => widget.waits;

  @override
  Widget build(BuildContext context) {
    final places = widget.places;
    final again = TryAgain.placeOn(places, context.skin, widget.taken);
    return Stack(
      children: [
        Positioned.fromRect(
          rect: places.bands.lamp,
          child: Semantics(
            container: true,
            liveRegion: true,
            label: widget.lost ? BannerCopy.offline : SpokenCopy.working,
          ),
        ),
        if (widget.onRetry case final retry? when widget.lost)
          Positioned.fromRect(
            rect: again.touch,
            child: TryAgain(
              places: places,
              under: again.paper.top - again.touch.top,
              onTap: retry,
            ),
          ),
      ],
    );
  }
}

/// "Try again" on a paper left of the lamp, written as the names are, so it is
/// never larger than they; a finger has more room than the paper shows.
class TryAgain extends StatelessWidget {
  const TryAgain({
    super.key,
    required this.places,
    required this.under,
    required this.onTap,
  });

  final BoardPlaces places;

  /// How far its paper hangs under the edge of the finger's place.
  final double under;
  final VoidCallback onTap;

  static const _pad = Space.md;
  static const _gap = 4.0;

  static TextStyle _style(BoardPlaces places, Skin skin) => skin
      .typography
      .nameSmall
      .sized(places.names.size, color: BoardPaper.ink, height: 1);

  /// Its paper and its place for a finger: beside the lamp, no higher than the
  /// title's paper. The paper stands over a sign that would reach under it, and
  /// neither covers anything that is [taken].
  static ({Rect paper, Rect touch}) placeOn(
    BoardPlaces places,
    Skin skin,
    Iterable<Rect> taken,
  ) {
    final lamp = places.bands.lamp;
    final width =
        acrossOf(BannerCopy.tryAgain, _style(places, skin)).ceilToDouble() +
        2 * _pad;
    final height = places.lineHeight;
    final right = lamp.left - _gap;
    final left = right - width;
    var top = lamp.center.dy - height / 2;
    var most = double.infinity;
    for (final other in taken) {
      final under = other.left < right + _gap && other.right > left - _gap;
      if (under && other.bottom > lamp.top) {
        most = math.min(most, other.top);
        top = math.min(top, other.top - _gap - height);
      }
    }
    final paper = Rect.fromLTWH(
      left,
      math.max(places.title.foot + _gap, top),
      width,
      height,
    );
    final foot = math.min(paper.center.dy + BoardPlaces.leastTap / 2, most);
    return (
      paper: paper,
      touch: Rect.fromLTRB(left, foot - BoardPlaces.leastTap, right, foot),
    );
  }

  @override
  Widget build(BuildContext context) {
    final height = places.lineHeight;
    return Semantics(
      button: true,
      label: BannerCopy.tryAgain,
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        builder: (context, press, _) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.only(top: under),
            child: PressFade(
              press: press,
              to: context.skin.dimmed,
              child: SizedBox(
                height: height,
                child: LayoutBuilder(
                  builder: (context, room) => Stack(
                    clipBehavior: Clip.none,
                    fit: StackFit.expand,
                    children: [
                      signPaper(context.skin, Size(room.maxWidth, height)),
                      Center(
                        child: Text(
                          BannerCopy.tryAgain,
                          style: _style(places, context.skin),
                          maxLines: 1,
                          softWrap: false,
                          textScaler: TextScaler.noScaling,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The lamp of a board whose own pictures are still on their way: drawn, where
/// the board's will hang, once the wait is long enough to see.
class LampAhead extends StatefulWidget {
  const LampAhead({super.key, required this.places});

  final BoardPlaces places;

  @override
  State<LampAhead> createState() => _LampAheadState();
}

class _LampAheadState extends State<LampAhead>
    with LostRegistration, WaitCounted {
  late final Timer _sign = Timer(
    Motion.signAfter,
    () => setState(() => _signed = true),
  );
  var _signed = false;

  @override
  bool get ownsLantern => true;

  @override
  void initState() {
    super.initState();
    _sign;
  }

  @override
  void dispose() {
    _sign.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lamp = widget.places.bands.lamp;
    return Stack(
      children: [
        if (_signed)
          Positioned.fromRect(
            rect: lamp,
            child: Semantics(
              container: true,
              liveRegion: true,
              label: SpokenCopy.working,
              child: Center(
                child: HangingLantern(
                  lit: true,
                  cord: 0,
                  size: lamp.width * 0.66,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Counted as a wait by the app's measurements while it is mounted and [waits].
mixin WaitCounted<T extends StatefulWidget> on State<T> {
  var _counted = false;

  bool get waits => true;

  void _count({required bool on}) {
    if (on == _counted) return;
    _counted = on;
    on ? Perf.recorder.waitingShown() : Perf.recorder.waitingGone();
  }

  @override
  void initState() {
    super.initState();
    _count(on: waits);
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _count(on: waits);
  }

  @override
  void dispose() {
    _count(on: false);
    super.dispose();
  }
}

/// At the board's foot for a player the night asks nothing of: the hourglass
/// where it does not ask [yet]. Under the open card ([opened]) nothing is
/// said: the card may say something to do.
class BoardRests extends StatelessWidget {
  const BoardRests({
    super.key,
    required this.places,
    required this.yet,
    required this.opened,
  });

  final BoardPlaces places;
  final bool yet;
  final ValueListenable<bool> opened;

  static const _mark = 40.0;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: places.size.height - places.foot,
    height: places.foot,
    child: ValueListenableBuilder(
      valueListenable: opened,
      builder: (_, open, said) => open ? const SizedBox.shrink() : said!,
      child: Center(
        child: yet
            ? Semantics(
                label: SpokenCopy.wait,
                child: const WaitingMark(size: _mark),
              )
            : Text(
                NightCopy.nothingToDo,
                textAlign: TextAlign.center,
                style: context.skin.typography.bodyStrong.copyWith(
                  color: context.ground.text,
                ),
              ),
      ),
    ),
  );
}

/// Reads the open face aloud to someone who opened it with a screen reader, a
/// switch or the keyboard. A finger's hold says nothing at the table.
class FaceAloud extends StatelessWidget {
  const FaceAloud({super.key, required this.shown, required this.content});

  final bool shown;
  final FaceContent content;

  @override
  Widget build(BuildContext context) => !shown || HoldPress.of(context)
      ? const SizedBox.expand()
      : Semantics(
          container: true,
          liveRegion: true,
          label: content.pages.map((page) => page.spoken).join(' '),
          child: const SizedBox.expand(),
        );
}
