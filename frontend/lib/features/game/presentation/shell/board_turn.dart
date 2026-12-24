import 'package:flutter/scheduler.dart';

import '../../../../design_system/night/night_board.dart' show BoardKeep;
import '../../../../design_system/night/night_card.dart';
import '../../domain/game_me.dart';
import '../../domain/screen_table.dart';
import '../table_screen.dart';

/// The night board that is up on this phone, as the shell holds it: the view
/// it is drawn from, what it has open or waits for ([NightBoard.onKeep]), how
/// long it outlives its window ([kept]), and the card it hands to the talk
/// ([card]).
class BoardTurn {
  /// The live night board's view, key and screen, while one is up.
  GameMe? _board;
  String? key;
  AppScreen? screen;

  /// What the board last said through [NightBoard.onKeep].
  var keeps = BoardKeep.nothing;

  /// The board's open card, and since when it is open.
  var link = NightCardLink();
  DateTime? _openedAt;

  /// What this phone's night still had to show as the talk came: the game's
  /// id with it, for that game's talk alone.
  (String, NightCard)? _card;

  var _slept = false;

  /// How many views of the server the phone had heard as it woke.
  int? _woke;

  /// The phone sleeps, or shows another app.
  void slept() => _slept = true;

  /// It is back, with [heard] views taken in. When the first it hears now is
  /// the talk, the night ended while it was away: what that told is in My
  /// night, and nothing plays.
  void woke(int Function(String gameId) heard) {
    if (_board case final board? when _slept) _woke = heard(board.gameId);
    _slept = false;
  }

  void keep(BoardKeep keeps, DateTime now) {
    if (keeps == BoardKeep.open) _openedAt = now;
    this.keeps = keeps;
  }

  /// The night's card for the talk of [gameId].
  NightCard? card(String? gameId) => switch (_card) {
    (final game, final card) when game == gameId => card,
    _ => null,
  };

  /// [me] has a night board to show.
  static bool open(GameMe? me) =>
      me != null && me.inWindow && me.prompt != null;

  /// The board's turn, kept up past it with [me]'s latest results, or null
  /// when the screen [named] is the one to show.
  GameMe? kept(AppScreen named, GameMe? me) {
    final board = _board;
    final turn = board?.prompt;
    if (keeps == BoardKeep.nothing || turn == null || !_isOf(board, me)) {
      return null;
    }
    // Her follow-up is a new turn of the same window: the live board's own.
    if (me!.inWindow && me.prompt?.stage == turn.stage) return null;
    final kept = board!.withNightOf(me);
    final stays =
        keeps == BoardKeep.open || kept.report.opensAfter(board.report, turn);
    return switch (named) {
      AppScreen.yourCard || AppScreen.nightBoard when stays => kept,
      _ => null,
    };
  }

  static bool _isOf(GameMe? board, GameMe? me) =>
      board != null &&
      me != null &&
      me.gameId == board.gameId &&
      me.playerId == board.playerId;

  /// The table has named [screen]. With the talk's own `/me/` ([me]) comes
  /// all the night told: the card the board had open goes on from where it
  /// was; news that came with the talk (an answer on its way, the
  /// Insomniac's look) opens there.
  void named(
    AppScreen? screen,
    GameMe? me, {
    required int Function(String gameId) heard,
  }) {
    if (screen != AppScreen.talk) {
      _card = null;
      return;
    }
    final board = _board;
    final turn = board?.prompt;
    if (turn == null ||
        !_isOf(board, me) ||
        me!.phase != GamePhase.discussion) {
      return;
    }
    if (_woke case final woke? when heard(me.gameId) - woke <= 1) return;
    final report = board!.withNightOf(me).report;
    final news = report.opensAfter(board.report, turn);
    final open = keeps == BoardKeep.open;
    if (!news && !open) return;
    // The next game's board has its own.
    final taken = link;
    link = NightCardLink();
    _card = (
      me.gameId,
      NightCard(
        face: report.you(turn),
        place: news ? null : taken.place,
        opened: news ? null : _openedAt,
      ),
    );
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => taken.taken.value = true,
    );
  }

  /// The screen [shown] is up, under [key], with [me].
  void shown(TableScreen shown, GameMe? me, String key) {
    final live =
        shown.gameId != null &&
        (shown.screen == AppScreen.yourCard ||
            shown.screen == AppScreen.nightBoard) &&
        open(me);
    if (!live) {
      // The talk's `/me/` still loads: what the night had to show waits.
      if (shown.screen == AppScreen.talk && me?.phase != GamePhase.discussion) {
        return;
      }
      _board = null;
      _woke = null;
      this.key = null;
      keeps = BoardKeep.nothing;
      return;
    }
    if (this.key != key) keeps = BoardKeep.nothing;
    _board = me;
    this.key = key;
    screen = shown.screen;
  }
}
