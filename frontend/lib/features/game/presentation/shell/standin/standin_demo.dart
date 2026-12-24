import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../../../design_system/feel/haptics.dart';
import '../../../../../design_system/primitives/clock_banner.dart';
import '../../../../../design_system/standin/standin_art.dart';
import '../../../domain/game_me.dart';
import '../../../domain/game_outcome.dart';
import 'standin_board.dart';

/// Where [StandinDemo] opens (`/standin?moment=<name>`).
enum StandinMoment { night, talk, vote, given, end }

/// The one [StandinBoard] with ten friends and no server
/// (`/standin?moment=...`, only with [boardStandin]): the bodies are the
/// contract's samples in `assets/standin/sample.json`. A tap on the title goes
/// to the next moment; the talk's and the vote's own buttons do too.
class StandinDemo extends StatefulWidget {
  const StandinDemo({super.key, required this.moment});

  final StandinMoment moment;

  @override
  State<StandinDemo> createState() => _StandinDemoState();
}

class _StandinDemoState extends State<StandinDemo> implements StandinActions {
  Map<String, dynamic>? _bodies;
  late var _moment = widget.moment;
  GameMe? _me;
  GameOutcome? _outcome;
  final _opened = DateTime.now();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final text = await rootBundle.loadString(StandinArt.sample, cache: false);
    if (!mounted) return;
    _bodies = jsonDecode(text) as Map<String, dynamic>;
    _go(_moment);
  }

  GameMe _of(String name) =>
      GameMe.fromJson(_bodies![name] as Map<String, dynamic>);

  void _go(StandinMoment moment) => setState(() {
    final had = _me?.myVote;
    _moment = moment;
    _outcome = moment == StandinMoment.end
        ? GameOutcome.fromJson(_bodies!['results'] as Map<String, dynamic>)
        : null;
    _me = switch (moment) {
      StandinMoment.night => _of('night'),
      StandinMoment.talk => _of('talk'),
      StandinMoment.vote => _of('vote'),
      StandinMoment.given => _of('vote').withVote(
        MyVote.local(
          had == null ? _bodies!['target'] as int : had.targetId,
          locked: true,
        ),
      ),
      StandinMoment.end => _of('end'),
    };
  });

  void _onward() {
    final next = _moment.index + 1;
    if (_bodies != null && next < StandinMoment.values.length) {
      _go(StandinMoment.values[next]);
    }
  }

  @override
  void pick(int? playerId) => setState(
    () => _me = _me!.withVote(MyVote.local(playerId, locked: false)),
  );

  @override
  void give(int? playerId) {
    Haptics.light(context);
    setState(() {
      _moment = StandinMoment.given;
      _me = _me!.withVote(MyVote.local(playerId, locked: true));
    });
  }

  @override
  void ready({required bool on}) => _go(StandinMoment.vote);

  @override
  void nightShown() {}

  @override
  void nightRead() {}

  @override
  void sendAgain() {}

  @override
  Future<void> again() async => _go(StandinMoment.night);

  @override
  Countdown clockOf(GameMe me) => Countdown.to(
    _opened.add(StandinArt.sampleClock),
    until: (moment) => moment.difference(DateTime.now()),
  );

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      StandinBoard(
        phase: switch (_moment) {
          StandinMoment.night => StandinPhase.night,
          StandinMoment.talk => StandinPhase.talk,
          StandinMoment.vote || StandinMoment.given => StandinPhase.vote,
          StandinMoment.end => StandinPhase.end,
        },
        me: _me,
        outcome: _outcome,
        unsent: false,
        failing: false,
        onRetry: () {},
        actions: this,
      ),
      Align(
        alignment: Alignment.topLeft,
        child: FractionallySizedBox(
          widthFactor: 0.6,
          heightFactor: 0.08,
          child: GestureDetector(
            key: const ValueKey('onward'),
            behavior: HitTestBehavior.opaque,
            onTap: _onward,
          ),
        ),
      ),
    ],
  );
}
