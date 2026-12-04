"""A server a test forks runs sync code whatever ran before it (tests/forks.py)."""

import os
from concurrent.futures import TimeoutError as FutureTimeout

from asgiref.sync import SyncToAsync


def test_a_forked_child_runs_thread_sensitive_work_after_the_parent_started_its_thread():
    SyncToAsync.single_thread_executor.submit(lambda: None).result(timeout=5)

    pid = os.fork()
    if pid == 0:
        try:
            done = SyncToAsync.single_thread_executor.submit(lambda: 7).result(
                timeout=5
            )
            os._exit(0 if done == 7 else 2)
        except FutureTimeout:
            os._exit(1)
    _, status = os.waitpid(pid, 0)

    assert os.waitstatus_to_exitcode(status) == 0, (
        "a forked server's database work never runs: its executor's thread was not"
        " forked with it, so every socket it serves is reset"
    )
