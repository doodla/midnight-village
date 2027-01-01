import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';

import '../../helpers/pump_skinned.dart';

// The game draws one of three Werewolves, each with its face at its own
// height: a small card shows the face, never only the ears.

void main() {
  // Brow to chin, as shares of the picture's height.
  const faces = {
    WerewolfPortrait.lunge: (0.2, 0.57),
    WerewolfPortrait.stare: (0.4, 0.8),
    WerewolfPortrait.snarl: (0.47, 0.88),
  };

  for (final MapEntry(key: wolf, value: (brow, chin)) in faces.entries) {
    for (final width in const [40.0, 56.0, 84.0, 120.0]) {
      testWidgets('the ${wolf.name}\'s whole face is on a $width wide card, '
          'and on the dealt card behind it', (tester) async {
        final board = Size(width + 8, width * 3 / 4 + 40);
        final dealt = Size(width / 2, width / 2 * 1.3);
        await pumpSkinned(
          tester,
          DressScope(
            dress: Dress.paper,
            child: WerewolfPortraitScope(
              portrait: wolf,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.fromSize(
                      size: board,
                      child: BoardCard(
                        name: 'Ana',
                        role: RoleId.werewolf,
                        strip: 'Werewolf',
                        paper: BoardPaper.loser,
                        size: board,
                        portraitWidth: width,
                        rect: Offset.zero & board,
                      ),
                    ),
                    SizedBox.fromSize(
                      size: dealt,
                      child: DealtCard(
                        role: RoleId.werewolf,
                        size: dealt,
                        rect: Offset.zero & dealt,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final pictures = find.byType(ArtPicture);
        expect(pictures, findsNWidgets(2));
        for (var i = 0; i < 2; i++) {
          final picture = tester.widget<ArtPicture>(pictures.at(i));
          final window = tester.getSize(pictures.at(i));
          final seen = picture.image.pixels.aspectRatio / window.aspectRatio;
          final focus = picture.focus ?? picture.image.focus;
          final from = seen >= 1 ? 0.0 : (1 - seen) * (focus.y + 1) / 2;
          expect(from, lessThanOrEqualTo(brow), reason: 'picture $i');
          expect(from + seen, greaterThanOrEqualTo(chin), reason: 'picture $i');
        }
      });
    }
  }
}
