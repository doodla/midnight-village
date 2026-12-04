"""The watch of ``tests/patches_undone.py``: a patch left behind is named and put back."""

from __future__ import annotations

import gc
import sys
import types
import weakref
from unittest.mock import patch

from channels.layers import get_channel_layer

from apps.core import views
from tests.patches_undone import left_behind, noted

NAME = "get_channel_layer"
LAYER = f"apps.core.views.{NAME}"
SETTINGS = "test"
ADDED = "a_handler_for_this_test"


def test_two_threads_patching_one_name_leave_a_mock_behind_which_is_named_and_put_back() -> (
    None
):
    before = noted()
    first = patch(LAYER, return_value=None)
    second = patch(LAYER, return_value=None)
    # Two threads' patches, in the order a race can run them: each keeps the
    # other's stand-in as the original, so the last to end puts a mock back.
    first.__enter__()
    second.__enter__()
    first.__exit__(None, None, None)
    second.__exit__(None, None, None)
    assert views.get_channel_layer is not get_channel_layer

    assert left_behind(before) == [LAYER]
    assert views.get_channel_layer is get_channel_layer


def test_a_function_swapped_for_another_object_is_named_and_put_back() -> None:
    before = noted()
    setattr(views, NAME, lambda: None)

    assert left_behind(before) == [LAYER]
    assert views.get_channel_layer is get_channel_layer


def test_a_name_a_patch_added_is_taken_away_again() -> None:
    before = noted()
    patch(f"{views.__name__}.added_by_a_test", create=True).start()

    assert left_behind(before) == [f"{views.__name__}.added_by_a_test"]
    assert not hasattr(views, "added_by_a_test")


def test_a_patch_undone_and_a_function_made_again_are_left_alone() -> None:
    before = noted()
    with patch(LAYER, return_value=None):
        pass
    # What ``importlib.reload`` does to each function: the same one, made again.
    again = types.FunctionType(
        get_channel_layer.__code__,
        get_channel_layer.__globals__,
        get_channel_layer.__name__,
        get_channel_layer.__defaults__,
    )
    again.__qualname__ = get_channel_layer.__qualname__
    setattr(views, NAME, again)
    try:
        assert left_behind(before) == []
    finally:
        setattr(views, NAME, get_channel_layer)


def test_a_module_loaded_again_is_left_alone() -> None:
    package = sys.modules["config.settings"]
    loaded = getattr(package, SETTINGS)
    before = noted()
    setattr(package, SETTINGS, types.ModuleType(loaded.__name__))
    try:
        assert left_behind(before) == []
    finally:
        setattr(package, SETTINGS, loaded)


def test_the_watch_keeps_no_function_alive() -> None:
    def handler() -> None:
        return None

    handler.__module__ = views.__name__
    setattr(views, ADDED, handler)
    try:
        before = noted()
        # A library that registered it by weak reference sees it go with its name.
        registered = weakref.ref(handler)
        del handler
        delattr(views, ADDED)
        gc.collect()
        assert registered() is None
        assert left_behind(before) == []
    finally:
        if hasattr(views, ADDED):
            delattr(views, ADDED)
