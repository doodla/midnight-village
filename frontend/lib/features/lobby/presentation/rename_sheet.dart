import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/notice.dart';
import '../../../design_system/primitives/primary_button.dart';
import '../../../design_system/primitives/sheet_scaffold.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../domain/lobby_state.dart';
import 'lobby_notifier.dart';
import 'name_field.dart';
import 'rename_sending.dart';

/// The sheet a player changes their own name on, at waiting table [code]:
/// 01's name field with the name they have, the cursor at its end and the
/// keyboard up, and "Done".
///
/// - "Done" or Enter asks for the name, and the sheet closes when the table
///   has it. A name with no answer yet stays in the field and is sent again
///   by itself; the button says "Try again" until something else is typed.
///   Another name asked for meanwhile goes after it.
/// - The name they have already closes it. With no name "Done" is as ever, and
///   a tap on it asks for one ([NameFieldState.ask]).
/// - A refusal closes it with no words, and the table is read again; only a
///   name the server does not take leaves it open and nudges the field, and one
///   a friend here has says "Taken here" under it until it is changed. A deal
///   closes it as it does every sheet over 02 (`BackPolicy`).
///
/// [context] is one under 02's `ScreenFrame` ([showSkinSheet]).
Future<void> showRenameSheet(BuildContext context, {required String code}) =>
    showSkinSheet<void>(context, builder: (_) => _RenameSheet(code));

class _RenameSheet extends ConsumerStatefulWidget {
  const _RenameSheet(this.code);

  final String code;

  @override
  ConsumerState<_RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends ConsumerState<_RenameSheet> {
  // The cursor set, not left to the focus: Flutter hangs its handle under a
  // cursor the focus had to place.
  late final _name = TextEditingController.fromValue(
    TextEditingValue(
      text: _mine ?? '',
      selection: TextSelection.collapsed(offset: _mine?.length ?? 0),
    ),
  );
  final _focus = FocusNode();
  final _field = GlobalKey<NameFieldState>();

  String? get _mine => switch (ref.read(authProvider)) {
    AuthAuthenticated(:final user) =>
      ref.read(lobbyProvider(widget.code)).value?.nameOf(user.id),
    _ => null,
  };

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _done() {
    final typed = NameField.typed(_name);
    if (typed.isEmpty) return _field.currentState?.ask();
    final step = ref.read(renameSendingProvider(widget.code)).step;
    // With another on its way or lost, the name they have is asked for too:
    // that one may land.
    final out = step == RenameStep.sending || step == RenameStep.lost;
    if (!out && typed == _mine) return _close();
    ref.read(renameSendingProvider(widget.code).notifier).send(typed);
  }

  void _close() {
    // Closing already: the page under it is not this sheet's to close.
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(renameSendingProvider(widget.code), (_, now) {
      switch (now.step) {
        case RenameStep.refused:
          _close();
        // Typed on since: that name is not asked for yet.
        case RenameStep.renamed when now.name == NameField.typed(_name):
          _close();
        case RenameStep.notAName when now.name == NameField.typed(_name):
          _field.currentState?.ask();
        case _:
      }
    });
    final sending = ref.watch(renameSendingProvider(widget.code));
    return SheetScaffold(
      navy: true,
      actions: [
        Expanded(
          child: ListenableBuilder(
            listenable: _name,
            builder: (_, _) => _button(sending, NameField.typed(_name)),
          ),
        ),
      ],
      child: Padding(
        // The field's shadow ends before the button's paper begins.
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NameField(
              key: _field,
              controller: _name,
              focusNode: _focus,
              autofocus: true,
              onEntered: _done,
            ),
            if (sending.step == RenameStep.taken)
              ListenableBuilder(
                listenable: _name,
                builder: (_, _) => sending.name == NameField.typed(_name)
                    ? const Padding(
                        padding: EdgeInsets.only(top: Space.lgPlus),
                        child: Notice(message: BannerCopy.nameTaken),
                      )
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _button(Renaming sending, String typed) {
    final asked = sending.name == typed;
    final lost = asked && sending.step == RenameStep.lost;
    return Semantics(
      container: true,
      liveRegion: lost,
      label: lost ? BannerCopy.notSent : null,
      child: PrimaryButton(
        label: lost ? BannerCopy.tryAgain : DeckCopy.done,
        onPressed: _done,
        busy: asked && sending.step == RenameStep.sending,
      ),
    );
  }
}
