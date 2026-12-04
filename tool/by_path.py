"""A script loaded from its file as a fresh module: `from by_path import load`.

Tests and tools load a script this way to set its ROOT or other names on a copy of
their own, never on the one `import` shares. The module's names are known only once
it has run, so it is typed `Any`.
"""

import importlib.util
import sys
from importlib.machinery import SourceFileLoader
from pathlib import Path
from typing import Any


def load(path: Path, name: str | None = None, *, keep: bool = False) -> Any:
    """The script at `path`, run as module `name` (its file's stem by default).
    `keep` leaves it in sys.modules, which a dataclass in it needs."""
    name = name or path.stem
    if not path.is_file():
        raise FileNotFoundError(f"{path}: no such script to load")
    loader = SourceFileLoader(name, str(path))
    spec = importlib.util.spec_from_loader(name, loader)
    if spec is None:
        raise ImportError(f"{path}: cannot be loaded as a module")
    module = importlib.util.module_from_spec(spec)
    if keep:
        sys.modules[name] = module
    loader.exec_module(module)
    return module
