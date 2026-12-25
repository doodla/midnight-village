import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../primitives/hold_to_reveal.dart';
import '../primitives/paper_scrap.dart';
import '../skin/skin.dart';
import 'board_places.dart';

/// On the cloth while the night's data is on its way: nothing to see, or a
/// scrap that tries again where the read is [failing].
class BoardComing extends StatelessWidget {
  const BoardComing({
    super.key,
    required this.places,
    required this.failing,
    required this.onRetry,
  });

  final BoardPlaces places;
  final bool failing;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final retry = onRetry;
    return Positioned(
      left: 0,
      right: 0,
      top: places.top,
      bottom: places.size.height - places.bottom,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        liveRegion: true,
        label: failing ? BannerCopy.offline : SpokenCopy.working,
        child: Center(
          child: failing && retry != null
              ? PaperScrap(label: BannerCopy.tryAgain, onTap: retry)
              : null,
        ),
      ),
    );
  }
}

/// At the board's foot for a player the night asks nothing of.
class BoardRests extends StatelessWidget {
  const BoardRests({super.key, required this.places});

  final BoardPlaces places;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: places.size.height - places.foot,
    height: places.foot,
    child: Center(
      child: Text(
        NightCopy.nothingToDo,
        textAlign: TextAlign.center,
        style: context.skin.typography.bodyStrong.copyWith(
          color: context.ground.text,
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
