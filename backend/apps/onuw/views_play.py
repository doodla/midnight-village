"""
ONUW views: what a player sends during a game.

A night choice, the ack of night results, the host's advance, ending the talk, a vote,
"ready", a knock on the last one missing, and the forced reveal. Each checks who is
asking and the stage they name, then calls the service.
"""

import logging
from typing import Any

from django.core.exceptions import ValidationError
from django.db import transaction
from django.db.models import Exists, OuterRef

from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.core import asked as ask

from .basics import AlreadyActedError
from .choose_night import (
    CHOOSE_ERROR_CODES,
    submit_asks,
    submit_choose,
    submit_pick,
)
from .knock import NoSuchTargetError, NotDoneError, knock
from .models import Game, PlayerRole
from .night_flow import advance_wave
from .night_results import acknowledge_night_results
from .protocol import (
    LOOK,
    NIGHT_CHOOSE_STAGES,
    TALK,
    VOTE,
    WrongStageError,
    require_stage,
)
from .view_helpers import MAX_NIGHT_RESULTS_SEEN, _bad_request, _stage_of, _wrong_stage
from .voting import (
    VOTE_ERROR_CODES,
    VOTE_GIVEN,
    end_discussion,
    reveal_votes,
    set_ready,
    submit_vote,
)

logger = logging.getLogger(__name__)


def _game_and_membership(game_id: str, user_id: int) -> tuple[Game, bool]:
    # Distinguish 404 and 403 in one trip. Services reread the game under lock.
    seats = PlayerRole.at_the_table().filter(game_id=OuterRef("pk"), user_id=user_id)
    game = Game.objects.only("id").annotate(is_player=Exists(seats)).get(id=game_id)
    return game, game.is_player  # ty: ignore[missing-attribute]


class NightActionView(APIView):
    """A phone's ``pick`` and ``choose`` for the open night window."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, game_id: str) -> Response:
        """``{"action_type": "choose", "picks": [...], "chosen": <the prompt's
        chosen>, "stage": <the stage from /me/>}`` from EVERY phone. The answer is
        ``{"status": "submitted", "night_results": [...], "chooses_left": n}`` for
        everyone, a resend of a choose already taken included (``chosen`` lower
        than the stored count): the caller's own results as ``GET /me/`` lists them
        now (a result already settled at the choose among them) and what the
        prompt still expects. The only refusals are ``wrong_stage`` (409),
        ``already_chosen`` (409) and ``bad_request`` (400), none of them depending
        on the caller's role. What the picks MEAN is the server's business
        (``choose_night``).

        ``"action_type": "pick"`` with the same keys and a required ``asked`` tells
        the server which cards are tapped and not confirmed: they count if the window
        closes on them. The answer is ``{"status": "picked", "picks": [...]}``; a tap
        older than the newest one judged gets 409 ``stale_request``, and once the
        prompt has had its choose 409 ``already_chosen``. Nobody else is told."""
        try:
            game, is_player = _game_and_membership(game_id, request.user.id)
        except Game.DoesNotExist, ValueError, ValidationError:
            return Response(
                {"detail": "Game not found."},
                status=status.HTTP_404_NOT_FOUND,
            )
        body = request.data if isinstance(request.data, dict) else {}
        action = body.get("action_type")
        if action not in ("choose", "pick") or "picks" not in body:
            return _bad_request("Invalid action.")
        answered = body.get("chosen")
        # A plain JSON integer only (a bool is not a count): required, so a resend
        # can always be told from a new choose.
        if type(answered) is not int or answered < 0:
            return _bad_request("chosen is required (the prompt's chosen).")
        asked, refusal = ask.read(body) if action == "pick" else (None, None)
        if refusal is not None:
            return refusal
        if action == "pick" and asked is None:
            return _bad_request("asked is required (when the phone was tapped).")
        stage, refusal = _stage_of(request)
        if refusal is not None:
            return refusal
        if not is_player:
            return Response(
                {"detail": "You are not a player in this game."},
                status=status.HTTP_403_FORBIDDEN,
            )
        taps = (game, request.user.id, body["picks"], stage, answered)
        try:
            if asked is not None:
                errors = submit_pick(*taps, asked)
                answer = {"status": "picked", "picks": body["picks"]}
            else:
                errors, more = submit_choose(*taps)
                answer = {"status": "submitted", **more}
        except WrongStageError:
            return _wrong_stage()
        except ask.StaleRequestError as stale:
            return ask.stale_response(stale.newest)
        except AlreadyActedError:
            return Response(
                {"detail": "You have already chosen.", "code": "already_chosen"},
                status=status.HTTP_409_CONFLICT,
            )
        if errors:
            return Response(
                {
                    "detail": errors[0],
                    "code": CHOOSE_ERROR_CODES.get(errors[0], "bad_request"),
                },
                status=status.HTTP_400_BAD_REQUEST,
            )
        return Response(answer)


class NightAsksView(APIView):
    """The phone's question "Who's with you?" is open or answered:
    ``{"open": true | false}``. Every phone says so whatever its card, and the answer
    is ``{"status": "ok"}`` for every one: it says nothing of who is waited for
    (``night_asks``). 409 ``wrong_stage`` outside the look at the card (open only) and
    the night."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, game_id: str) -> Response:
        try:
            game = Game.objects.get(id=game_id)
        except Game.DoesNotExist, ValueError, ValidationError:
            return Response(
                {"detail": "Game not found."},
                status=status.HTTP_404_NOT_FOUND,
            )
        body = request.data if isinstance(request.data, dict) else {}
        is_open = body.get("open")
        if type(is_open) is not bool:
            return _bad_request("open must be true or false")
        if not PlayerRole.at_the_table().filter(game=game, user=request.user).exists():
            return Response(
                {"detail": "You are not a player in this game."},
                status=status.HTTP_403_FORBIDDEN,
            )
        try:
            submit_asks(game, request.user.id, is_open)
        except WrongStageError:
            return _wrong_stage()
        return Response({"status": "ok"})


