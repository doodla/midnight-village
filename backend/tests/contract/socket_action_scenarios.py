"""Record private game frames with the same bodies the stage views just returned."""

from apps.onuw.socket_actions import CAPABILITY, envelope

from .recorder import Recording


def action_samples(run: Recording) -> None:
    recorder = run.recorder
    direct = {"kind": "ws", "socket": "game", "group": "socket"}
    recorder.add(
        "ws/game/actions",
        {
            **direct,
            "type": "actions",
            "recipients": ["requester"],
            "description": "Only on a game connection that asked to send actions.",
        },
        CAPABILITY,
    )
    for kind, source in (
        ("vote", "vote_locked"),
        ("ready", "ready_talk"),
        ("action", "choose_submitted_robber"),
        ("seen", "night_results_seen"),
        ("refused", "vote_not_a_player"),
    ):
        http = recorder.samples[f"http/game/{source}"]
        recorder.add(
            f"ws/game/action_reply_{kind}",
            {
                **direct,
                "type": "action_reply",
                "recipients": ["requester"],
                "description": f"Only the requesting socket gets the answer to {http.name}.",
                "answer": http.name,
            },
            envelope(1, http.meta["status"], http.payload),
        )
