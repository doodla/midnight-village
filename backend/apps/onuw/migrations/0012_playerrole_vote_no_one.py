"""A vote for no one: ``PlayerRole.vote_no_one`` (issue #339).

Safe to run while the previous code still serves (see "Deploy-safe changes" in
backend/CLAUDE.md): the first operation sets a lock timeout, so an ALTER that
cannot get its lock fails the deploy at once instead of blocking the live site
behind it, and the new NOT NULL column has a database default (false), so the
old code's INSERTs (the deal's ``bulk_create``, which omits it) keep working.
Nothing is backfilled: no finished game had a vote for no one.
"""

from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [
        ("onuw", "0011_playerrole_asked"),
    ]

    operations = [
        migrations.RunSQL("SET LOCAL lock_timeout = '5s'", migrations.RunSQL.noop),
        migrations.AddField(
            model_name="playerrole",
            name="vote_no_one",
            field=models.BooleanField(
                db_default=False,
                default=False,
                help_text="The vote is for no one (vote_target is then null)",
            ),
        ),
    ]
