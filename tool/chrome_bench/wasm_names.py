"""The names of a trace's WebAssembly, for chrome_trace.py: which library a wasm file
or a `.js.symbols` file is, each drawing library's own names, and what stays nameless.

A build's drawing library is one of the files under its `canvaskit/` folder:
`skwasm.wasm` or `skwasm_heavy.wasm` (the --wasm build, drawing on its own thread),
`canvaskit.wasm` or `chromium/canvaskit.wasm` (the JavaScript build). Each has its own
`<name>.js.symbols` beside it ("index:name" a line), and an index names a function of
that file only. The Dart of a --wasm build is `main.dart.wasm`; a release build keeps
no names in it and this bench reads no source map for it.
"""

import re

DART_WASM = "main.dart.wasm: Dart, unnamed (the app, Flutter and its engine)"
NAMELESS = re.compile(r"wasm-function\[\d+\]|\$?func\d+|")
SYMBOLS_HELP = (
    "a drawing library's names, <build>/canvaskit/skwasm.js.symbols (or skwasm_heavy,"
    " canvaskit, chromium/canvaskit): once per library"
)


def library_of(path):
    """`skwasm`, `skwasm_heavy`, `canvaskit`, `chromium/canvaskit`, ... for a wasm file's
    address or a symbols file's path: its place under `canvaskit/`, less the suffix."""
    path = path.split("?", 1)[0].split("#", 1)[0]
    _, cut, tail = path.rpartition("/canvaskit/")
    if not cut:
        parts = path.rsplit("/", 2)
        tail = "/".join(parts[-2:]) if parts[-2:-1] == ["chromium"] else parts[-1]
    for suffix in (".js.symbols", ".wasm", ".symbols"):
        if tail.endswith(suffix):
            return tail[: -len(suffix)]
    return tail


def wasm_symbols(path):
    """{index: name} from one `.js.symbols` file, with C++ argument lists cut."""
    out = {}
    with open(path) as f:
        for line in f:
            index, _, name = line.rstrip("\n").partition(":")
            name = re.sub(r"\\([0-9a-f]{2})", lambda m: chr(int(m.group(1), 16)), name)
            out[index] = name.split("(", 1)[0][:90]
    return out


def symbols_of(paths):
    """{library: {index: name}} of every symbols file given."""
    return {library_of(p): wasm_symbols(p) for p in paths}


def notes(ran, unnamed, given, dart_wasm, mapped, js_ran):
    """Plain lines on what a trace's functions could not be named by: `ran` the drawing
    libraries that ran, `unnamed` those of them without symbols, `given` those with
    symbols, `dart_wasm` whether nameless Dart in main.dart.wasm ran, `mapped` whether a
    source map was given and `js_ran` whether main.dart.js ran."""
    out = []
    if dart_wasm:
        out.append(
            "main.dart.wasm (Dart compiled to wasm) keeps no names and this bench reads no"
            " source map for it: its time is one part, not split into the app, Flutter"
            " and its engine"
        )
    if mapped and not js_ran:
        out.append(
            "--map: main.dart.js never ran in this trace, so the map named nothing"
        )
    for lib in sorted(unnamed):
        out.append(
            f"{lib}.wasm ran without --wasm-symbols <build>/canvaskit/{lib}.js.symbols:"
            " its functions are numbered, not named"
        )
    for lib in sorted(set(given) - set(ran)):
        out.append(f"--wasm-symbols {lib}: that library never ran in this trace")
    return out
