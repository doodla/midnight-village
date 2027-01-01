"""The single-process production settings can initialize Django's pool."""

import os
import subprocess
import sys
from pathlib import Path

import pytest


@pytest.mark.unit
def test_production_can_construct_the_postgres_pool():
    # Use a separate process so Django loads the actual production settings.
    # Inspect the unopened pool without making a connection.
    env = {
        **os.environ,
        "DJANGO_SETTINGS_MODULE": "config.settings.production",
        "SECRET_KEY": "test-only",
        "DB_USER": "test",
        "DB_PASSWORD": "test",
        "DB_HOST": "localhost",
    }
    probe = (
        "import django; django.setup(); "
        "from django.db import connection; "
        "print(connection.pool is not None and connection.pool.closed)"
    )
    run = subprocess.run(  # noqa: S603  (fixed interpreter and probe)
        [sys.executable, "-c", probe],
        env=env,
        cwd=Path(__file__).resolve().parents[2],
        capture_output=True,
        text=True,
        check=True,
    )
    assert run.stdout.strip() == "True", run.stderr
