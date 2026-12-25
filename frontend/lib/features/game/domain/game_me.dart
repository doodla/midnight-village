import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../design_system/faces/face_content.dart' show serverRole;
import '../../../design_system/faces/night_report.dart';
import '../../../design_system/models/role.dart';
import '../../../design_system/night/choose_prompt.dart';
import '../../../design_system/night/night_pick.dart';
import 'stage_progress.dart';

/// A game's phase, as `/me/` names it.
enum GamePhase {
  night('night'),
  discussion('discussion'),
  voting('voting'),
  results('results');

  const GamePhase(this.server);

  final String server;

  static GamePhase fromServer(Object? name) =>
      tryFromServer(name) ?? (throw FormatException('Unknown phase', name));

  /// The phase named [name]; null for a name this app does not know.
  static GamePhase? tryFromServer(Object? name) =>
      values.where((p) => p.server == name).firstOrNull;
}

/// One row of the vote's board: a player, or "No one" ([noOne], the last
/// row). Sent as `target_player_id`, null for no one.
@immutable
class VoteChoice {
  const VoteChoice.player(int this.playerId);

  const VoteChoice._noOne() : playerId = null;

  static const noOne = VoteChoice._noOne();

  /// The player; null for no one.
  final int? playerId;

  @override
  bool operator ==(Object other) =>
      other is VoteChoice && other.playerId == playerId;

  @override
  int get hashCode => playerId.hashCode;

  @override
  String toString() => 'VoteChoice(${playerId ?? 'no one'})';
}

/// This phone's own vote in the vote (`/me/`'s `my_vote`): picked, or
/// given ([locked]). A given vote can still be changed until the vote ends.
/// Nobody else's is ever sent.
@immutable
class MyVote {
  const MyVote._(this.targetId, {required this.locked});

  factory MyVote.fromJson(Map<String, dynamic> json) => MyVote._(
    json['target_player_id'] as int?,
    locked: json['locked'] as bool,
  );

  /// The vote as this phone holds it from the tap on (see `LiveGame`).
  const MyVote.local(this.targetId, {required this.locked});

  /// The player voted for; null for a vote for no one.
  final int? targetId;

  /// Given: it counts. The server takes no more picks, only another given
  /// vote, which moves it.
  final bool locked;

  VoteChoice get choice =>
      targetId == null ? VoteChoice.noOne : VoteChoice.player(targetId!);

  @override
  bool operator ==(Object other) =>
      other is MyVote && other.targetId == targetId && other.locked == locked;

  @override
  int get hashCode => Object.hash(targetId, locked);

  @override
  String toString() => 'MyVote($targetId${locked ? ', locked' : ''})';
}

/// `GET /onuw/games/<id>/me/`, everything this
/// phone may know, parsed strictly (a key the server always sends is
/// required; a missing one throws, so a fixture cannot lean on a default).
///
/// The night is not parsed here a second time: [prompt], [seats] and
/// [report] are the design system's own parsers (`ChoosePrompt.fromMe`,
/// `NightSeat.seatsOf`, `NightReport.fromMe`), run once on the same body, so
/// the board, the faces and this model can never read the night differently.
/// The rest (phase, stage, deadline, counts, the vote, ready) is read here.
///
/// Two are equal when they were read from the same body and carry the same
/// taps and counts on it ([==]): a poll or a heal that brings back the
/// `/me/` already shown changes nothing, so it redraws nothing (the owner,
/// 24 November 2026: "it felt like I was watching a ppt").
@immutable
class GameMe {
  const GameMe._({
    required String body,
    required String told,
    required this.playerId,
    required this.gameId,
    required this.lobbyCode,
    required this.phase,
    required this.window,
    required this.deadline,
    required this.stageStartedAt,
    required this.nightExtraSeconds,
    required this.stage,
    required this.dealt,
    required this.finalRole,
    required this.isHost,
    required this.hostId,
    required this.seats,
    required this.practiceIds,
    required this.prompt,
    required this.deck,
    required this.report,
    required this.nightResultCount,
    required this.nightResultsSeen,
    required this.myVote,
    required this.ready,
    required this.progress,
    required this.voteTargets,
  }) : _body = body,
       _told = told;

