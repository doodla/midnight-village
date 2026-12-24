import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/text_action.dart';
import 'package:midnight_village/features/lobby/presentation/notes_line.dart';

import '../../../../test_screens/table_fixtures.dart';
import '../../../helpers/finger.dart';

// Players are told that notes are kept before their first game: every phone
// passes 01, a guest from a table's link too; and a tap says what is in them.
void main() {
  for (final (how, open) in [
    ('on a new phone', pumpJoinFresh),
    ('from a table\'s link', pumpJoinLink),
  ]) {
    testWidgets('01 $how says that notes are kept; a tap opens what is in '
        'them, and it closes', (tester) async {
      await open(tester);
      final line = find.byType(NotesLine);
      expect(
        find.descendant(of: line, matching: find.text(NotesCopy.line)),
        findsOneWidget,
      );
      expect(
        tester.getSize(line).height,
        greaterThanOrEqualTo(TextAction.minTap),
      );

      await pressLikeAFinger(tester, line);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      for (final words in [
        NotesCopy.kept,
        NotesCopy.neverKept,
        NotesCopy.why,
      ]) {
        expect(find.text(words), findsOneWidget);
      }
      final name = tester.widget<EditableText>(find.byType(EditableText).first);
      expect(name.focusNode.hasFocus, isFalse, reason: 'no keyboard over it');

      await pressLikeAFinger(tester, find.text(RoleSheetCopy.close));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(NotesCopy.kept), findsNothing);
    });
  }
}
