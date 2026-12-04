"""Tiers: tests a plain run of the whole suite leaves out, each run on its own.

A tier is a marker. A run that names nothing (no path, no ``-m``, no ``-k``: ``just test``,
``just test-fast``) leaves its tests out; one that names its file, a test, or its marker
(``-m privacy_wide``: ``just test-privacy-wide``) runs them. GitHub runs each tier as a job
that "Backend Checks" needs (``tests/test_left_out_runs_on_github.py`` holds that).

- ``privacy_wide``: the viewers' two-deal games (``tests/privacy/test_two_deals_viewers.py``),
  about 95 games of 6-7 s each.
- ``phase_machine``: random long games of the phase machine
  (``tests/onuw/test_phase_machine.py``), each played twice.
"""

from __future__ import annotations

import pytest

TIERS = ("privacy_wide", "phase_machine")


def leaves_tiers_out(config: pytest.Config) -> bool:
    named = config.args_source != pytest.Config.ArgsSource.TESTPATHS
    return not (named or config.option.markexpr or config.option.keyword)


def pytest_collection_modifyitems(
    config: pytest.Config, items: list[pytest.Item]
) -> None:
    if not leaves_tiers_out(config):
        return
    kept, left = [], []
    for item in items:
        tiered = {mark.name for mark in item.iter_markers()} & set(TIERS)
        (left if tiered else kept).append(item)
    if left:
        config.hook.pytest_deselected(items=left)
        items[:] = kept
