// A tap on a button that looks live does something the player can tell: within
// [_window] of game time it changes what the screen shows, sends something to
// the server, or says why not. Every state of the catalogue, every control a
// finger can tap on it, each from a fresh pump, against a server that accepts,
// one that refuses and one that never answers.
//
// The control is the same moment without the tap: the state is opened again,
// nothing is pressed, and the two are compared frame by frame. So a clock, an
// ambient loop or a screen that moves on by itself cancels out, with no list
// of them. The press's own dip, glow and sound do not count: while the window
// runs, only words and parts away from the finger do; at its end, when a dip
// is long over, any difference on the screen does.
//
// Two readings are judged from one run. LITERAL: changed, or sent, or said.
// SHOWN (the rule of record): the same, but a request that was refused or
// never answered is no answer to the player by itself: the screen must differ
// at the end of the window.
//
//   flutter test --dart-define=ENV=dev test/screen_cases/live_tap_rule_test.dart
//   --dart-define=TAP_STATE=09-      only the states whose id starts so
//   --dart-define=TAP_ALL=true       print every tap, not only the reds
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/in_this_task.dart' show requestLeft;
import 'package:midnight_village/design_system/feel/sounds.dart';

import '../../test_screens/screen_catalogue.dart';
import '../helpers/contract/contract_samples.dart';
import '../helpers/mock_http_client.dart';
import '../helpers/reach.dart';
import '../helpers/settled_parts.dart' show takesTapOrHold;
import 'sweep_run.dart' show sweptEntries;

const _only = String.fromEnvironment('TAP_STATE');
const _all = bool.fromEnvironment('TAP_ALL');

const _phone = Size(390, 844);

/// What a tap may take to be answered: the app's own word for a sending in
/// doubt (`HealTiming.doubtAfter`).
const _window = Duration(seconds: 2);
const _frame = Duration(milliseconds: 100);

/// A foot takes no press for half a second after its screen came by itself.
const _footWakes = Duration(milliseconds: 600);

/// Reds that are the app's own rule, each with where it is written.
const _allowed = <String, String>{};

enum _Server { accepts, refuses, silent }

/// Stands between the app and the state's own server from the tap on.
class _Line extends Interceptor {
  _Line(this.mock, this.server);

  final MockHttpClient mock;
  final _Server server;
  final sent = <String>[];
  final unknownReads = <String>[];

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final method = options.method.toUpperCase();
    final path = options.path;
    final write = method != 'GET' && method != 'OPTIONS';
    if (write) sent.add('$method $path');
    final status = mock.statusFor(method, path);
    if (server == _Server.silent) return requestLeft();
    if (!write) {
      if (status != null) return handler.next(options);
      unknownReads.add('$method $path');
      return requestLeft();
    }
    final accepts = server == _Server.accepts;
    if (accepts && status != null && status < 400) return handler.next(options);
    requestLeft();
    final sample = _sample(method, path, accepts: accepts);
    final response = Response<dynamic>(
      requestOptions: options,
      statusCode: sample.$1,
      data: sample.$2,
    );
    if (accepts) return handler.resolve(response);
    handler.reject(
      DioException.badResponse(
        statusCode: sample.$1,
        requestOptions: options,
        response: response,
      ),
    );
  }

  /// The first recorded answer of that kind, whatever it says.
  static (int, dynamic) _sample(
    String method,
    String path, {
    required bool accepts,
  }) {
    for (final s in ContractSamples.index) {
      final status = s.status ?? 0;
      final fits = accepts
          ? status >= 200 && status < 300
          : status >= 400 && status < 500 && status != 401 && status != 429;
      if (s.isHttp && s.method == method && fits && s.matchesPath(path)) {
        return (status, ContractSamples.load(s.name));
      }
    }
    return accepts ? (200, <String, dynamic>{}) : (400, <String, dynamic>{});
  }
}

typedef _Control = ({int nth, String name, bool away});

/// One run: what the screen said and where, each frame, and its last picture.
class _Seen {
  _Seen(this.frames, this.end, this.sent, this.unknownReads, this.at);

  final List<Map<String, Rect>> frames;
  final Uint8List end;
  final List<String> sent;
  final List<String> unknownReads;

  /// Where the finger's control lay.
  final Rect? at;
}

