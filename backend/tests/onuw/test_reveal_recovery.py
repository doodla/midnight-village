"""The live reveal survives a lost or reordered group frame."""

from unittest.mock import AsyncMock, call

import pytest

from apps.onuw.consumers import GameConsumer

pytestmark = pytest.mark.unit


@pytest.mark.parametrize("first", ["reveal", "results", "opening", "lost_results"])
async def test_reveal_once_before_results(first):
    listener = GameConsumer()
    listener.send_json = AsyncMock()
    data = {
        "results": {
            "players": [
                {"player_id": 10, "vote_target_id": 20},
                {"player_id": 20, "vote_target_id": None},
            ]
        }
    }
    votes = {"10": 20, "20": None}
    event = {"type": "game.results", "data": data}
    if first == "lost_results":
        await listener.vote_reveal({"votes": votes, "final_data": data})
        assert listener.send_json.await_count == 2
    if first == "opening":
        await listener.game_results({"data": data})
    if first == "reveal":
        await listener.vote_reveal({"votes": votes})
    await listener.game_results(event)
    await listener.vote_reveal({"votes": votes})
    await listener.game_results(event)
    expected = [call({"type": "game_results", "data": data})]
    if first != "opening":
        expected.insert(0, call({"type": "vote_reveal", "votes": votes}))
    assert listener.send_json.await_args_list == expected
