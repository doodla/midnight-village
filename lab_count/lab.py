# lab.py <frontend dir>: the throwaway lab on a clean checkout of either side
import os
import runpy
import shutil
import sys

F = sys.argv[1]
L = os.path.dirname(os.path.abspath(__file__))
os.chdir(F)


def put(a, b):
    os.makedirs(os.path.dirname(b), exist_ok=True)
    shutil.copy(f"{L}/{a}", b)


for f in ("bare_js_stub.dart", "bare_js_web.dart", "papers.dart", "inv_canvas.dart"):
    put(f, f"lib/{f}")
put("inv_binding.dart", "test/inv/inv_binding.dart")
put("count_test.dart", "test/inv/count_test.dart")
runpy.run_path(f"{L}/canvas_edit.py")


def edit(p, *rs):
    s = open(p).read()
    for a, b in rs:
        if s.count(a) != 1:
            sys.exit(f"{p}: {s.count(a)} times: {a}")
        s = s.replace(a, b)
    open(p, "w").write(s)


edit(
    "lib/design_system/primitives/paper_surface.dart",
    (
        "import 'dart:ui' as ui;\n",
        "import 'dart:ui' as ui;\nimport 'package:flutter/rendering.dart' show RenderObject;\n",
    ),
    (
        "  static int _pixels = 0;\n",
        "  static int peak = 0;\n  static final made = <String>[];\n  static final refused = <PaperSurface>{};\n  static final oversize = <String>[];\n  static int get keptNow => _pixels;\n  static int get refusedNow => 0;\n  static int _pixels = 0;\n",
    ),
    (
        " > limit) {\n      return null;\n    }\n    final recorder",
        " > limit) {\n      refused.add(this);\n      return null;\n    }\n    final recorder",
    ),
    (
        "      _pixels += width * height;\n",
        "      _pixels += width * height;\n      made.add('${width}x$height ${RenderObject.debugActivePaint?.debugCreator}');\n      refused.remove(this);\n      if (_pixels > peak) peak = _pixels;\n",
    ),
    ("  void release() {\n", "  void release() {\n    refused.remove(this);\n"),
)
edit(
    "lib/features/speed/speed_script.dart",
    ("import 'hand.dart';", "import '../../papers.dart';\nimport 'hand.dart';"),
    (
        "    _playing = (moment: moment, from: now());\n",
        "    papersMark(moment.name, 'go');\n    _playing = (moment: moment, from: now());\n",
    ),
    (
        "    _playing = null;\n    await _rest();",
        "    _playing = null;\n    papersMark(moment.name, 'end');\n    await _rest();",
    ),
)
if len(sys.argv) > 2:  # counting: the test engine's canvas instead of #731's
    edit(
        "lib/design_system/primitives/torn_paper.dart",
        (
            "import 'dart:ui' as ui;",
            "import 'dart:ui' as ui;\nimport '../../inv_canvas.dart';",
        ),
        (
            "    final recorder = ui.PictureRecorder();\n    final canvas = Canvas(recorder);\n    _draw(TornPaper.watch?.call(canvas) ?? canvas, offset, configuration);",
            "    final recorder = invRecorder();\n    _draw(invCanvas(recorder), offset, configuration);",
        ),
    )
    edit(
        "test/flutter_test_config.dart",
        ("DrawnShapes.ensureInitialized()", "Inv()"),
        ("import 'helpers/drawn_shapes.dart';", "import 'inv/inv_binding.dart';"),
    )