void main() {
  final entries = [
    for (final e in sweptEntries())
      if (e.id.startsWith(_only)) e,
  ];
  final clock = Stopwatch()..start();
  var taps = 0;
  final reds = <String>[];
  final unsteady = <String>[];
  final unreached = <String>[];

  for (final entry in entries) {
    testWidgets('${entry.id}: every live control answers a tap', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = _phone;
      addTearDown(tester.view.reset);
      final here = <String>[];

      // Pictures decode once, outside the runs that are compared.
      await _open(tester, entry);
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(_frame);
      }
      final controls = _controls(tester);
      await _close(tester);

      final still = <(_Server, int), _Seen>{};
      Future<_Seen> without(_Server server, _Control c) async =>
          still[(server, c.away ? c.nth : -1)] ??= (await _run(
            tester,
            entry,
            server,
            c,
            press: false,
          ))!;

      for (final control in controls) {
        for (final server in _Server.values) {
          final base = await without(server, control);
          final tap = await _run(tester, entry, server, control, press: true);
          if (tap == null) {
            unreached.add('${entry.id} | ${control.name}');
            break;
          }
          taps++;
          final during = _during(base, tap);
          final end = _differs(base.end, tap.end);
          final sent = tap.sent.length > base.sent.length;
          final literal = during != null || end || sent;
          final shown = sent && server != _Server.accepts ? end : literal;
          final line =
              '${entry.id} | ${control.name} | server ${server.name} | '
              'literal ${literal ? 'ok' : 'RED'} | '
              'shown ${shown ? 'ok' : 'RED'} | '
              'during ${during ?? '-'} | end ${end ? 'differs' : 'same'} | '
              'sent ${sent ? tap.sent.join(', ') : '-'}'
              '${tap.unknownReads.isEmpty ? '' : ' | reads unanswered ${tap.unknownReads.toSet().join(', ')}'}';
          if (!shown || _all) _say('TAP $line');
          if (!shown &&
              !_allowed.containsKey('${entry.id} | ${control.name}')) {
            here.add(line);
          }
        }
      }
      // The same moment twice is the same, or the comparison says nothing.
      if (still.entries.firstOrNull case final first?) {
        final again = await _run(
          tester,
          entry,
          first.key.$1,
          controls.firstWhere((c) => (c.away ? c.nth : -1) == first.key.$2),
          press: false,
        );
        if (_differs(first.value.end, again!.end) ||
            _during(first.value, again) != null) {
          unsteady.add(entry.id);
          _say(
            'UNSTEADY ${entry.id} | ${_during(first.value, again)} | '
            '${_where(first.value.end, again.end)}',
          );
        }
      }
      await tester.pump(const Duration(seconds: 12));
      reds.addAll(here);
      expect(
        here,
        isEmpty,
        reason: '${entry.id}: a button that looks live and does nothing',
      );
    });
  }

  tearDownAll(() {
    _say(
      'TAPS ${entries.length} states, $taps taps, ${reds.length} red, '
      '${unsteady.length} unsteady, ${unreached.length} not reached, '
      '${clock.elapsed.inSeconds} s',
    );
    unreached.toSet().forEach((u) => _say('NOT REACHED $u'));
  });
}

// ignore: avoid_print
void _say(String line) => print(line);

late MockHttpClient _server;

