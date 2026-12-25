"""The app times a request under its address, and keeps only the words it knows
(``apiWords``). A new address whose word is missing there is red here, beside the change
that adds it, and not only in the app's own tests."""

from __future__ import annotations

import re
from pathlib import Path

from apps.observe.vocabulary import route_words

RECORDS = Path(__file__).parents[3] / "frontend/lib/core/perf/perf_records.dart"


def test_the_apps_words_are_the_words_of_the_servers_addresses() -> None:
    listed = re.search(r"const apiWords = \{(.*?)\};", RECORDS.read_text(), re.S)
    assert listed is not None

    assert set(re.findall(r"'([^']+)'", listed[1])) == route_words()
