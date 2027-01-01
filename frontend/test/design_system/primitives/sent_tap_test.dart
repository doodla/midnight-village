import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/primary_button_kinds.dart';
import 'package:midnight_village/design_system/primitives/sent_tap.dart';

class _Screen extends StatefulWidget {
  const _Screen();

  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> with SentTap {
  ButtonTap tap(Object? id, {bool sending = false, bool lost = false}) =>
      sentTap(id, sending: sending, lost: lost, notStored: false);

  Future<void> again(Future<void> Function() send) => tryAgain(send);

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('a new tap (the Doppelganger\'s second turn) never takes over '
      'the "Try again" still pressed for the one before it', (tester) async {
    await tester.pumpWidget(const _Screen());
    final screen = tester.state<_ScreenState>(find.byType(_Screen));
    final first = Object(), second = Object();
    final firstAnswer = Completer<void>(), secondAnswer = Completer<void>();

    expect(screen.tap(first, lost: true), ButtonTap.lost);
    unawaited(screen.again(() => firstAnswer.future));
    expect(screen.tap(first, sending: true), ButtonTap.sendingAgain);

    expect(screen.tap(second, sending: true), ButtonTap.sending);
    expect(screen.tap(second, lost: true), ButtonTap.lost);
    var sent = 0;
    unawaited(
      screen.again(() {
        sent++;
        return secondAnswer.future;
      }),
    );
    expect(sent, 1, reason: 'its own "Try again" can be pressed');
    expect(screen.tap(second, sending: true), ButtonTap.sendingAgain);

    firstAnswer.complete();
    await tester.pump();
    expect(
      screen.tap(second, sending: true),
      ButtonTap.sendingAgain,
      reason: 'the first one\'s answer lets go of nothing here',
    );
    secondAnswer.complete();
    await tester.pump();
    expect(screen.tap(second, lost: true), ButtonTap.lost);
  });
}