  /// A `/me/` body. One without a `stage` key is a broken payload (a failed
  /// fetch, healed like any other).
  factory GameMe.fromJson(Map<String, dynamic> me) {
    if (!me.containsKey('stage')) {
      throw FormatException('No stage in /me/', me);
    }
    // Sent in every /me/, null or not: a missing one is a broken payload,
    // never "nothing".
    for (final key in _alwaysSent) {
      if (!me.containsKey(key)) throw FormatException('No $key in /me/', me);
    }
    final role = me['your_role'] as Map<String, dynamic>;
    final rawVote = me['my_vote'] as Map<String, dynamic>?;
    final rawProgress = me['progress'] as Map<String, dynamic>?;
    final results = me['night_results'] as List;
    final deadline = me['deadline'] as String?;
    final stageStartedAt = me['stage_started_at'] as String?;
    final voteTargets = me['vote_targets'] as List?;
    final finalRole = role['current_role'] as String?;
    return GameMe._(
      body: jsonEncode(me),
      told: jsonEncode(results),
      playerId: me['player_id'] as int,
      gameId: me['game_id'] as String,
      lobbyCode: me['lobby_code'] as String,
      phase: GamePhase.fromServer(me['phase']),
      window: me['current_wave'] as int,
      deadline: deadline == null ? null : DateTime.parse(deadline),
      stageStartedAt: stageStartedAt == null
          ? null
          : DateTime.parse(stageStartedAt),
      nightExtraSeconds: me['night_extra_seconds'] as int,
      stage: me['stage'] as String?,
      dealt: serverRole(role['original_role']),
      finalRole: finalRole == null ? null : serverRole(finalRole),
      isHost: me['is_host'] as bool,
      hostId: me['host_id'] as int,
      seats: NightSeat.seatsOf(me),
      practiceIds: _practiceIds(me['players'] as List),
      prompt: me['action_prompt'] == null ? null : ChoosePrompt.fromMe(me),
      deck: {
        for (final entry in (me['roles_in_game'] as List).cast<Map>())
          serverRole(entry['role']): entry['count'] as int,
      },
      report: NightReport.fromMe(me),
      nightResultCount: results.length,
      nightResultsSeen: me['night_results_seen'] as int,
      myVote: rawVote == null ? null : MyVote.fromJson(rawVote),
      ready: me['ready'] as bool?,
      progress: rawProgress == null
          ? null
          : StageProgress.fromJson(rawProgress),
      voteTargets: voteTargets == null
          ? null
          : List.unmodifiable(voteTargets.cast<int>()),
    );
  }

  static Set<int> _practiceIds(List players) => {
    for (final player in players.cast<Map<String, dynamic>>())
      if (player['practice'] == true) player['player_id'] as int,
  };

  static const _alwaysSent = [
    'deadline',
    'stage_started_at',
    'action_prompt',
    'my_vote',
    'ready',
    'progress',
    'vote_targets',
  ];

  /// The body this was read from, as text: everything below but the values
  /// a tap or an event puts on it ([_with]) follows from it.
  final String _body;

  /// The night results [report] was read from, as text: a taken choose brings
  /// newer ones than the body's ([withNightResults]).
  final String _told;

  /// This phone's own player id (`player_id`).
  final int playerId;

  final String gameId;

  /// The table (lobby) this game is played at.
  final String lobbyCode;
  final GamePhase phase;

  /// `current_wave`: 0 is the look stage (or a night about to open), 1 the
  /// Doppelganger's window, 2 everyone's; 0 outside the night.
  final int window;

  /// When the server ends the stage on its own; null when untimed. Every
  /// countdown is read from this, never assumed.
  final DateTime? deadline;

