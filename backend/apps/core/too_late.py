"""A request the phone has given up on makes nothing.

The app waits 10 s for an answer (``frontend/lib/core/api/api_client.dart``), then says
"Not sent." with "Try again". Had the first request gone through after that, whatever
kept it, one person would have two accounts or two tables. So the requests where a second
try makes a second thing (a guest account, a table) call ``check`` as the last thing in
their transaction: past ``LIMIT`` everything is rolled back, and the answer is a 503,
which the app shows as "Not sent." with "Try again" too.

``LIMIT`` counts from the request's arrival (``server_timing.waited``) and is 1.5 s below
the app's 10. The app counts from its own tap: on a new line that is the connection (two
trips), the browser's question whether it may ask, and the request itself, then the
commit and the way back. Four or five trips of a quarter of a second fit. Nothing waits
for the limit: a request that is on time never notices it.

Every other request of the app is harmless when it comes twice (the contract's section 9,
``tests/onuw/test_resend.py``), so none is ever thrown away.

What is left: a commit that is itself slow, and an answer lost on its way back.
"""

from __future__ import annotations

from rest_framework import status
from rest_framework.exceptions import APIException

from . import server_timing

LIMIT = 8.5


class TooLateError(APIException):
    status_code = status.HTTP_503_SERVICE_UNAVAILABLE
    default_detail = "This took too long, so nothing was done."
    default_code = "too_late"


def check() -> None:
    """Raise ``TooLateError`` when the phone has given up on this request, or is about
    to. Inside the transaction, after its last query. Asks the database nothing."""
    waited = server_timing.waited()
    if waited is not None and waited >= LIMIT:
        raise TooLateError
