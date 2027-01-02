import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/night/night_board.dart' show BoardKeep;
import '../../../../design_system/night/night_card.dart';
import '../../../../design_system/night/night_card_link.dart';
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

  /// Where that card lay as the talk was named: the board may be gone before
  /// the talk has loaded.
  Rect? _lay;

  /// What this phone's night still had to show as the talk came: the game's
  /// id with it, for that game's talk alone.
  (String, NightCard)? _card;

  /// The board as last shown past its window: its view with the results that
  /// came since.
  GameMe? _keptBoard;

  /// The game whose night board is up.
  String? get gameId => _board?.gameId;

  /// Whether the shell has something new to draw: a look at the own card is
  /// the board's own, so a finger's hold costs no new screen.
  bool keep(BoardKeep keeps, DateTime now) {
    if (keeps.shows && !this.keeps.shows) _openedAt = now;
    final before = _drawn(this.keeps);
    this.keeps = keeps;
    return _drawn(keeps) != before;
  }

  static BoardKeep _drawn(BoardKeep keeps) => switch (keeps) {
    BoardKeep.looks => BoardKeep.nothing,
    BoardKeep.looksComing => BoardKeep.coming,
    _ => keeps,
  };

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
    if (keeps == BoardKeep.nothing ||
        keeps == BoardKeep.looks ||
        turn == null ||
        !_isOf(board, me)) {
      return null;
    }
    // Her follow-up is a new turn of the same window: the live board's own.
    if (me!.inWindow && me.prompt?.stage == turn.stage) return null;
    final kept = board!.withNightOf(me);
    final stays =
        keeps == BoardKeep.open ||
        keeps == BoardKeep.lifting ||
        kept.report.opensAfter(board.report, turn);
    return _keptBoard = switch (named) {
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
  /// Insomniac's look) opens there. A phone that was away as the talk came
  /// ([missed]) finds it in My night: nothing plays.
  void named(AppScreen? screen, GameMe? me, {required bool missed}) {
    final talk = screen == AppScreen.talk;
    // Opened in this very frame, the night has not drawn it: it is up, and
    // lies nowhere yet.
    if (talk && !link.stays.value) {
      _lay = link.place;
      if (!link.up || _lay == null) link.finger.comesLate();
    }
    link.stays.value = talk;
    if (!talk) {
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
    if (missed) return;
    final report = board!.withNightOf(me).report;
    final news = report.opensAfter((_keptBoard ?? board).report, turn);
    final held = link.finger.value != null;
    // Covered while the talk's `/me/` was still loading, it stays covered.
    final open = link.up && (held || keeps.shows && !link.finger.putAway);
    // Not a hold yet: the same finger gets the card once it is.
    final onHold = !news && !open && link.finger.mayHold;
    if (!news && !open && !onHold) return;
    final asked = keeps == BoardKeep.coming || keeps == BoardKeep.looksComing;
    // The next game's board has its own.
    final taken = link..stays.value = false;
    link = NightCardLink();
    _card = (
      me.gameId,
      NightCard(
        face: report.you(turn),
        place: news || onHold ? null : taken.place ?? _lay,
        opened: news || !keeps.shows ? null : _openedAt,
        waits: news && !asked,
        finger: news ? null : taken.finger,
        onHold: onHold,
        own: news || keeps == BoardKeep.open ? null : taken.own,
      ),
    );
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => taken.taken.value = true,
    );
  }

  /// A finger lands while the talk loads, over a board that takes none any
  /// more: on the open card, or where "You" was, it is the card's.
  void early(PointerDownEvent event) {
    final on = [
      link.place ?? _lay,
      link.own,
    ].any((place) => place?.contains(event.position) ?? false);
    if (!on || !link.up || link.finger.putAway) return;
    link.finger.early(event, told: keeps == BoardKeep.open);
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
      _board = _keptBoard = null;
      this.key = null;
      keeps = BoardKeep.nothing;
      return;
    }
    if (this.key != key) {
      keeps = BoardKeep.nothing;
      link.shows(false);
    }
    _board = me;
    _keptBoard = null;
    this.key = key;
    screen = shown.screen;
  }
}
