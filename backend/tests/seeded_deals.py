"""A game dealt with no seed takes it from the run's seed (CLAUDE.md: all randomness seeded).

Tests run with ``DEBUG`` off, so ``/start/`` ignores a ``debug.seed`` and draws the game's
seed from ``secrets``. Under ``seeded_deals`` (``tests/conftest.py``, autouse) that draw
comes from ``random`` instead, which pytest-randomly reseeds before every test from the
run's seed. Every run ends by printing it (``tests/says_failures.py``), so a failing
shuffled run plays the same deals again with ``--randomly-seed=N``. Every other draw
of the game already comes from the game's seed.
It patches ``secrets.randbits`` itself, so a test that pins the draw with its own patch of
``secrets.randbits`` (the contract recorder) still wins.
"""

from __future__ import annotations

import random
from collections.abc import Generator
from unittest.mock import patch

import pytest


@pytest.fixture(autouse=True)
def seeded_deals() -> Generator[None]:
    with patch("secrets.randbits", random.getrandbits):
        yield
