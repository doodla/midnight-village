import 'package:flutter/foundation.dart';

import '../copy/copy.dart' show Words;
import '../faces/night_report.dart';
import 'choose_prompt.dart';
import 'night_pick.dart';

/// How a card stands to the picks on a board.
enum CardStand {
  /// A tap picks it, beside what is picked.
  open,
  picked,

  /// A tap picks it in the place of what is picked.
  replaces,

  /// A tap changes nothing.
  shut,
}

/// How far this phone is with its turn.
enum TurnStep {
  /// Nothing picked, or nothing to choose.
  idle,
  picking,

  /// The choose is on its way.
  sending,

  /// The player has been told the choose did not arrive.
  lost,

  /// The server has the turn: the picks are what it did.
  chosen,
}

/// The night's two turns.
enum NightHalf { first, second }

/// Where the card is that holds what a turn showed.
enum TurnResult {
  none,
  coming,

  /// Told with nothing chosen (a team): the player looks for themselves
  /// ([NightTurn.look]), whether the news was there from the start or came
  /// during the turn. The phone is not told whether it was looked at (the
  /// server first hears so at the talk), so after a reload it waits again.
  waits,
  up,
  putAway,
}

/// What the server has said of a turn, and how far the phone's choose is.
@immutable
class NightNews {
  const NightNews({
    required this.prompt,
    this.choose = ChooseState.none,
    this.told = false,
    this.became = false,
    this.took,
    this.move,
    this.held = false,
    this.onward,
    this.extraSeconds = 0,
    this.over = false,
  });

  /// [prompt]'s turn as this player's own [report] tells it.
  factory NightNews.of(
    NightReport report,
    ChoosePrompt prompt,
    List<NightSeat> seats, {
    ChooseState choose = ChooseState.none,
    bool held = false,
    Words? onward,
    int extraSeconds = 0,
    bool over = false,
  }) => NightNews(
    prompt: prompt,
    choose: choose,
    told: report.toldOn(prompt),
    became: report.became,
    took: report.tookOn(prompt, seats),
    move: report.moveOn(prompt, seats),
    held: held,
    onward: onward,
    extraSeconds: extraSeconds,
    over: over,
  );

  final ChoosePrompt prompt;
  final ChooseState choose;

  /// The report holds a result of this turn (`NightReport.toldOn`).
  final bool told;

  /// The Doppelganger's look is back (`NightReport.became`).
  final bool became;

  /// The cards the server took (`NightReport.tookOn`); null: not known.
  final Set<NightPick>? took;

  /// What the server did (`NightReport.moveOn`); null: not known, or nothing.
  final NightMove? move;

  /// The server has the prompt's own picks (`LiveGame.pickHeld`).
  final bool held;

  /// The table has moved on under the open card: where putting it away leads.
  final Words? onward;

  /// What the table gives past the second turn's 0.
  final int extraSeconds;

  /// The board is kept past its turn.
  final bool over;

  @override
  bool operator ==(Object other) =>
      other is NightNews &&
      other.prompt == prompt &&
      other.choose == choose &&
      other.told == told &&
      other.became == became &&
      setEquals(other.took, took) &&
      other.move == move &&
      other.held == held &&
      other.onward == onward &&
      other.extraSeconds == extraSeconds &&
      other.over == over;

  @override
  int get hashCode => Object.hash(
    prompt,
    choose,
    told,
    became,
    took == null ? null : Object.hashAllUnordered(took!),
    move,
    held,
    onward,
    extraSeconds,
    over,
  );
}

/// One player's turn of the night, for any board to draw: what it stands at,
/// and what a tap, Choose, "Try again" and a touch on the open card make of
/// it. It holds no rule of the game (a tap reads the prompt's own shapes) and
/// nothing of another player: all it knows is [NightNews], which is this
/// player's own prompt and report.
///
/// A new stage, or the Doppelganger's second question, is a fresh turn.
@immutable
class NightTurn {
  /// The turn [news] opens on: nothing picked but what the server gives back
  /// ([ChoosePrompt.picks]), no card up.
  NightTurn(this.news)
    : picks = _given(news),
      again = false,
      _tapped = false,
      _awaiting = false,
      _did = null,
      _toldLost = news.choose == ChooseState.lost,
      _card = TurnResult.none;

