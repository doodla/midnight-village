import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import '../test/helpers/pump_skinned.dart';

const sets = {
  'short': ['Jo', 'Ida', 'Gus', 'Max', 'Eva', 'Tom', 'Lea', 'Ben', 'Zoe'],
  'usual': [
    'Christopher',
    'Maximiliano',
    'Jo',
    'Esmeralda',
    'Bartholomew',
    'Ida',
    'Alexandra',
    'Wolfgang',
    'Penelope',
  ],
  'mixed': [
    'Maximiliano',
    'Jo',
    'Esmeralda',
    'Bartholomew',
    'Ida',
    'Rosalind Fairweather',
    'Wolfgang',
    'Penelope',
    'Gus',
  ],
  'long': [
    'Christopherina Woods',
    'Maximiliano Wormwood',
    'Wilhelmina Thornbury',
    'Bartholomew Longname',
    'Rosalind Fairweather',
    'Philippa Ravenscroft',
    'Wolfgang Hammerstein',
    'Penelope Butterworth',
    'Montgomery Whitlock',
  ],
  'oneword': [
    'Wolfeschlegelsteinha',
    'Maximilianwilhelmina',
    'Jo',
    'Esmeralda',
    'Bartholomew',
    'Ida',
    'Featherstonehaughton',
    'Wolfgang',
    'Penelope',
  ],
};
void main() => testWidgets('bench', (t) async {
  final skin = skinsUnderTest.values.first;
  final sink = StringBuffer();
  var worst = 0, all = 0, count = 0;
  for (final e in sets.entries) {
    for (final w in [
      320.0,
      344.0,
      360.0,
      375.0,
      390.0,
      393.0,
      412.0,
      430.0,
      480.0,
      600.0,
      768.0,
    ]) {
      for (var h = 440.0; h <= 1030; h += w > 430 ? 40 : 9) {
        for (final text in [1.0, 1.3, 1.6, 2.0]) {
          for (final inset in [
            0.0,
            if (e.key == 'long' || e.key == 'usual') ...[24.0, 47.0, 59.0],
          ]) {
            for (var n = 3; n <= 10; n++) {
              final here = [...e.value.take(n - 1), 'You'];
              final longest = BoardName.longest(here, skin);
              final sw = Stopwatch()..start();
              final p = BoardPlaces(
                size: Size(w, h),
                friends: n,
                textScale: text,
                longestName: longest.whole,
                longestLine: longest.line,
                inset: inset,
              );
              sw.stop();
              worst = math.max(worst, sw.elapsedMicroseconds);
              all += sw.elapsedMicroseconds;
              count++;
              final bad = <String>{};
              final names = [
                for (final x in here) BoardName.of(x, skin, p.names),
              ];
              final cards = [for (var i = 0; i < n; i++) p.cardAt(i)],
                  centers = [for (var i = 0; i < 3; i++) p.centerAt(i)];
              final signs = [
                for (var i = 0; i < n; i++) p.signAt(i, names[i].width),
              ];
              bool meet(Rect a, Rect b, [double m = .5]) {
                final x = a.intersect(b);
                return x.width > m && x.height > m;
              }

              if (!p.clear) bad.add('its own rule says no');
              for (var i = 0; i < n; i++) {
                if (names[i].written.contains('\u200B')) {
                  bad.add('name parted inside a word');
                }
                if (names[i].lines > p.names.lines) {
                  bad.add('name on more lines than its sign');
                }
                if (signs[i].left < 7.4 || signs[i].right > w - 7.4) {
                  bad.add('sign nearer than 8 to the side');
                }
                for (final r in [cards[i], signs[i]]) {
                  if (r.left < -.5 || r.right > w + .5) bad.add('off the side');
                  if (r.bottom > h - p.foot + .5) bad.add('on the button');
                }
                if (cards[i].top < p.titleFoot) bad.add('card under the title');
                if (meet(p.centerSign, signs[i])) {
                  bad.add('name on the Center paper');
                }
                if (meet(p.centerSign, cards[i])) {
                  bad.add('card on the Center paper');
                }
                for (var j = i + 1; j < n; j++) {
                  if (meet(cards[i], cards[j])) bad.add('card on card');
                  if (meet(signs[i].inflate(2.5), signs[j].inflate(2.5))) {
                    bad.add('signs nearer than 5');
                  }
                  if (meet(p.touchAt(i), p.touchAt(j), 1)) {
                    bad.add('touch on touch');
                  }
                }
                final below = Rect.fromLTRB(
                  signs[i].left,
                  signs[i].top + p.tuck,
                  signs[i].right,
                  signs[i].bottom,
                );
                for (var j = 0; j < n; j++) {
                  if (meet(below, cards[j])) bad.add('sign over a card');
                }
                for (var c = 0; c < 3; c++) {
                  if (meet(below, centers[c])) {
                    bad.add('sign over a center card');
                  }
                  if (meet(cards[i], centers[c])) {
                    bad.add('card on a center card');
                  }
                  if (meet(p.touchAt(i), p.touchCenter(c), 1)) {
                    bad.add('touch on touch, center');
                  }
                }
              }
              final moon = Rect.fromCenter(
                center: p.moonAtNight,
                width: p.moon.width,
                height: p.moon.height,
              );
              final paper = Rect.fromLTWH(
                (w - p.titleWidest) / 2,
                inset + p.titleTop,
                p.titleWidest,
                p.titleHeight,
              );
              final hid = moon.intersect(paper);
              var free =
                  1 -
                  (hid.width > 0 && hid.height > 0
                      ? hid.width * hid.height / (moon.width * moon.height)
                      : 0);
              if (moon.top < inset - .5) bad.add('moon in the notch');
              if (free < .5) bad.add('less than half the moon free');
              if (p.moon.height < 14) bad.add('moon under 14');
              if (p.hand.top < p.titleFoot) bad.add('held card on the title');
              if (p.hand.width < 120) bad.add('held card narrower than 120');
              sink.writeln(
                jsonEncode({
                  'set': e.key,
                  'w': w,
                  'h': h,
                  't': text,
                  'n': n,
                  'inset': inset,
                  'size': (p.names.size * 10).round() / 10,
                  'lines': p.names.lines,
                  'card': p.card.width.round(),
                  'cardh': p.card.height.round(),
                  'center': (p.card.width * p.centerScale).round(),
                  'moon': p.moon.height.round(),
                  'hand': p.hand.width.round(),
                  'bad': bad.toList()..sort(),
                }),
              );
            }
          }
        }
      }
    }
  }
  File(
    '${const String.fromEnvironment('OUT')}/numbers2.jsonl',
  ).writeAsStringSync(sink.toString());
  debugPrint('boards $count, solve mean ${all / count} us, worst $worst us');
}, timeout: const Timeout(Duration(minutes: 20)));
