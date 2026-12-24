import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/primitives/scene_switcher.dart';
import '../../../../design_system/skin/card_back.dart';
import '../../../../design_system/skin/card_back_scope.dart';
import '../../../../design_system/skin/werewolf_portrait.dart';
import '../../../auth/domain/auth_state.dart';
import '../../domain/game_me.dart';
import '../../domain/screen_table.dart';
import '../../domain/vote_table.dart';
import 'vote_screen.dart';

/// Whether the board stands from screen to screen and the next one is made
/// ahead (`SceneSwitcher.carries`, `SceneSwitcher.ahead`). Off, no screen is
/// made ahead and no board stands. On and off alike, a change counts from when
/// its first frame was handed over, and what a finger held open closes as its
/// screen goes.
final madeAheadProvider = Provider<bool>(
  (_) => const bool.fromEnvironment('NEXT_SCREEN_AHEAD'),
);

/// Every card of the game, on every screen of it, has the game's one [back]
/// and [portrait]; the screens that are not a game's (01 to 03) the
/// fallback.
Widget inGame({
  required CardBack? back,
  required WerewolfPortrait? portrait,
  required Widget screen,
}) => CardBackScope(
  back: back,
  child: WerewolfPortraitScope(portrait: portrait, child: screen),
);

/// The screen the table shows next, where what it opens with is known to
/// all of it: the vote (09) during the talk (08), from the table's public
/// names ([VoteAhead]) and nothing else, so from the same `/me/` on every
/// phone and never from a secret. The same widget until one of them changes.
class NextScreen {
  VoteAhead? _opening;
  VoteScreen? _vote;
  Object? _dress;
  Widget? _child;

  /// 09 as it opens, for the wait between the table naming the vote and its
  /// `/me/`; null: not known for [gameId] and the player signed in ([auth]).
  VoteScreen? opening(String? gameId, AuthState auth) =>
      switch ((auth, _opening)) {
        (AuthAuthenticated(:final user), final opening?)
            when opening.gameId == gameId && opening.playerId == user.id =>
          _vote,
        _ => null,
      };

  /// What to make ahead of [me]'s screen, shown as [stageOf] names it; null
  /// outside the talk.
  SceneAhead<T>? of<T>(
    AppScreen? shown,
    GameMe? me, {
    required T Function(AppScreen next) stageOf,
    required CardBack? back,
    required WerewolfPortrait? portrait,
  }) {
    if (shown != AppScreen.talk || me?.phase != GamePhase.discussion) {
      if (shown != AppScreen.vote) _opening = _vote = null;
      _child = null;
      return null;
    }
    final opening = VoteAhead.of(me!);
    if (opening != _opening) {
      _opening = opening;
      _vote = VoteScreen.ahead(opening);
      _child = null;
    }
    if (_dress != (back, portrait)) _child = null;
    _dress = (back, portrait);
    return SceneAhead(
      stage: stageOf(AppScreen.vote),
      child: _child ??= inGame(back: back, portrait: portrait, screen: _vote!),
    );
  }
}
