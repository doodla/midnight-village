import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The colour of the handle Material hangs under the cursor (an Android phone,
/// its app or its browser), or null where none shows.
Color? handleUnderCursor(WidgetTester tester) {
  final field = tester.state<EditableTextState>(find.byType(EditableText));
  if (!(field.selectionOverlay?.handlesVisible ?? false)) return null;
  final painters = tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .where((p) => '${p.runtimeType}' == '_TextSelectionHandlePainter');
  return painters.isEmpty ? null : (painters.first! as dynamic).color as Color;
}
