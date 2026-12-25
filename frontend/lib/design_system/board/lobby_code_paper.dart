import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../primitives/qr_picture.dart';
import '../skin/skin.dart';
import 'lobby_paper.dart';
import 'lobby_places.dart';

/// The way in, on its paper: the square code of the table's link and the code
/// to type under it. A tap anywhere on it shares the link. With no link (an app
/// with no web address) the letters alone, as large as the paper takes.
class LobbyCodePaper extends StatelessWidget {
  const LobbyCodePaper({
    super.key,
    required this.places,
    required this.code,
    required this.link,
    this.onShare,
  });

  final LobbyPlaces places;
  final String code;
  final Uri? link;
  final ValueChanged<Uri>? onShare;

  @override
  Widget build(BuildContext context) {
    final link = this.link;
    final share = onShare;
    final tap = link == null || share == null ? null : () => share(link);
    const quiet = QrPicture.quietModules;
    return Semantics(
      container: true,
      button: tap != null,
      label: link == null ? code : '${TableCopy.scan}. $code',
      hint: tap == null ? null : TableCopy.share,
      onTap: tap,
      excludeSemantics: true,
      child: Pressable(
        enabled: tap != null,
        builder: (context, press, child) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tap,
          child: PressSink(press: press, by: PressSink.dip, child: child!),
        ),
        child: PaperSheet(
          LobbyPaper.bone,
          child: Builder(
            builder: (context) {
              final letters = FittedBox(
                child: Text(
                  code,
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: context.skin.typography.heroCode.copyWith(
                    color: context.ground.text,
                  ),
                ),
              );
              if (link == null) {
                return Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: letters,
                );
              }
              // `QrPicture` counts its own light border into its side.
              final modules = QrPicture.modulesOf(link.toString());
              final side = places.codeSide * (modules + 2 * quiet) / modules;
              final round = (side - places.codeSide) / 2;
              final above = places.codeQuiet - round;
              return Column(
                children: [
                  SizedBox(height: above),
                  QrPicture(data: link.toString(), side: side),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        places.codeQuiet,
                        0,
                        places.codeQuiet,
                        places.big ? Space.md : Space.sm,
                      ),
                      child: letters,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
