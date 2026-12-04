"""A settings module never changes the one it is built on.

``from .base import *`` shares base's dicts and lists: a module that changes one in
place (``REST_FRAMEWORK["..."] = ...``) changes base for the whole process, so a test
that reads base passes or fails by which tests ran before it.
"""

from __future__ import annotations

import copy
import importlib
import pkgutil
import sys

import pytest

import config.settings
from config.settings import base

NEEDED = {
    "SECRET_KEY": "not-a-real-secret",
    "DB_USER": "app",
    "DB_PASSWORD": "p",
    "DB_HOST": "db.example.com",
    "DATABASE_URL": "postgres://app:p@db.example.com:5432/mv",
    "REDIS_URL": "redis://cache.example.com:6379",
}


def _modules() -> list[str]:
    return sorted(
        f"config.settings.{info.name}"
        for info in pkgutil.iter_modules(config.settings.__path__)
        if info.name != "base"
    )


def _base() -> dict[str, object]:
    return {
        name: copy.deepcopy(value)
        for name, value in vars(base).items()
        if name.isupper()
    }


@pytest.mark.parametrize("module", _modules())
def test_loading_a_settings_module_leaves_base_as_it_was(module, monkeypatch) -> None:
    for name, value in NEEDED.items():
        monkeypatch.setenv(name, value)
    before = _base()
    loaded = sys.modules.pop(module, None)
    try:
        importlib.import_module(module)
    finally:
        sys.modules.pop(module, None)
        if loaded is not None:
            sys.modules[module] = loaded

    changed = sorted(name for name, value in _base().items() if before[name] != value)
    assert not changed, (
        f"{module} changed base's {changed} in place. Fix: build a new value"
        " ({**BASE, ...}) instead of assigning into the imported one"
    )