  const NightTurn._(
    this.news, {
    required this.picks,
    required this.again,
    required bool tapped,
    required bool awaiting,
    required bool? did,
    required bool toldLost,
    required TurnResult card,
  }) : _tapped = tapped,
       _awaiting = awaiting,
       _did = did,
       _toldLost = toldLost,
       _card = card;

  final NightNews news;

  /// The picks, in tap order; once [TurnStep.chosen], what the server did.
  final List<NightPick> picks;

  /// [TurnStep.sending] by the player's "Try again".
  final bool again;

  /// The player has picked on this board: from then on the picks are theirs,
  /// whatever a read says. It shows nowhere, so [==] leaves it out.
  final bool _tapped;

  /// Choose was pressed on this board and the result it may bring has not
  /// come: its answer brings it, or the view of the window's close.
  final bool _awaiting;

  /// Whether the server did something for the pressed turn, once its result
  /// has said so; null before.
  final bool? _did;

  /// The player has been told the choose is lost. It goes again by itself
  /// meanwhile, on its way and lost by turns: the step does not follow that.
  final bool _toldLost;

  /// None, up or put away; [TurnResult.coming] and [TurnResult.waits] are
  /// read off the news in [result].
  final TurnResult _card;

  ChoosePrompt get prompt => news.prompt;

  NightHalf get turn => prompt.window == 1 ? NightHalf.first : NightHalf.second;

  /// The picks are whole: Choose can send them.
  bool get complete => prompt.rule.fits(picks);

  static List<NightPick> _given(NightNews news) =>
      news.prompt.used || news.choose != ChooseState.none
      ? const []
      : news.prompt.picks ?? const [];

  /// The picks are whole and sent as tapped, with no Choose pressed: the
  /// server plays them when the turn's time runs out, and what they show
  /// opens as after a Choose.
  bool get plays =>
      !prompt.sleeps &&
      !_chosen &&
      !_onItsWay &&
      complete &&
      listEquals(prompt.picks, picks);

  /// [plays], and the server is known to have them.
  bool get counts => plays && news.held;

  /// This player's report holds what the turn showed.
  bool get told => news.told;

  /// Where the touch that puts the card away leads; null with no card up.
  Words? get onward => _card == TurnResult.up ? news.onward : null;

  bool get _chosen => switch (news.choose) {
    ChooseState.landed => true,
    ChooseState.none => _did ?? prompt.used,
    ChooseState.sending || ChooseState.lost || ChooseState.notStored => false,
  };

  bool get _onItsWay => switch (news.choose) {
    ChooseState.sending || ChooseState.lost || ChooseState.notStored => true,
    ChooseState.none || ChooseState.landed => false,
  };

  TurnStep get step => prompt.sleeps
      ? TurnStep.idle
      : _chosen
      ? TurnStep.chosen
      : _onItsWay
      ? _toldLost && !again
            ? TurnStep.lost
            : TurnStep.sending
      : picks.isEmpty
      ? TurnStep.idle
      : TurnStep.picking;

  TurnResult get result => switch (_card) {
    TurnResult.up => TurnResult.up,
    _
        when _awaiting &&
            news.choose != ChooseState.lost &&
            (_chosen || _onItsWay) =>
      TurnResult.coming,
    TurnResult.none when _tellsTeam(news) => TurnResult.waits,
    final card => card,
  };

  /// Told to a player who had nothing to choose, and of no card: a look at a
  /// card (the Insomniac's) comes up by itself.
  static bool _tellsTeam(NightNews news) =>
      news.told && news.prompt.sleeps && news.move == null;

  /// What the turn did, from this player's own report alone: null until the
  /// server has told it, and for a turn that did nothing. Of two seats with
  /// one name it is the picked one.
  NightMove? get move {
    final move = news.move;
    if (move == null || picks.isEmpty) return move;
    if (!picks.every(move.places.contains)) return move;
    return NightMove(move.verb, [
      for (final place in move.places)
        if (place is SelfPick || picks.contains(place)) place,
    ]);
  }

  /// The clock stands at 0 ([zero]) and this player still owes a choice. A
  /// choose on its way is a choice made; one the player was told is lost is
  /// owed until it lands.
  bool late({required bool zero}) =>
      zero &&
      news.extraSeconds > 0 &&
      prompt.mayFinishLate &&
      !news.over &&
      !_chosen &&
      (!_onItsWay || _toldLost);

