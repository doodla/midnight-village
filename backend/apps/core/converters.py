"""How a table's code is read out of an address, the same for a route and a socket."""

import re

from django.urls import register_converter
from django.urls.converters import StringConverter

# What a code can be made of (``Lobby.code``: at most six characters).
CODE = re.compile(r"[0-9A-Za-z]{1,6}")


class CodeConverter(StringConverter):
    """``<code:code>``: anything that cannot be a code (a NUL, half a character) is read
    as the empty one, which no table has, so it is answered like any unknown code and
    never reaches the database, which refuses some of it with an error."""

    def to_python(self, value: str) -> str:
        return value if CODE.fullmatch(value) else ""


register_converter(CodeConverter, "code")