class NightResultsSeenView(APIView):
    """Acknowledge night results the caller has shown, so a restart does not show
    them again. ``{"seen": n}`` (a whole number, 0 to 10) answers
    ``{"night_results_seen": <stored count>}``. The count only goes up and is
    capped at the results the caller can see; it is the caller's own."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, game_id: str) -> Response:
        try:
            game = Game.objects.get(id=game_id)
        except Game.DoesNotExist, ValueError, ValidationError:
            return Response(
                {"detail": "Game not found."},
                status=status.HTTP_404_NOT_FOUND,
            )

        seen = request.data.get("seen") if isinstance(request.data, dict) else None
        # A plain JSON integer only: a bool, float or string is never coerced.
        if type(seen) is not int or not 0 <= seen <= MAX_NIGHT_RESULTS_SEEN:
            return Response(
                {
                    "detail": f"seen must be a whole number from 0 to {MAX_NIGHT_RESULTS_SEEN}.",
                    "code": "bad_request",
                },
                status=status.HTTP_400_BAD_REQUEST,
            )

        stored = acknowledge_night_results(game, request.user.id, seen)
        if stored is None:
            return Response(
                {"detail": "You are not a player in this game."},
                status=status.HTTP_403_FORBIDDEN,
            )
        return Response({"night_results_seen": stored})


class WaveAdvanceView(APIView):
    """Close the current night window now (host only): cards tapped and not
    confirmed count, a phone with none gets its role's default. In the look stage it
    opens the night."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, game_id: str) -> Response:
        # Look up game (unlocked read for 404 and auth checks)
        try:
            game = Game.objects.select_related("lobby").get(id=game_id)
        except Game.DoesNotExist, ValueError, ValidationError:
            return Response(
                {"detail": "Game not found."},
                status=status.HTTP_404_NOT_FOUND,
            )

        # Host-only check
        if not game.lobby.is_host(request.user.id):
            return Response(
                {"detail": "Only the host can force-advance the wave."},
                status=status.HTTP_403_FORBIDDEN,
            )

        # The stage the host saw when they tapped: a stale tap (the window already
        # moved on) must not close the next one.
        stage, refusal = _stage_of(request)
        if refusal is not None:
            return refusal

        # Acquire row lock and re-check phase to prevent race with timer
        # callbacks. Without this, concurrent timer + host requests can
        # double-process a wave, duplicating log entries and resetting
        # has_acted for the next wave (losing already-submitted actions).
        with transaction.atomic():
            game = Game.objects.select_for_update().get(id=game_id)
            try:
                require_stage(game, stage, expected=(LOOK, *NIGHT_CHOOSE_STAGES))
            except WrongStageError:
                return _wrong_stage()
            advance_wave(game)  # at window 0 it opens the first window

        # Refresh to get updated state
        game.refresh_from_db()

        return Response(
            {
                "status": "advanced",
                "phase": game.phase,
                "current_wave": game.current_wave,
            }
        )