  /// When the timed stage open now began (`stage_started_at`), the same on
  /// every phone; null whenever [deadline] is.
  final DateTime? stageStartedAt;

  /// The table's extra time (`night_extra_seconds`), the same on every phone
  /// and in every stage: how long the night's second turn stays open past its
  /// [deadline] for those who still owe a choice. 0: none.
  final int nightExtraSeconds;

  /// The opaque name of the stage the game is in, which every stage-scoped
  /// request echoes; null when no stage takes requests (the results).
  final String? stage;

  /// The card this phone was dealt.
  final RoleId dealt;

  /// The card it holds at the end: sent in the results only.
  final RoleId? finalRole;

  /// Whether this phone holds the host role now (the acting host included).
  final bool isHost;
  final int hostId;

  /// Everyone at the table, in seat order.
  final List<NightSeat> seats;

  /// The practice players at the table (`players[].practice`): seats the
  /// server plays, tagged "Practice". Empty from an older server.
  final Set<int> practiceIds;

  /// This phone's night turn, while a window is open.
  final ChoosePrompt? prompt;

  /// The deck tonight (`roles_in_game`), in the server's order.
  final Map<RoleId, int> deck;

  /// What the server told this phone about its card and its night, as faces.
  final NightReport report;

  /// How many `night_results` entries `/me/` lists (closed windows only, and
  /// the Doppelganger's look at once).
  final int nightResultCount;

  /// How many of them this phone has acknowledged (`night-results/seen`).
  final int nightResultsSeen;

  /// This phone's own pick or locked vote, in the vote.
  final MyVote? myVote;

  /// This phone's own flag at the look and the talk; null elsewhere.
  final bool? ready;

  /// Counts and who is pending at the look, talk and vote; null elsewhere.
  final StageProgress? progress;

  /// In the vote: the player ids this phone may vote for, in seat order
  /// (`vote_targets`, every other player); null elsewhere.
  final List<int>? voteTargets;

  /// Results this phone has not acknowledged yet.
  bool get hasUnseenResults => nightResultCount > nightResultsSeen;

  /// The look stage (night, window 0).
  bool get inLook => phase == GamePhase.night && window == 0;

  /// A night window is open (1 or 2).
  bool get inWindow => phase == GamePhase.night && window > 0;

  /// Where this `/me/`'s stage is in its game ([placeOf]): within a game the
  /// stage only moves forward, so of two views of one game the one with the
  /// higher place is the newer (contract, section 4).
  int get place => placeOf(phase, window);

  /// [place] in the words of the beat's token: `night.2`, `discussion.0`.
  String get placeName => '${phase.server}.$window';

  /// The place of the stage at [phase] and night [window]: the phase, then
  /// the window (the look 0, the Doppelganger's 1, everyone's 2).
  static int placeOf(GamePhase phase, int window) => phase.index * 3 + window;

  GameMe _with({
    String? told,
    ChoosePrompt? prompt,
    NightReport? report,
    int? nightResultCount,
    MyVote? myVote,
    bool clearVote = false,
    bool? ready,
    bool clearReady = false,
    StageProgress? progress,
    int? nightResultsSeen,
    int? hostId,
    bool? isHost,
  }) => GameMe._(
    body: _body,
    told: told ?? _told,
    playerId: playerId,
    gameId: gameId,
    lobbyCode: lobbyCode,
    phase: phase,
    window: window,
    deadline: deadline,
    stageStartedAt: stageStartedAt,
    nightExtraSeconds: nightExtraSeconds,
    stage: stage,
    dealt: dealt,
    finalRole: finalRole,
    isHost: isHost ?? this.isHost,
    hostId: hostId ?? this.hostId,
    seats: seats,
    practiceIds: practiceIds,
    prompt: prompt ?? this.prompt,
    deck: deck,
    report: report ?? this.report,
    nightResultCount: nightResultCount ?? this.nightResultCount,
    nightResultsSeen: nightResultsSeen ?? this.nightResultsSeen,
    myVote: clearVote ? null : myVote ?? this.myVote,
    ready: clearReady ? null : ready ?? this.ready,
    progress: progress ?? this.progress,
    voteTargets: voteTargets,
  );

