# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Deliberate breaks of the scans of the app: the one listing of `lib/` every scan reads
(frontend/test/helpers/lib_scan.dart) and the rule that no test keeps a loop of its own;
part of breaks_app.APP (tool/prove_guards.py)."""

from breaks_kit import Break, Edit

LIB_SCAN = "frontend/test/helpers/lib_scan.dart"
LISTED = "        if (entity is File) entity.path.replaceAll(r'\\', '/'),\n"
LOOPS = "frontend/test/design_system/feel/loops_only_here_test.dart"
LOOPS_READ = (
    "      for (final file in libFiles(\n"
    "        allowed: const {_ambient: 'Ambient, the one place that loops'},\n"
    "      ))\n"
    "        if (file.text.contains('.repeat(')) file.path,\n"
)
FIXTURES = "frontend/test/helpers/contract/fixture_sources_test.dart"

SCANS: tuple[Break, ...] = (
    Break(
        name="a_scan_of_lib_skips_a_folder",
        promise="guards-hold",
        why="the listing every scan of lib/ reads skips lib/design_system/night/, so every"
        " rule passes on files it never read",
        edits=(
            Edit(
                LIB_SCAN,
                LISTED,
                "        if (entity is File && !entity.path.contains('/night/'))\n"
                "          entity.path.replaceAll(r'\\', '/'),\n",
            ),
        ),
        tests=(
            "frontend/test/helpers/lib_scan_test.dart::"
            "every scan reads every file git holds in lib/",
        ),
        guards=(LIB_SCAN,),
    ),
    Break(
        name="a_scan_keeps_its_own_loop_over_lib",
        promise="guards-hold",
        why="a rule lists lib/ itself again, with its own filters, instead of libFiles",
        edits=(
            Edit(
                LOOPS,
                LOOPS_READ,
                "      for (final file in Directory('lib').listSync(recursive: true))\n"
                "        if (file is File && file.path != _ambient && _repeats(file.path))\n"
                "          file.path,\n",
            ),
        ),
        tests=(
            f"{FIXTURES}::no test bypasses the guard with its own loop over lib/"
            " (read it with libFiles, lib_scan.dart)",
        ),
    ),
)
