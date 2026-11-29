"""Every table the tool makes is seeded, so two plays of one commit draw the same tables.

A table's code is its QR and its players' badges (backend/apps/core/tokens.py), so a
code drawn by chance differs on every screen of two films of one commit. A DEBUG
server reads `debug.seed` on the request that makes a table and on its deal
(backend/apps/core/seed.py; docs/dev/debug-harness/contract.md); `Seeded` adds it to
both, with the script's forced roles (`forced`, filled by phone_frames.Table.force) on
the deal. On run.sh's fresh database the same tables made in the same order get the
same codes every run. Every phone (phone_frames.phone, by `watch`) and the bots
(phone_frames.Bots.call, by `body`) go through one `Seeded` per pass, so a new table
or a new phone in script.py is seeded without a word about it.
"""

import json
import re
import sys

SEED = 246
# The requests that make a table and deal it, by a phone or a bot.
TABLE_MADE = re.compile(r"/api/lobbies/$")
DEALT = re.compile(r"/api/onuw/lobbies/[^/]+/start/$")


def seeds(url):
    """Is `url` a request that makes a table or deals it?"""
    return bool(TABLE_MADE.search(url) or DEALT.search(url))


class Seeded:
    def __init__(self, seed=SEED, dump=False):
        self.seed, self.dump, self.forced = seed, dump, {}

    def body(self, url, body):
        """The request's JSON body with this pass's `debug` added (others untouched)."""
        debug = {**(body.get("debug") or {}), "seed": self.seed}
        if TABLE_MADE.search(url):
            return {**body, "debug": debug}
        if DEALT.search(url):
            if self.forced:
                debug["forced_assignment"] = self.forced
            if self.dump:
                print(f"[start] {url} {debug}", file=sys.stderr)
            return {**body, "debug": debug}
        return body

    async def route(self, route):
        if route.request.method != "POST":
            await route.continue_()
            return
        body = self.body(route.request.url, json.loads(route.request.post_data or "{}"))
        await route.continue_(post_data=json.dumps(body))

    async def watch(self, page):
        """Seed every table `page` makes and every deal it starts."""
        for made in (TABLE_MADE, DEALT):
            await page.route(made, self.route)
