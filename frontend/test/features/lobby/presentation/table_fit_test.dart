import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/notice.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/qr_picture.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';

import '../../../../test_screens/table_fixtures.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/table_setup.dart';

// 02 on a small phone: once the table is past nearly empty, the host sees
// who is here, the deck (its chip and cards face up) and Deal without
// scrolling, for six at 390 x 844 and five at 360 x 640; the QR code never
// under its scannable least. The bodies are recorded tables (a member or
// two fewer for six: the layout's case, not the deal's).

/// The lowest a thing may end and still be read: above the body's fade.
const _fade = Space.xxl;

Future<TableSetup> _pumpAt(
  WidgetTester tester,
  Size size,
  Map<String, dynamic> lobby,
  String viewer, {
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return TableSetup.pump(
    tester,
    lobby: lobby,
    viewer: viewer,
    textScale: textScale,
  );
}

/// Everything the host needs next ends above the Deal button's top, less
/// the fade, with nothing scrolled.
void _expectAllInView(WidgetTester tester, {required int players}) {
  final deal = tester.getRect(find.byType(PrimaryButton).last);
  final limit = deal.top - _fade;
  final rows = find.byType(PlayerRow);
  expect(rows, findsNWidgets(players));
  for (final rect in [
    for (final e in rows.evaluate()) tester.getRect(find.byWidget(e.widget)),
    for (final e in find.byType(RoleCard).evaluate())
      tester.getRect(find.byWidget(e.widget)),
  ]) {
    expect(rect.bottom, lessThanOrEqualTo(limit));
  }
  expect(find.byType(RoleCard), findsWidgets);
  final qr = tester.getSize(find.byType(QrPicture));
  expect(qr.width, greaterThanOrEqualTo(Sizes.qrScannable));
}

void main() {
  testWidgets('six at 390 x 844: the rows, the deck and Deal in view', (
    tester,
  ) async {
    final body = v2Lobby('detail_deck_classic_7');
    (body['players'] as List).removeLast();
    final setup = await _pumpAt(tester, const Size(390, 844), body, 'Kai');

    _expectAllInView(tester, players: 6);
    expect(find.text(TableCopy.editDeck), findsOneWidget);
    await setup.close(tester);
  });

  testWidgets('five at 360 x 640: the rows, the deck and Deal in view', (
    tester,
  ) async {
    final setup = await _pumpAt(
      tester,
      const Size(360, 640),
      v2Lobby('detail_auto_deck_5'),
      'Ana',
    );

    _expectAllInView(tester, players: 5);
    await setup.close(tester);
  });

  testWidgets('at 320 the QR code stacks over the code, still scannable', (
    tester,
  ) async {
    final setup = await _pumpAt(
      tester,
      const Size(320, 692),
      v2Lobby('detail_auto_deck_5'),
      'Ana',
    );

    final qr = tester.getRect(find.byType(QrPicture));
    final code = tester.getRect(find.text('V9YC2J'));
    expect(qr.width, greaterThanOrEqualTo(Sizes.qrScannable));
    expect(code.top, greaterThanOrEqualTo(qr.bottom));
    await setup.close(tester);
  });

  testWidgets('alone: the picture, the QR code large and centred', (
    tester,
  ) async {
    final setup = await _pumpAt(
      tester,
      const Size(390, 844),
      v2Lobby('created_with_defaults'),
      'Ana',
    );

    final qr = tester.getRect(find.byType(QrPicture));
    expect(qr.width, greaterThan(Sizes.qrScannable));
    expect(qr.center.dx, closeTo(390 / 2, Space.lg));
    await setup.close(tester);
  });

  // Alone at a table set for eight: the empty places are a line of small
  // circles, so the deck face up and Leave stay in view above Deal.
  for (final (width, scale) in [
    (320.0, 1.0),
    (360.0, 1.0),
    (390.0, 1.0),
    (320.0, 1.3),
    (390.0, 1.3),
  ]) {
    testWidgets('alone and set for 8 at $width wide, text x$scale: the deck '
        'face up and Leave in view', (tester) async {
      final setup = await _pumpAt(
        tester,
        Size(width, 844),
        v2Lobby('detail_seats_8_custom_alone'),
        'Tia',
        textScale: scale,
      );
      final deal = tester.getRect(find.byType(PrimaryButton).last);
      final limit = deal.top - _fade;
      final leave = find.text(CommonCopy.leave);
      // Leave is a quiet word at the main button's side, in view.
      expect(
        tester.getRect(leave).bottom,
        lessThanOrEqualTo(tester.view.physicalSize.height),
      );
      expect(
        tester.getRect(leave).center.dy,
        closeTo(deal.center.dy, Space.sm),
      );
      for (final e in find.byType(RoleCard).evaluate()) {
        expect(
          tester.getRect(find.byWidget(e.widget)).bottom,
          lessThanOrEqualTo(limit),
        );
      }
      await setup.close(tester);
    });
  }

  for (final (who, pump) in [
    ('the host\'s deal', pumpTableDealNotSent),
    ('a guest\'s Leave', pumpTableLeaveNotSent),
  ]) {
    testWidgets('$who not sent, 320 wide at text x2: "Try again" is whole, '
        'between the margins and over the cog', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester);
      expect(tester.takeException(), isNull);
      final sign = tester.getRect(find.byType(LostSign));
      expect(sign.left, Space.gutter);
      expect(sign.right, 320 - Space.gutter);
      expect(
        sign.bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(SettingsOpener)).top),
      );
    });
  }

  testWidgets('a line over the foot comes and goes, and the button under it '
      'is the same one', (tester) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: v2Lobby('detail_auto_deck_5'),
      viewer: 'Ana',
      before: (s) => s.http.answer(
        'POST',
        '/onuw/lobbies/${s.code}/start/',
        'Server Error',
        status: 503,
      ),
    );
    expect(find.byType(LostSign), findsNothing);
    final button = tester.state(find.byType(PrimaryButton).last);
    final leave = tester.element(find.text(CommonCopy.leave));
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    await setup.settle(tester);
    expect(find.byType(LostSign), findsOneWidget);
    expect(tester.state(find.byType(PrimaryButton).last), same(button));
    expect(tester.element(find.text(CommonCopy.leave)), same(leave));
  });
}
