import 'package:flutter/foundation.dart';

import '../copy/role_text.dart';
import '../copy/win_text.dart';
import '../models/role.dart';
import '../night/choose_prompt.dart';
import '../night/night_pick.dart';
import 'face_content.dart';

/// What `/me/` tells this phone about its night, as the faces that show it:
/// the dealt card (04), "You" at night, My night at the talk. Read from the
/// server's payload, nothing decided here.
@immutable
class NightReport {
  const NightReport._({
    required this.dealt,
    required this.inGame,
    this.windowOne,
    this.saw,
  });

  /// A `/me/` from the look stage on: `your_role`, `roles_in_game` and
  /// `night_results`.
  factory NightReport.fromMe(Map<String, dynamic> me) {
    final role = me['your_role'] as Map<String, dynamic>;
    return NightReport._of(
      serverRole(role['original_role']),
      (me['night_results'] as List).cast<Map<String, dynamic>>(),
      inGame: {
        for (final entry in me['roles_in_game'] as List)
          serverRole((entry as Map)['role']),
      },
    );
  }

  factory NightReport._of(
    RoleId dealt,
    List<Map<String, dynamic>> results, {
    required Set<RoleId> inGame,
  }) {
    List<Map<String, dynamic>> wave(int n) => [
      for (final entry in results)
        if (entry['wave'] == n) entry,
    ];
    final second = wave(2);
    return NightReport._(
      dealt: dealt,
      inGame: inGame,
      // Window 1 runs, and every phone has its page, when the deck holds the
      // Doppelganger (spec section 3), whoever holds her.
      windowOne: inGame.contains(RoleId.doppelganger)
          ? WindowOneResult.fromEntries(wave(1))
          : null,
      saw: second.isEmpty ? null : NightResult.fromEntry(second.first),
    );
  }

  /// The same night with [results] (a `/me/`'s `night_results`) as what it
  /// told: the list a taken choose answers with, a result settled at the
  /// choose among them.
  NightReport withResults(List<Map<String, dynamic>> results) =>
      NightReport._of(dealt, results, inGame: inGame);

  final RoleId dealt;

  /// The roles in the game, dealt or in the center: the deck every player
  /// sees. A card names no role that is not among them.
  final Set<RoleId> inGame;

  /// Window 1's page, when it ran.
  final WindowOneResult? windowOne;

  /// What window 2 told this phone; null when it told it nothing.
  final NightResult? saw;

  /// 04: the card dealt.
  FaceContent get card => FaceContent.roleText(dealt, inGame: inGame);

  /// "You" on the board for [prompt]: once the Doppelganger's look is back,
  /// for the rest of the night, the role she is now; else the prompt. [talk]:
  /// the same card once the night is over, where her card may have moved
  /// since: it says whom she copied, not who she is now.
  FaceContent you(ChoosePrompt prompt, {bool talk = false}) {
    final told = prompt.window == 2 ? saw : null;
    return switch (windowOne) {
      final CopiedResult look => FaceContent.became(
        look,
        prompt.kind,
        saw: told,
        inGame: inGame,
        talk: talk,
      ),
      _ => FaceContent.nightYou(
        dealt: dealt,
        prompt: prompt.kind,
        saw: told,
        inGame: inGame,
      ),
    };
  }

  /// The Doppelganger's look is back: she has another role now. The board
  /// opens "You" by itself when this comes, in whichever window it does.
  bool get became => windowOne is CopiedResult;

  static bool _tells(NightResult? result) => switch (result) {
    null || SleptResult() || DidNothingResult() => false,
    _ => true,
  };

  /// "You" on the board for [prompt] holds what this phone's turn showed: the
  /// result window 2 told (first, or a team under the role's name), or the
  /// Doppelganger's follow-up's in window 1.
  /// The board opens it by itself when a choose's answer brings it.
  bool toldOn(ChoosePrompt prompt) => switch (windowOne) {
    final CopiedResult look when prompt.window == 1 => _tells(look.followUp),
    _ => prompt.window == 2 && _tells(saw),
  };

  /// "You" on [prompt]'s turn opens by itself on a board that last showed
  /// [before]: what the turn showed ([toldOn]) or the role the Doppelganger's
  /// look gave her ([became]) has come since.
  bool opensAfter(NightReport before, ChoosePrompt prompt) =>
      (toldOn(prompt) && !before.toldOn(prompt)) || (became && !before.became);

  /// The cards the server says [prompt]'s turn took or looked at, among
  /// [seats]: chosen, or the server's own choice for a turn that ran out.
  /// Empty when it names none. Two seats with one name are both in it.
  Set<NightPick> tookOn(ChoosePrompt prompt, List<NightSeat> seats) {
    Set<NightPick> named(List<String> names) => {
      for (final seat in seats)
        if (names.contains(seat.name)) PlayerPick(seat.id),
    };
    Set<NightPick> cards(NightResult? result) => switch (result) {
      SeerPlayerResult(:final name) ||
      RobbedResult(:final name) => named([name]),
      SwappedResult(:final a, :final b) => named([a, b]),
      SeerCenterResult(:final cards) => {
        for (final (index, _) in cards) CenterPick(index),
      },
      DrunkResult(:final center) => {CenterPick(center)},
      LoneWerewolfResult(look: (final index, _)) => {CenterPick(index)},
      _ => const {},
    };
    return switch (windowOne) {
      final CopiedResult look when prompt.window == 1 =>
        prompt.kind == NightPrompt.doppelgangerLook
            ? named([look.name])
            : cards(look.followUp),
      _ => prompt.window == 2 ? cards(saw) : const {},
    };
  }

  /// How this player wins, by the last card they know they have.
  WinText get wins {
    final copy = switch (windowOne) {
      final CopiedResult copied => copied,
      _ => null,
    };
    final played = copy?.role ?? dealt;
    // The Insomniac looks last; nobody moves the Drunk's card after his own
    // turn, but a Doppelganger who copied him took hers before the others.
    final settled = played == RoleId.insomniac || dealt == RoleId.drunk;
    final mayHaveMoved = !settled && RoleText.maySwap(dealt, inGame);
    final act = [
      ?saw,
      ?copy?.followUp,
    ].where((r) => r is RobbedResult || r is DrunkResult || r is NewCardResult);
    WinText holding(RoleId role) =>
        WinText.holding(role, inGame: inGame, mayHaveMoved: mayHaveMoved);
    return switch (act.firstOrNull) {
      DrunkResult() => WinText.unseen(
        inGame: inGame,
        mayHaveMoved: mayHaveMoved,
      ),
      RobbedResult(:final role) => holding(role),
      // Her own card, back or never moved: it still plays as her copy.
      NewCardResult(:final role) when copy == null || role != dealt => holding(
        role,
      ),
      _ => holding(played),
    };
  }

  /// 08's My night.
  FaceContent get myNight => FaceContent.myNight(
    dealt: dealt,
    windowOne: windowOne,
    saw: saw ?? SleptResult.none,
  );
}
