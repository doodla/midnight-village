import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/config/env.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/mock_websocket.dart';

/// A phone whose line drops for five seconds as its player taps, in fake
/// time: when the server has the tap, and over which connection.
void main() {
  if (!Env.gameSocketActions) return;

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    addTearDown(binding.reset);
    ReconnectingWebSocket.forgetTheBeat();
  });

  for (final tap in _taps) {
    group('${tap.name}:', () {
      for (final drop in _Drop.values) {
        test('${drop.name} line, HTTP hanging: lands on the new offer', () {
          _play(tap, (table) {
            table
              ..drop(drop)
              ..tap()
              ..wait(5000)
              ..lineBack()
              ..wait(_greeting)
              ..landedNow(by: 'socket')
              ..wait(30000)
              ..landedOnce();
          });
        });
      }

      test('only the socket is dead: HTTP has it within the check', () {
        _play(tap, (table) {
          table
            ..drop(_Drop.silent, http: false)
            ..tap()
            ..wait(tap.overHttp - 1);
          expect(table.landings, isEmpty);
          table
            ..wait(1)
            ..landedNow(by: 'http');
          expect(table.posts, 1);
        });
      });
    });
  }

  for (final tap in [_look, _talk, _choice, _seen]) {
    test('${tap.name}: a slow living line is asked once, sent once', () {
      _play(tap, (table) {
        table
          ..lag = 1200
          ..tap()
          ..wait(8000);
        expect(table.wires, hasLength(1));
        expect(table.wires.single.pings, 1);
        expect(table.posts, 0);
        table.landedOnce();
      });
    });

    test('${tap.name}: an answered tap brings no ping', () {
      _play(tap, (table) {
        table
          ..tap()
          ..wait(8000);
        expect(table.wires.single.sentMessages, hasLength(1));
      });
    });

    test('${tap.name}: what friends do cannot hide a dead sender', () {
      _play(tap, (table) {
        table
          ..drop(_Drop.silent)
          ..tap();
        final wire = table.wires.single;
        for (var i = 0; i < 6; i++) {
          table.wait(200);
          wire.addServerEvent(
            GameEvents.playerPresence(playerId: 29, connected: i.isOdd),
          );
        }
        table.wait(149);
        expect(wire.isClosed, isFalse);
        table.wait(1);
        expect(wire.isClosed, isTrue);
      });
    });
  }

  test('a server that answers pings but not the tap gets one HTTP copy', () {
    _play(_talk, (table) {
      table
        ..mute = true
        ..tap()
        ..wait(1999);
      expect(table.posts, 0);
      table.wait(8000);
      expect(table.posts, 1);
      expect(table.wires, hasLength(1));
    });
  });

  for (final tap in [_talk, _vote]) {
    test('${tap.name}: a server slower than the check is not dialled on', () {
      _play(tap, (table) {
        table
          ..lag = 3000
          ..httpHangs()
          ..tap()
          ..wait(30000);
        expect(table.wires, hasLength(4));
        expect(table.landings, hasLength(3));
      });
    });
  }

  test('a server without the offer is sent HTTP only, and no pings', () {
    _play(_talk, offers: false, (table) {
      table
        ..drop(_Drop.told)
        ..tap()
        ..wait(5000)
        ..lineBack()
        ..wait(30000)
        ..landedOnce();
      expect(table.landings.single.$2, 'http');
      for (final wire in table.wires) {
        expect(wire.sentMessages, isEmpty);
      }
    });
  });

  test('hiding the app cancels the check', () {
    _play(_talk, (table) {
      table
        ..drop(_Drop.silent)
        ..tap()
        ..wait(500);
      final phone = table.phone;
      phone.container.read(gameWebSocketProvider(phone.gameId))!.pause();
      table.wait(4000);
      expect(table.wires, hasLength(1));
      expect(table.wires.single.pings, 1);
    });
  });

  test('a former player sends nothing on the new line', () {
    _play(_talk, (table) {
      table
        ..drop(_Drop.silent)
        ..tap()
        ..wait(1000)
        ..phone.signIn(999)
        ..wait(4000)
        ..lineBack()
        ..wait(30000);
      expect(table.landings, isEmpty);
    });
  });

  test('a queued Ready goes on the new line in the place of its elder', () {
    _play(_talk, (table) {
      table
        ..drop(_Drop.silent)
        ..tap();
      unawaited(table.phone.notifier.setReady(false));
      table
        ..wait(5000)
        ..lineBack()
        ..wait(_greeting)
        ..landedNow(by: 'socket');
      expect(table.taken.single['ready'], isFalse);
    });
  });

  test('a lock goes on the new line in the place of a pick', () {
    _play(_vote, (table) {
      table.drop(_Drop.silent);
      unawaited(table.phone.notifier.pickVote(30));
      table
        ..wait(100)
        ..tap()
        ..wait(5000)
        ..lineBack()
        ..wait(_greeting)
        ..landedNow(by: 'socket');
      expect(table.taken.single['lock'], isTrue);
      expect(table.taken.single['target_player_id'], 29);
    });
  });

  test('a tap sent again keeps its body and its time', () {
    _play(_vote, (table) {
      table
        ..drop(_Drop.silent)
        ..tap()
        ..wait(5000)
        ..lineBack()
        ..wait(_greeting);
      final sent = [
        for (final wire in table.wires)
          for (final frame in wire.sentMessages.cast<String>())
            if (frame.contains('"action"')) frame,
      ];
      expect(sent, hasLength(2));
      expect(sent.first, sent.last);
    });
  });

  test(
    'a late HTTP answer after the new line has answered changes nothing',
    () {
      _play(_choice, (table) {
        table
          ..drop(_Drop.silent)
          ..tap()
          ..wait(5000)
          ..lineBack()
          ..wait(_greeting);
        expect(table.phone.game.me.nightResultCount, 1);
        final outbox = table.phone.game.outbox;
        table.answerHeldTaps();
        expect(table.phone.game.me.nightResultCount, 1);
        expect(table.phone.game.outbox, same(outbox));
      });
    },
  );
}

