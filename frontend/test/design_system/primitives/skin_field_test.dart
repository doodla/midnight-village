import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/primitives/skin_field.dart';

import '../../helpers/pump_skinned.dart';

/// The text fields a screen reader meets under [root].
List<SemanticsNode> _fields(SemanticsNode root) {
  final found = <SemanticsNode>[];
  void visit(SemanticsNode node) {
    if (node.getSemanticsData().flagsCollection.isTextField) found.add(node);
    if (node.mergeAllDescendantsIntoThisNode) return;
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(root);
  return found;
}

void main() {
  for (final (name, make) in [
    (
      'paper',
      (TextEditingController c) => SkinField.paper(
        controller: c,
        hint: 'Your name',
        semanticLabel: 'Your name',
      ),
    ),
    (
      'code',
      (TextEditingController c) => SkinField.code(
        controller: c,
        hint: 'Table code',
        semanticLabel: 'Table code',
      ),
    ),
  ]) {
    testWidgets('a screen reader meets one $name field, named and typed in', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final typed = TextEditingController();
      addTearDown(typed.dispose);
      await pumpSkinned(
        tester,
        Center(child: SizedBox(width: 296, child: make(typed))),
      );
      final label = name == 'paper' ? 'Your name' : 'Table code';
      SemanticsNode only() {
        var root = tester.getSemantics(find.byType(SkinField));
        while (root.parent != null) {
          root = root.parent!;
        }
        return _fields(root).single;
      }

      expect(only().getSemanticsData().label, label);
      expect(only().getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

      await tester.enterText(find.byType(TextField), 'Rosalind');
      await tester.pumpAndSettle();
      final data = only().getSemanticsData();
      expect(data.label, label);
      expect(data.value, 'Rosalind');
      expect(data.hasAction(SemanticsAction.setText), isTrue);
      semantics.dispose();
    });
  }
}
