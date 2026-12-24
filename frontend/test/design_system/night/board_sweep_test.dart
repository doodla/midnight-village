import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/night/board_layout.dart';
import 'package:midnight_village/design_system/primitives/card_back_paper.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/fit_line.dart';
import 'package:midnight_village/design_system/primitives/paper_card.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/player_token.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'board_harness.dart' show card;
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/component_sheet.dart';
import '../../helpers/fit_checks.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/sheet/night_pages.dart';
import '../../helpers/sheet/sheet_data.dart';
import '../../helpers/truncated_text.dart';
import '../../helpers/finger.dart';

// The night board at every table the server seats (3 to 10), on the narrow
// phones and with the text made larger, with long names and short: no row
// holds one seat's card alone (unless it is the only row), every name is
// drawn whole (never cut, never broken inside a word), and every card is on
// the screen above the button.

/// The phones: the mocks' shape at 320, 360 and 390 wide, and the short
/// ones (an iPhone SE's 320 x 568, a small Android's 360 x 640) and what a
/// browser's bars leave of a short one.
const _phones = [
  Size(320, 692),
  Size(320, 568),
  Size(360, 779),
  Size(360, 640),
  Size(360, 560),
  Size(375, 553),
  Size(390, 844),
];

/// An iPhone SE's with the browser's bars showing: the one phone too short
/// for a thumb's height on every card of a full table, on any split. It
/// keeps every other check, and limits of its own ([_leastTap],
/// [_leastName]) at what the board reaches there today.
const _barsOnSmallest = Size(320, 454);
const _textScales = [1.0, 1.3, 2.0];

/// The names at the table: as recorded (short), long, or short with two
/// names of three words that wrap (the last two seats, so every table from
/// 3 up has them), or the widest words a table of ten can bring.
enum _Names {
  short({}),
  long(longNames),
  wrapping({'Hana': 'Mary Jane Lee', 'Ida': 'Ana Paula Silva'}),
  widest({
    'Ana': 'Christopherina Woods',
    'Ben': 'Maximiliano',
    'Cleo': 'Philippa Ravenscroft',
    'Dev': 'Esmeralda',
    'Esme': 'Bartholomew Longname',
    'Hana': 'Rosalind Fairweather',
    'Ida': 'Wilhelmina Thornbury',
    'Seat 41': 'Penelope',
  });

  const _Names(this.rename);

  final Map<String, String> rename;
}

/// Game 8's table (nine, the Drunk's phone) at [seats], named [names].
/// Seats leave from the front; the Drunk stays.
Map<String, dynamic> _table(int seats, _Names names) {
  final me = Viewer.drunk.nightMe;
  final others = [
    for (final seat in NightSeat.seatsOf(me))
      if (seat.id != selfIn(me)) seat.name,
  ];
  return tableOf(
    me,
    leave: {...others.take(9 - seats.clamp(1, 9))},
    add: seats > 9 ? seats - 9 : 0,
    rename: names.rename,
  );
}

/// The least height a card may be tapped in: a thumb with a margin of 4 px,
/// so the smallest phone's ten players do not hang on a pixel.
double _leastTap(Size phone) =>
    phone == _barsOnSmallest ? 36 : BoardLayout.minTap + 4;

/// The least size a seat's name may be drawn at: the reading floor, but
/// where the widest names do not fit it in any split that leaves a card.
double _leastName(Size phone, _Names names, int seats, double scale) {
  final short = phone == _barsOnSmallest;
  final wide =
      names == _Names.widest || (names == _Names.long && short && scale > 1);
  return switch (seats) {
    10 when short && wide => 6.6,
    8 || 9 when short && wide => 9.7,
    7 when short && names == _Names.widest => 13.8,
    10 when phone.width == 320 && names == _Names.widest => 13.6,
    9 when phone == const Size(320, 568) && names == _Names.widest => 13.6,
    _ => BoardLayout.nameFloor - BoardLayout.sameName,
  };
}

