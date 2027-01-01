"""The server's deliberate leaks (tool/prove_guards.py; breaks_server.py ends with them):
each one a two-deal test (backend/tests/privacy/test_two_deals.py, main's cases, or
test_two_deals_viewers.py, the host and seat 1 holding every role) must see by its
comparison failing, never by a word it looks for. One more a word scan catches; the last two are an opening
socket's view sent to the wrong person."""

from breaks_kit import Break, Edit

NIGHT_WINDOW = "backend/apps/onuw/night_window.py"
TWO_DEALS = "backend/tests/privacy/test_two_deals.py"
VIEWERS = "backend/tests/privacy/test_two_deals_viewers.py"
SERIALIZERS = "backend/apps/onuw/serializers.py"
ME_ANCHOR = '        data["vote_targets"] = self._vote_targets(instance)\n'
GAME_SOCKET = "backend/apps/onuw/consumers.py"
# The view an opening socket sends, past the check that it is its own player's.
SENT_UNCHECKED = Edit(
    GAME_SOCKET,
    'await self.own_view({"me": view})',
    'await self.send_json({"type": "me", "me": view})',
    within="GameConsumer.connect",
)
PLAYERS_LIST = "backend/apps/onuw/views_read.py"
PLAYERS = '        return Response({"players": players})'
# The two-deal test's comparison, and only it, says this word: a scripted move refused
# or a case that did not differ is a ScriptError, which proves nothing.
LEARNS = "learns"
WOLF_IDS = (
    'sorted(Game.objects.get(id=game_id).player_roles.filter(original_role="Werewolf")'
    '.values_list("user_id", flat=True))'
)
RESULT = (
    "        results.append(\n"
    '            {"wave": window, "action_type": action_type, "revealed_info": revealed}'
)


def _two_deals(name: str, why: str, *edits: Edit, viewers: bool = False) -> Break:
    """A leak a two-deal test must see (the reviews of 28 November and 3 and 4 December
    2026 found each): main's cases, or (``viewers``) the host's and seat 1's."""
    return Break(
        name=name,
        why=why,
        edits=edits,
        tests=(VIEWERS,) if viewers else (TWO_DEALS,),
        expect=LEARNS,
    )


def _on_me(name: str, why: str, line: str, *, viewers: bool = False) -> Break:
    return _two_deals(
        name, why, Edit(SERIALIZERS, ME_ANCHOR, ME_ANCHOR + line), viewers=viewers
    )