Future<void> _open(WidgetTester tester, ScreenEntry entry) async {
  // The sound's choice outlives a pump (it is the phone's, not the screen's).
  Sounds.reset();
  Sounds.available = true;
  MockHttpClient.onMade = (client) => _server = client;
  await entry.build!(tester);
  for (var i = 0; i < (entry.frames ?? 10); i++) {
    await tester.pump(_frame);
  }
  await tester.pump(_footWakes);
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

/// Every control in the front route that takes a finger, on the screen or
/// scrolled out of it.
List<_Control> _controls(WidgetTester tester) => [
  for (final (i, r) in reaches(tester).indexed)
    (
      nth: i,
      name: r.name,
      away: _point(r.detector.renderObject! as RenderBox) == null,
    ),
];

/// Opens the state, waits out the foot, and presses [control] (or, without
/// [press], lets the same time go by). Null: no finger reaches it.
Future<_Seen?> _run(
  WidgetTester tester,
  ScreenEntry entry,
  _Server server,
  _Control control, {
  required bool press,
}) async {
  await _open(tester, entry);
  final detector = reaches(tester)[control.nth].detector;
  if (control.away) {
    await Scrollable.ensureVisible(detector, alignment: 0.5);
    await tester.pump();
  }
  final box = detector.renderObject! as RenderBox;
  final at = MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
  final line = _Line(_server, server);
  _server.dio.interceptors.insert(0, line);
  TestGesture? finger;
  if (press) {
    final point = _point(box);
    if (point == null) {
      await _close(tester);
      return null;
    }
    finger = await tester.createGesture();
    await finger.down(point, timeStamp: _now(tester));
  }
  for (var i = 0; i < 6; i++) {
    SchedulerBinding.instance.scheduleFrame();
    await tester.pump(const Duration(milliseconds: 16));
  }
  await finger?.up(timeStamp: _now(tester));
  await tester.pump();
  final frames = [_words()];
  for (var t = Duration.zero; t < _window; t += _frame) {
    await tester.pump(_frame);
    frames.add(_words());
  }
  final end = await _picture(tester);
  await _close(tester);
  return _Seen(frames, end, line.sent, line.unknownReads, press ? at : null);
}

Duration _now(WidgetTester tester) =>
    Duration(microseconds: tester.binding.clock.now().microsecondsSinceEpoch);

/// A point of [box] on the phone where it is the first thing that taps.
Offset? _point(RenderBox box) {
  for (final (x, y) in const [
    (0.5, 0.5),
    (0.5, 0.12),
    (0.12, 0.5),
    (0.88, 0.5),
    (0.5, 0.88),
  ]) {
    final at = box.localToGlobal(
      Offset(box.size.width * x, box.size.height * y),
    );
    if (!(Offset.zero & _phone).contains(at)) continue;
    final result = HitTestResult();
    RendererBinding.instance.hitTestInView(result, at, 0);
    for (final hit in result.path) {
      final target = hit.target;
      if (target is! RenderObject) continue;
      if (identical(target, box)) return at;
      final creator = target.debugCreator;
      if (creator is DebugCreator && takesTapOrHold(creator.element.widget)) {
        break;
      }
    }
  }
  return null;
}

/// Every word shown and where, the same words told apart by their order.
Map<String, Rect> _words() {
  final out = <String, Rect>{};
  final count = <String, int>{};
  void visit(RenderObject r) {
    final words = switch (r) {
      RenderParagraph() => r.text.toPlainText(),
      RenderEditable() => 'field:${r.text?.toPlainText()}:${r.hasFocus}',
      _ => null,
    };
    if (words != null && r is RenderBox && r.hasSize) {
      final rect = MatrixUtils.transformRect(
        r.getTransformTo(null),
        Offset.zero & r.size,
      );
      if (rect.overlaps(Offset.zero & _phone)) {
        final nth = count.update(words, (n) => n + 1, ifAbsent: () => 0);
        out['$words#$nth'] = rect;
      }
    }
    r.visitChildren((c) {
      if (r.paintsChild(c)) visit(c);
    });
  }

  visit(RendererBinding.instance.renderViews.first);
  return out;
}

/// The first thing the tap changed while the window ran: words that came or
/// went, or words away from the finger that moved.
String? _during(_Seen base, _Seen tap) {
  final own = tap.at?.inflate(8);
  for (final (i, now) in tap.frames.indexed) {
    final then = base.frames[i];
    for (final key in now.keys) {
      if (!then.containsKey(key)) return 'came "$key"';
    }
    for (final MapEntry(:key, value: was) in then.entries) {
      final rect = now[key];
      if (rect == null) return 'went "$key"';
      if ((own == null || !own.contains(was.center)) &&
          (rect.topLeft - was.topLeft).distance > 0.5) {
        return 'moved "$key"';
      }
    }
  }
  return null;
}

/// The phone's picture at half its size.
Future<Uint8List> _picture(WidgetTester tester) async {
  final layer =
      // ignore: invalid_use_of_protected_member
      tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  return (await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & _phone, pixelRatio: 0.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!.buffer.asUint8List();
  }))!;
}

/// The box, in the phone's own points, two pictures differ in.
Rect? _where(Uint8List a, Uint8List b) {
  Rect? box;
  final width = (_phone.width / 2).round();
  for (var i = 0; i < a.length; i += 4) {
    if ((a[i] - b[i]).abs() > 16 ||
        (a[i + 1] - b[i + 1]).abs() > 16 ||
        (a[i + 2] - b[i + 2]).abs() > 16) {
      final dot =
          Offset((i ~/ 4 % width) * 2, (i ~/ 4 ~/ width) * 2) &
          const Size.square(2);
      box = box?.expandToInclude(dot) ?? dot;
    }
  }
  return box;
}

/// More than a speck of the two pictures differs.
bool _differs(Uint8List a, Uint8List b) {
  var pixels = 0;
  for (var i = 0; i < a.length; i += 4) {
    if ((a[i] - b[i]).abs() > 16 ||
        (a[i + 1] - b[i + 1]).abs() > 16 ||
        (a[i + 2] - b[i + 2]).abs() > 16) {
      if (++pixels > 12) return true;
    }
  }
  return false;
}
