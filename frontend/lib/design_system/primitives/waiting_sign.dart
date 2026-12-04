import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/perf/perf.dart';
import '../copy/copy.dart';
import '../layout/space.dart';
import 'hanging_lantern.dart';
import 'paper_scrap.dart';
import 'screen_lantern.dart';

/// The one body every waiting screen has (opening the app, joining, entering
/// a game, the stage's data not here yet): one paper lantern let down on its
/// cord, lit and swinging gently, after [Motion.signAfter] (an answer that
/// comes sooner shows nothing at all, so nothing flashes). Its cord runs up
/// from where it is laid to the edge above it (a band's foot, the title,
/// else the top of the screen: `LanternEdge`).
///
/// While the fetch is [failing] (it is made again by itself) the lantern
/// goes out, and beside it, the same frame, a pinned scrap "Try again" when
/// [onRetry] is given; when the fetch comes back it relights. It is the
/// screen's one lantern: no other hangs while it is there (`ScreenLantern`).
///
/// It is laid in the frame of the screen it waits for (its ground, its
/// header, its headline), so the answer lands on a screen already there; it
/// never holds anything back: its height is kept from the first frame, and
/// the real content replaces it the frame it arrives (`SceneSwitcher`'s
/// crossfade). With reduce motion the lantern hangs still.
class Waiting extends StatefulWidget {
  const Waiting({
    super.key,
    this.failing = false,
    this.onRetry,
    this.centred = false,
  });

  /// The fetch is failing and being made again.
  final bool failing;

  /// "Try again": the fetch now, instead of at its next turn.
  final VoidCallback? onRetry;

  /// The lantern in the middle (hung from a band or a picture's edge), else
  /// at the start (under a headline).
  final bool centred;

  @override
  State<Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<Waiting> with LostRegistration {
  Timer? _sign;
  var _signed = false;

  @override
  bool get lostNow => false;

  @override
  bool get ownsLantern => true;

  @override
  void initState() {
    super.initState();
    Perf.recorder.waitingShown();
    _sign = Timer(Motion.signAfter, () => setState(() => _signed = true));
  }

  @override
  void dispose() {
    Perf.recorder.waitingGone();
    _sign?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final failing = widget.failing;
    final retry = widget.onRetry;
    final scrap = failing && retry != null
        ? Padding(
            padding: const EdgeInsets.only(top: Sizes.hangCord),
            child: PaperScrap(label: BannerCopy.tryAgain, onTap: retry),
          )
        : null;
    final lantern = HangingLantern(lit: !failing, down: _signed || failing);
    return Semantics(
      container: true,
      liveRegion: true,
      label: failing ? BannerCopy.offline : SpokenCopy.working,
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
    );
  }
}
