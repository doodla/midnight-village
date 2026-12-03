"""A game dealt with no seed takes it from the run's seed (CLAUDE.md: all randomness seeded).

Tests run with ``DEBUG`` off, so ``/start/`` ignores a ``debug.seed`` and draws the game's
seed from ``secrets``. Under ``seeded_deals`` (``tests/conftest.py``, autouse) that draw
comes from ``random`` instead, which pytest-randomly reseeds before every test from the
seed it prints, so a failing shuffled run plays the same deals again with
``--randomly-seed=N``. Every other draw of the game already comes from the game's seed.
"""

from __future__ import annotations

import random
import secrets
import types
from collections.abc import Generator
from unittest.mock import patch

import pytest


@pytest.fixture(autouse=True)
def seeded_deals() -> Generator[None]:
    drawn = types.SimpleNamespace(**vars(secrets))
    drawn.randbits = random.getrandbits
    with patch("apps.onuw.views.secrets", drawn):
        yield
