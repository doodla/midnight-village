import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:midnight_village/core/api/in_this_task.dart' show requestLeft;

import 'contract/contract_samples.dart';
import 'live_game_setup.dart';

/// A stand-in server's night turn, and the line to it, as the test drives
/// them: what the phone sends to `.../action/` waits in [out] until it
/// arrives, is lost, or is answered, in any order. Everything else goes to
/// the setup's own mock.
///
/// The server's rules for a tapped card: of one `chosen` the pick asked last
/// stands; none is taken once the turn is chosen.
class PickLine extends Interceptor {
  PickLine(this.setup, {this.old = false, this.straight = true}) {
    setup.http.dio.interceptors.insert(0, this);
  }

  final LiveGameSetup setup;

  /// A server from before the tapped card counted.
  final bool old;

  /// Each request arrives and is answered at once.
  bool straight;

  /// The `/me/` this line carries too, with what the server holds as it
  /// arrives; null: the setup's own mock answers it.
  Map<String, dynamic>? reads;

  final out = <Sent>[];

  /// Everything the phone sent, in the order it left.
  final sent = <Map<String, dynamic>>[];

  /// What the server holds: the tapped cards, and the confirmed ones.
  var picks = <Object?>[];
  List<Object?>? confirmed;
  int chosen = 0;
  int _asked = 0;

  List<Map<String, dynamic>> get picksSent => _of('pick');
  List<Map<String, dynamic>> get choosesSent => _of('choose');

  List<Map<String, dynamic>> _of(String type) => [
    for (final body in sent)
      if (body['action_type'] == type) body,
  ];

  /// The newest message still out of this [type].
  Sent waiting(String type) =>
      out.lastWhere((sent) => sent.body['action_type'] == type);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final read =
        reads != null &&
        options.method == 'GET' &&
        options.path.endsWith('${setup.gameId}/me/');
    final tap = options.method == 'POST' && options.path.endsWith('/action/');
    if (!read && !tap) return handler.next(options);
    requestLeft();
    final body = read
        ? const {'action_type': 'read'}
        : (options.data as Map).cast<String, dynamic>();
    if (tap) sent.add(body);
    final message = Sent._(this, options, handler, body);
    out.add(message);
    if (straight) message.answer();
  }

  ({int status, Object body}) _take(Map<String, dynamic> body) {
    ({int status, Object body}) no(int status, String code, [int? newest]) => (
      status: status,
      body: {'detail': code, 'code': code, 'newest': ?newest},
    );
    if (body['action_type'] == 'read') {
      return (status: 200, body: withPicks(reads!, [...picks]));
    }
    final pick = body['action_type'] == 'pick';
    if (pick && old) return no(400, 'bad_request');
    if (body['stage'] != setup.game.server.stage) return no(409, 'wrong_stage');
    if (body['chosen'] as int < chosen || confirmed != null) {
      return pick ? no(409, 'already_chosen') : _submitted;
    }
    if (!pick) {
      confirmed = body['picks'] as List;
      chosen++;
      return _submitted;
    }
    final asked = body['asked'] as int;
    if (asked < _asked) return no(409, 'stale_request', _asked);
    _asked = asked;
    picks = body['picks'] as List;
    return (status: 200, body: {'status': 'picked', 'picks': picks});
  }

  ({int status, Object body}) get _submitted => (
    status: 200,
    body: ContractSamples.load('http/game/choose_submitted_troublemaker'),
  );

  /// Another phone of this player's put [cards] there at [asked].
  void heldFromElsewhere(List<Object?> cards, {required int asked}) {
    picks = cards;
    _asked = asked;
  }

  /// A copy of [body] the network kept reaches the server after all.
  void arrivesLate(Map<String, dynamic> body) => _take(body);

  bool holds(List<Object?> cards) => listEquals(
    [for (final pick in picks) '$pick'],
    [for (final pick in cards) '$pick'],
  );
}

/// One request on its way.
class Sent {
  Sent._(this._line, this._options, this._handler, this.body);

  final PickLine _line;
  final RequestOptions _options;
  final RequestInterceptorHandler _handler;
  final Map<String, dynamic> body;
  ({int status, Object body})? _reply;

  /// It reaches the server; its answer is not back yet.
  void arrive() => _reply ??= _line._take(body);

  /// Its answer is back.
  void answer() {
    arrive();
    _line.out.remove(this);
    final (:status, body: data) = _reply!;
    final response = Response<dynamic>(
      requestOptions: _options,
      statusCode: status,
      data: data,
    );
    if (status < 400) return _handler.resolve(response, true);
    _handler.reject(
      DioException.badResponse(
        statusCode: status,
        requestOptions: _options,
        response: response,
      ),
      true,
    );
  }

  /// The server answers [status] and has done nothing with it.
  void refuse(int status) {
    _reply = (status: status, body: {'detail': 'no', 'code': 'no'});
    answer();
  }

  /// It, or its answer, is lost.
  void lose() {
    _line.out.remove(this);
    _handler.reject(
      DioException.connectionError(
        requestOptions: _options,
        reason: 'the line is gone',
      ),
      true,
    );
  }
}

/// [me] with the server's `picks` in its prompt.
Map<String, dynamic> withPicks(Map<String, dynamic> me, List<Object?> picks) =>
    {
      ...me,
      'action_prompt': {
        ...me['action_prompt'] as Map<String, dynamic>,
        'picks': picks,
      },
    };
