"""Names a failing test the moment it fails, as well as in the summary at the end.

A whole run takes minutes; a helper that asked for it as a job (tool/jobs.py) hears of a
`FAILED <test>` line as soon as it is printed (tool/job_run.py), instead of at the end.
With `-n auto` the main process hears every worker's reports, so it says it once.
The run's last lines say the shuffle's seed (`-q` drops pytest-randomly's own header line),
so a red run, a builder's or GitHub's, plays again with `--randomly-seed=N`.
"""

_CONFIG = []


def pytest_configure(config):
    _CONFIG[:] = [config]


def say(report, terminal) -> None:
    if not report.failed or terminal is None:
        return
    # after pytest's own `F` on the progress line, a line of its own
    getattr(terminal, "write", lambda text: None)("\n")
    if report.when == "call":
        terminal.write_line(f"FAILED {report.nodeid}")
    else:
        terminal.write_line(f"ERROR {report.nodeid} (in its {report.when})")


def pytest_runtest_logreport(report):
    if _CONFIG:
        say(report, _CONFIG[0].pluginmanager.get_plugin("terminalreporter"))


def pytest_terminal_summary(terminalreporter, exitstatus, config):
    seed = getattr(config.option, "randomly_seed", None)
    if seed is not None:
        terminalreporter.write_line(f"shuffled: replay with --randomly-seed={seed}")
