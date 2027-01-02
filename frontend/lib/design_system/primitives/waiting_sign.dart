import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import '../../core/perf/perf.dart';
import '../copy/copy.dart';
import '../feel/phase_change.dart';
import '../layout/space.dart';
import 'hanging_lantern.dart';
import 'paper_scrap.dart';
import 'screen_lantern.dart';

/// The one body every waiting screen has. Opening the app, joining, entering
/// a game, the stage's data not here yet: one paper lantern let down on its
/// cord, lit and swinging gently, after [after] (an answer that comes sooner
/// shows nothing at all, so nothing flashes). Its cord runs up
/// from where it is laid to the edge above it (a band's foot, the title,
/// else the top of the screen: `LanternEdge`).
///
/// While the fetch is [failing] (it is made again by itself) the lantern
/// goes out, and beside it, the same frame, a pinned scrap "Try again" when
/// [onRetry] is given; when the fetch comes back it relights. It is the
/// screen's one lantern: no other hangs while it is there, so it goes out
/// too, with no scrap, while the screen has lost something else (the server
/// out of reach: `ScreenLantern.lost`), and a screen reader hears that.
///
/// It is laid in the frame of the screen it waits for (its ground, its
/// header, its headline), so the answer lands on a screen already there; it
/// never holds anything back: its height is kept from the first frame, and
/// the real content comes from the frame it arrives, standing up where the
/// screen declares it (`SceneSwitcher.landed`), else in place. With reduce
/// motion the lantern hangs still.
class Waiting extends StatefulWidget {
  const Waiting({
    super.key,
    this.failing = false,
    this.onRetry,
    this.centred = false,
    this.aside = 0,
    this.after = Motion.signAfter,
  });

  /// The fetch is failing and being made again.
  final bool failing;

  /// "Try again": the fetch now, instead of at its next turn.
  final VoidCallback? onRetry;

  /// The lantern in the middle (hung from a band or a picture's edge), else
  /// at the start (under a headline).
  final bool centred;

  /// How far left of its place the sign hangs, so the lantern is clear of what
  /// the picture behind it has there; "Try again" hangs beside it as ever.
  final double aside;

  /// When the lantern comes: later than [Motion.signAfter] where the change to
  /// this screen shows that it goes on.
  final Duration after;

  @override
  State<Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<Waiting> with LostRegistration {
  Timer? _sign;
  var _signed = false;

  /// This screen is folding away: what it waited for is here, and no lantern
  /// is let down any more.
  var _leaving = false;
  var _due = false;

  @override
  bool get ownsLantern => true;

  @override
  void initState() {
    super.initState();
    Perf.recorder.waitingShown();
    _sign = Timer(widget.after, () {
      _due = true;
      if (!_leaving) setState(() => _signed = true);
    });
    ScreenLantern.lost.addListener(_lostChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _leaving = ChangeScope.maybeOf(context)?.leaving ?? false;
    // The change was taken back: it waits on.
    if (_due && !_leaving) _signed = true;
  }

  void _lostChanged() => SchedulerBinding.instance
    ..addPostFrameCallback((_) {
      if (mounted) setState(() {});
    })
    ..ensureVisualUpdate();

  @override
  void dispose() {
    Perf.recorder.waitingGone();
    _sign?.cancel();
    ScreenLantern.lost.removeListener(_lostChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lost = ScreenLantern.lost.value;
    final failing = widget.failing || lost.isNotEmpty;
    final retry = widget.onRetry;
    final scrap = widget.failing && retry != null
        ? Padding(
            padding: const EdgeInsets.only(top: Sizes.hangCord),
            child: PaperScrap(label: BannerCopy.tryAgain, onTap: retry),
          )
        : null;
    final lantern = HangingLantern(lit: !failing, down: _signed || failing);
    return Semantics(
      container: true,
      liveRegion: true,
      label: failing
          ? (lost.firstOrNull ?? BannerCopy.offline)
          : SpokenCopy.working,
      child: Transform.translate(
        offset: Offset(-widget.aside, 0),
        child: widget.centred
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Space.md,
                children: [
                  const Spacer(),
                  lantern,
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      heightFactor: 1,
                      child: scrap,
                    ),
                  ),
                ],
              )
            : Align(
                alignment: AlignmentDirectional.topStart,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Space.md,
                  children: [lantern, ?scrap],
                ),
              ),
      ),
    );
  }
}