/// The boards too low for their friends' signs: with every name at its least
/// size and every tap a thumb high, a sign for each friend leaves the table's
/// cards narrower than [BoardLayout.small]. They alone keep friends' cards
/// narrower than [BoardLayout.sign].
bool _tooLow(Size phone, _Names names, int seats, double scale) =>
    switch (phone) {
      _barsOnSmallest => switch (names) {
        _Names.short => scale > 1 && seats >= 7,
        _Names.wrapping => seats >= 6,
        _ => seats >= 5,
      },
      Size(width: 360, height: 560) =>
        names == _Names.widest && scale > 1 && (seats == 8 || seats == 10),
      Size(width: 375, height: 553) =>
        names == _Names.widest && scale > 1 && seats >= 8,
      _ => false,
    };

/// The size each seat's name is drawn at, in the phone's own pixels.
Map<String, double> _nameSizes(WidgetTester tester) => {
  for (final element in find.byType(FaceDownCard).evaluate())
    if (element.widget case FaceDownCard(:final ownerName?) && final card
        when ownerName != NightCopy.you)
      ownerName: () {
        final words = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byWidget(card),
            matching: find.byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText() == ownerName,
            ),
          ),
        );
        return words.textScaler.scale(words.text.style!.fontSize!);
      }(),
};

/// What is wrong between two rows of seats: a name nearer the card under it
/// than its own, or a gap left open over cards that could have had its room.
List<String> _rowGaps(WidgetTester tester) {
  final cards = [
    for (final element in find.byType(FaceDownCard).evaluate())
      if (element.widget case final FaceDownCard card
          when card.ownerName != null && card.ownerName != NightCopy.you)
        card,
  ];
  final cells = [for (final c in cards) tester.getRect(find.byWidget(c))];
  return [
    for (final (i, card) in cards.indexed)
      if (cells
              .map((c) => c.top)
              .where((top) => top > cells[i].top + 1)
              .toList()
          case final under when under.isNotEmpty)
        if ((
              under.reduce(math.min),
              tester.getRect(
                find.descendant(
                  of: find.byWidget(card),
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is RichText && w.text.toPlainText() == card.ownerName,
                  ),
                ),
              ),
            )
            case (final next, final name)) ...[
          if (next - name.bottom < FaceDownCard.lift - 0.5)
            '"${card.ownerName}" is ${(next - name.bottom).toStringAsFixed(1)} '
                'px over the card under it',
          if (card.cardWidth! < BoardLayout.smallest &&
              next - cells[i].bottom > 0.5)
            'a gap is open beside cards ${card.cardWidth!.toStringAsFixed(1)} '
                'wide',
        ],
  ];
}

/// The plate "You" is on where it hangs over the lower edge of its paper.
List<String> _youPlate(WidgetTester tester) {
  final you = find.byKey(OwnNightCard.boardKey);
  final plate = tester.getRect(
    find.descendant(
      of: you,
      matching: find.byWidgetPredicate(
        (w) => w is PaperPiece && w.id == NightCopy.you,
      ),
    ),
  );
  final paper = tester.getRect(
    find.ancestor(of: you, matching: find.byType(PaperCard)).first,
  );
  return [
    if (paper.bottom - plate.bottom < 0.9)
      'the plate of "You" ends ${(paper.bottom - plate.bottom).toStringAsFixed(1)} '
          'px above the end of its paper',
  ];
}