LEAKS: tuple[Break, ...] = (
    _on_me(
        "L1_wolf_count_on_me",
        "/me/ counts the werewolves seated",
        '        data["x"] = sum(pr.original_role == "Werewolf"'
        ' for pr in self.context.get("all_player_roles", []))\n',
    ),
    _on_me(
        "L2_wolf_in_the_centre_on_me",
        "/me/ says whether a werewolf is in the centre",
        '        data["x"] = "Werewolf" in (instance.dealt_center_cards'
        " or instance.center_cards)\n",
    ),
    _on_me(
        "L3_your_card_now_while_voting",
        "/me/ shows the card you hold now, while voting",
        '        data["x"] = self.context["player_role"].current_role'
        ' if instance.phase == "voting" else None\n',
    ),
    _on_me(
        "L4_votes_on_you_before_the_reveal",
        "/me/ counts the votes on you before the reveal",
        '        data["x"] = sum(pr.vote_target_id == self.context["player_role"].user_id'
        ' for pr in self.context.get("all_player_roles", []))\n',
    ),
    _two_deals(
        "L5_players_ordered_by_role",
        "the players list is ordered by role",
        Edit(
            PLAYERS_LIST,
            'all_prs = game.player_roles.select_related("user").all()',
            'all_prs = game.player_roles.select_related("user").order_by("original_role", "user_id")',
        ),
    ),
    _two_deals(
        "L6_seen_answers_wolf_ids",
        "marking the night results seen answers the werewolves' ids",
        Edit(
            "backend/apps/onuw/views_play.py",
            '        return Response({"night_results_seen": stored})',
            '        return Response({"night_results_seen": stored, "w": sorted(game.player_roles'
            '.filter(original_role="Werewolf").values_list("user_id", flat=True))})',
        ),
    ),
    # The review's own edit set Server-Timing in the view; the timing middleware writes
    # that header last, so it leaked nothing. The same seat in a header that stays:
    _two_deals(
        "L7_a_seat_in_a_header_of_me",
        "/me/ answers with a header carrying the first werewolf's seat",
        Edit(
            "backend/apps/onuw/views.py",
            "            return Response(me.read_me(game_id, request.user))\n",
            "            r = Response(me.read_me(game_id, request.user))\n"
            "            wolves = Game.objects.get(id=game_id).player_roles.filter("
            'original_role="Werewolf")\n'
            '            r["X-Table"] = str(min(wolves.values_list("seat", flat=True),'
            " default=0))\n"
            "            return r\n",
            within="GameMeView.get",
        ),
    ),
    _two_deals(
        "L8_timing_detail_on_live",
        "the live settings switch the Server-Timing detail on (its counts tell hidden play)",
        Edit(
            "backend/config/settings/vercel.py",
            "SERVER_TIMING_DETAIL = False",
            "SERVER_TIMING_DETAIL = True",
        ),
    ),
    _two_deals(
        "L9_wolf_ids_in_the_beat",
        "the game socket's beat, sent straight on the socket (no group), carries the"
        " werewolves' ids",
        Edit(
            "backend/apps/onuw/beat.py",
            '    return _token(game["phase"], game["current_wave"], moved_on)',
            '    return {**_token(game["phase"], game["current_wave"], moved_on),'
            f' "w": {WOLF_IDS}}}',
            within="token",
        ),
    ),
    _two_deals(
        "L10_troublemaker_told_the_cards_it_swapped",
        "the Troublemaker's night result names the two cards it swapped (it reads nothing)",
        Edit(
            "backend/apps/onuw/night_results.py",
            RESULT,
            '        if entry.get("action_type") == "swap_others":\n'
            '            ids = entry.get("targets", {}).get("player_ids", [])\n'
            '            revealed = {**revealed, "roles": [PlayerRole.objects.get('
            "game=game, user_id=i).original_role for i in ids]}\n" + RESULT,
            within="night_results_for_player",
        ),
    ),
    _two_deals(
        "L11_drunk_told_the_card_it_took",
        "the Drunk's night result names the centre card it took (it reads nothing)",
        Edit(
            "backend/apps/onuw/night_results.py",
            RESULT,
            '        if entry.get("action_type") == "swap_with_center":\n'
            '            i = int(entry.get("targets", {}).get("center_index", 0))\n'
            '            revealed = {**revealed, "took": (game.dealt_center_cards'
            " or game.center_cards)[i]}\n" + RESULT,
            within="night_results_for_player",
        ),
    ),
    _two_deals(
        "L12_wolf_ids_in_the_pushed_own_view",
        "each phone's own view, pushed as a stage opens, carries the werewolves' ids",
        Edit(
            "backend/apps/onuw/own_view.py",
            "        views = [_own_message(game.id, view) for view in views_for(game, prs)]",
            '        views = [(g, {**m, "me": {**m["me"], "w": sorted(pr.user_id for pr in'
            ' prs if pr.original_role == "Werewolf")}}) for g, m in (_own_message('
            "game.id, view) for view in views_for(game, prs))]",
            within="stage_batch",
        ),
    ),
    _two_deals(
        "L13_a_pack_flag_on_the_players_list",
        "the players list says whether two werewolves are seated",
        Edit(
            PLAYERS_LIST,
            PLAYERS,
            '        return Response({"players": players, "pack": sum(pr.original_role =='
            ' "Werewolf" for pr in all_prs) >= 2})',
        ),
    ),
    _two_deals(
        "L14_a_longer_night_when_a_wolf_is_in_the_centre",
        "a night window lasts five seconds longer when a werewolf is in the centre",
        Edit(
            NIGHT_WINDOW,
            "opened_at + timedelta(seconds=seconds) if seconds > 0 else None",
            'opened_at + timedelta(seconds=seconds + (5 if "Werewolf" in'
            " (game.dealt_center_cards or game.center_cards) else 0))"
            " if seconds > 0 else None",
        ),
    ),
    _two_deals(
        "L15_where_am_i_names_the_werewolves_by_id",
        "where am I (/me/table/) answers the werewolves' ids: no role word in it",
        Edit(
            "backend/apps/onuw/hooks.py",
            '        return {"game_id": str(game["id"]), "phase": game["phase"]}',
            '        return {"game_id": str(game["id"]), "phase": game["phase"], "w":'
            ' sorted(PlayerRole.objects.filter(game=game["id"],'
            ' original_role="Werewolf").values_list("user_id", flat=True))}',
        ),
        viewers=True,
    ),
    _two_deals(
        "L16_the_players_list_tells_the_host_every_card",
        "the players list tells the host, and only the host, every seat's card",
        Edit(
            PLAYERS_LIST,
            PLAYERS,
            "        if game.lobby.host_id == request.user.id:\n"
            '            players = [{**p, "x": pr.original_role} for p, pr in'
            " zip(players, all_prs)]\n" + PLAYERS,
        ),
        viewers=True,
    ),
    _two_deals(
        "L17_the_players_list_names_a_card_to_all_but_a_villager",
        "every seat but a Villager is told, on the players list, the card three seats on",
        Edit(
            PLAYERS_LIST,
            PLAYERS,
            "        _me = game.player_roles.get(user=request.user)\n"
            '        if _me.original_role != "Villager":\n'
            '            players = [*players, {"x": [p.original_role for p in all_prs'
            " if p.seat == (_me.seat + 3) % len(all_prs)]}]\n" + PLAYERS,
        ),
        viewers=True,
    ),
    _two_deals(
        "L18_advancing_the_wave_answers_every_card",
        "the host's advance-the-wave answer names every seat's card",
        Edit(
            "backend/apps/onuw/views_play.py",
            '                "status": "advanced",\n',
            '                "status": "advanced",\n'
            '                "x": [p.original_role for p in game.player_roles.all()],\n',
        ),
        viewers=True,
    ),
    _two_deals(
        "L19_a_refused_choose_names_the_hosts_card",
        "a choose refused at night, by its own checks, names the host's card",
        Edit(
            "backend/apps/onuw/views_play.py",
            '                    "detail": errors[0],\n'
            '                    "code": CHOOSE_ERROR_CODES',
            '                    "detail": errors[0] + " "'
            " + game.player_roles.get(seat=0).original_role,\n"
            '                    "code": CHOOSE_ERROR_CODES',
        ),
        viewers=True,
    ),
    _on_me(
        "L20_the_seers_me_says_whether_a_werewolf_is_in_the_centre",
        "the Seer's /me/, and no one else's, says whether a werewolf is in the centre",
        '        if self.context["player_role"].original_role == "Seer":\n'
        '            data["x"] = "Werewolf" in (instance.dealt_center_cards'
        " or instance.center_cards)\n",
        viewers=True,
    ),
    _two_deals(
        "L21_a_refused_vote_names_a_card",
        "a vote the game refuses (for yourself, for nobody) names every other seat's card",
        Edit(
            "backend/apps/onuw/views_play.py",
            "                errors[0],\n                VOTE_ERROR_CODES",
            '                errors[0] + "".join(game.player_roles.exclude('
            'user_id=request.user.id).order_by("seat")'
            '.values_list("original_role", flat=True)),\n'
            "                VOTE_ERROR_CODES",
        ),
        viewers=True,
    ),
    _on_me(
        "L22_a_doppelganger_as_seer_told_whether_a_werewolf_is_in_the_centre",
        "a Doppelganger that copied the Seer is told, on /me/, whether a werewolf is in"
        " the centre",
        '        if (self.context["player_role"].night_action_data or {})'
        '.get("copied_role") == "Seer":\n'
        '            data["x"] = "Werewolf" in (instance.dealt_center_cards'
        " or instance.center_cards)\n",
    ),
    Break(
        name="L23_a_robber_past_seat_one_shown_the_hosts_card",
        why="a Robber at seat 2 or later is shown the host's card on the players list",
        edits=(
            Edit(
                PLAYERS_LIST,
                PLAYERS,
                "        _me = game.player_roles.get(user=request.user)\n"
                '        if _me.seat >= 2 and _me.original_role == "Robber":\n'
                '            players = [*players, {"x": [p.original_role for p in all_prs'
                " if p.seat == 0]}]\n" + PLAYERS,
            ),
        ),
        tests=(
            "backend/tests/onuw/test_payloads_no_leak.py::test_payloads_contain_no"
            "_foreign_role_names[robber-night]",
        ),
        expect="names",
    ),
    Break(
        name="L24_a_malformed_centre_pick_names_a_centre_card",
        why="a choose whose centre pick is malformed is refused naming the first centre"
        " card",
        edits=(
            Edit(
                "backend/apps/onuw/choose_night.py",
                "        if picks is None:\n            return [CHOOSE_BAD_PICKS]\n",
                "        if picks is None:\n"
                '            if "center_index" in str(raw_picks):\n'
                '                return [CHOOSE_BAD_PICKS + " " + game.center_cards[0]]\n'
                "            return [CHOOSE_BAD_PICKS]\n",
                within="_take_choose",
            ),
        ),
        tests=(
            VIEWERS + "::test_a_hidden_card_never_changes_what_a_seat_is_told"
            "[host-Villager-3-cover-small]",
        ),
        expect=LEARNS,
    ),
    Break(
        name="L25_an_opening_socket_sent_another_players_view",
        why="a phone back behind the table is sent the view of another seat",
        edits=(
            Edit(
                GAME_SOCKET,
                'me.read(self.game_id, self.scope["user"])',
                "me.read(self.game_id, next(pr.user for pr in me.PlayerRole.objects"
                ".filter(game_id=self.game_id).exclude(user_id=self.user_id)))",
                within="GameConsumer._view_at_opening",
            ),
            SENT_UNCHECKED,
        ),
        tests=(TWO_DEALS,),
        expect="not its own view",
    ),
    Break(
        name="L26_a_bystanders_socket_sent_a_players_view",
        why="someone who is not in the game opens its socket and is sent the first"
        " seat's view",
        edits=(
            Edit(
                "backend/apps/onuw/routing.py",
                "User.objects.get(id=user_id, is_active=True, onuw_roles__game_id=game_id)",
                "User.objects.get(id=user_id, is_active=True)",
                within="GameAuth.lookup",
            ),
            Edit(
                "backend/apps/onuw/me.py",
                "        raise NotAPlayerError from error\n",
                "        player_role = PlayerRole.objects.filter(game=game).first()\n"
                "        if player_role is None:\n"
                "            raise NotAPlayerError from error\n",
                within="read",
            ),
            SENT_UNCHECKED,
        ),
        tests=(
            "backend/tests/onuw/test_game_socket_at.py"
            "::test_whoever_the_read_refuses_gets_no_view",
        ),
    ),
)
