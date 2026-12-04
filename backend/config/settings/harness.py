"""
Harness settings — for the deterministic integration-test harness ONLY.

Inherits development (DEBUG=True, InMemoryChannelLayer, CORS open) but points at a
THROWAWAY database so the harness never touches dev data, and relaxes the guest
throttle so a suite can create many guests rapidly without 429s.

Game timers are per-game settings (lobby ``settings``), not Django settings, so
the harness sets them when it creates a table: it passes ``night_min_window_seconds``
and ``night_doppelganger_window_seconds`` of 0 (and the other timers 0) so the
two-window night closes as soon as every actor has submitted, and uses the
DEBUG fire-timer hook or the host's advance-wave to close a window early. A
scenario that wants the real window lengths passes the real values.

NOTE: GuestCreateView sets its own throttle (``SignUpThrottle``, scope "sign_up"),
so we relax by raising that rate, not by clearing DEFAULT_THROTTLE_CLASSES.
"""

import os
import re

from .development import *
from .development import DATABASES, REST_FRAMEWORK

# Throwaway DB — ALWAYS this fixed name, never dev. We deliberately do NOT honor
# DB_NAME (development.py does): an exported DB_NAME=midnight_village_dev would
# otherwise aim the harness's migrate / throwaway-data workflow at the dev
# database. The `harness-serve` recipe createdb's this same name.
# A run of its own (`tool/phone_frames/run.sh`): HARNESS_DB_NAME names a fresh
# throwaway database, so a seeded table (apps.core.seed) takes the same code every
# run. Only a name under the harness's own is taken, never dev's.
HARNESS_DB = "midnight_village_harness"
_OWN = os.environ.get("HARNESS_DB_NAME", "")
_OWN_OK = re.fullmatch(HARNESS_DB + r"_[A-Za-z0-9_]+", _OWN) is not None
DATABASES = {
    **DATABASES,
    "default": {**DATABASES["default"], "NAME": _OWN if _OWN_OK else HARNESS_DB},
}

# Effectively disable rate limiting for the harness (high ceiling beats removing
# the class, since the guest view sets its throttle explicitly).
REST_FRAMEWORK = {
    **REST_FRAMEWORK,
    "DEFAULT_THROTTLE_RATES": {
        "sign_up": "1000000/minute",
        "online_stats": "1000000/minute",
        "field_summary": "1000000/minute",
        "field_report": "1000000/minute",
    },
}
