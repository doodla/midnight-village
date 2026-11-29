"""The harness's database: its own fixed name, or a run's own under it, never another.

A play-through gives its server a fresh database (HARNESS_DB_NAME) so its seeded
tables take the same codes every run (apps.core.seed). The live server's settings
never read the name.
"""

import importlib
import sys

import pytest

RUN_OWN = "midnight_village_harness_pf_40123"


def _harness(monkeypatch, name):
    if name is None:
        monkeypatch.delenv("HARNESS_DB_NAME", raising=False)
    else:
        monkeypatch.setenv("HARNESS_DB_NAME", name)
    sys.modules.pop("config.settings.harness", None)
    return importlib.import_module("config.settings.harness").DATABASES["default"]


def test_a_play_through_run_gets_a_database_of_its_own(monkeypatch):
    assert _harness(monkeypatch, RUN_OWN)["NAME"] == RUN_OWN


@pytest.mark.parametrize(
    "name",
    [
        None,
        "",
        "midnight_village_dev",
        "midnight_village_harness",
        "midnight_village_harness_x; DROP DATABASE mv",
        "mv_midnight_village_harness_x",
    ],
)
def test_any_other_name_leaves_the_harness_on_its_shared_database(monkeypatch, name):
    assert _harness(monkeypatch, name)["NAME"] == "midnight_village_harness"


def test_the_harness_never_renames_the_development_database(monkeypatch):
    _harness(monkeypatch, RUN_OWN)
    development = importlib.import_module("config.settings.development")
    assert development.DATABASES["default"]["NAME"] != RUN_OWN


def test_the_live_settings_never_read_the_harness_database_name(monkeypatch):
    from tests.onuw.test_vercel_settings import load

    monkeypatch.setenv("HARNESS_DB_NAME", RUN_OWN)
    s = load(monkeypatch)
    assert s.DEBUG is False
    assert s.DATABASES["default"]["NAME"] == "mv"