  /// How [card] stands to the picks. With none made ("You" alone is none) no
  /// card is told apart from another.
  CardStand card(NightPick card) {
    if (picks.contains(card)) return CardStand.picked;
    if (prompt.sleeps) return CardStand.open;
    if (_chosen || _onItsWay) return CardStand.shut;
    if (picks.isEmpty || picks.first is SelfPick) return CardStand.open;
    if (card is SelfPick) return CardStand.replaces;
    if (!prompt.rule.canPick(card)) return CardStand.shut;
    return dims(card) ? CardStand.replaces : CardStand.open;
  }

  /// [card] could not join the picks: drawn quieter, before Choose and after.
  bool dims(NightPick card) => !prompt.sleeps && prompt.rule.dims(card, picks);

  /// [other] is this same turn, however far.
  bool isTurnOf(NightTurn other) => _sameTurn(other.news);

  bool _sameTurn(NightNews now) =>
      now.prompt.stage == prompt.stage && now.prompt.turn == prompt.turn;

  /// A tap on [card].
  NightTurn tap(NightPick card) => prompt.sleeps || _chosen || _onItsWay
      ? this
      : _with(picks: prompt.rule.tap(picks, card), tapped: true);

  /// Choose: the caller sends [picks].
  NightTurn choose() => step == TurnStep.picking && complete
      ? _with(awaiting: true, tapped: true)
      : this;

  /// "Try again": the caller sends the choose again, and says when that one
  /// has ended ([triedAgain]).
  NightTurn tryAgain() =>
      step == TurnStep.lost ? _with(awaiting: true, again: true) : this;

  NightTurn triedAgain() => again ? _with(again: false) : this;

  /// A look at what waits.
  NightTurn look() =>
      result == TurnResult.waits ? _with(card: TurnResult.up) : this;

  /// A touch on the open card.
  NightTurn putAway() =>
      _card == TurnResult.up ? _with(card: TurnResult.putAway) : this;

  /// The turn as [now] leaves it.
  NightTurn hear(NightNews now) {
    if (now == news) return this;
    final sameStage = now.prompt.stage == prompt.stage;
    final cameBecame = now.became && !news.became;
    if (!_sameTurn(now)) {
      // Her look's answer and her follow-up's turn come one after the other:
      // the new turn arms the board under the card she is reading.
      final fresh = NightTurn(now);
      return cameBecame || sameStage && _card == TurnResult.up
          ? fresh._with(card: TurnResult.up)
          : fresh;
    }
    final cameTold = now.told && !news.told && !_tellsTeam(now);
    final toldLost = switch (now.choose) {
      ChooseState.lost => true,
      ChooseState.sending => _toldLost,
      _ => false,
    };
    final heard = _with(
      news: now,
      picks: _tapped || _chosen || _onItsWay || now.prompt.used
          ? picks
          : now.prompt.picks,
      toldLost: toldLost,
      again: again && toldLost,
    );
    return cameTold || cameBecame
        ? heard._followed()._with(awaiting: false, card: TurnResult.up)
        : heard;
  }

  /// The result of a turn that was pressed, or played as tapped, is here: the
  /// picks and the step are what the server did, whatever was tapped. "You"
  /// alone takes no card, so a result that names none agrees with it.
  NightTurn _followed() {
    final took = news.took;
    if (took == null || !(_awaiting || plays) || _onItsWay) return this;
    final kept = picks.length == 1 && picks.single is SelfPick;
    final stands = took.isEmpty ? kept : took.containsAll(picks);
    return _with(
      did: took.isNotEmpty || kept,
      picks: stands ? picks : List.unmodifiable(took),
    );
  }

  NightTurn _with({
    NightNews? news,
    List<NightPick>? picks,
    bool? again,
    bool? tapped,
    bool? awaiting,
    bool? did,
    bool? toldLost,
    TurnResult? card,
  }) => NightTurn._(
    news ?? this.news,
    picks: picks ?? this.picks,
    again: again ?? this.again,
    tapped: tapped ?? _tapped,
    awaiting: awaiting ?? _awaiting,
    did: did ?? _did,
    toldLost: toldLost ?? _toldLost,
    card: card ?? _card,
  );

  @override
  bool operator ==(Object other) =>
      other is NightTurn &&
      other.news == news &&
      listEquals(other.picks, picks) &&
      other.again == again &&
      other._awaiting == _awaiting &&
      other._did == _did &&
      other._toldLost == _toldLost &&
      other._card == _card;

  @override
  int get hashCode => Object.hash(
    news,
    Object.hashAll(picks),
    again,
    _awaiting,
    _did,
    _toldLost,
    _card,
  );
}
