"""No socket test fails because the machine was slow enough for a beat to fall in it.

``tests/sockets.py`` reads a socket past its beats. A test that reads one itself
(``receive_json_from``) can meet a beat where it expects something else, so it is named
here with why it cannot (issue 375).
"""

from __future__ import annotations

from pathlib import Path

TESTS = Path(__file__).resolve().parents[1]
MAY_READ_ITSELF = {
    "sockets.py": "the helpers",
    "core/test_channel_layer.py": "its consumer sends no beat",
    "core/test_lobby_beat.py": "the first beat is what it reads",
    "core/test_lobby_socket_at.py": "looks for one frame among all",
    "core/test_no_writes_from_received_frames.py": "reads up to the first beat",
    "onuw/test_game_socket_at.py": "reads up to the refusal",
    "onuw/test_own_view_sockets.py": "reads up to a kind, or the beats",
}


def test_only_the_named_files_read_a_socket_themselves() -> None:
    reading = {
        str(path.relative_to(TESTS))
        for path in TESTS.rglob("*.py")
        if ".receive_json_from(" in path.read_text() and path != Path(__file__)
    }
    assert reading == set(MAY_READ_ITSELF)
