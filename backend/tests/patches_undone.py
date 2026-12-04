# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""A test leaves the server's code as it found it.

``mock.patch`` swaps a name in a module for a stand-in and puts the original back when
it ends. It is not thread-safe: two threads patching one name at once each keep the
other's stand-in as "the original", so the one that ends last puts a mock back for the
rest of the process. That happened (main, 4 December 2026): two threads patched the
lobby views' ``get_channel_layer`` to answer None, and every later test in that worker
had lobby views that sent no socket message, so the tap budget failed far away, only in
some orders.

So every test runs under this watch (``tests/conftest.py``): before the first test every
``apps`` module is loaded (but migrations), so that what a test patches was there before
it; before each test and its fixtures, the names of every loaded ``apps`` and ``config``
module are noted; after it
and its fixtures, a name holding a mock it did not hold before, or a function, class or
module replaced by something else, fails the test that did it, with its file and line,
and is put back, so the tests after it run on the real code. A module reloaded
(``importlib.reload``) is not a change: its functions come back under the same names.

What it cannot see: a name outside ``apps`` and ``config``, or a value changed in place
(a dict or list a test fills and leaves).
"""

from __future__ import annotations

import importlib
import inspect
import pkgutil
import sys
from collections.abc import Generator
from types import ModuleType
from typing import Any
from unittest.mock import NonCallableMock

import pytest

OURS = ("apps.", "config.")
_MISSING = object()
_NOTED = pytest.StashKey[dict[str, dict[str, Any]]]()

Names = dict[str, dict[str, Any]]


def _ours() -> list[tuple[str, ModuleType]]:
    return [
        (name, module)
        for name, module in list(sys.modules.items())
        if name.startswith(OURS) and isinstance(module, ModuleType)
    ]


def load_ours() -> None:
    """Load every ``apps`` module but migrations (one that needs a package this
    environment lacks stays unloaded)."""
    import apps

    for found in pkgutil.walk_packages(apps.__path__, "apps."):
        if ".migrations" in found.name:
            continue
        try:
            importlib.import_module(found.name)
        except ImportError:
            continue


def noted() -> Names:
    """Every name of every loaded ``apps`` and ``config`` module, as it is now."""
    return {name: dict(vars(module)) for name, module in _ours()}


def _definition(value: Any) -> bool:
    return (
        inspect.isfunction(value)
        or inspect.isclass(value)
        or inspect.ismodule(value)
        or inspect.isbuiltin(value)
    )


def _same_definition(original: Any, value: Any) -> bool:
    """The same function or class made again (its module reloaded)."""
    return (
        _definition(value)
        and type(value) is type(original)
        and getattr(value, "__module__", None) == getattr(original, "__module__", 0)
        and getattr(value, "__qualname__", None) == getattr(original, "__qualname__", 0)
    )


def _wrong(original: Any, value: Any) -> bool:
    if value is original:
        return False
    if issubclass(type(value), NonCallableMock):
        return True
    return _definition(original) and not _same_definition(original, value)


def left_behind(before: Names) -> list[str]:
    """Each name changed since ``before`` that a test must undo, put back as it was
    (a name the module did not have is taken away again)."""
    found = []
    for name, module in _ours():
        had = before.get(name)
        for attr, value in list(vars(module).items()):
            original = _MISSING if had is None else had.get(attr, _MISSING)
            if original is _MISSING:
                if not issubclass(type(value), NonCallableMock):
                    continue
            elif not _wrong(original, value):
                continue
            found.append(f"{name}.{attr}")
            if had is None:
                continue
            if original is _MISSING:
                delattr(module, attr)
            else:
                setattr(module, attr, original)
    return found


@pytest.hookimpl(wrapper=True, tryfirst=True)
def pytest_runtest_setup(item: pytest.Item) -> Generator[None]:
    if _NOTED not in item.session.stash:
        load_ours()
        item.session.stash[_NOTED] = {}
    item.stash[_NOTED] = noted()
    return (yield)


@pytest.hookimpl(wrapper=True, trylast=True)
def pytest_runtest_teardown(
    item: pytest.Item, nextitem: pytest.Item | None
) -> Generator[None]:
    result = yield
    before = item.stash.get(_NOTED, None)
    if before is None:
        return result
    left = left_behind(before)
    if left:
        path, line, _ = item.location
        pytest.fail(
            f"{path}:{(line or 0) + 1}: left {', '.join(left)} changed after it ended (a"
            " patch not undone; mock.patch is not thread-safe, so two threads patching"
            " one name leave a mock behind). Put back for the tests after it. Fix:"
            " patch once in the test's own thread, around the threads, or undo the"
            " change in the test.",
            pytrace=False,
        )
    return result