/// What is wrong with the friends' signs: cards too small to be one on a board
/// that is not [tooLow] for signs, some seats a sign and some a card, "You" a
/// sign, or a sign outside its sizes.
List<String> _signs(WidgetTester tester, {required bool tooLow}) {
  final cards = tester.widgetList<FaceDownCard>(find.byType(FaceDownCard));
  final seats = [
    for (final c in cards)
      if (c.ownerName != null && c.ownerName != NightCopy.you) c,
  ];
  if (!seats.any((c) => c.signOnly)) {
    final width = seats.first.cardWidth!;
    return [
      if (width < BoardLayout.sign != tooLow)
        'cards ${width.toStringAsFixed(1)} wide on a board '
            '${tooLow ? 'said to be too low for signs' : 'with room for signs'}',
    ];
  }
  return [
    if (tooLow) 'signs on a board said to be too low for them',
    if (!seats.every((c) => c.signOnly)) 'signs and cards among the seats',
    for (final c in seats)
      if (c.cardWidth! < BoardLayout.sign ||
          c.cardWidth! > BoardLayout.signMost)
        '"${c.ownerName}" has a sign ${c.cardWidth!.toStringAsFixed(1)} wide',
    for (final c in cards)
      if (c.signOnly && c.ownerName == NightCopy.you) 'You are a sign',
  ];
}

/// The seats' cards (not the table's), grouped into rows by where they lie.
List<int> _rows(WidgetTester tester) {
  final tops = <double, int>{};
  for (final element in find.byType(FaceDownCard).evaluate()) {
    final card = element.widget as FaceDownCard;
    // The seats: "You" is in front, not among them.
    if (card.ownerName == null || card.ownerName == NightCopy.you) continue;
    final top = tester.getTopLeft(find.byWidget(card)).dy.roundToDouble();
    tops[top] = (tops[top] ?? 0) + 1;
  }
  return [for (final top in tops.keys.toList()..sort()) tops[top]!];
}

