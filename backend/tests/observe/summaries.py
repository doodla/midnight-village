"""A summary as the app sends one (``frontend/lib/core/perf/field_summary.dart``):
the shape its own test pins (``field_summary_test.dart``), with seeded values."""

from __future__ import annotations

import copy
import random
from typing import Any

AGENT = (
    "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/131.0.0.0 Mobile Safari/537.36"
)


def summary(seed: int = 7, **over: Any) -> dict[str, Any]:
    """Two kinds of tap, three screens, two paths, one cold start, a few stalls."""
    rng = random.Random(seed)  # noqa: S311 — seeded on purpose, not cryptographic

    def ms(low: float, high: float, n: int = 6) -> list[float]:
        return [round(rng.uniform(low, high), 1) for _ in range(n)]

    body: dict[str, Any] = {
        "v": 1,
        "cause_within_ms": 1000,
        "commit": "faf62a1c0ffee",
        "end": "end_board",
        "env": {
            "agent": AGENT,
            "pixel_ratio": 2.625,
            "renderer": "canvaskit",
            "cores": 8,
            "memory_gb": 4,
            "first_frame_ms": 2310,
            "main_bundle_ms": 1650,
            "engine_ms": 1200,
        },
        "taps": {
            "talk tap main_button POST /api/onuw/games/·/ready/": {
                "n": 6,
                "heard": ms(1, 9),
                "screen": ms(20, 90),
                "left": ms(2, 12),
                "answer": ms(80, 400),
                "applied": ms(5, 40),
                "shown": ms(10, 40),
                "total": ms(150, 600),
            },
            "vote tap player_row": {"n": 4, "screen": ms(16, 60, 4)},
            "table tap other": {
                "n": 5,
                "idle": 3,
                "heard": ms(1, 5, 5),
                "total": ms(30, 60, 2),
            },
        },
        "frames": {
            "talk": {"frames": 900, "over_50": 12, "over_100": 3, "worst": 180.0},
            "vote": {"frames": 400, "over_50": 2, "over_100": 0, "worst": 70.0},
            "end": {"frames": 300, "over_50": 9, "over_100": 4, "worst": 240.0},
        },
        "pace": {
            "screens": {
                "talk": {
                    "pictures": 800,
                    "ms": 14000.0,
                    "late": 20,
                    "over_50": 5,
                    "over_100": 1,
                    "worst": 180.0,
                    "page": 6,
                    "drawing": 12,
                    "due": 840,
                    "missed": 42,
                },
                "vote": {
                    "pictures": 120,
                    "ms": 2000.0,
                    "late": 0,
                    "over_50": 0,
                    "over_100": 0,
                    "worst": 17.5,
                    "page": 0,
                    "drawing": 0,
                    "due": 120,
                    "missed": 0,
                },
            },
            "changes": {
                "vote_opens": {
                    "pictures": 50,
                    "ms": 1000.0,
                    "late": 8,
                    "over_50": 2,
                    "over_100": 0,
                    "worst": 84.0,
                    "page": 3,
                    "drawing": 7,
                    "due": 60,
                    "missed": 12,
                }
            },
        },
        "screens": {
            "talk > vote (socket phase_change)": {
                "n": 1,
                "first": ms(30, 60, 1),
                "content": ms(80, 200, 1),
            },
            "nightBoard > yourCard (none)": {"n": 2},
        },
        "requests": {
            "POST /api/onuw/games/·/ready/": {
                "n": 6,
                "round": ms(80, 400),
                "server": [50.0, 100.0, 50.0, 50.0, 150.0, 50.0],
                "connect": ms(8, 30),
                "outside": ms(30, 250),
                "setup": [0.0, 0.0, 0.0, 0.0, 0.0, 140.0],
                "before": ms(150, 300),
                "wait": ms(250, 400),
            },
            "GET /api/onuw/games/·/me/": {"n": 3, "round": ms(60, 1900, 3)},
        },
        "cold": [
            {
                "kind": "db_wake",
                "path": "GET /api/onuw/games/·/me/",
                "round": 1900.0,
                "server": 1350.0,
                "connect": 1100.0,
                "outside": 550.0,
                "gap_s": 412.0,
            }
        ],
        "socket": {"events": 40, "opened": 2, "dropped": 0},
        "failed": {
            "POST /api/onuw/games/·/vote/": {"no_answer": 2, "server_error": 1},
            "GET /api/onuw/games/·/me/": {"no_answer": 1},
        },
        "lost_taps": {"vote": {"lost": 2, "landed": 1}, "ready": {"lost": 1}},
        "errors": {"vote": {"widgets type": 3}, "talk": {"async state": 1}},
        "stalls": {"tasks": 1, "frames": 2, "worst": 1350.0},
    }
    body.update(copy.deepcopy(over))
    return body
