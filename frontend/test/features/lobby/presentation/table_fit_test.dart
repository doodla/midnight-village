import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/lobby/presentation/friend_street.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/qr_picture.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';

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
  final rows = find.byType(FriendStreet);
  expect(tester.widget<FriendStreet>(rows).friends, hasLength(players));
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
  testWidgets('a full table shows its code without the picture to scan: '
      'nobody can join it; one place free, the picture is there', (
    tester,
  ) async {
    // Nine at the table; [seats] the number it is set for, if any.
    for (final (places, seats, pictures) in [
      (9, null, findsNothing),
      (10, null, findsOneWidget),
      (10, 9, findsNothing),
      (10, 10, findsOneWidget),
    ]) {
      final body = v2Lobby('detail_auto_deck_9')..['max_players'] = places;
      if (seats != null) (body['settings'] as Map)['seats'] = seats;
      final setup = await _pumpAt(tester, const Size(390, 844), body, 'Ana');
      expect(find.byType(QrPicture), pictures, reason: '$places, $seats');
      expect(find.text(body['code'] as String), findsOneWidget);
      await setup.close(tester);
    }
  });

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

  testWidgets('seven of eight at 360 x 640, also at large text: "Play with 7" '
      'is whole over the main button, nothing to scroll for', (tester) async {
    for (final scale in [1.0, 2.0]) {
      final setup = await _pumpAt(
        tester,
        const Size(360, 640),
        v2Lobby('detail_seats_8_seven_here'),
        'Tia',
        textScale: scale,
      );
      final play = find.text(TableCopy.playWith.fill({'n': 7}));
      expect(play.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(play).bottom,
        lessThan(tester.getRect(find.byType(PrimaryButton).last).top),
      );
      await setup.close(tester);
    }
  });

  testWidgets('up to nine at 360 x 640: every name is whole, nothing to scroll '
      'for', (tester) async {
    final nine = v2Lobby('detail_auto_deck_9');
    for (final (body, me) in [
      for (var n = 3; n <= 9; n++)
        (
          {...nine, 'players': (nine['players'] as List).take(n).toList()},
          'Ana',
        ),
      (v2Lobby('detail_seats_8_seven_here'), 'Tia'),
    ]) {
      final setup = await _pumpAt(tester, const Size(360, 640), body, me);
      final foot = tester.getRect(find.byType(SingleChildScrollView)).bottom;
      for (final player in body['players'] as List) {
        final name = ((player as Map)['user'] as Map)['display_name'] as String;
        expect(
          tester.getRect(find.text(name)).bottom,
          lessThan(foot),
          reason: '$name of ${(body['players'] as List).length}',
        );
      }
      await setup.close(tester);
    }
  });

  testWidgets('the smallest iPhone with its bars, 375 x 553: the host sees the '
      'way to the deck without scrolling, alone, at five and at eight', (
    tester,
  ) async {
    for (final (body, viewer) in [
      ('created_with_defaults', 'Ana'),
      ('detail_auto_deck_5', 'Ana'),
      ('detail_seats_8_full', 'Tia'),
    ]) {
      final setup = await _pumpAt(
        tester,
        const Size(375, 553),
        v2Lobby(body),
        viewer,
      );
      final main = tester.getRect(find.byType(PrimaryButton).last);
      expect(
        tester.getRect(find.text(TableCopy.editDeck)).bottom,
        lessThanOrEqualTo(main.top - _fade),
        reason: body,
      );
      await setup.close(tester);
    }
  });

  testWidgets('the talk\'s length stays on one line beside the chip, also at '
      'large text', (tester) async {
    for (final scale in [1.0, 1.15, 1.3, 1.37]) {
      final setup = await _pumpAt(
        tester,
        const Size(360, 640),
        v2Lobby('detail_auto_deck_5'),
        'Ana',
        textScale: scale,
      );
      final talk = find.textContaining(DeckCopy.talk);
      final line = tester.renderObject<RenderParagraph>(
        find.descendant(of: talk, matching: find.byType(RichText)).first,
      );
      expect(
        line.size.height,
        lessThan(1.5 * line.text.style!.fontSize! * scale),
        reason: 'x$scale',
      );
      await setup.close(tester);
    }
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
}
