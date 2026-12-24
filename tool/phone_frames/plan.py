"""Which moments a run measures (`Plan`), and how it ends early: `Lost`, `Enough`."""


def named(words, name):
    """Does `words` (comma-separated, each a case-insensitive part of a name, as
    `--moments` takes them) name this moment?"""
    parts = [w.strip().lower() for w in (words or "").split(",") if w.strip()]
    return any(w in name.lower() for w in parts)


class Lost(Exception):
    """The measured pass did not do what the map pass did at this step."""

    def __init__(self, name, why):
        super().__init__(f"{name}: {why}")
        self.name, self.why = name, why


class Enough(Exception):
    """Every moment the plan asked for is measured."""


class Plan:
    """The moments to measure (None: all) and the last of them, where the run ends."""

    def __init__(self, names=None, last=None):
        self.names = None if names is None else set(names)
        self.last = last

    def wants(self, name):
        return self.names is None or name in self.names