  /// With this turn's choose sent ([ChoosePrompt.afterChoose]).
  GameMe withChosen() {
    final open = prompt;
    return open == null ? this : _with(prompt: open.afterChoose);
  }

  /// With [results] as this phone's `night_results`: what a taken choose
  /// answered (the results `/me/` lists at that moment, a result settled at
  /// the choose among them).
  GameMe withNightResults(List<Map<String, dynamic>> results) => _with(
    told: jsonEncode(results),
    report: report.withResults(results),
    nightResultCount: results.length,
  );

  /// This turn as it was, with what [later] (a later view of the same game)
  /// says the night told this phone, when it says no less.
  GameMe withNightOf(GameMe later) => later.nightResultCount < nightResultCount
      ? this
      : _with(
          told: later._told,
          report: later.report,
          nightResultCount: later.nightResultCount,
        );

  /// With this phone's [ready] flag as tapped, and the count with it: the
  /// table's count and who is pending show this phone's own tap at once, then
  /// the server's (a count is only ever moved against the `ready` of its own
  /// `/me/`, so the server's counting it is never added twice).
  GameMe withReady(bool ready) =>
      _with(ready: ready, progress: _counted(this.ready ?? false, ready));

  /// With this phone's vote as tapped; a lock counts at once, as [withReady].
  GameMe withVote(MyVote vote) => _with(
    myVote: vote,
    progress: _counted(myVote?.locked ?? false, vote.locked),
  );

  /// [progress] with this phone moved from [was] to [now].
  StageProgress? _counted(bool was, bool now) {
    final counts = progress;
    if (counts == null || was == now) return counts;
    return counts.marked(
      playerId,
      done: now,
      seatOrder: [for (final seat in seats) seat.id],
    );
  }

  /// With what a tap's answer says the server stored: this phone's [ready] or
  /// [vote] and the table's [progress] counted with it, exactly (nothing is
  /// counted here, unlike [withReady]).
  GameMe withStored({bool? ready, MyVote? vote, StageProgress? progress}) =>
      _with(ready: ready, myVote: vote, progress: progress);

  /// With the server's newer counts, when they are for this stage's counts;
  /// otherwise unchanged (a count for another stage is a reason to fetch).
  GameMe withProgress(StageProgress next) =>
      progress?.stage == next.stage ? _with(progress: next) : this;

  /// With results acknowledged up to [seen] (the count only goes up).
  GameMe withSeen(int seen) =>
      seen > nightResultsSeen ? _with(nightResultsSeen: seen) : this;

  /// With the host role where a `host_changed` event says it is now.
  GameMe withHost(int hostId) =>
      _with(hostId: hostId, isHost: hostId == playerId);

  /// The same body, with the same values put on it: the night's results, the
  /// [prompt]'s count
  /// (the one part of it a tap moves, [ChoosePrompt.afterChoose]), the vote,
  /// ready, the counts, the results seen and the host.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameMe &&
          other._body == _body &&
          other._told == _told &&
          other.prompt?.chosen == prompt?.chosen &&
          other.prompt?.choosesLeft == prompt?.choosesLeft &&
          other.myVote == myVote &&
          other.ready == ready &&
          other.progress == progress &&
          other.nightResultsSeen == nightResultsSeen &&
          other.hostId == hostId &&
          other.isHost == isHost;

  @override
  int get hashCode => Object.hash(
    _body,
    _told,
    prompt?.chosen,
    prompt?.choosesLeft,
    myVote,
    ready,
    progress,
    nightResultsSeen,
    hostId,
    isHost,
  );
}
