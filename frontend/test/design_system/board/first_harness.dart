import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/lobby/presentation/join_flow.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';

import '../../helpers/pump_skinned.dart';

/// The states 01's board is looked at in.
final firstStates = <(String, FirstHarness Function())>[
  ('new', FirstHarness.new),
  ('known', () => FirstHarness(name: 'Maya', lastWon: true)),
  (
    'known-long',
    () => FirstHarness(name: 'Rosalind Fairweather', lastWon: false),
  ),
  ('typing', () => FirstHarness(keyboard: 330, typed: 'May')),
  ('code', () => FirstHarness(name: 'Maya', openCode: true, keyboard: 330)),
  (
    'code-refused',
    () => FirstHarness(
      name: 'Maya',
      openCode: true,
      draftCode: 'W3XF7K',
      keyboard: 330,
      banner: BannerCopy.lobbyNotFound,
    ),
  ),
  ('link', () => FirstHarness(code: 'W3XF7K', keyboard: 330)),
  ('link-known', () => FirstHarness(name: 'Maya', code: 'W3XF7K')),
  (
    'closed',
    () => FirstHarness(
      name: 'Maya',
      lastWon: true,
      banner: BannerCopy.tableClosed,
    ),
  ),
  (
    'offline',
    () => FirstHarness(
      name: 'Maya',
      lastWon: true,
      banner: BannerCopy.offline,
      retry: true,
    ),
  ),
  ('known-x2', () => FirstHarness(name: 'Maya', lastWon: true, textScale: 2)),
  (
    'code-x2',
    () =>
        FirstHarness(name: 'Maya', openCode: true, keyboard: 330, textScale: 2),
  ),
];

/// 01 on the painted board.
class FirstHarness {
  FirstHarness({
    this.name = '',
    this.typed,
    this.code,
    this.openCode = false,
    this.draftCode,
    this.lastWon,
    this.banner,
    this.retry = false,
    this.keyboard = 0,
    this.textScale = 1,
    this.still = false,
  });

  final String name;

  /// Typed on the name's paper once the page is up.
  final String? typed;
  final String? code;
  final bool openCode;
  final String? draftCode;
  final bool? lastWon;
  final String? banner;
  final bool retry;

  /// How much of the screen the keyboard covers.
  final double keyboard;
  final double textScale;
  final bool still;

  /// What was asked for, in order.
  final asked = <String>[];

  Widget build() => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: skinTheme(skinsUnderTest.values.first),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: still,
        textScaler: TextScaler.linear(textScale),
        viewInsets: EdgeInsets.only(bottom: keyboard),
      ),
      child: child!,
    ),
    home: JoinView(
      bold: true,
      name: name,
      code: code,
      openCode: openCode,
      draft: draftCode == null
          ? null
          : JoinDraft(name: name, code: draftCode!, codeOpen: true),
      online: 23,
      lastWon: lastWon,
      banner: banner,
      bannerAction: retry ? BannerCopy.tryAgain : null,
      onBannerAction: retry ? () => asked.add('retry') : null,
      scanner: () => throw StateError('no camera here'),
      onScanOpen: () => asked.add('scan'),
      onStart: (name) => asked.add('start $name'),
      onJoin: (name, code) => asked.add('join $name $code'),
    ),
  );

  /// The board up, every picture of it unpacked and drawn.
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(411, 915),
    double ratio = 1,
  }) async {
    tester.view.physicalSize = size * ratio;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(build());
    for (var i = 0; i < 16; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    if (typed case final typed?) {
      await tester.enterText(find.byType(TextField).first, typed);
      await tester.pump(const Duration(milliseconds: 60));
    }
  }
}
