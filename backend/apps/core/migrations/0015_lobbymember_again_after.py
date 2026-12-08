"""A member's "Play again" mark after a finished game: ``LobbyMember.again_after``.

Safe to run while the previous code still serves (see "Deploy-safe changes" in
backend/CLAUDE.md): the first operation sets a lock timeout, and the new NOT NULL
column has a database default (""), so the old code's INSERTs (which omit it) keep
working. Nothing is backfilled: no member has a mark yet.
"""

from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [
        ("core", "0014_lobby_rev"),
    ]

    operations = [
        migrations.RunSQL("SET LOCAL lock_timeout = '5s'", migrations.RunSQL.noop),
        migrations.AddField(
            model_name="lobbymember",
            name="again_after",
            field=models.CharField(
                blank=True, db_default="", default="", max_length=64
            ),
        ),
    ]
