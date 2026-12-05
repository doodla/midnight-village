import 'package:material_ui/material_ui.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../skin/skin.dart';
import 'fit_line.dart';
import 'hanging_lantern.dart';
import 'paper_scrap.dart';
import 'screen_lantern.dart';
import 'text_action.dart';

/// A banner on the screen's ground (first-time play spec, "Banners and
/// errors"): one line, its [message] and, when there is one, the action that
/// answers it as a quiet word. No box, so it takes one line of the screen
/// and nothing else; a screen reader hears it as it appears.
///
/// A tap that was not sent ([BannerCopy.notSent]) or a server out of reach
/// ([BannerCopy.offline]) is not said in words: it is a [LostSign].
class Notice extends StatelessWidget {
  const Notice({super.key, required this.message, this.action, this.onAction})
    : assert((action == null) == (onAction == null));

  final String message;
  final String? action;
  final VoidCallback? onAction;

  /// Whether [message] is said by the lantern going out, not in words.
  static bool lost(String message) =>
      message == BannerCopy.notSent || message == BannerCopy.offline;

  @override
  Widget build(BuildContext context) {
    if (lost(message)) return LostSign(spoken: message, onRetry: onAction);
    final style = context.skin.typography.body.copyWith(
      color: context.ground.text,
    );
    return Semantics(
      liveRegion: true,
      child: Row(
        spacing: Space.sm,
        children: [
          Expanded(child: FitWords(message, style: style)),
          if (action case final action?)
            TextAction(label: action, onPressed: onAction),
        ],
      ),
    );
  }
}

/// Something is lost (a tap not sent, the server out of reach). When there
/// is something to try ([onRetry]), here, where the lost thing was asked
/// for: the screen's lantern, out, its cord up to the edge above, and
/// beside it one pinned scrap "Try again", the two one sign, no taller than
/// the scrap's tap. Else nothing
/// here at all, and the screen hangs its own lantern ([ScreenLantern]). A
/// screen reader hears [spoken] as it appears, from the lantern that shows
/// it, and presses the scrap as a node of its own, the scrap's size, never
/// the whole row's.
class LostSign extends StatefulWidget {
  const LostSign({super.key, required this.spoken, this.onRetry});

  final String spoken;
  final VoidCallback? onRetry;

  @override
  State<LostSign> createState() => _LostSignState();
}

class _LostSignState extends State<LostSign> with LostRegistration {
  @override
  String? get lostWords => widget.onRetry == null ? widget.spoken : null;

  @override
  bool get ownsLantern => widget.onRetry != null;

  @override
  Widget build(BuildContext context) => switch (widget.onRetry) {
    final retry? => Semantics(
      container: true,
      liveRegion: true,
      label: widget.spoken,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: Space.md,
          children: [
            HangingLantern(
              lit: false,
              cord: Space.xs,
              size: HangingLantern.widthIn(
                PaperScrap.touchHeight,
                cord: Space.xs,
              ),
            ),
            Semantics(
              container: true,
              child: PaperScrap(label: BannerCopy.tryAgain, onTap: retry),
            ),
          ],
        ),
      ),
    ),
    null => const SizedBox.shrink(),
  };
}