class EndDiscussionView(APIView):
    """End discussion early and transition to voting (host only)."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, game_id: str) -> Response:
        # Look up game (unlocked read for 404 and auth checks)
        try:
            game = Game.objects.select_related("lobby").get(id=game_id)
        except Game.DoesNotExist, ValueError, ValidationError:
            return Response(
                {"detail": "Game not found."},
                status=status.HTTP_404_NOT_FOUND,
            )

        # Host-only check
        if not game.lobby.is_host(request.user.id):
            return Response(
                {"detail": "Only the host can end the discussion."},
                status=status.HTTP_403_FORBIDDEN,
            )

        # Acquire row lock and re-check phase to prevent race with the
        # discussion timer callback. Without this, both paths can call
        # transition_to_voting, and the second resets has_acted/vote_target
        # for all players — deleting any votes submitted in the window.
        stage, refusal = _stage_of(request)
        if refusal is not None:
            return refusal
        with transaction.atomic():
            game = Game.objects.select_for_update().get(id=game_id)
            try:
                require_stage(game, stage, expected=(TALK,))
            except WrongStageError:
                return _wrong_stage()
            end_discussion(game)

        return Response({"status": "voting_started"})


class VoteView(APIView):
    """Submit a vote during the voting phase."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, game_id: str) -> Response:
        # Look up game
        try:
            game, is_player = _game_and_membership(game_id, request.user.id)
        except Game.DoesNotExist, ValueError, ValidationError:
            return Response(
                {"detail": "Game not found."},
                status=status.HTTP_404_NOT_FOUND,
            )

        def refuse(detail: Any, code: str, http_status: int) -> Response:
            return Response({"detail": detail, "code": code}, status=http_status)

        body = request.data if isinstance(request.data, dict) else None
        if body is None:
            return refuse("Body must be an object.", "bad_request", 400)

        # A plain JSON integer, or null for no one: nothing else is coerced.
        if "target_player_id" not in body:
            return refuse("target_player_id is required.", "bad_request", 400)
        target_player_id = body["target_player_id"]
        if target_player_id is not None and type(target_player_id) is not int:
            return refuse("target_player_id must be an integer.", "bad_request", 400)

        # ``lock`` is required: a pick (false) or a given vote (true), never guessed.
        lock = body.get("lock")
        if type(lock) is not bool:
            return refuse("lock must be true or false", "bad_request", 400)

        stage, stage_refusal = _stage_of(request)
        if stage_refusal is not None:
            return stage_refusal

        # Check player membership (403) before delegating to service
        if not is_player:
            return Response(
                {"detail": "You are not a player in this game."},
                status=status.HTTP_403_FORBIDDEN,
            )
        asked, asked_refusal = ask.read(body)  # optional: the phone's tap time
        if asked_refusal is not None:
            return asked_refusal

        told: dict[str, Any] = {}
        try:
            errors = submit_vote(
                game,
                request.user.id,
                target_player_id,
                lock=lock,
                stage=stage,
                asked=asked,
                told=told,
            )
        except WrongStageError:
            return _wrong_stage()
        except ask.StaleRequestError as stale:
            return ask.stale_response(stale.newest)
        except AlreadyActedError:
            return refuse(VOTE_GIVEN, "vote_locked", status.HTTP_409_CONFLICT)
        if errors:
            # One message, a string, as every other refusal's ``detail`` is.
            return refuse(
                errors[0],
                VOTE_ERROR_CODES.get(errors[0], "bad_request"),
                status.HTTP_400_BAD_REQUEST,
            )

        if lock:
            # The given vote and the count (sent to the table for a first vote;
            # a move or a resend sends nothing and answers the count read again).
            return Response(
                {
                    "status": "submitted",
                    "target_player_id": target_player_id,
                    "locked": True,
                    **told,
                }
            )
        # The stored pick, echoed: a lost or reordered request shows what stuck.
        return Response({"status": "picked", "target_player_id": target_player_id})