/// From a connection's opening to its offer: the server's first frames.
const _greeting = 50;

/// How the phone hears that its line has gone: not at all, from the browser
/// (every dial fails until it says the network is back), or by a close.
enum _Drop { silent, told, closed }

typedef _Tap = ({
  String name,
  OutboxLane lane,
  String me,
  String endpoint,
  String answer,
  int overHttp,
  Future<TapOutcome> Function(LiveGameSetup) send,
});

final _taps = [_look, _talk, _choice, _seen, _pick, _vote];

final _Tap _look = (
  name: 'Ready in the look',
  lane: OutboxLane.ready,
  me: 'me_look_stage',
  endpoint: '/ready/',
  answer: 'game/ready_look',
  overHttp: 1350,
  send: (s) => s.notifier.setReady(true),
);

final _Tap _talk = (
  name: 'Ready in the talk',
  lane: OutboxLane.ready,
  me: 'me_discussion_choose_seer',
  endpoint: '/ready/',
  answer: 'game/ready_talk',
  overHttp: 1350,
  send: (s) => s.notifier.setReady(true),
);

final _Tap _choice = (
  name: 'night choice',
  lane: OutboxLane.choose,
  me: 'me_choose_prompt_robber',
  endpoint: '/action/',
  answer: 'game/choose_submitted_robber',
  overHttp: 1350,
  send: (s) =>
      s.notifier.choose(s.game.me.prompt!.stage, [const PlayerPick(27)]),
);

final _Tap _seen = (
  name: 'night results seen',
  lane: OutboxLane.ack,
  me: 'me_discussion_choose_seer',
  endpoint: '/night-results/seen/',
  answer: 'game/night_results_seen',
  overHttp: 1350,
  send: (s) => s.notifier.acknowledgeNightResults(),
);

final _Tap _pick = (
  name: 'pick',
  lane: OutboxLane.vote,
  me: 'me_voting_unpicked',
  endpoint: '/vote/',
  answer: 'game/vote_repicked',
  overHttp: 450,
  send: (s) => s.notifier.pickVote(29),
);

final _Tap _vote = (
  name: 'vote',
  lane: OutboxLane.vote,
  me: 'me_voting_unpicked',
  endpoint: '/vote/',
  answer: 'game/vote_locked',
  overHttp: 250,
  send: (s) => s.notifier.lockVote(29),
);

void _play(_Tap tap, void Function(_Table table) body, {bool offers = true}) {
  fakeAsync((time) {
    final table = _Table(tap, time, offers: offers);
    body(table);
    table.phone.dispose();
    table.wait(20000);
  });
}

/// The phone, its line and the server behind it.
class _Table {
  _Table(this._tap, this._time, {required this.offers}) {
    phone = LiveGameSetup.create(
      recordedMe(_tap.me),
      timing: const HealTiming(),
      clock: () => sampleClockStart.add(_time.elapsed),
      channels: (_) => _dial(),
    )..answerPost(_tap.endpoint, _tap.answer);
    phone.http.answerEach(
      method: 'POST',
      path: '/onuw/games/${phone.gameId}${_tap.endpoint}',
      answer: (request) {
        if (!_httpDead) _land('http', request.data);
      },
    );
    unawaited(phone.load());
    wait(1000);
  }

