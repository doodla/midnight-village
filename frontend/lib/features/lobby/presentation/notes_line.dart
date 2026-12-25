import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/feel/press.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/fit_line.dart';
import '../../../design_system/primitives/sheet_scaffold.dart';
import '../../../design_system/primitives/text_action.dart';
import '../../../design_system/skin/skin.dart';

/// The quiet last line of 01 and 03: the server keeps notes of the games. A
/// tap opens the slip that says what is in them.
class NotesLine extends StatelessWidget {
  const NotesLine({super.key});

  /// The part of the margin at a page's foot that the line's reach may take:
  /// what is left keeps it off the phone's own edge gestures.
  static const footAir = Space.screenBottom - Space.xxs;

  void _open(BuildContext context) {
    // The keyboard is up for the name on 01: it would cover the slip.
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(showNotesSlip(context));
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: NotesCopy.line,
    onTap: () => _open(context),
    excludeSemantics: true,
    child: Pressable(
      enabled: true,
      builder: (context, press, _) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TextAction.minTap),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(
              // Larger text runs over lines: it keeps its air too. On a
              // narrow phone two small lines are no taller than the reach.
              padding: const EdgeInsets.symmetric(vertical: Space.smPlus),
              child: FadeTransition(
                opacity: press.drive(Tween(begin: 1, end: context.skin.dimmed)),
                child: FitWords(
                  NotesCopy.line,
                  // One line, set smaller to the phone's width, so the title
                  // over it stays put; larger text takes two.
                  maxLines: MediaQuery.textScalerOf(context).scale(1) > 1
                      ? 2
                      : 1,
                  noWidow: true,
                  // The serif of every quiet action on paper: it can be tapped.
                  style: context.skin.typography.name.copyWith(
                    color: context.ground.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// What is in the notes, what never is, and who reads them.
Future<void> showNotesSlip(BuildContext context) => showSkinSheet<void>(
  context,
  builder: (sheet) => SheetScaffold(
    actions: [
      const Spacer(),
      SheetClose(
        label: RoleSheetCopy.close,
        onPressed: () => Navigator.of(sheet).pop(),
      ),
    ],
    child: const _Slip(),
  ),
);

class _Slip extends StatelessWidget {
  const _Slip();

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    final body = type.body.copyWith(color: ink);
    Widget part(Words title, Words text, {bool first = false}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.xs,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: (first ? type.headline : type.action).copyWith(color: ink),
          ),
        ),
        Text(text, style: body),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.lg,
      children: [
        part(NotesCopy.inThem, NotesCopy.kept, first: true),
        part(NotesCopy.never, NotesCopy.neverKept),
        Text(NotesCopy.why, style: body),
      ],
    );
  }
}
