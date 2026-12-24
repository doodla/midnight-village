"""The arithmetic of an opening (openings.py): what the first screen took, and what came
after it, kept apart. Times are ms from the navigation's start unless a name says else."""


class Coming:
    """The files a page has asked for and not got. The clock is the caller's, in s."""

    def __init__(self):
        self.now, self.last = {}, 0.0

    def asked(self, name, url):
        if url.startswith("http"):
            self.now[name] = url

    def came(self, name, at):
        if name in self.now:
            del self.now[name]
            self.last = at


def empty(ranges):
    """Is a picture one colour, but for its JPEG's noise? `ranges`: (lowest, highest) of
    each colour."""
    return all(high - low < 16 for low, high in ranges)


def there(at, changed, coming, still, empty=False):
    """Is the screen all there at `at`? Its picture (last `changed`) has held still, is
    not `empty` (the app's first frame, not drawn yet), and no file is coming, or came
    too lately to be drawn: a page waiting for its picture holds still too."""
    return not empty and not coming.now and at - max(changed, coming.last) > still


def busy_ms(looks, at):
    """The page's main thread's own processor time from the navigation to `at`: between
    the two looks (Chrome's Performance.getMetrics, thread time) around it. None when
    nobody looked after `at`."""
    if not looks:
        return None
    opened = looks[-1]["NavigationStart"]
    before = (0.0, 0.0)
    for look in looks:
        if look["NavigationStart"] != opened:
            continue
        now = ((look["Timestamp"] - opened) * 1000, look["TaskDuration"] * 1000)
        if now[0] >= at:
            share = (at - before[0]) / (now[0] - before[0])
            return before[1] + (now[1] - before[1]) * share
        before = now
    return None


def long_tasks(tasks, screen_ms):
    """`tasks`: [start, length] of each task over 50 ms."""
    lengths = [length for start, length in tasks if start < screen_ms]
    return {
        "count": len(lengths),
        "total": sum(lengths),
        "longest": max(lengths, default=0),
    }


def together(spans, start, end):
    """How much of [start, end) at least one of `spans` covers."""
    covered, reached = 0.0, start
    for a, b in sorted(spans):
        a, b = max(a, reached), min(b, end)
        if b > a:
            covered += b - a
            reached = b
    return covered


ICON = "/favicon.ico"  # Chrome asks for it by itself; the app never does.


def failed(log, called_off=()):
    """Each file of the server's log (app_server.py) that was missing or cut short, but
    for the page's own requests for `called_off`: the page itself ended those."""
    return [
        f"{path} ({status if status >= 400 else 'dropped'})"
        for _, _, path, status, _, workers, whole in log
        if path != ICON
        and (status >= 400 or not (whole or (path in called_off and not workers)))
    ]


def answers(log, opened, screen_ms):
    """The server's log of one visit (app_server.py): the app's own files cut at the
    first screen, the worker's own whenever they came. `opened`: the navigation's start,
    in the log's own clock (s)."""
    screen = opened + screen_ms / 1000
    workers = [line for line in log if line[1] >= opened and line[5]]
    log = [line for line in log if line[1] >= opened and not line[5]]
    first = [line for line in log if line[1] <= screen]
    later = [line for line in log if line[1] > screen]
    spans = [(line[0], line[1]) for line in log]
    return {
        "files": len(first),
        "unchanged": sum(1 for line in first if line[3] == 304),
        "kb": sum(line[4] for line in first) / 1000,
        "downloading_ms": together(spans, opened, screen) * 1000,
        "files_after": len(later),
        "kb_after": sum(line[4] for line in later) / 1000,
        "files_worker": len(workers),
        "kb_worker": sum(line[4] for line in workers) / 1000,
    }
