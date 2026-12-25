import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../primitives/fit_line.dart';
import '../primitives/notice.dart';
import '../primitives/paper_scrap.dart';
import '../skin/skin.dart';
import 'lobby_paper.dart';

/// Something said on the board before the game, and the way out of it. A tap
/// that was lost (`Notice.lost`) and a small word ("Copied") are one scrap
/// beside the lamp; what went wrong is a line on red paper.
class BoardSaid extends StatelessWidget {
  const BoardSaid({
    super.key,
    required this.message,
    this.action,
    this.onAction,
  });

  /// What an ordinary banner says.
  BoardSaid.of(Notice notice, {Key? key})
    : this(
        key: key,
        message: notice.message,
        action: notice.action,
        onAction: notice.onAction,
      );

  final String message;
  final String? action;
  final VoidCallback? onAction;

  bool get beside => Notice.lost(message) || message == BannerCopy.copied;

  /// How tall the red paper is, for a text size of [text].
  static double heightFor(double text, {required bool big}) =>
      (big ? 52.0 : 48.0) * text.clamp(1.0, 1.3);

  /// Where it hangs over papers whose upper edge is [papers], from [left] to
  /// [right]: nothing that is used lies under it.
  Widget over({
    required double left,
    required double right,
    required double papers,
    required double screen,
    required double text,
    required bool big,
  }) {
    final tall = beside ? PaperScrap.touchHeight : heightFor(text, big: big);
    return Positioned(
      left: beside ? screen / 2 + (big ? 30 : 18) : left,
      right: screen - right,
      top: papers - tall - Space.xs,
      height: tall,
      child: beside
          ? Align(alignment: AlignmentDirectional.centerStart, child: this)
          : this,
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    explicitChildNodes: beside,
    label: beside ? message : null,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: beside ? _scrap(context) : _red(),
    ),
  );

  Widget _scrap(BuildContext context) {
    if (onAction case final act?) return _way(act);
    if (Notice.lost(message)) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: SizedBox(
        width: 104,
        height: 40,
        child: PaperSheet(
          LobbyPaper.bone,
          child: Builder(
            builder: (context) => Center(
              child: FitLine(
                message,
                style: context.skin.typography.nameSmall.copyWith(
                  color: context.ground.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _red() => PaperSheet(
    LobbyPaper.red,
    child: Builder(
      builder: (context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.md),
        child: Row(
          spacing: Space.sm,
          children: [
            Expanded(
              child: FitWords(
                message,
                textAlign: onAction == null
                    ? TextAlign.center
                    : TextAlign.start,
                style: context.skin.typography.bodyStrong.copyWith(
                  color: context.ground.text,
                ),
              ),
            ),
            if (onAction case final act?) _way(act),
          ],
        ),
      ),
    ),
  );

  Widget _way(VoidCallback act) => PaperScrap(
    label: switch (action) {
      BannerCopy.goThere => BannerCopy.goThere,
      BannerCopy.goHome => BannerCopy.goHome,
      _ => BannerCopy.tryAgain,
    },
    pinned: false,
    onTap: act,
  );
}
