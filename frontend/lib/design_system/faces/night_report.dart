import 'package:flutter/foundation.dart';

import '../models/role.dart';
import '../night/choose_prompt.dart';
import '../night/night_pick.dart';
import 'face_content.dart';

/// What `/me/` tells this phone about its night, as the faces that show it:
/// the dealt card (04), "You" at night, My night at the talk. Read from the
/// server's payload, nothing decided here.
@immutable
class NightReport {
  const NightReport._({required this.dealt, this.windowOne, this.saw});

  /// A `/me/` from the look stage on: `your_role`, `roles_in_game` and
  /// `night_results`.
  factory NightReport.fromMe(Map<String, dynamic> me) {
    final role = me['your_role'] as Map<String, dynamic>;
    // Window 1 runs, and every phone has its page, when the deck holds the
    // Doppelganger (spec section 3), whoever holds her.
    final windowOneRan = (me['roles_in_game'] as List).any(
      (entry) => serverRole((entry as Map)['role']) == RoleId.doppelganger,
    );
    return NightReport._of(
      serverRole(role['original_role']),
      (me['night_results'] as List).cast<Map<String, dynamic>>(),
      windowOneRan: windowOneRan,
    );
  }

  factory NightReport._of(
    RoleId dealt,
    List<Map<String, dynamic>> results, {
    required bool windowOneRan,
  }) {
    List<Map<String, dynamic>> wave(int n) => [
      for (final entry in results)
        if (entry['wave'] == n) entry,
    ];
    final second = wave(2);
    return NightReport._(
      dealt: dealt,
      windowOne: windowOneRan ? WindowOneResult.fromEntries(wave(1)) : null,
      saw: second.isEmpty ? null : NightResult.fromEntry(second.first),
    );
  }

  /// The same night with [results] (a `/me/`'s `night_results`) as what it
  /// told: the list a taken choose answers with, a result settled at the
  /// choose among them.
  NightReport withResults(List<Map<String, dynamic>> results) =>
      NightReport._of(dealt, results, windowOneRan: windowOne != null);

  final RoleId dealt;

  /// Window 1's page, when it ran.
  final WindowOneResult? windowOne;

  /// What window 2 told this phone; null when it told it nothing.
  final NightResult? saw;

  /// 04: the card dealt.
  FaceContent get card => FaceContent.roleText(dealt);

  /// "You" on the board for [prompt]: once the Doppelganger's look is back,
  /// for the rest of the night, the role she is now; else the prompt.
  FaceContent you(ChoosePrompt prompt) {
    final told = prompt.window == 2 ? saw : null;
    return switch (windowOne) {
      final CopiedResult look => FaceContent.became(
        look,
        prompt.kind,
        saw: told,
      ),
      _ => FaceContent.nightYou(dealt: dealt, prompt: prompt.kind, saw: told),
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
  Set<NightPick> tookOn(ChoosePrompt prompt, List<NightSeat> seats) => {
    for (final place in moveOn(prompt, seats)?.places ?? const <NightPick>[])
      if (place is! SelfPick) place,
  };

  /// What [prompt]'s turn did, and with which cards, among [seats]; null while
  /// the server has told nothing, and for a turn that moved and looked at no
  /// card. Two seats with one name are both in it.
  NightMove? moveOn(ChoosePrompt prompt, List<NightSeat> seats) {
    List<NightPick> named(List<String> names) => [
      for (final name in names)
        for (final seat in seats)
          if (seat.name == name) PlayerPick(seat.id),
    ];
    NightMove? move(NightResult? result) => switch (result) {
      SeerPlayerResult(:final name) => NightMove(
        NightVerb.looked,
        named([name]),
      ),
      SeerCenterResult(:final cards) => NightMove(NightVerb.looked, [
        for (final (index, _) in cards) CenterPick(index),
      ]),
      LoneWerewolfResult(look: (final index, _)) => NightMove(
        NightVerb.looked,
        [CenterPick(index)],
      ),
      NewCardResult() => const NightMove(NightVerb.looked, [SelfPick()]),
      RobbedResult(:final name) => NightMove(NightVerb.swapped, [
        const SelfPick(),
        ...named([name]),
      ]),
      SwappedResult(:final a, :final b) => NightMove(
        NightVerb.swapped,
        named([a, b]),
      ),
      DrunkResult(:final center) => NightMove(NightVerb.swapped, [
        const SelfPick(),
        CenterPick(center),
      ]),
      _ => null,
    };
    return switch (windowOne) {
      final CopiedResult look when prompt.window == 1 =>
        prompt.kind == NightPrompt.doppelgangerLook
            ? NightMove(NightVerb.looked, named([look.name]))
            : move(look.followUp),
      _ => prompt.window == 2 ? move(saw) : null,
    };
  }

  /// 08's My night.
  FaceContent get myNight => FaceContent.myNight(
    dealt: dealt,
    windowOne: windowOne,
    saw: saw ?? SleptResult.none,
  );
}
