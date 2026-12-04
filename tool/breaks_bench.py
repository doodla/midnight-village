# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Deliberate breaks of the bench's build and its names (tool/phone_frames/, tool/chrome_bench/):
a bench that measures some other build than the deploy's, or names one library's work by
another's, answers the wrong question. Part of breaks_tools.TOOLS (tool/prove_guards.py)."""

from breaks_kit import Break, Edit

GUARDRAILS = ".claude/guardrails/tests"
BUILD_TESTS = f"{GUARDRAILS}/test_phone_frames_build.py"
NAMES_TESTS = f"{GUARDRAILS}/test_chrome_bench_builds.py"
APP_SERVER = "tool/phone_frames/app_server.py"
ISOLATED = "Cross-Origin-Opener-Policy: same-origin; Cross-Origin-Embedder-Policy: credentialless"


def _bench(name, why, edit, test) -> Break:
    return Break(name=name, promise="the-wall", why=why, edits=(edit,), tests=(test,))


BENCH_BUILD: tuple[Break, ...] = (
    _bench(
        "plain_phone_frames_builds_a_copy_of_the_deploys_flags",
        "the bench keeps its own copy of the deploy's flags, so a change to"
        " vercel_build.sh is measured as the old build",
        Edit(
            APP_SERVER,
            'flags = deployed_flags(os.path.join(front, "tool", "vercel_build.sh"))',
            'flags = "--wasm --no-web-resources-cdn"',
            within="plan",
        ),
        f"{BUILD_TESTS}::Plan.test_plain_follows_the_checkouts_own_files_whatever_they_say",
    ),
    _bench(
        "plain_phone_frames_serves_a_copy_of_the_deploys_headers",
        "the bench sends its own copy of the deploy's headers on every path, so"
        " vercel.json's own rules are never what is measured",
        Edit(
            APP_SERVER,
            'rules = deployed_headers(os.path.join(front, "vercel.json"))',
            f'rules = [(_pattern(EVERY), headers("{ISOLATED}"))]',
            within="plan",
        ),
        f"{BUILD_TESTS}::Plan.test_plain_follows_the_checkouts_own_files_whatever_they_say",
    ),
    _bench(
        "an_empty_flags_override_builds_the_default",
        "PHONE_FRAMES_FLAGS= is read as unset, so the JavaScript build is never made"
        " and the default is measured twice",
        Edit(
            APP_SERVER,
            'if "PHONE_FRAMES_FLAGS" in env:',
            'if env.get("PHONE_FRAMES_FLAGS"):',
            within="plan",
        ),
        f"{BUILD_TESTS}::Plan.test_set_empty_means_none_never_the_deploys_own",
    ),
    _bench(
        "an_empty_headers_override_serves_the_deploys",
        "PHONE_FRAMES_HEADERS= is read as unset, so the JavaScript build is served"
        " cross-origin isolated",
        Edit(
            APP_SERVER,
            'if "PHONE_FRAMES_HEADERS" in env:',
            'if env.get("PHONE_FRAMES_HEADERS"):',
            within="plan",
        ),
        f"{BUILD_TESTS}::Plan.test_set_empty_means_none_never_the_deploys_own",
    ),
    _bench(
        "a_first_screens_answer_is_kept_before_it_is_drawn",
        "the map pass keeps the cold load's answer as soon as its words arrive, before"
        " skwasm draws them, so the measured pass is lost on a blank picture",
        Edit(
            "tool/phone_frames/moments.py",
            "await self.record(name, wall, markers, empty)",
            "await self.record(name, wall, markers)",
            within="Run.cold",
        ),
        f"{BUILD_TESTS}::ColdAnswer.test_a_first_screen_is_kept_once_drawn_not_when_its_words_arrive",
    ),
    _bench(
        "one_drawing_librarys_symbols_name_another",
        "the first symbols file names every library's functions, so skwasm's time is"
        " given the names of skwasm_heavy's or CanvasKit's",
        Edit(
            "tool/chrome_bench/chrome_trace.py",
            "return said + self.wasm.get(lib, {}).get(index, fn)",
            "return said + next(iter(self.wasm.values()), {}).get(index, fn)",
            within="Trace._label",
        ),
        f"{NAMES_TESTS}::LabelTest.test_a_librarys_symbols_name_only_that_library",
    ),
)
