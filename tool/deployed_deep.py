"""The deep health step of tool/deployed_check.py: the live server reaches its database
and its Redis (`/api/health/?deep=1`, backend/apps/core/health.py).

Asked again after `AGAIN` seconds when it fails in any way, and red only when it fails both
times: a database that is slow to answer once is no outage. When the first ask named a
part and the second had no answer, both are said. The second ask waits `LIMIT` seconds at
most, so a watch (two looks) takes at most 2 x (`AGAIN` + `LIMIT`) = 40 seconds longer.

tool/live_watch.py reads "database failed" and "redis failed" in what it says: the words
stay, and why the database failed comes after them.
"""

import json
import time

AGAIN = 5
LIMIT = 15
# Said only from this list: the log is public.
WHY = ("slow", "slow_query", "refused", "error")


def names_a_part(said):
    return "database failed" in said or "redis failed" in said


def ask(api, call, failed, **limit):
    status, _, raw = call("GET", f"{api}/api/health/?deep=1", **limit)
    try:
        body = json.loads(raw)
    except ValueError:
        body = None
    if not isinstance(body, dict):
        raise failed(f"the server answered {status} and no JSON object")
    parts = {k: body.get(k) for k in ("database", "redis")}
    if status == 200 and body.get("status") == "ok" and None not in parts.values():
        return
    if status == 200 and None in parts.values():
        raise failed(
            "the server does not answer the deep check (a build from before it?)"
        )
    why = body.get("database_why")
    raise failed(
        f"the server answered {status}: database {parts['database']}"
        f"{f' ({why})' if why in WHY else ''}, redis {parts['redis']}."
        " A failed database: Neon (suspended at the month's limit, or down); a failed"
        " redis: Upstash (over its monthly commands, or down). Look in their consoles."
    )


def check(api, call, failed):
    try:
        return ask(api, call, failed)
    except Exception as error:  # noqa: BLE001 (whatever broke the first ask, the second decides)
        first = str(error) if isinstance(error, failed) else repr(error)
    print(f"      failed once, asked again in {AGAIN} s: {first}", flush=True)
    time.sleep(AGAIN)
    try:
        ask(api, call, failed, timeout=LIMIT)
    except Exception as error:
        second = str(error) if isinstance(error, failed) else repr(error)
        if names_a_part(first) and not names_a_part(second):
            raise failed(f"{second}. The first ask: {first}") from error
        raise
