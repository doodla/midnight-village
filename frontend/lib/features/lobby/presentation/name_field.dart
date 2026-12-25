import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/primitives/hanging_lantern.dart';
import '../../../design_system/primitives/nudge.dart';
import '../../../design_system/primitives/skin_field.dart';

/// The field a player's name is typed in: 01's, and the sheet that changes
/// it at the table (`rename_sheet.dart`).
class NameField extends StatefulWidget {
  const NameField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onEntered,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// Enter, whatever is typed.
  final VoidCallback onEntered;
  final bool autofocus;

  /// The server's names: letters, digits and single spaces, 20 at most.
  static const nameLength = 20;

  /// What [controller] holds as a name: empty while there is none.
  static String typed(TextEditingController controller) =>
      controller.text.trim();

  @override
  State<NameField> createState() => NameFieldState();
}

class NameFieldState extends State<NameField> {
  final _nudge = GlobalKey<NudgeState>();
  late final _letters = _NameFormatter(
    onFull: () => _nudge.currentState?.nudge(),
  );

  /// A tap on what needs a name before there is one: the cursor goes to the
  /// field, a screen reader with it, the keyboard opens and the field is
  /// nudged, so the button never looks dead.
  void ask() {
    final field = widget.focusNode.context;
    // Not the focus alone: a field that has it already would leave a keyboard
    // the player put away where it is, and the screen reader on the button.
    field?.findAncestorStateOfType<EditableTextState>()?.requestKeyboard();
    field?.findRenderObject()?.sendSemanticsEvent(const FocusSemanticEvent());
    _nudge.currentState?.nudge();
  }

  // The one light is the mood's lantern (01's lit door): no second pool round
  // the name.
  @override
  Widget build(BuildContext context) => Nudge(
    key: _nudge,
    child: LanternEdge(
      child: SkinField.paper(
        controller: widget.controller,
        focusNode: widget.focusNode,
        hint: JoinCopy.nameHint,
        semanticLabel: JoinCopy.nameHint,
        autofocus: widget.autofocus,
        maxLength: NameField.nameLength,
        inputFormatters: [_letters],
        textInputAction: TextInputAction.go,
        onSubmitted: (_) => widget.onEntered(),
      ),
    ),
  );
}

/// A name as the server takes it: letters, digits and single spaces, no
/// space first.
class _NameFormatter extends TextInputFormatter {
  _NameFormatter({required this.onFull});

  /// A letter past the last one the name has room for.
  final VoidCallback onFull;

  static final _unwanted = RegExp(r'[^\p{L}\p{N} ]', unicode: true);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text
        .replaceAll(_unwanted, '')
        .replaceAll(RegExp(' {2,}'), ' ')
        .replaceFirst(RegExp('^ '), '');
    if (text.trimRight().characters.length > NameField.nameLength) onFull();
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