class ReadyView(APIView):
    """Tap "ready" at the stage that asks for it: ``{"ready": true | false}``.

    It toggles at the look at the card and in the talk; when every present player is
    ready the server opens the night or ends the talk (what the host's button does).
    Answers ``{"status": "ok", "ready": <stored>, "progress": <the count>}``.
    409 ``wrong_stage`` anywhere else.
    A look at the card may carry ``"asks": true``: the phone will ask "Who's with
    you?" in the night (``night_asks``); the answer does not mention it.
    """

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, game_id: str) -> Response:
        try:
            game = Game.objects.get(id=game_id)
        except Game.DoesNotExist, ValueError, ValidationError:
            return Response(
                {"detail": "Game not found."},
                status=status.HTTP_404_NOT_FOUND,
            )

        body = request.data if isinstance(request.data, dict) else {}
        ready = body.get("ready")
        if type(ready) is not bool:
            return _bad_request("ready must be true or false")
        asks = body.get("asks", False)
        if type(asks) is not bool:
            return _bad_request("asks must be true or false")

        if not PlayerRole.at_the_table().filter(game=game, user=request.user).exists():
            return Response(
                {"detail": "You are not a player in this game."},
                status=status.HTTP_403_FORBIDDEN,
            )

        stage, refusal = _stage_of(request)
        if refusal is not None:
            return refusal
        asked, refusal = ask.read(body)  # optional: the phone's tap time
        if refusal is not None:
            return refusal
        told: dict[str, Any] = {}
        try:
            set_ready(game, request.user.id, ready, stage, asked, told, asks=asks)
        except WrongStageError:
            return _wrong_stage()
        except ask.StaleRequestError as stale:
            return ask.stale_response(stale.newest)
        # The stored flag and the count the table was sent: the tapper's phone
        # shows both as the server holds them and reads nothing after its tap.
        return Response({"status": "ok", "ready": ready, **told})


class KnockView(APIView):
    """Knock on the phone of the only one still missing: ``{"player_id": <id>}``.

    In the talk and the vote, from someone who is done. Answers
    ``{"knocked": <whether it went out>}`` (``knock.knock`` says when it does not).
    """

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, game_id: str) -> Response:
        try:
            game = Game.objects.get(id=game_id)
        except Game.DoesNotExist, ValueError, ValidationError:
            return Response(
                {"detail": "Game not found."},
                status=status.HTTP_404_NOT_FOUND,
            )

        body = request.data if isinstance(request.data, dict) else {}
        player_id = body.get("player_id")
        if type(player_id) is not int:
            return _bad_request("player_id must be a whole number")

        if not PlayerRole.at_the_table().filter(game=game, user=request.user).exists():
            return Response(
                {"detail": "You are not a player in this game."},
                status=status.HTTP_403_FORBIDDEN,
            )

        stage, refusal = _stage_of(request)
        if refusal is not None:
            return refusal
        try:
            knocked = knock(game, request.user.id, player_id, stage)
        except WrongStageError:
            return _wrong_stage()
        except NoSuchTargetError:
            return _bad_request("Nobody to knock on.")
        except NotDoneError:
            return Response(
                {"detail": "You are not done yet.", "code": "not_ready"},
                status=status.HTTP_409_CONFLICT,
            )
        return Response({"knocked": knocked})


class ForceRevealView(APIView):
    """Force-reveal all votes (host only). Marks non-voters as abstaining."""

    permission_classes = [IsAuthenticated]

    def post(self, request: Request, game_id: str) -> Response:
        # Look up game (unlocked read for 404 and auth checks)
        try:
            game = Game.objects.select_related("lobby").get(id=game_id)
        except Game.DoesNotExist, ValueError, ValidationError:
            return Response(
                {"detail": "Game not found."},
                status=status.HTTP_404_NOT_FOUND,
            )

        # Host-only check
        if not game.lobby.is_host(request.user.id):
            return Response(
                {"detail": "Only the host can force-reveal votes."},
                status=status.HTTP_403_FORBIDDEN,
            )

        # Acquire row lock and re-check phase to prevent race with the
        # voting timer callback. Without this, both paths can call
        # reveal_votes, producing duplicate vote_reveal and game_results
        # WebSocket events.
        stage, refusal = _stage_of(request)
        if refusal is not None:
            return refusal
        with transaction.atomic():
            game = Game.objects.select_for_update().get(id=game_id)
            try:
                require_stage(game, stage, expected=(VOTE,))
            except WrongStageError:
                return _wrong_stage()
            reveal_votes(game)

        return Response({"status": "revealed"})
