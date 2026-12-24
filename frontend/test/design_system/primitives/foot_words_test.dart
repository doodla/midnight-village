import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/foot_row.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';

import '../../helpers/pump_skinned.dart';

// The big button is the middle 0.6 of the phone ([FootRow]): every word it says
// anywhere is there whole, at the player's own text size too.

/// The longest name a player may have (20), and the longest pair of a table's.
const _long = 'Rosalind Fairweather';
const _two = 'Rosalind Fairweather and Bartholomew';

final _said = [
  JoinCopy.join,
  JoinCopy.startTable,
  ScanCopy.typeCode,
  TableCopy.start,
  TableCopy.needPlayers,
  DeckCopy.done,
  CardCopy.ready,
  NightCopy.chooseNone,
  NightCopy.nothingToDo,
  NightCopy.see.fill({'cards': _two}),
  NightCopy.swap.fill({'cards': _two}),
  NightCopy.swapWith.fill({'cards': _long}),
  NightCopy.copyCard.fill({'cards': _long}),
  TalkCopy.readyToVote,
  VoteCopy.voteFor.fill({'name': _long}),
  VoteCopy.changeTo.fill({'name': _long}),
  EndCopy.playAgain,
  RoleSheetCopy.close,
];

void main() {
  for (final phone in const [Size(360, 560), Size(411, 915)]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('every big button says its words whole at ${phone.width}, '
          'text x$scale', (tester) async {
        tester.view.physicalSize = phone;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        for (final words in _said) {
          await pumpSkinned(
            tester,
            FootRow(
              child: PrimaryButton(
                label: words,
                size: ButtonSize.large,
                onPressed: () {},
              ),
            ),
          );
          await tester.pump(const Duration(seconds: 1));
          final drawn = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(words),
              matching: find.byType(RichText),
            ),
          );
          final button = tester.getRect(find.byType(PrimaryButton));
          expect(button.width, closeTo(phone.width * 0.6, 0.1));
          expect(drawn.didExceedMaxLines, isFalse, reason: words);
          expect(
            drawn.getMinIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(drawn.size.width + 0.1),
            reason: '$words: no word is broken',
          );
          final size = drawn.textScaler.scale(drawn.text.style!.fontSize!);
          expect(size, greaterThanOrEqualTo(ReadingFloor.caption));
          debugPrint(
            '${phone.width.toInt()} x$scale $words: ${size.toStringAsFixed(1)}'
            ' px, button ${button.height.toInt()} high',
          );
        }
      });
    }
  }
}