  final _Tap _tap;
  final FakeAsync _time;
  late final LiveGameSetup phone;
  final wires = <_Wire>[];
  final landings = <(int, String)>[];
  final taken = <Map<String, dynamic>>[];
  final bool offers;
  int lag = 0;

  /// The server answers pings and nothing else.
  bool mute = false;
  _Drop? _down;
  bool _httpDead = false;
  HeldReplies? _heldTaps;
  Completer<void> _back = Completer();

  int get posts => phone.posts(_tap.endpoint);
  Leg? get leg => phone.game.outbox.current(_tap.lane)?.leg;
  int get _now => _time.elapsed.inMilliseconds;

  void wait(int ms) => _time.elapse(Duration(milliseconds: ms));

  void tap() {
    unawaited(_tap.send(phone));
    wait(0);
  }

  void drop(_Drop how, {bool http = true}) {
    _down = how;
    _back = Completer();
    for (final wire in wires) {
      wire.dead = true;
      if (how == _Drop.closed) unawaited(wire.close());
    }
    if (http) httpHangs();
    wait(0);
  }

  void httpHangs() {
    _httpDead = true;
    final held = <(String, String), HeldReplies>{
      for (final (method, path) in [
        ('POST', '/onuw/games/${phone.gameId}${_tap.endpoint}'),
        ('GET', '/onuw/games/${phone.gameId}/me/'),
        ('GET', '/me/table/'),
      ])
        (method, path): phone.http.hold(method: method, path: path),
    };
    _heldTaps = held.values.first;
    unawaited(
      _back.future.then((_) async {
        await Future<void>.delayed(const Duration(seconds: 10));
        _httpDead = false;
        for (final MapEntry(key: (method, path), value: replies)
            in held.entries) {
          phone.http.stopHolding(method: method, path: path);
          while (replies.length > 0) {
            replies.lose();
          }
        }
      }),
    );
  }

  /// The network is back; HTTP hangs on its dead connection for ten seconds
  /// more.
  void lineBack() {
    final how = _down;
    _down = null;
    _back.complete();
    if (how == _Drop.told) phone.networkBack();
  }

  void landedNow({required String by}) => expect(landings, [(_now, by)]);

  void landedOnce() {
    expect(landings, hasLength(1));
    expect(leg, isNot(anyOf(Leg.inFlight, Leg.unsent)));
  }

  void _land(String by, dynamic body) {
    landings.add((_now, by));
    taken.add((body as Map).cast<String, dynamic>());
  }

  void answerHeldTaps() {
    _heldTaps!.releaseAll();
    wait(0);
  }

  _Wire _dial() {
    final wire = _Wire(this, switch (_down) {
      null => Future<void>.value(),
      _Drop.told => Future<void>.error(StateError('no network')),
      _Drop.silent || _Drop.closed => _back.future,
    });
    wires.add(wire);
    return wire;
  }

  void _take(_Wire wire, String data) {
    final frame = jsonDecode(data) as Map<String, dynamic>;
    final reply = frame['type'] == 'ping'
        ? {'type': 'pong'}
        : {
            'type': 'action_reply',
            'id': frame['id'],
            'status': 200,
            'body': ContractSamples.load('http/${_tap.answer}'),
          };
    if (frame['type'] == 'action') {
      if (mute) return;
      _land('socket', frame['body']);
    }
    // One connection's frames are handled in order: a pong waits for the tap
    // before it.
    final begins = math.max(_now, wire.busyUntil);
    wire.busyUntil = begins + (frame['type'] == 'action' ? lag : 0);
    Timer(
      Duration(milliseconds: wire.busyUntil - _now),
      () => wire.addOffContractEvent(jsonEncode(reply)),
    );
  }
}

class _Wire extends MockWebSocketChannel {
  _Wire(this._table, Future<void> opens)
    : super(acceptsSends: true, opens: opens) {
    unawaited(
      opens.then(
        (_) => Timer(const Duration(milliseconds: _greeting), () {
          _beat();
          if (_table.offers) {
            addServerEvent(ContractSamples.map('ws/game/actions'));
          }
        }),
        onError: (Object _) {},
      ),
    );
  }

  final _Table _table;
  bool dead = false;
  int busyUntil = 0;
  int get pings => sentMessages.where((m) => m == '{"type":"ping"}').length;

  void _beat() {
    if (dead || isClosed) return;
    final phase = recordedMe(_table._tap.me)['phase'] as String;
    addServerEvent(GameEvents.beat(every: 5.0, phase: phase));
    Timer(const Duration(seconds: 5), _beat);
  }

  @override
  void send(dynamic data) {
    super.send(data);
    if (!dead) _table._take(this, data as String);
  }
}