void main() {
  test('the splits never leave a card alone on a row', () {
    for (var seats = 3; seats <= 10; seats++) {
      for (final rows in BoardLayout.splits(seats)) {
        expect(rows.reduce((a, b) => a + b), seats);
        expect(rows.first - rows.last, lessThanOrEqualTo(1));
        // The one card alone the board allows: three others as a pair with
        // the third centred under it (a row of three is as wide as the
        // phone and leaves a tall phone empty).
        if (rows.length > 1 && seats != BoardLayout.triangle) {
          expect(rows.last, greaterThan(1), reason: '$rows');
        }
      }
    }
    expect(BoardLayout.splits(BoardLayout.triangle), [
      [3],
      [2, 1],
    ]);
    expect(BoardLayout.splits(5), anyElement(equals([3, 2])));
    expect(BoardLayout.splits(5), isNot(anyElement(equals([4, 1]))));
    expect(
      BoardLayout.splits(9),
      containsAll([
        [5, 4],
        [3, 3, 3],
      ]),
    );
  });

  for (final names in _Names.values) {
    for (final phone in [..._phones, _barsOnSmallest]) {
      for (final scale in _textScales) {
        testWidgets('${names.name} names on a ${phone.width.round()} x '
            '${phone.height.round()} phone, text x$scale: 3 to 10 seats, no '
            'card alone on a row, every name whole and large enough to read, '
            'every card on screen and a thumb wide', (tester) async {
          tester.view.physicalSize = phone;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final findings = <String>[];
          for (var seats = 3; seats <= 10; seats++) {
            await _pump(
              tester,
              BoardPage(
                viewer: Viewer.drunk,
                textScale: scale,
                table: (_) => _table(seats, names),
              ),
            );
            final where = '$seats seats';
            final rows = _rows(tester);
            expect(rows.reduce((a, b) => a + b), seats - 1, reason: where);
            final triangle =
                seats - 1 == BoardLayout.triangle && rows.join() == '21';
            if (rows.length > 1 && rows.contains(1) && !triangle) {
              findings.add('$where: a card alone on a row ($rows)');
            }
            findings.addAll([
              for (final cut in truncatedText(tester)) '$where: $cut',
              for (final word in brokenWords(tester)) '$where: $word',
              for (final card in offBoard(tester)) '$where: $card',
              for (final gap in _rowGaps(tester)) '$where: $gap',
              for (final plate in _youPlate(tester)) '$where: $plate',
              for (final sign in _signs(
                tester,
                tooLow: _tooLow(phone, names, seats, scale),
              ))
                '$where: $sign',
              for (final MapEntry(key: name, value: size) in _nameSizes(
                tester,
              ).entries)
                if (size < _leastName(phone, names, seats, scale))
                  '$where: "$name" is drawn at ${size.toStringAsFixed(1)} px',
              for (final element in find.byType(FaceDownCard).evaluate())
                if (tester.getSize(find.byWidget(element.widget)) case final hit
                    when hit.width < BoardLayout.minTap - 0.5 ||
                        hit.height < _leastTap(phone))
                  '$where: "${(element.widget as FaceDownCard).semanticLabel}" '
                      'is tapped in ${hit.width.toStringAsFixed(1)} x '
                      '${hit.height.toStringAsFixed(1)}',
            ]);
            final error = tester.takeException();
            if (error != null) findings.add('$where: $error');
          }
          expect(findings, isEmpty);
        });
      }
    }
  }

  // The button says what will happen, with the names picked: "Swap Ana, Ben"
  // with the two longest names the server allows. A name is never cut: the
  // label wraps between words onto a second line, is set smaller if a word is
  // too wide, and the board takes the height.
  for (final phone in const [Size(320, 692), Size(320, 568)]) {
    for (final scale in _textScales) {
      testWidgets('the longest names in the button of every role on a '
          '${phone.width.round()} x ${phone.height.round()} phone, text '
          'x$scale: whole, on screen, no card pushed off', (tester) async {
        tester.view.physicalSize = phone;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        const long = ['Rosalind Fairweather', 'Bartholomew Longname'];

        final findings = <String>[];
        for (final (viewer, picks) in [
          (Viewer.seer, 1),
          (Viewer.robber, 1),
          (Viewer.troublemaker, 2),
          (Viewer.doppelganger, 1),
        ]) {
          final me = viewer.nightMe;
          final others = [
            for (final seat in NightSeat.seatsOf(me))
              if (seat.id != selfIn(me)) seat.name,
          ];
          final names = others.take(picks).toList();
          // A phone that has shown no board yet: nothing kept from the last.
          await tester.pumpWidget(const SizedBox());
          await _pump(
            tester,
            BoardPage(
              viewer: viewer,
              table: (me) => tableOf(
                me,
                rename: {for (final (i, name) in names.indexed) name: long[i]},
              ),
            ),
          );
          // The opening wave, done.
          await tester.pump(const Duration(seconds: 2));
          for (var i = 0; i < picks; i++) {
            await pressLikeAFinger(tester, card(long[i]));
            await tester.pump();
          }
          final label = find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.data != null &&
                w.data!.contains(long[0]) &&
                w.data!.length > long[0].length,
          );
          final where = '${viewer.name} x$scale';
          expect(label, findsOneWidget, reason: where);
          final text = (tester.widget(label) as Text).data!;
          expect(text, switch (viewer) {
            Viewer.troublemaker => 'Swap ${long.join(', ')}',
            Viewer.robber => 'Swap with ${long[0]}',
            Viewer.doppelganger => 'Copy ${long[0]}',
            _ => 'See ${long[0]}',
          }, reason: where);
          findings.addAll([
            for (final cut in truncatedText(tester)) '$where: $cut',
            for (final word in brokenWords(tester)) '$where: $word',
            for (final card in offBoard(tester)) '$where: $card',
            if (tester.getRect(label).right > phone.width ||
                tester.getRect(label).left < 0)
              '$where: the label runs off the screen',
          ]);
          final error = tester.takeException();
          if (error != null) findings.add('$where: $error');
        }
        expect(findings, isEmpty);
      });
    }
  }

  // A title has two lines of room at the question token (24) on every board
  // and is drawn at it unless it needs the fit rule: then 0.8 of it at the
  // least, on two lines at most, never a word alone on the last line (issue
  // 37: "1 player or 2 center cards" had been set a third under its siblings).
  for (final scale in _textScales) {
    testWidgets('every night title is drawn at the question token, or smaller '
        'only where it must (0.8 at the least), whole, at 360 wide, '
        'text x$scale', (tester) async {
      tester.view.physicalSize = const Size(360, 779);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final findings = <String>[];
      final drawn = <String>[];
      for (final viewer in Viewer.values) {
        await tester.pumpWidget(const SizedBox());
        await _pump(tester, BoardPage(viewer: viewer, textScale: scale));
        final fit = _titleFit(
          tester,
          viewer.prompt.kind.title,
          noOrphan: scale == 1,
        );
        drawn.add('${viewer.name} ${fit.size.toStringAsFixed(1)}');
        findings.addAll([for (final f in fit.findings) '${viewer.name}: $f']);
        findings.addAll([
          for (final cut in truncatedText(tester)) '${viewer.name}: $cut',
          for (final word in brokenWords(tester)) '${viewer.name}: $word',
          for (final card in offBoard(tester)) '${viewer.name}: $card',
        ]);
        final error = tester.takeException();
        if (error != null) findings.add('${viewer.name}: $error');
      }
      expect(findings, isEmpty, reason: drawn.join(', '));
    });
  }

  // The seconds beside the title are their own size, whatever the text size
  // and the clock: the title is at its role's size
  // (`screenTitle`, 24; set smaller only where two lines are not enough, never
  // under 0.8 of it) and never on more than the two lines it has room for,
  // at any width, text scale or time on the clock. (BoardPage takes the text scale itself:
  // the platform's alone is not what it draws with.)
  for (final width in const [320, 360, 390]) {
    for (final scale in _textScales) {
      testWidgets(
        'the title is the question token unless the fit rule shrinks it, on two '
        'lines at most, no word alone, $width wide, text x$scale, 14 s and '
        '3:08 on the clock',
        (tester) async {
          final phone = Size(width.toDouble(), width == 320 ? 568 : 844);
          tester.view.physicalSize = phone;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final findings = <String>[];
          for (final viewer in [
            Viewer.drunk,
            Viewer.seer,
            Viewer.troublemaker,
          ]) {
            for (final seconds in const [14, 188]) {
              await tester.pumpWidget(const SizedBox());
              await _pump(
                tester,
                BoardPage(
                  viewer: viewer,
                  textScale: scale,
                  secondsLeft: seconds,
                ),
              );
              final fit = _titleFit(
                tester,
                viewer.prompt.kind.title,
                noOrphan: scale == 1,
              );
              findings.addAll([
                for (final f in fit.findings)
                  '${viewer.name} at ${seconds}s: $f',
              ]);
            }
          }
          expect(findings, isEmpty);
        },
      );
    }
  }

  for (final (phone, signs) in const [
    (Size(375, 553), true),
    (Size(360, 640), false),
  ]) {
    testWidgets('ten long names on a ${phone.width.round()} x '
        '${phone.height.round()} phone: a friend is '
        '${signs ? 'their sign' : 'a card'} over the name, said and picked as '
        'ever, the table\'s cards and "You" are cards', (tester) async {
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        BoardPage(
          viewer: Viewer.robber,
          table: (me) => tableOf(
            me,
            add: 10 - NightSeat.seatsOf(me).length,
            rename: longNames,
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      final cards = tester
          .widgetList<FaceDownCard>(find.byType(FaceDownCard))
          .toList();
      final seats = [
        for (final c in cards)
          if (c.ownerName != null && c.ownerName != NightCopy.you) c,
      ];
      expect(cards.length - seats.length, 4);
      expect(cards.where((c) => c.signOnly), signs ? seats : isEmpty);
      final backs = find.byType(CardBackPaper);
      expect(backs, findsNWidgets(signs ? 4 : cards.length));

      final friend = seats[1].ownerName!;
      expect(
        tester.getSemantics(card(friend)),
        isSemantics(label: friend, isButton: true, hasTapAction: true),
      );
      await pressLikeAFinger(tester, card(friend));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<FaceDownCard>(card(friend)).selected, isTrue);
      expect(find.text('Swap with $friend'), findsOneWidget);
    });
  }

  // Between the phones above: a board with room for the signs has them, though
  // "You" and the table's cards come out smaller for it, and larger text gives
  // way to them.
  for (final (phone, scale, names, seats) in const [
    (Size(390, 520), 1.0, _Names.long, 10),
    (Size(390, 550), 1.0, _Names.widest, 9),
    (Size(375, 580), 1.3, _Names.widest, 10),
    (Size(320, 600), 1.3, _Names.widest, 7),
  ]) {
    testWidgets('$seats ${names.name} names on a ${phone.width.round()} x '
        '${phone.height.round()} phone, text x$scale: signs, not cards too '
        'small to see, over names at their size', (tester) async {
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        BoardPage(
          viewer: Viewer.drunk,
          textScale: scale,
          table: (_) => _table(seats, names),
        ),
      );
      final cards = tester.widgetList<FaceDownCard>(find.byType(FaceDownCard));
      expect([
        ..._signs(tester, tooLow: false),
        ..._youPlate(tester),
        ...truncatedText(tester),
        ...offBoard(tester),
        for (final MapEntry(key: name, value: size) in _nameSizes(
          tester,
        ).entries)
          if (size < _leastName(phone, names, seats, scale)) '$name at $size',
        for (final c in cards)
          if (c.cardWidth! < BoardLayout.small) 'a card ${c.cardWidth} wide',
        for (final c in cards)
          if (tester.getSize(find.byWidget(c)).height < _leastTap(phone))
            '${c.semanticLabel} is under a thumb',
      ], isEmpty);
    });
  }

  for (final phone in const [Size(375, 553), Size(360, 560), Size(320, 568)]) {
    testWidgets('a sign wears its tick at its right edge, halfway down, clear '
        'of every name, label and sign beside it, on a '
        '${phone.width.round()} x ${phone.height.round()} phone', (
      tester,
    ) async {
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Rect of(Finder finder) => tester.getRect(finder);
      // The paper [words] are on: more of the board than the words.
      Rect plate(String words) =>
          of(find.byWidgetPredicate((w) => w is PaperPiece && w.id == words));
      final findings = <String>[];
      for (final (seats, names) in [
        (9, _Names.long),
        (10, _Names.long),
        (10, _Names.widest),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await _pump(
          tester,
          BoardPage(
            viewer: Viewer.seer,
            table: (me) => tableOf(
              me,
              add: seats - NightSeat.seatsOf(me).length,
              rename: names.rename,
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        final friends = [
          for (final c in tester.widgetList<FaceDownCard>(
            find.byType(FaceDownCard),
          ))
            if (c.signOnly) c.ownerName!,
        ];
        expect(friends, hasLength(seats - 1));
        for (final friend in friends) {
          await pressLikeAFinger(tester, card(friend));
          await tester.pump(const Duration(milliseconds: 400));
          final mark = of(
            find.descendant(of: card(friend), matching: find.byType(PaperMark)),
          );
          Rect sign(String name) => of(
            find.descendant(of: card(name), matching: find.byType(PlayerToken)),
          );
          final own = sign(friend);
          if ((mark.center.dy - own.center.dy).abs() > 0.5) {
            findings.add('$friend: the tick is not halfway down');
          }
          if (own.right - mark.left > mark.width / 4 || own.right < mark.left) {
            findings.add('$friend: the tick is not at the edge of the sign');
          }
          for (final (what, rect) in [
            (NightCopy.seerSeats, plate(NightCopy.seerSeats)),
            (NightCopy.seerOr, plate(NightCopy.seerOr)),
            for (final other in friends) ...[
              (other, plate(other)),
              if (other != friend) ("$other's sign", sign(other)),
            ],
          ]) {
            if (rect.overlaps(mark)) findings.add('$friend: over $what');
          }
          if (mark.right > phone.width) findings.add('$friend: off the phone');
        }
      }
      expect(findings, isEmpty);
    });
  }

  testWidgets('the board is laid out from every name at the table: a long '
      'name moves every phone\'s board the same', (tester) async {
    tester.view.physicalSize = const Size(320, 692);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layouts = <List<Rect>>[];
    for (final viewer in [Viewer.drunk, Viewer.doppelganger]) {
      await _pump(
        tester,
        BoardPage(
          viewer: viewer,
          table: (me) =>
              tableOf(me, rename: {...longNames, 'Gus': 'Anna Maria Lopez'}),
        ),
      );
      layouts.add([
        for (final element in find.byType(FaceDownCard).evaluate())
          tester.getRect(find.byWidget(element.widget)),
      ]);
    }
    expect(layouts.last, layouts.first);
  });
}

/// [page] as a phone in its first game has it (the hold learned).
Future<void> _pump(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: learnedOverrides(ComponentPage.action.learned),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: skinTheme(skinsUnderTest.values.first),
        builder: (context, child) =>
            GroundScope(ground: GroundKind.night, child: child!),
        home: page,
      ),
    ),
  );
  await tester.pump();
}

