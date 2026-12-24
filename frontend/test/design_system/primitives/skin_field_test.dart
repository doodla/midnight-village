import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/skin_field.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/skin.dart';

import '../../helpers/cursor_handle.dart';
import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';
import 'paper_rules_test.dart' show contrast;

// The cursor of the field a name is written in, on 01 and on the sheet that
// changes it: seen on the field's paper, and so is the handle under it.

void main() {
  testWidgets('empty, the cursor stands clear of the hint by 2 px or more; a '
      'name typed starts where the cursor stood', (tester) async {
    final name = TextEditingController();
    addTearDown(name.dispose);
    await pumpSkinned(
      tester,
      DressScope(
        dress: Dress.paper,
        child: Material(
          type: MaterialType.transparency,
          child: Center(
            child: SkinField.paper(controller: name, hint: JoinCopy.nameHint),
          ),
        ),
      ),
    );
    final field = find.byType(EditableText);
    final start = tester.getTopLeft(field).dx;
    final cursor = tester.widget<EditableText>(field).cursorWidth;
    final hint = tester.getTopLeft(find.text(JoinCopy.nameHint)).dx;
    expect(hint - start - cursor, inInclusiveRange(2, 3));
    name.text = 'Ana';
    await tester.pump();
    expect(tester.getTopLeft(field).dx, start);
  });

  testWidgets('the cursor is ink on the paper; the handle a tap hangs under it '
      'reads on the paper and on both navies round it', (tester) async {
    final name = TextEditingController(text: 'Ana');
    addTearDown(name.dispose);
    await pumpSkinned(
      tester,
      DressScope(
        dress: Dress.paper,
        child: Material(
          type: MaterialType.transparency,
          child: Center(
            child: SkinField.paper(controller: name, hint: JoinCopy.nameHint),
          ),
        ),
      ),
      ground: GroundKind.night,
    );
    final field = find.byType(EditableText);
    final skin = tester.element(field).skin;
    final paper = skin.paper.ground;
    expect(
      contrast(tester.widget<EditableText>(field).cursorColor, paper),
      greaterThanOrEqualTo(4.5),
    );
    expect(handleUnderCursor(tester), isNull);

    await pressLikeAFinger(tester, field);
    await tester.pump(const Duration(milliseconds: 400));
    final handle = handleUnderCursor(tester);
    expect(handle, isNotNull);
    for (final under in [paper, skin.night.ground, skin.night.panel]) {
      expect(
        contrast(handle!, under),
        greaterThanOrEqualTo(3),
        reason: '$under',
      );
    }
  });
}
