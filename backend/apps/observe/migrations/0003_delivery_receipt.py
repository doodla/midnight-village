"""A separate table for retries. Old servers still write summaries as before."""

from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("observe", "0002_server_count")]

    operations = [
        migrations.RunSQL("SET LOCAL lock_timeout = '5s'", migrations.RunSQL.noop),
        migrations.CreateModel(
            name="DeliveryReceipt",
            fields=[
                (
                    "digest",
                    models.BinaryField(
                        max_length=32, primary_key=True, serialize=False
                    ),
                ),
                ("hour", models.DateTimeField(db_index=True)),
            ],
        ),
    ]