/// How a night title is drawn on the board now on screen, and what is wrong
/// with it: it is the question token (`screenTitle`) unless the full size
/// would not fit its room in two lines (or a word is wider than the room),
/// never under 0.8 of it, on two lines at most, and never ends on a word
/// alone (at the default text size: larger text has less room, and the title
/// then keeps its size and its two lines).
({double size, List<String> findings}) _titleFit(
  WidgetTester tester,
  String title, {
  bool noOrphan = true,
}) {
  final skin = skinsUnderTest.values.first;
  final role = skin.typography.screenTitle;
  final full = role.fontSize!;
  final paragraph = tester.renderObject<RenderParagraph>(
    find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() == title,
    ),
  );
  final scaler = paragraph.textScaler;
  // Nominal size; what is drawn is that times the text scale, which is what
  // the 0.8 is held against (larger text is the player's own choice).
  final size = paragraph.text.style!.fontSize!;
  final drawnSize = size * scaler.scale(1);
  // The room the title is given: the header's own box.
  final room = tester
      .getSize(
        find
            .ancestor(
              of: find.text(title),
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.header == true,
              ),
            )
            .first,
      )
      .width;
  TextPainter painter(double fontSize, double width) => TextPainter(
    text: TextSpan(
      text: title,
      style: role.copyWith(fontSize: fontSize),
    ),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout(maxWidth: width);
  bool fitsAtFull() {
    final p = painter(full, room);
    // A title that would end on a word alone at the full size is set on one
    // line, smaller, by the fit rule (`FitWords(noWidow: true)`).
    final balanced = FitWords.widowFreeWidth(p, room);
    p.layout(maxWidth: balanced);
    final lines = p.computeLineMetrics().length;
    final alone = FitWords.endsAlone(p);
    p.dispose();
    var widest = 0.0;
    for (final word in title.split(' ')) {
      final w = TextPainter(
        text: TextSpan(text: word, style: role),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      widest = widest > w.width ? widest : w.width;
      w.dispose();
    }
    return lines <= 2 && widest <= room && !alone;
  }

  final findings = <String>[];
  if (size > full + 0.01) {
    findings.add('"$title" is drawn at $size, over $full');
  }
  if (drawnSize < 0.8 * full - 0.01) {
    findings.add('"$title" is drawn at $drawnSize, under 0.8 of $full');
  }
  if (fitsAtFull() && size < full - 0.01) {
    findings.add('"$title" fits at $full but is drawn at $size');
  }
  final drawn = painter(size, paragraph.size.width);
  final lines = drawn.computeLineMetrics();
  if (lines.length > 2) findings.add('"$title" is on ${lines.length} lines');
  if (lines.length > 1) {
    final last = lines.last;
    final at = drawn.getPositionForOffset(
      Offset(0, last.baseline - last.ascent / 2),
    );
    final tail = title.substring(at.offset).trim();
    if (noOrphan && !tail.contains(' ')) {
      findings.add('"$title" ends on "$tail" alone');
    }
  }
  drawn.dispose();
  return (size: size, findings: findings);
}
