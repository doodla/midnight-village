import 'package:flutter_test/flutter_test.dart';

import '../helpers/lib_scan.dart';

// A raw Listener takes a finger without a recognizer, so the reach rule
// (test/helpers/reach.dart) never finds it as a tap. lib/ has a Listener only
// where it is no tap of its own; a new one is said here, or is a detector.
void main() {
  test('lib/ has a raw Listener only where it is no tap of its own', () {
    final listener = RegExp(r'(?<![A-Za-z_])Listener\(');
    final offenders = [
      for (final file in libFiles(
        allowed: const {
          'lib/design_system/feel/press.dart':
              'Pressable: the press look round a detector the rule measures',
          'lib/design_system/primitives/hold_to_reveal.dart':
              'the hold\'s finger times round its own long press detector',
          'lib/design_system/feel/card_flight.dart':
              'a touch anywhere lands a card in flight; the page, no part',
          'lib/design_system/primitives/scene_switcher.dart':
              'a touch settles a change of screen; the control still takes it',
          'lib/features/game/presentation/end/end_board_view.dart':
              'a touch anywhere settles the end board\'s reveal; the page',
          'lib/design_system/night/night_card.dart':
              'the finger that lifts from the night\'s card puts it away; a '
              'screen reader presses its Close',
          'lib/features/game/presentation/shell/talk_screen.dart':
              'a touch anywhere covers My night opened by a tap; the page',
          'lib/features/lobby/presentation/at_table_screen.dart':
              'which cards were offered when the finger came down; the page, '
              'the controls take the tap',
          'lib/features/game/presentation/shell/waits.dart':
              'a finger that lands while the talk loads is told to the '
              'night\'s card still open over it; the page, no part',
          'lib/design_system/night/night_board.dart':
              'the finger that put a result away lifts before the dawn; the '
              'page, no part',
          'lib/features/settings/presentation/settings_layer.dart':
              'where the touch that closed the settings fell; the layer, no '
              'part',
          'lib/design_system/board/bold_night.dart':
              'a touch anywhere puts an open result away, as on the night '
              'board; the page, no part',
        },
      ))
        if (listener.hasMatch(file.code)) file.path,
    ];
    expect(
      offenders,
      isEmpty,
      reason:
          'A raw Listener the reach rule cannot see: take the tap with a '
          'GestureDetector, or say here why it is none.',
    );
  });
}
